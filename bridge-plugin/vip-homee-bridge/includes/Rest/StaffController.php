<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Permissions\RoleMapper;

defined('ABSPATH') || exit;

/**
 * Manager-only seller administration.
 * Passwords are never returned or written to audit logs.
 */
final class StaffController
{
    public static function index($request)
    {
        try {
            $users = get_users([
                'role'    => 'vipb_seller',
                'number'  => 100,
                'orderby' => 'registered',
                'order'   => 'ASC',
            ]);

            $items = [];
            foreach ($users as $user) {
                if (!$user instanceof \WP_User) {
                    continue;
                }
                $items[] = self::payload($user);
            }

            return rest_ensure_response([
                'items' => $items,
                'count' => count($items),
            ]);
        } catch (\Throwable $e) {
            return new \WP_Error(
                'vipb_staff_unavailable',
                'دریافت فهرست فروشندگان انجام نشد.',
                ['status' => 500]
            );
        }
    }

    public static function create($request)
    {
        $username = sanitize_user((string) $request->get_param('username'), true);
        $display_name = sanitize_text_field((string) $request->get_param('display_name'));
        $email = sanitize_email((string) $request->get_param('email'));
        $password = (string) $request->get_param('password');

        if ($username === '' || strlen($username) < 3 || username_exists($username)) {
            return new \WP_Error(
                'vipb_invalid_username',
                'نام کاربری نامعتبر است یا قبلاً ثبت شده است.',
                ['status' => 400]
            );
        }

        if ($display_name === '') {
            return new \WP_Error(
                'vipb_invalid_display_name',
                'نام نمایشی فروشنده الزامی است.',
                ['status' => 400]
            );
        }

        if (strlen($password) < 8) {
            return new \WP_Error(
                'vipb_weak_password',
                'رمز اولیه باید حداقل ۸ نویسه داشته باشد.',
                ['status' => 400]
            );
        }

        if ($email !== '' && (!is_email($email) || email_exists($email))) {
            return new \WP_Error(
                'vipb_invalid_email',
                'ایمیل نامعتبر است یا قبلاً استفاده شده است.',
                ['status' => 400]
            );
        }

        $user_id = 0;

        try {
            $data = [
                'user_login'   => $username,
                'user_pass'    => $password,
                'display_name' => $display_name,
                'role'         => 'vipb_seller',
            ];

            if ($email !== '') {
                $data['user_email'] = $email;
            }

            $user_id = wp_insert_user($data);
            unset($password, $data);

            if (is_wp_error($user_id) || !is_numeric($user_id) || (int) $user_id < 1) {
                return new \WP_Error(
                    'vipb_staff_create_failed',
                    'ساخت حساب فروشنده انجام نشد.',
                    ['status' => 400]
                );
            }

            $user_id = (int) $user_id;
            $defaults = RoleMapper::default_seller_permissions();

            update_user_meta(
                $user_id,
                'vipb_seller_permissions',
                $defaults
            );
            delete_user_meta($user_id, 'vipb_app_disabled');

            $stored_permissions = get_user_meta(
                $user_id,
                'vipb_seller_permissions',
                true
            );
            $disabled = (bool) get_user_meta(
                $user_id,
                'vipb_app_disabled',
                true
            );

            $user = get_user_by('id', $user_id);

            $initialization_ok =
                $user instanceof \WP_User
                && in_array('vipb_seller', (array) $user->roles, true)
                && is_array($stored_permissions)
                && array_values($stored_permissions) === array_values($defaults)
                && !$disabled;

            if (!$initialization_ok) {
                // Fail closed: a partially initialized account must not remain a seller.
                $role_change = wp_update_user([
                    'ID'   => $user_id,
                    'role' => 'subscriber',
                ]);

                $quarantined = get_user_by('id', $user_id);
                $safe = !is_wp_error($role_change)
                    && $quarantined instanceof \WP_User
                    && !in_array('vipb_seller', (array) $quarantined->roles, true);

                if (!$safe) {
                    update_user_meta($user_id, 'vipb_app_disabled', 1);
                    $safe = (bool) get_user_meta(
                        $user_id,
                        'vipb_app_disabled',
                        true
                    );
                }

                self::audit('seller_creation_failed', $user_id, [
                    'result' => $safe
                        ? 'account_quarantined'
                        : 'quarantine_verification_failed',
                ]);

                return new \WP_Error(
                    'vipb_staff_initialization_failed',
                    $safe
                        ? 'حساب ساخته شد اما راه‌اندازی کامل نشد؛ دسترسی فروشندگی آن غیرفعال شد.'
                        : 'راه‌اندازی حساب ناقص ماند و غیرفعال‌سازی آن نیز تأیید نشد؛ بررسی فوری مدیر لازم است.',
                    ['status' => 500]
                );
            }

            self::audit('seller_created', $user_id);

            return rest_ensure_response([
                'item' => self::payload($user),
            ]);
        } catch (\Throwable $e) {
            unset($password, $data);

            $safe = false;

            if ($user_id > 0) {
                try {
                    $role_change = wp_update_user([
                        'ID'   => $user_id,
                        'role' => 'subscriber',
                    ]);

                    $quarantined = get_user_by('id', $user_id);
                    $safe = !is_wp_error($role_change)
                        && $quarantined instanceof \WP_User
                        && !in_array('vipb_seller', (array) $quarantined->roles, true);
                } catch (\Throwable $cleanup_error) {
                    $safe = false;
                }

                if (!$safe) {
                    try {
                        update_user_meta($user_id, 'vipb_app_disabled', 1);
                        $safe = (bool) get_user_meta(
                            $user_id,
                            'vipb_app_disabled',
                            true
                        );
                    } catch (\Throwable $cleanup_error) {
                        $safe = false;
                    }
                }

                try {
                    self::audit('seller_creation_failed', $user_id, [
                        'result' => $safe
                            ? 'account_quarantined'
                            : 'quarantine_verification_failed',
                    ]);
                } catch (\Throwable $audit_error) {
                    // Audit failure must not undo account quarantine.
                }
            }

            return new \WP_Error(
                'vipb_staff_create_failed',
                $safe
                    ? 'ساخت حساب کامل نشد؛ دسترسی فروشندگی حساب غیرفعال شد.'
                    : 'ساخت حساب کامل نشد؛ ایمن‌سازی حساب تأیید نشد و بررسی فوری مدیر لازم است.',
                ['status' => 500]
            );
        }
    }

