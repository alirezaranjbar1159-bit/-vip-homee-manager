<?php
// SIMULATED tests: real StaffController, RoleMapper and Settings;
// WordPress, sessions and audit database are replaced by test doubles.
// Run: php tests/staff_test.php

declare(strict_types=1);

namespace {
    define('ABSPATH', __DIR__ . '/');

    $GLOBALS['staff_users'] = [];
    $GLOBALS['staff_meta'] = [];
    $GLOBALS['staff_events'] = [];
    $GLOBALS['staff_next_id'] = 100;
    $GLOBALS['staff_options'] = [];

    class WP_Error
    {
        private $code;
        private $message;
        private $data;

        public function __construct($code = '', $message = '', $data = '')
        {
            $this->code = $code;
            $this->message = $message;
            $this->data = $data;
        }

        public function get_error_code() { return $this->code; }
        public function get_error_message() { return $this->message; }
        public function get_error_data() { return $this->data; }
    }

    class WP_User
    {
        public $ID;
        public $user_login;
        public $display_name;
        public $user_email;
        public $roles;

        public function __construct(array $data)
        {
            $this->ID = $data['ID'];
            $this->user_login = $data['user_login'];
            $this->display_name = $data['display_name'];
            $this->user_email = $data['user_email'] ?? '';
            $this->roles = $data['roles'];
        }
    }

    class StaffRequest
    {
        private $params;

        public function __construct(array $params)
        {
            $this->params = $params;
        }

        public function get_param($name)
        {
            return $this->params[$name] ?? null;
        }
    }

    function is_wp_error($value): bool
    {
        return $value instanceof WP_Error;
    }

    function rest_ensure_response($value)
    {
        return $value;
    }

    function absint($value): int
    {
        return abs((int) $value);
    }

    function sanitize_user($value, $strict = false): string
    {
        $value = strtolower(trim((string) $value));
        return $strict
            ? (string) preg_replace('/[^a-z0-9_\-]/', '', $value)
            : $value;
    }

    function sanitize_text_field($value): string
    {
        return trim(strip_tags((string) $value));
    }

    function sanitize_email($value): string
    {
        return strtolower(trim((string) $value));
    }

    function is_email($value): bool
    {
        return filter_var($value, FILTER_VALIDATE_EMAIL) !== false;
    }

    function username_exists($username)
    {
        foreach ($GLOBALS['staff_users'] as $user) {
            if ($user['user_login'] === $username) {
                return $user['ID'];
            }
        }
        return false;
    }

    function email_exists($email)
    {
        foreach ($GLOBALS['staff_users'] as $user) {
            if ($user['user_email'] === $email) {
                return $user['ID'];
            }
        }
        return false;
    }

    function wp_insert_user($data)
    {
        $id = ++$GLOBALS['staff_next_id'];

        $GLOBALS['staff_users'][$id] = [
            'ID' => $id,
            'user_login' => $data['user_login'],
            'display_name' => $data['display_name'],
            'user_email' => $data['user_email'] ?? '',
            'user_pass' => $data['user_pass'],
            'roles' => [$data['role']],
        ];

        $GLOBALS['staff_events'][] = 'user_insert';
        return $id;
    }

    function wp_update_user($data)
    {
        $id = (int) $data['ID'];

        if (!isset($GLOBALS['staff_users'][$id])) {
            return new WP_Error('missing_user');
        }

        if (isset($data['role'])) {
            $GLOBALS['staff_users'][$id]['roles'] = [$data['role']];
        }

        return $id;
    }

    function get_user_by($field, $value)
    {
        if ($field !== 'id') {
            return false;
        }

        $data = $GLOBALS['staff_users'][(int) $value] ?? null;
        return $data ? new WP_User($data) : false;
    }

    function get_userdata($id)
    {
        return get_user_by('id', $id);
    }

    function wp_delete_user($id, $reassign = 0)
    {
        if (!isset($GLOBALS['staff_users'][(int) $id])) return false;
        unset($GLOBALS['staff_users'][(int) $id], $GLOBALS['staff_meta'][(int) $id]);
        return true;
    }

    function get_users($args = [])
    {
        $result = [];

        foreach ($GLOBALS['staff_users'] as $user) {
            if (
                !isset($args['role'])
                || in_array($args['role'], $user['roles'], true)
            ) {
                $result[] = new WP_User($user);
            }
        }

        return $result;
    }

    function update_user_meta($id, $key, $value)
    {
        $GLOBALS['staff_events'][] = 'meta_update:' . $key;

        if (
            $key === 'vipb_app_disabled'
            && !empty($GLOBALS['staff_meta_write_fail'])
        ) {
            return false;
        }

        $GLOBALS['staff_meta'][(int) $id][$key] = $value;
        return true;
    }

