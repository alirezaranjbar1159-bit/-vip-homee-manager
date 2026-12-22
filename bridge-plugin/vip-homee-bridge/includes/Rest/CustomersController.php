<?php
namespace VipHomee\\Bridge\\Rest;

use VipHomee\\Bridge\\Auth\\Authenticator;
use VipHomee\\Bridge\\Audit\\AuditLogger;
use VipHomee\\Bridge\\Core\\Cache;

defined('ABSPATH') || exit;

/**
 * Customer directory for registered WooCommerce customers.
 *
 * Guest-order identity consolidation is deliberately kept out of this first
 * API slice; it will be implemented with the loyalty member identity layer.
 */
final class CustomersController
{
    const MAX_PER_PAGE = 50;

    /** GET /customers - paginated customer directory. */
    public static function index(\\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $params = $request->get_query_params();
            $page = self::positive_int($params['page'] ?? 1, 1, 10000);
            $per_page = self::positive_int($params['per_page'] ?? 20, 1, self::MAX_PER_PAGE);
            $search = isset($params['search']) && is_scalar($params['search'])
                ? sanitize_text_field((string) $params['search']) : '';
            if ($page === null || $per_page === null || strlen($search) > 100) {
                return new \\WP_Error('vipb_invalid_request', 'Invalid customer directory query.', ['status' => 400]);
            }

            $search = trim($search);
            $query_args = [
                'role' => 'customer',
                'number' => $per_page,
                'paged' => $page,
                'orderby' => 'registered',
                'order' => 'DESC',
                'count_total' => true,
            ];
            if ($search !== '') {
                $digits = preg_replace('/[^0-9]/', '', self::latin_digits($search));
                if ($digits !== '' && strlen($digits) >= 4) {
                    $query_args['meta_query'] = [[
                        'key' => 'billing_phone',
                        'value' => $digits,
                        'compare' => 'LIKE',
                    ]];
                } else {
                    $query_args['search'] = '*' . $search . '*';
                    $query_args['search_columns'] = ['user_email', 'user_login', 'display_name'];
                }
            }

            $query = new \\WP_User_Query($query_args);
            $items = [];
            foreach ((array) $query->get_results() as $user) {
                if (!$user instanceof \\WP_User) {
                    continue;
                }
                $customer = new \\WC_Customer((int) $user->ID);
                $items[] = self::present($customer, $user);
            }

            return ApiGuard::ok([
                'items' => $items,
                'pagination' => [
                    'page' => $page,
                    'per_page' => $per_page,
                    'total' => (int) $query->get_total(),
                    'total_pages' => (int) ceil($query->get_total() / $per_page),
                ],
            ], false);
        });
    }

    /** GET /customers/{id} - customer profile and purchase summary. */
    public static function show(\\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = self::positive_int($request->get_param('id'), 1, PHP_INT_MAX);
            if ($id === null) {
                return new \\WP_Error('vipb_invalid_request', 'Invalid customer id.', ['status' => 400]);
            }
            $user = get_user_by('id', $id);
            if (!$user instanceof \\WP_User || !in_array('customer', (array) $user->roles, true)) {
                return new \\WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            }
            $customer = new \\WC_Customer($id);
            $profile = self::present($customer, $user);
            $orders = wc_get_orders([
                'type' => 'shop_order',
                'customer_id' => $id,
                'limit' => 10,
                'page' => 1,
                'orderby' => 'date',
                'order' => 'DESC',
                'return' => 'objects',
            ]);
            $recent = [];
            foreach ((array) $orders as $order) {
                if (!$order instanceof \\WC_Order) {
                    continue;
                }
                $recent[] = [
                    'id' => (int) $order->get_id(),
                    'number' => (string) $order->get_order_number(),
                    'status' => (string) $order->get_status(),
                    'status_label' => (string) wc_get_order_status_name($order->get_status()),
                    'date_created' => $order->get_date_created() ? $order->get_date_created()->date('c') : null,
                    'total' => (string) $order->get_total(),
                    'currency' => (string) $order->get_currency(),
                    'items_count' => (int) $order->get_item_count(),
                ];
            }
            $profile['recent_orders'] = $recent;
            $profile['orders_count'] = (int) $customer->get_order_count();
            $profile['total_spent'] = (string) $customer->get_total_spent();
            $profile['currency'] = function_exists('get_woocommerce_currency') ? get_woocommerce_currency() : '';
            return ApiGuard::ok(['customer' => $profile], false);
        });
    }

    /** GET /customers/{id}/orders - paginated purchase history. */
    public static function orders(\\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = self::positive_int($request->get_param('id'), 1, PHP_INT_MAX);
            $params = $request->get_query_params();
            $page = self::positive_int($params['page'] ?? 1, 1, 10000);
            $per_page = self::positive_int($params['per_page'] ?? 20, 1, self::MAX_PER_PAGE);
            if ($id === null || $page === null || $per_page === null) {
                return new \\WP_Error('vipb_invalid_request', 'Invalid customer order history query.', ['status' => 400]);
            }
            $user = get_user_by('id', $id);
            if (!$user instanceof \\WP_User || !in_array('customer', (array) $user->roles, true)) {
                return new \\WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            }
            $result = wc_get_orders([
                'type' => 'shop_order',
                'customer_id' => $id,
                'limit' => $per_page,
                'page' => $page,
                'paginate' => true,
                'orderby' => 'date',
                'order' => 'DESC',
            ]);
            $items = [];
            foreach ((array) $result->orders as $order) {
                if (!$order instanceof \\WC_Order) {
                    continue;
                }
                $items[] = [
                    'id' => (int) $order->get_id(),
                    'number' => (string) $order->get_order_number(),
                    'status' => (string) $order->get_status(),
                    'status_label' => (string) wc_get_order_status_name($order->get_status()),
                    'date_created' => $order->get_date_created() ? $order->get_date_created()->date('c') : null,
                    'total' => (string) $order->get_total(),
                    'currency' => (string) $order->get_currency(),
                    'items_count' => (int) $order->get_item_count(),
                ];
            }
            return ApiGuard::ok([
                'items' => $items,
                'pagination' => [
                    'page' => $page,
                    'per_page' => $per_page,
                    'total' => (int) $result->total,
                    'total_pages' => (int) $result->max_num_pages,
                ],
            ], false);
        });
    }

    private static function present(\\WC_Customer $customer, \\WP_User $user): array
    {
        $first = (string) $customer->get_first_name();
        $last = (string) $customer->get_last_name();
        $name = trim($first . ' ' . $last);
        if ($name === '') {
            $name = (string) $user->display_name;
        }
        return [
            'id' => (int) $customer->get_id(),
            'name' => sanitize_text_field($name),
            'first_name' => sanitize_text_field($first),
            'last_name' => sanitize_text_field($last),
            'email' => sanitize_email((string) $customer->get_email()),
            'phone' => sanitize_text_field((string) $customer->get_billing_phone()),
            'city' => sanitize_text_field((string) $customer->get_billing_city()),
            'date_registered' => $user->user_registered ? gmdate('c', strtotime($user->user_registered . ' UTC')) : null,
        ];
    }

    private static function positive_int($value, int $min, int $max): ?int
    {
        if (!is_scalar($value) || !preg_match('/^\\d{1,12}$/', (string) $value)) {
            return null;
        }
        $number = (int) $value;
        return $number >= $min && $number <= $max ? $number : null;
    }

    private static function latin_digits(string $value): string
    {
        return strtr($value, [
            '۰'=>'0','۱'=>'1','۲'=>'2','۳'=>'3','۴'=>'4','۵'=>'5','۶'=>'6','۷'=>'7','۸'=>'8','۹'=>'9',
            '٠'=>'0','١'=>'1','٢'=>'2','٣'=>'3','٤'=>'4','٥'=>'5','٦'=>'6','٧'=>'7','٨'=>'8','٩'=>'9',
        ]);
    }
}