    public static function update_permissions($request)
    {
        $user_id = absint($request->get_param('id'));
        $permissions = $request->get_param('permissions');
        $internal_manager = $request->get_param('internal_manager') === true;

        if (!$internal_manager && !is_array($permissions)) {
            return new \WP_Error(
                'vipb_invalid_permissions',
                'فهرست مجوزها معتبر نیست.',
                ['status' => 400]
            );
        }

        $user = get_user_by('id', $user_id);
        if (!$user instanceof \WP_User || !in_array('vipb_seller', (array) $user->roles, true)) {
            return new \WP_Error(
                'vipb_seller_not_found',
                'فروشنده موردنظر پیدا نشد.',
                ['status' => 404]
            );
        }

        $allowed = array_values(array_diff(RoleMapper::all_permissions(), RoleMapper::manager_only_permissions()));
        $clean = [];
        foreach (($internal_manager ? [] : $permissions) as $permission) {
            if (!is_string($permission) || !in_array($permission, $allowed, true)) {
                return new \WP_Error(
                    'vipb_invalid_permission',
                    'یکی از مجوزهای ارسالی معتبر نیست.',
                    ['status' => 400]
                );
            }
            if (!in_array($permission, $clean, true)) {
                $clean[] = $permission;
            }
        }

        try {
            update_user_meta($user_id, 'vipb_seller_permissions', $clean);
            if ($internal_manager) {
                update_user_meta($user_id, 'vipb_internal_manager', 1);
            } else {
                delete_user_meta($user_id, 'vipb_internal_manager');
            }

            $stored = get_user_meta($user_id, 'vipb_seller_permissions', true);
            $role_flag = (bool) get_user_meta($user_id, 'vipb_internal_manager', true);
            if (!is_array($stored) || array_values($stored) !== $clean || $role_flag !== $internal_manager) {
                self::audit('seller_permissions_updated', $user_id, [
                    'result' => 'meta_verification_failed',
                ]);

                return new \WP_Error(
                    'vipb_permissions_save_failed',
                    'ذخیره مجوزها تأیید نشد. لطفاً دوباره تلاش کنید.',
                    ['status' => 500]
                );
            }

            // Permission changes invalidate every previous app session.
            $revoked = SessionRepository::revoke_all_for_user($user_id, time());

            if ($revoked === null) {
                // Fail closed: disable the seller if old sessions cannot be revoked.
                update_user_meta($user_id, 'vipb_app_disabled', 1);
                $disabled = (string) get_user_meta($user_id, 'vipb_app_disabled', true) === '1';

                self::audit('seller_permissions_updated', $user_id, [
                    'result' => $disabled
                        ? 'session_revocation_failed_seller_disabled'
                        : 'session_revocation_and_disable_failed',
                ]);

                return new \WP_Error(
                    $disabled
                        ? 'vipb_permissions_session_error'
                        : 'vipb_permissions_security_error',
                    $disabled
                        ? 'نشست‌های قبلی لغو نشدند؛ حساب فروشنده برای حفظ امنیت غیرفعال شد.'
                        : 'لغو نشست‌ها و غیرفعال‌سازی فروشنده ناموفق بود. دسترسی او را فوراً بررسی کنید.',
                    ['status' => 500]
                );
            }

            self::audit('seller_permissions_updated', $user_id, [
                'permissions' => $clean,
                'internal_manager' => $internal_manager,
                'sessions_revoked' => $revoked,
            ]);

            $fresh = get_user_by('id', $user_id);

            return rest_ensure_response([
                'item' => self::payload($fresh instanceof \WP_User ? $fresh : $user),
            ]);
        } catch (\Throwable $e) {
            return new \WP_Error(
                'vipb_permissions_update_failed',
                'ذخیره مجوزهای فروشنده انجام نشد.',
                ['status' => 500]
            );
        }
    }