    function get_user_meta($id, $key, $single = false)
    {
        return $GLOBALS['staff_meta'][(int) $id][$key] ?? '';
    }

    function delete_user_meta($id, $key)
    {
        unset($GLOBALS['staff_meta'][(int) $id][$key]);
        $GLOBALS['staff_events'][] = 'meta_delete:' . $key;
        return true;
    }

    function get_option($name, $default = false)
    {
        return $GLOBALS['staff_options'][$name] ?? $default;
    }
}

namespace VipHomee\Bridge\Auth {
    final class Authenticator
    {
        public static function context(): ?array
        {
            return null;
        }
    }

    final class SessionRepository
    {
        public static $result = 0;
        public static $calls = [];

        public static function revoke_all_for_user(int $user_id, int $now): ?int
        {
            self::$calls[] = $user_id;
            $GLOBALS['staff_events'][] = 'session_revoke';
            return self::$result;
        }
    }
}

namespace VipHomee\Bridge\Audit {
    final class AuditLogger
    {
        public static $calls = [];

        public static function log(
            string $action,
            string $result,
            ?int $user_id = null,
            ?int $session_id = null,
            array $details = []
        ): void {
            self::$calls[] = [
                'action' => $action,
                'result' => $result,
                'details' => $details,
            ];
        }
    }
}

namespace {
    $root = __DIR__ . '/../includes/';

    require $root . 'Core/Settings.php';
    require $root . 'Permissions/RoleMapper.php';
    require $root . 'Rest/StaffController.php';

    use VipHomee\Bridge\Audit\AuditLogger;
    use VipHomee\Bridge\Auth\SessionRepository;
    use VipHomee\Bridge\Permissions\RoleMapper;
    use VipHomee\Bridge\Rest\StaffController;

    $failures = 0;
    $tests = 0;

    function check(string $name, bool $condition): void
    {
        global $failures, $tests;
        $tests++;

        echo ($condition ? 'PASS  ' : 'FAIL  ') . $name . PHP_EOL;

        if (!$condition) {
            $failures++;
        }
    }

    function reset_staff_state(): void
    {
        $GLOBALS['staff_users'] = [];
        $GLOBALS['staff_meta'] = [];
        $GLOBALS['staff_events'] = [];
        $GLOBALS['staff_next_id'] = 100;
        $GLOBALS['staff_options'] = [];
        $GLOBALS['staff_meta_write_fail'] = false;

        AuditLogger::$calls = [];
        SessionRepository::$calls = [];
        SessionRepository::$result = 0;
    }

    function make_seller(int $id = 10): int
    {
        $GLOBALS['staff_users'][$id] = [
            'ID' => $id,
            'user_login' => 'seller' . $id,
            'display_name' => 'Test Seller',
            'user_email' => 'seller' . $id . '@example.com',
            'user_pass' => 'internal-test-password',
            'roles' => ['vipb_seller'],
        ];

        $GLOBALS['staff_meta'][$id]['vipb_seller_permissions']
            = RoleMapper::default_seller_permissions();

        return $id;
    }

    function error_code($value): string
    {
        return $value instanceof WP_Error ? $value->get_error_code() : '';
    }

    // 1. Successful creation.
    reset_staff_state();

    $result = StaffController::create(new StaffRequest([
        'username' => 'new_seller',
        'display_name' => 'New Seller',
        'email' => 'new@example.com',
        'password' => 'StrongPassword123',
    ]));

    $item = $result['item'] ?? [];
    $created_id = (int) ($item['id'] ?? 0);

    check('valid seller creation succeeds', $created_id > 0);
    check('new account has seller role',
        isset($GLOBALS['staff_users'][$created_id])
        && in_array('vipb_seller', $GLOBALS['staff_users'][$created_id]['roles'], true)
    );
    check('default seller permissions are stored',
        ($GLOBALS['staff_meta'][$created_id]['vipb_seller_permissions'] ?? null)
        === RoleMapper::default_seller_permissions()
    );
    check('created seller is active', ($item['active'] ?? false) === true);
    check('password is not returned in payload', !array_key_exists('password', $item));
    check('creation audit is success',
        (AuditLogger::$calls[0]['result'] ?? '') === 'success'
    );
    check('password is not present in audit data',
        strpos(json_encode(AuditLogger::$calls), 'StrongPassword123') === false
    );

    // 2. Input validation.
    reset_staff_state();

    $weak = StaffController::create(new StaffRequest([
        'username' => 'seller_weak',
        'display_name' => 'Weak',
        'password' => 'short',
    ]));

