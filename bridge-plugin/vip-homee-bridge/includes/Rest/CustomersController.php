<?php
namespace VipHomee\Bridge\Rest;

defined('ABSPATH') || exit;

/** Stage 5 read-only customer directory and customer order history. */
final class CustomersController
{
    const MAX_PER_PAGE = 50;

    public static function index(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            if (!class_exists('WC_Customer')) {
                return new \WP_Error('vipb_woocommerce_missing', 'WooCommerce customer support is unavailable.', ['status' => 503]);
            }

            $page = max(1, min(10000, absint($request->get_param('page') ?: 1)));
            $per_page = max(1, min(self::MAX_PER_PAGE, absint($request->get_param('per_page') ?: 20)));
            $search = sanitize_text_field((string) $request->get_param('search'));

            // Use WordPress' supported user query API. WooCommerce customers are users
            // with the customer role; each result is hydrated through WC_Customer.
            $args = [
                'role' => 'customer',
                'number' => $per_page,
                'offset' => ($page - 1) * $per_page,
                'orderby' => 'user_registered',
                'order' => 'DESC',
                'fields' => 'ID',
                'count_total' => true,
            ];

            if ($search !== '') {
                $term = function_exists('mb_substr') ? mb_substr($search, 0, 100) : substr($search, 0, 100);
                $args['search'] = '*' . $term . '*';
                $args['search_columns'] = ['user_login', 'user_email', 'user_nicename', 'display_name'];
            }

            $query = new \WP_User_Query($args);
            $items = [];

            foreach ($query->get_results() as $customer_id) {
                $customer = self::load_customer((int) $customer_id);
                if ($customer instanceof \WC_Customer) {
                    $items[] = self::present($customer);
                }
            }

            $total = (int) $query->total_users;

            return ApiGuard::ok([
                'items' => $items,
                'pagination' => [
                    'page' => $page,
                    'per_page' => $per_page,
                    'total' => $total,
                    'total_pages' => (int) ceil($total / $per_page),
                ],
            ], false);
        });
    }

    public static function show(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $customer = self::load_customer(absint($request->get_param('id')));

            if (!$customer instanceof \WC_Customer) {
                return new \WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            }

            return ApiGuard::ok(['customer' => self::present($customer, true)], false);
        });
    }

    public static function orders(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = absint($request->get_param('id'));
            $customer = self::load_customer($id);

            if (!$customer instanceof \WC_Customer) {
                return new \WP_Error('vipb_not_found', 'Customer not found.', ['status' => 404]);
            }

            $page = max(1, min(10000, absint($request->get_param('page') ?: 1)));
            $per_page = max(1, min(self::MAX_PER_PAGE, absint($request->get_param('per_page') ?: 20)));
            $result = wc_get_orders([
                'type' => 'shop_order',
                'customer_id' => $id,
                'status' => array_keys(wc_get_order_statuses()),
                'limit' => $per_page,
                'page' => $page,
                'paginate' => true,
                'orderby' => 'date',
                'order' => 'DESC',
            ]);

            $items = [];
            foreach ($result->orders as $order) {
                if ($order instanceof \WC_Order) {
                    $items[] = \VipHomee\Bridge\Woo\OrderPresenter::summary(
                        $order,
                        wc_get_order_status_name($order->get_status())
                    );
                }
            }

            return ApiGuard::ok([
                'customer_id' => $id,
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

    private static function load_customer(int $customer_id): ?\WC_Customer
    {
        if ($customer_id <= 0 || !class_exists('WC_Customer') || !get_user_by('id', $customer_id)) {
            return null;
        }

        try {
            $customer = new \WC_Customer($customer_id);
            return $customer->get_id() > 0 ? $customer : null;
        } catch (\Throwable $e) {
            return null;
        }
    }

    private static function present(\WC_Customer $customer, bool $details = false): array
    {
        $data = [
            'id' => (int) $customer->get_id(),
            'name' => self::clean($customer->get_first_name() . ' ' . $customer->get_last_name(), 160),
            'email' => sanitize_email($customer->get_email()),
            'username' => self::clean($customer->get_username(), 100),
            'date_registered' => $customer->get_date_created() ? $customer->get_date_created()->date('c') : null,
            'orders_count' => (int) $customer->get_order_count(),
            'total_spent' => (string) $customer->get_total_spent(),
        ];

        if ($details) {
            $data['billing'] = [
                'phone' => self::clean($customer->get_billing_phone(), 40),
                'company' => self::clean($customer->get_billing_company(), 160),
                'city' => self::clean($customer->get_billing_city(), 100),
                'postcode' => self::clean($customer->get_billing_postcode(), 20),
                'country' => self::clean($customer->get_billing_country(), 2),
            ];
        }

        return $data;
    }

    private static function clean($value, int $length): string
    {
        $value = sanitize_text_field((string) $value);
        return function_exists('mb_substr') ? mb_substr($value, 0, $length) : substr($value, 0, $length);
    }
}