    public static function update_status($request)
    {
        $user_id = absint($request->get_param('id'));
        $active = $request->get_param('active');

        if (!is_bool($active)) {
            return new \WP_Error(
                'vipb_invalid_status',
                'وضعیت حساب باید فعال یا غیرفعال باشد.',
                ['status' => 400]
            );
        }

        $user = get_user_by('id', $user_id);
        if (!$user instanceof \WP_User || !in_array('vipb_seller', (array) $user->roles, true)) {
            return new \WP_Error(
                'vipb_seller_not_found',
                'فروشنده موردنظر پیدا نشد.',
                ['status' => 404]
            );
        }

        try {
            $revoked = 0;

            if ($active) {
                $revoked = SessionRepository::revoke_all_for_user($user_id, time());

                if ($revoked === null) {
                    self::audit('seller_status_updated', $user_id, [
                        'active' => true,
                        'result' => 'session_revocation_failed',
                    ]);

                    return new \WP_Error(
                        'vipb_status_session_error',
                        'نشست‌های قبلی لغو نشدند؛ حساب همچنان غیرفعال باقی ماند.',
                        ['status' => 500]
                    );
                }

                delete_user_meta($user_id, 'vipb_app_disabled');

                if ((bool) get_user_meta($user_id, 'vipb_app_disabled', true)) {
                    self::audit('seller_status_updated', $user_id, [
                        'active' => true,
                        'result' => 'meta_verification_failed',
                    ]);

                    return new \WP_Error(
                        'vipb_status_save_failed',
                        'فعال‌سازی حساب تأیید نشد.',
                        ['status' => 500]
                    );
                }
            } else {
                update_user_meta($user_id, 'vipb_app_disabled', 1);

                if (!(bool) get_user_meta($user_id, 'vipb_app_disabled', true)) {
                    self::audit('seller_status_updated', $user_id, [
                        'active' => false,
                        'result' => 'meta_verification_failed',
                    ]);

                    return new \WP_Error(
                        'vipb_status_save_failed',
                        'غیرفعال‌سازی حساب تأیید نشد.',
                        ['status' => 500]
                    );
                }

                $revoked = SessionRepository::revoke_all_for_user($user_id, time());

                if ($revoked === null) {
                    self::audit('seller_status_updated', $user_id, [
                        'active' => false,
                        'result' => 'session_revocation_failed',
                    ]);

                    return new \WP_Error(
                        'vipb_status_session_error',
                        'حساب غیرفعال شد، اما لغو نشست‌های قبلی با خطا روبه‌رو شد.',
                        ['status' => 500]
                    );
                }
            }

            self::audit('seller_status_updated', $user_id, [
                'active' => $active,
                'sessions_revoked' => $revoked,
            ]);

            $fresh = get_user_by('id', $user_id);

            return rest_ensure_response([
                'item' => self::payload($fresh instanceof \WP_User ? $fresh : $user),
            ]);
        } catch (\Throwable $e) {
            return new \WP_Error(
                'vipb_status_update_failed',
                'تغییر وضعیت حساب فروشنده انجام نشد.',
                ['status' => 500]
            );
        }
    }