    check('weak password is rejected',
        error_code($weak) === 'vipb_weak_password'
    );

    reset_staff_state();
    $seven_char_password = StaffController::create(new StaffRequest([
        'username' => 'seller_seven',
        'display_name' => 'Seven',
        'password' => 'Abc123!',
    ]));

    check('seven-character password is rejected',
        error_code($seven_char_password) === 'vipb_weak_password'
    );

    reset_staff_state();
    $eight_char_password = StaffController::create(new StaffRequest([
        'username' => 'seller_eight',
        'display_name' => 'Eight',
        'password' => 'Abc123!@',
    ]));

    check('eight-character password is accepted',
        isset($eight_char_password['item']['id'])
    );

    $bad_name = StaffController::create(new StaffRequest([
        'username' => 'ab',
        'display_name' => 'Invalid',
        'password' => 'StrongPassword123',
    ]));

    check('short username is rejected',
        error_code($bad_name) === 'vipb_invalid_username'
    );

    $bad_display = StaffController::create(new StaffRequest([
        'username' => 'seller_good',
        'display_name' => '   ',
        'password' => 'StrongPassword123',
    ]));

    check('empty display name is rejected',
        error_code($bad_display) === 'vipb_invalid_display_name'
    );

    $bad_email = StaffController::create(new StaffRequest([
        'username' => 'seller_email',
        'display_name' => 'Email Test',
        'email' => 'not-an-email',
        'password' => 'StrongPassword123',
    ]));

    check('invalid email is rejected',
        error_code($bad_email) === 'vipb_invalid_email'
    );

    // 3. Manager-only permission rejection.
    reset_staff_state();
    $seller_id = make_seller();

    $bad_permission = StaffController::update_permissions(new StaffRequest([
        'id' => $seller_id,
        'permissions' => ['orders.view', 'users.manage'],
    ]));

    check('manager-only permission is rejected',
        error_code($bad_permission) === 'vipb_invalid_permission'
    );
    check('rejected permission does not change stored permissions',
        $GLOBALS['staff_meta'][$seller_id]['vipb_seller_permissions']
        === RoleMapper::default_seller_permissions()
    );

    // 4. Allowed permissions are deduplicated.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = 2;

    $updated = StaffController::update_permissions(new StaffRequest([
        'id' => $seller_id,
        'permissions' => ['orders.view', 'products.view', 'orders.view'],
    ]));

    $expected = ['orders.view', 'products.view'];

    check('allowed permissions update succeeds', isset($updated['item']));
    check('duplicate permissions are removed',
        ($GLOBALS['staff_meta'][$seller_id]['vipb_seller_permissions'] ?? null)
        === $expected
    );
    check('permission update revokes sessions',
        SessionRepository::$calls === [$seller_id]
    );
    check('successful permission update audit is success',
        (AuditLogger::$calls[0]['result'] ?? '') === 'success'
    );

    // 4b. Internal manager receives all manager capabilities except seller management.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = 1;
    $internal = StaffController::update_permissions(new StaffRequest([
        'id' => $seller_id,
        'permissions' => [],
        'internal_manager' => true,
    ]));
    $internal_role = RoleMapper::resolve(get_user_by('id', $seller_id));
    check('internal manager mode saves successfully', isset($internal['item']));
    check('internal manager receives manager role capabilities', is_array($internal_role)
        && $internal_role['role'] === 'internal_manager'
        && in_array('settings.manage', $internal_role['permissions'], true));
    check('internal manager cannot manage sellers', is_array($internal_role)
        && !in_array('users.manage', $internal_role['permissions'], true));
    check('internal manager flag is returned in seller payload', ($internal['item']['internal_manager'] ?? false) === true);

    // 4c. Seller deletion revokes sessions before removing the account.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = 2;
    $deleted = StaffController::delete(new StaffRequest(['id' => $seller_id]));
    check('seller deletion succeeds after session revocation', ($deleted['deleted'] ?? false) === true);
    check('deleted seller account no longer exists', get_user_by('id', $seller_id) === false);
    check('seller deletion revokes sessions', SessionRepository::$calls === [$seller_id]);

    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = null;
    $delete_blocked = StaffController::delete(new StaffRequest(['id' => $seller_id]));
    check('seller deletion is blocked when session revocation fails',
        error_code($delete_blocked) === 'vipb_seller_delete_session_error'
        && get_user_by('id', $seller_id) instanceof WP_User);

    // 5. Session revocation failure must disable the seller.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = null;

    $failed_permissions = StaffController::update_permissions(new StaffRequest([
        'id' => $seller_id,
        'permissions' => ['orders.view'],
    ]));

