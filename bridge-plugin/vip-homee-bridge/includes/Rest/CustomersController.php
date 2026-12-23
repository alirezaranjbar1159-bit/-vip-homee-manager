<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Core\Settings;

defined('ABSPATH') || exit;

/**
 * Unified customer directory built from registered WooCommerce customers and
 * WooCommerce orders (including guest and staff-entered in-person orders).
 * No customer records are written: identity is derived from source records.
 */
final class CustomersController
{
    const MAX_PER_PAGE = 50;
    const ORDER_BATCH = 100;
    const MAX_ORDER_PAGES = 1000;

    public static function index(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $params = $request->get_query_params();
            $page = self::positive_int($params['page'] ?? 1, 1, 10000);
            $perPage = self::positive_int($params['per_page'] ?? 20, 1, self::MAX_PER_PAGE);
            $search = isset($params['search']) && is_scalar($params['search'])
                ? trim(sanitize_text_field((string) $params['search'])) : '';
            if ($page === null || $perPage === null || strlen($search) > 100) {
                return new \WP_Error('vipb_invalid_request', 'Invalid customer directory query.', ['status' => 400]);
            }

            $customers = self::dataset();
            $items = array_values(array_filter($customers, static function ($customer) use ($search) {
                if ($search === '') return true;
                $needle = self::latin_digits($search);
                foreach (['name', 'phone', 'email', 'city'] as $field) {
                    $haystack = self::latin_digits((string) ($customer[$field] ?? ''));
                    if (stripos($haystack, $needle) !== false) return true;
                }
                return false;
            }));
            usort($items, static function ($a, $b) {
                return strcmp((string) ($b['last_order_date'] ?? $b['date_registered'] ?? ''),
                    (string) ($a['last_order_date'] ?? $a['date_registered'] ?? ''));
            });
            $total = count($items);
            $offset = ($page - 1) * $perPage;
            return ApiGuard::ok([
                'items' => array_map(static function ($customer) { unset($customer['_orders'], $customer['_identity']); return $customer; }, array_slice($items, $offset, $perPage)),
                'pagination' => [
                    'page' => $page, 'per_page' => $perPage, 'total' => $total,
                    'total_pages' => (int) ceil($total / $perPage),
                ],
            ], false);
        });
    }

    public static function show(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = self::valid_customer_id($request->get_param('id'));
            if ($id === null) return new \WP_Error('vipb_invalid_request', 'Invalid customer id.', ['status' => 400]);
            $customers = self::dataset();
            if (!isset($customers[$id])) return new \WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            $customer = $customers[$id];
            $customer['recent_orders'] = array_slice($customer['_orders'], 0, 10);
            unset($customer['_orders'], $customer['_identity']);
            $customer['currency'] = function_exists('get_woocommerce_currency') ? get_woocommerce_currency() : '';
            return ApiGuard::ok(['customer' => $customer], false);
        });
    }

    public static function orders(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = self::valid_customer_id($request->get_param('id'));
            $params = $request->get_query_params();
            $page = self::positive_int($params['page'] ?? 1, 1, 10000);
            $perPage = self::positive_int($params['per_page'] ?? 20, 1, self::MAX_PER_PAGE);
            if ($id === null || $page === null || $perPage === null) {
                return new \WP_Error('vipb_invalid_request', 'Invalid customer order history query.', ['status' => 400]);
            }
            $customers = self::dataset();
            if (!isset($customers[$id])) return new \WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            $all = $customers[$id]['_orders'];
            $total = count($all);
            return ApiGuard::ok([
                'items' => array_slice($all, ($page - 1) * $perPage, $perPage),
                'pagination' => [
                    'page' => $page, 'per_page' => $perPage, 'total' => $total,
                    'total_pages' => (int) ceil($total / $perPage),
                ],
            ], false);
        });
    }

    /** Delete registered customer accounts only; WooCommerce orders remain untouched. */
    public static function bulk_delete(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $params = $request->get_json_params();
            $ids = is_array($params) && isset($params['customer_ids']) ? $params['customer_ids'] : null;
            if (!is_array($ids) || !$ids || count($ids) > 50) {
                return new \WP_Error('vipb_invalid_request', 'Select between 1 and 50 customer accounts.', ['status' => 400]);
            }
            $unique = [];
            foreach ($ids as $id) {
                if (!is_string($id) || self::valid_customer_id($id) === null) return new \WP_Error('vipb_invalid_request', 'Invalid customer selection.', ['status' => 400]);
                if (!in_array($id, $unique, true)) $unique[] = $id;
            }
            $customers = self::dataset();
            $context = Authenticator::context();
            $actorId = is_array($context) && isset($context['user']) && $context['user'] instanceof \WP_User ? (int) $context['user']->ID : 0;
            if (!Settings::is_customer_delete_owner($actorId)) {
                return new \WP_Error('vipb_forbidden', 'Only the configured store owner may delete customer accounts.', ['status' => 403]);
            }
            $completedWarnings = [];
            foreach ($unique as $customerId) {
                if (!isset($customers[$customerId])) continue;
                $completedCount = (int) ($customers[$customerId]['completed_orders_count'] ?? 0);
                if ($completedCount > 0) $completedWarnings[] = ['customer_id' => $customerId, 'name' => (string) ($customers[$customerId]['name'] ?? ''), 'completed_orders_count' => $completedCount];
            }
            if ($completedWarnings && ($params['confirm_completed_orders'] ?? false) !== true) {
                return new \WP_Error('vipb_completed_orders_confirmation_required', 'Selected customers have completed orders. Explicit confirmation is required.', ['status' => 409, 'completed_orders' => $completedWarnings]);
            }
            $deleted = 0; $skipped = 0;
            if (!function_exists('wp_delete_user')) require_once ABSPATH . 'wp-admin/includes/user.php';
            foreach ($unique as $customerId) {
                if (!isset($customers[$customerId])) { $skipped++; continue; }
                $customer = $customers[$customerId];
                $userId = (int) ($customer['user_id'] ?? 0);
                if ($userId < 1 || ($customer['customer_type'] ?? '') !== 'registered') { $skipped++; continue; }
                $user = get_user_by('id', $userId);
                $roles = $user instanceof \WP_User ? (array) $user->roles : [];
                if (!$user instanceof \WP_User || !array_intersect(['customer', 'subscriber'], $roles)
                    || array_intersect(['administrator', 'vipb_manager', 'vipb_seller'], $roles)) {
                    $skipped++; continue;
                }
                $revoked = SessionRepository::revoke_all_for_user($userId, time());
                if ($revoked === null) {
                    $skipped++;
                    AuditLogger::log('customer_account_delete_failed', 'failure', $actorId > 0 ? $actorId : null, null, ['customer_user_id' => $userId, 'reason' => 'session_revocation_failed']);
                    continue;
                }
                // Reassign authored WP content to the manager. Do not delete or edit orders.
                $result = wp_delete_user($userId, $actorId > 0 ? $actorId : 0);
                if (!$result || get_user_by('id', $userId)) {
                    $skipped++;
                    AuditLogger::log('customer_account_delete_failed', 'failure', $actorId > 0 ? $actorId : null, null, ['customer_user_id' => $userId, 'reason' => 'deletion_not_verified']);
                    continue;
                }
                $deleted++;
                AuditLogger::log('customer_account_deleted', 'success', $actorId > 0 ? $actorId : null, null, ['customer_user_id' => $userId, 'orders_preserved' => true, 'sessions_revoked' => $revoked]);
            }
            return ApiGuard::ok(['deleted_count' => $deleted, 'skipped_count' => $skipped, 'orders_preserved' => true], false);
        });
    }
    /**
     * Build one in-memory directory. Orders are paged so stores with more than
     * one WooCommerce page are not silently truncated. HPOS is supported by
     * using wc_get_orders/WC_Order APIs only.
     */
    private static function dataset(): array
    {
        $customers = [];
        $byUser = [];
        $byPhone = [];
        $byEmail = [];

        $users = get_users([
            'role__in' => ['customer', 'subscriber'], 'number' => 5000, 'orderby' => 'registered',
            'order' => 'DESC', 'fields' => 'all',
        ]);
        foreach ((array) $users as $user) {
            if (!$user instanceof \WP_User) continue;
            $customer = new \WC_Customer((int) $user->ID);
            $first = (string) $customer->get_first_name();
            $last = (string) $customer->get_last_name();
            $name = trim($first . ' ' . $last);
            if ($name === '') $name = (string) $user->display_name;
            $phone = (string) $customer->get_billing_phone();
            $email = (string) $customer->get_email();
            $identity = self::identity_key($phone, $email, 'user:' . (int) $user->ID);
            $id = self::public_id($identity);
            if (!isset($customers[$id])) {
                $customers[$id] = self::empty_customer($id, $identity);
            }
            $customers[$id]['user_id'] = (int) $user->ID;
            $customers[$id]['customer_type'] = 'registered';
            $customers[$id]['date_registered'] = $user->user_registered
                ? gmdate('c', strtotime($user->user_registered . ' UTC')) : null;
            self::merge_profile($customers[$id], $name, $first, $last, $email, $phone,
                (string) $customer->get_billing_city());
            $byUser[(int) $user->ID] = $id;
            self::index_identity($id, $phone, $email, $byPhone, $byEmail);
        }

        if (!function_exists('wc_get_orders')) return $customers;
        $statuses = function_exists('wc_get_order_statuses') ? array_keys(wc_get_order_statuses()) : ['any'];
        for ($page = 1; $page <= self::MAX_ORDER_PAGES; $page++) {
            $result = wc_get_orders([
                'type' => 'shop_order', 'status' => $statuses,
                'limit' => self::ORDER_BATCH, 'page' => $page,
                'paginate' => true, 'orderby' => 'date', 'order' => 'DESC',
                'return' => 'objects',
            ]);
            if (!is_object($result) || !isset($result->orders)) break;
            $orders = (array) $result->orders;
            foreach ($orders as $order) {
                if (!$order instanceof \WC_Order) continue;
                $userId = (int) $order->get_customer_id();
                $phone = (string) $order->get_billing_phone();
                $email = (string) $order->get_billing_email();
                $id = $userId > 0 && isset($byUser[$userId]) ? $byUser[$userId] : null;
                if ($id === null) $id = self::find_identity($phone, $email, $byPhone, $byEmail);
                if ($id === null) {
                    $fallback = $userId > 0 ? 'user:' . $userId : 'order:' . (int) $order->get_id();
                    $identity = self::identity_key($phone, $email, $fallback);
                    $id = self::public_id($identity);
                    if (!isset($customers[$id])) $customers[$id] = self::empty_customer($id, $identity);
                }
                $first = (string) $order->get_billing_first_name();
                $last = (string) $order->get_billing_last_name();
                $name = trim($first . ' ' . $last);
                self::merge_profile($customers[$id], $name, $first, $last, $email, $phone,
                    (string) $order->get_billing_city());
                if ($userId > 0) {
                    $byUser[$userId] = $id;
                    if ($customers[$id]['user_id'] === 0) $customers[$id]['user_id'] = $userId;
                }
                self::index_identity($id, $phone, $email, $byPhone, $byEmail);
                $date = $order->get_date_created() ? $order->get_date_created()->date('c') : null;
                $row = [
                    'id' => (int) $order->get_id(),
                    'number' => (string) $order->get_order_number(),
                    'status' => (string) $order->get_status(),
                    'status_label' => (string) wc_get_order_status_name($order->get_status()),
                    'date_created' => $date,
                    'total' => (string) $order->get_total(),
                    'currency' => (string) $order->get_currency(),
                    'items_count' => (int) $order->get_item_count(),
                    'channel' => (string) $order->get_meta('_vipb_sale_channel', true) === 'in_store' ? 'in_person' : 'online',
                ];
                $customers[$id]['_orders'][] = $row;
                $customers[$id]['orders_count']++;
                $customers[$id]['total_spent_raw'] += (float) $order->get_total();
                if ($date !== null && ($customers[$id]['last_order_date'] === null || $date > $customers[$id]['last_order_date'])) {
                    $customers[$id]['last_order_date'] = $date;
                }
            }
            if (count($orders) < self::ORDER_BATCH || count($orders) >= (int) ($result->total ?? 0)) break;
        }

        foreach ($customers as &$customer) {
            usort($customer['_orders'], static function ($a, $b) {
                return strcmp((string) ($b['date_created'] ?? ''), (string) ($a['date_created'] ?? ''));
            });
            $customer['completed_orders_count'] = count(array_filter($customer['_orders'], static function ($order) { return ($order['status'] ?? '') === 'completed'; }));
            $customer['total_spent'] = wc_format_decimal($customer['total_spent_raw']);
            unset($customer['total_spent_raw'], $customer['_identity']);
            if ($customer['customer_type'] !== 'registered') $customer['customer_type'] = 'guest';
        }
        unset($customer);
        return $customers;
    }

    private static function empty_customer(string $id, string $identity): array
    {
        return [
            'id' => $id, 'user_id' => 0, 'name' => '', 'first_name' => '',
            'last_name' => '', 'email' => '', 'phone' => '', 'city' => '',
            'date_registered' => null, 'customer_type' => 'guest',
            'orders_count' => 0, 'total_spent_raw' => 0.0, 'total_spent' => '0',
            'last_order_date' => null, '_orders' => [], '_identity' => $identity,
        ];
    }

    private static function merge_profile(array &$target, string $name, string $first, string $last,
        string $email, string $phone, string $city): void
    {
        if ($target['name'] === '' && $name !== '') $target['name'] = sanitize_text_field($name);
        if ($target['first_name'] === '' && $first !== '') $target['first_name'] = sanitize_text_field($first);
        if ($target['last_name'] === '' && $last !== '') $target['last_name'] = sanitize_text_field($last);
        if ($target['email'] === '' && $email !== '') $target['email'] = sanitize_email($email);
        if ($target['phone'] === '' && $phone !== '') $target['phone'] = sanitize_text_field($phone);
        if ($target['city'] === '' && $city !== '') $target['city'] = sanitize_text_field($city);
    }

    private static function index_identity(string $id, string $phone, string $email, array &$byPhone, array &$byEmail): void
    {
        $p = self::normalize_phone($phone);
        $e = strtolower(trim($email));
        if ($p !== '') $byPhone[$p] = $id;
        if ($e !== '') $byEmail[$e] = $id;
    }

    private static function find_identity(string $phone, string $email, array $byPhone, array $byEmail): ?string
    {
        $p = self::normalize_phone($phone);
        if ($p !== '' && isset($byPhone[$p])) return $byPhone[$p];
        $e = strtolower(trim($email));
        if ($e !== '' && isset($byEmail[$e])) return $byEmail[$e];
        return null;
    }

    private static function identity_key(string $phone, string $email, string $fallback): string
    {
        $p = self::normalize_phone($phone);
        if ($p !== '') return 'phone:' . $p;
        $e = strtolower(trim($email));
        if ($e !== '') return 'email:' . $e;
        return $fallback;
    }

    private static function public_id(string $identity): string
    {
        return 'c_' . substr(hash_hmac('sha256', $identity, wp_salt('auth')), 0, 32);
    }

    private static function normalize_phone(string $phone): string
    {
        $phone = self::latin_digits(trim($phone));
        $phone = preg_replace('/[^0-9]/', '', $phone);
        if (strpos($phone, '0098') === 0) $phone = substr($phone, 4);
        elseif (strpos($phone, '98') === 0 && strlen($phone) >= 12) $phone = substr($phone, 2);
        if (strlen($phone) === 10 && strpos($phone, '9') === 0) $phone = '0' . $phone;
        return $phone;
    }

    private static function latin_digits(string $value): string
    {
        return strtr($value, [
            '۰'=>'0','۱'=>'1','۲'=>'2','۳'=>'3','۴'=>'4','۵'=>'5','۶'=>'6','۷'=>'7','۸'=>'8','۹'=>'9',
            '٠'=>'0','١'=>'1','٢'=>'2','٣'=>'3','٤'=>'4','٥'=>'5','٦'=>'6','٧'=>'7','٨'=>'8','٩'=>'9',
        ]);
    }

    private static function positive_int($value, int $min, int $max): ?int
    {
        if (!is_scalar($value) || !preg_match('/^\d{1,12}$/', (string) $value)) return null;
        $number = (int) $value;
        return $number >= $min && $number <= $max ? $number : null;
    }

    private static function valid_customer_id($value): ?string
    {
        return is_string($value) && preg_match('/^c_[a-f0-9]{32}$/', $value) ? $value : null;
    }
}