    public static function delete($request)
    {
        $user_id = absint($request->get_param('id'));
        $user = get_user_by('id', $user_id);
        if (!$user instanceof \WP_User || !in_array('vipb_seller', (array) $user->roles, true)) {
            return new \WP_Error('vipb_seller_not_found', 'فروشنده موردنظر پیدا نشد.', ['status' => 404]);
        }
        try {
            $revoked = SessionRepository::revoke_all_for_user($user_id, time());
            if ($revoked === null) {
                return new \WP_Error('vipb_seller_delete_session_error', 'نشست‌های فروشنده لغو نشدند؛ حذف انجام نشد.', ['status' => 500]);
            }
            if (!function_exists('wp_delete_user')) {
                require_once ABSPATH . 'wp-admin/includes/user.php';
            }
            $deleted = wp_delete_user($user_id, function_exists('get_current_user_id') ? get_current_user_id() : 0);
            if (!$deleted || get_user_by('id', $user_id)) {
                return new \WP_Error('vipb_seller_delete_failed', 'حذف حساب فروشنده تأیید نشد.', ['status' => 500]);
            }
            self::audit('seller_deleted', $user_id, ['sessions_revoked' => $revoked]);
            return rest_ensure_response(['deleted' => true, 'seller_id' => $user_id]);
        } catch (\Throwable $e) {
            return new \WP_Error('vipb_seller_delete_failed', 'حذف حساب فروشنده انجام نشد.', ['status' => 500]);
        }
    }

    private static function payload(\WP_User $user): array
    {
        return [
            'id'           => (int) $user->ID,
            'username'     => (string) $user->user_login,
            'display_name' => (string) $user->display_name,
            'email'        => (string) $user->user_email,
            'active'       => !((bool) get_user_meta((int) $user->ID, 'vipb_app_disabled', true)),
            'internal_manager' => (bool) get_user_meta((int) $user->ID, 'vipb_internal_manager', true),
            'permissions'  => RoleMapper::resolve($user)['permissions'] ?? [],
        ];
    }

    private static function audit(string $action, int $seller_id, array $details = []): void
    {
        $context = Authenticator::context();
        $actor_id = 0;

        if (is_array($context) && isset($context['user']) && $context['user'] instanceof \WP_User) {
            $actor_id = (int) $context['user']->ID;
        }

        $details['seller_id'] = $seller_id;

        $audit_result = array_key_exists('result', $details)
            ? 'failure'
            : 'success';

        AuditLogger::log(
            $action,
            $audit_result,
            $actor_id > 0 ? $actor_id : null,
            null,
            $details
        );
    }
}