    check('permission update reports session failure',
        error_code($failed_permissions) === 'vipb_permissions_session_error'
    );
    check('new permissions remain stored after session failure',
        ($GLOBALS['staff_meta'][$seller_id]['vipb_seller_permissions'] ?? null)
        === ['orders.view']
    );
    check('seller is disabled after session revocation failure',
        (string) ($GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] ?? '') === '1'
    );
    check('disabled seller is rejected by RoleMapper',
        RoleMapper::resolve(get_user_by('id', $seller_id)) === null
    );
    check('session failure audit is failure',
        (AuditLogger::$calls[0]['result'] ?? '') === 'failure'
    );

    // 5b. If emergency disable also fails, return the security error.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = null;
    $GLOBALS['staff_meta_write_fail'] = true;

    $security_failure = StaffController::update_permissions(new StaffRequest([
        'id' => $seller_id,
        'permissions' => ['orders.view'],
    ]));

    check('failed emergency disable returns security error',
        error_code($security_failure) === 'vipb_permissions_security_error'
    );
    check('failed emergency disable is not reported as successful',
        !isset($GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'])
    );
    check('emergency disable failure audit is failure',
        (AuditLogger::$calls[0]['result'] ?? '') === 'failure'
    );

    // 6. Disable seller: disable flag must be written before session revocation.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = 3;

    $disabled = StaffController::update_status(new StaffRequest([
        'id' => $seller_id,
        'active' => false,
    ]));

    $events = $GLOBALS['staff_events'];
    $meta_position = array_search('meta_update:vipb_app_disabled', $events, true);
    $revoke_position = array_search('session_revoke', $events, true);

    check('seller disable succeeds', isset($disabled['item']));
    check('disabled flag is set',
        (bool) ($GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] ?? false)
    );
    check('disable flag is set before session revocation',
        $meta_position !== false && $revoke_position !== false
        && $meta_position < $revoke_position
    );
    check('disabled seller is denied by RoleMapper',
        RoleMapper::resolve(get_user_by('id', $seller_id)) === null
    );

    // 7. Reactivation: revoke sessions before clearing disabled flag.
    reset_staff_state();
    $seller_id = make_seller();
    $GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] = 1;
    SessionRepository::$result = 1;

    $activated = StaffController::update_status(new StaffRequest([
        'id' => $seller_id,
        'active' => true,
    ]));

    $events = $GLOBALS['staff_events'];
    $revoke_position = array_search('session_revoke', $events, true);
    $delete_position = array_search('meta_delete:vipb_app_disabled', $events, true);

    check('seller reactivation succeeds', isset($activated['item']));
    check('reactivation clears disabled flag',
        !((bool) ($GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] ?? false))
    );
    check('sessions are revoked before disabled flag is cleared',
        $revoke_position !== false && $delete_position !== false
        && $revoke_position < $delete_position
    );

    // 8. Reactivation failure must leave seller disabled.
    reset_staff_state();
    $seller_id = make_seller();
    $GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] = 1;
    SessionRepository::$result = null;

    $activation_failure = StaffController::update_status(new StaffRequest([
        'id' => $seller_id,
        'active' => true,
    ]));

    check('reactivation reports session failure',
        error_code($activation_failure) === 'vipb_status_session_error'
    );
    check('seller remains disabled after reactivation failure',
        (bool) ($GLOBALS['staff_meta'][$seller_id]['vipb_app_disabled'] ?? false)
    );
    check('reactivation failure audit is failure',
        (AuditLogger::$calls[0]['result'] ?? '') === 'failure'
    );

    // 9. Manager role must not be blocked by seller disabled flag.
    reset_staff_state();

    $GLOBALS['staff_users'][50] = [
        'ID' => 50,
        'user_login' => 'manager_test',
        'display_name' => 'Manager',
        'user_email' => 'manager@example.com',
        'user_pass' => 'internal',
        'roles' => ['administrator'],
    ];
    $GLOBALS['staff_meta'][50]['vipb_app_disabled'] = 1;

    $manager = RoleMapper::resolve(get_user_by('id', 50));

    check('administrator remains manager despite disabled meta',
        is_array($manager) && $manager['role'] === 'manager'
    );

    // 10. Audit result classification.
    reset_staff_state();
    $seller_id = make_seller();
    SessionRepository::$result = 0;

    StaffController::update_status(new StaffRequest([
        'id' => $seller_id,
        'active' => false,
    ]));

    check('normal status update audit is success',
        (AuditLogger::$calls[0]['result'] ?? '') === 'success'
    );

    echo PHP_EOL . "Tests: {$tests}, Failures: {$failures}" . PHP_EOL;
    exit($failures === 0 ? 0 : 1);
}
