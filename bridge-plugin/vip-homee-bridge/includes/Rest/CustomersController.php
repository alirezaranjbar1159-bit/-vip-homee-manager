<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Woo\OrdersQuery;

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
            $result = self::customer_orders_page($id, $customer->get_email(), $page, $per_page);

            $items = [];
            foreach ($result['items'] as $entry) {
                $order = $entry['order'];
                if ($order instanceof \WC_Order) {
                    $summary = \VipHomee\Bridge\Woo\OrderPresenter::summary(
                        $order,
                        wc_get_order_status_name($order->get_status())
                    );
                    $summary['order_source'] = $entry['source'];
                    $items[] = $summary;
                }
            }

            return ApiGuard::ok([
                'customer_id' => $id,
                'items' => $items,
                'pagination' => [
                    'page' => $page,
                    'per_page' => $per_page,
                    'total' => $result['total'],
                    'total_pages' => (int) ceil($result['total'] / $per_page),
                ],
            ], false);
        });
    }

    /**
     * Count account and matching guest orders without hydrating every order object.
     * The two groups are disjoint because guest orders must have customer_id = 0.
     *
     * @return array{account:int,guest:int,total:int}
     */
    private static function customer_order_counts(int $customer_id, string $email): array
    {
        $base = self::base_order_query();
        $account_args = $base + ['customer_id' => $customer_id];
        $account = self::count_orders($account_args);

        $normalized_email = self::normalize_email($email);
        $guest = 0;
        if ($normalized_email !== '') {
            $guest_args = $base + ['customer_id' => 0, 'billing_email' => $normalized_email];
            $guest = self::count_orders($guest_args);
        }

        return ['account' => $account, 'guest' => $guest, 'total' => $account + $guest];
    }

    /**
     * Return only the requested history page. Each source is independently ordered
     * and limited to the first offset + page-size records, then the two short lists
     * are merged in PHP. This avoids limit=-1 and keeps HPOS/legacy access on WC APIs.
     *
     * @return array{items:array<int,array{order:\WC_Order,source:string}>,total:int}
     */
    private static function customer_orders_page(int $customer_id, string $email, int $page, int $per_page): array
    {
        $counts = self::customer_order_counts($customer_id, $email);
        $offset = ($page - 1) * $per_page;
        $window = $offset + $per_page;
        $base = self::base_order_query();
        $merged = [];

        $account_args = $base + [
            'customer_id' => $customer_id,
            'limit' => $window,
            'orderby' => 'date',
            'order' => 'DESC',
        ];
        $account_orders = wc_get_orders($account_args);
        foreach ((array) $account_orders as $order) {
            if ($order instanceof \WC_Order) {
                $merged[(int) $order->get_id()] = ['order' => $order, 'source' => 'registered_account'];
            }
        }

        $normalized_email = self::normalize_email($email);
        if ($normalized_email !== '') {
            $guest_args = $base + [
                'customer_id' => 0,
                'billing_email' => $normalized_email,
                'limit' => $window,
                'orderby' => 'date',
                'order' => 'DESC',
            ];
            $guest_orders = wc_get_orders($guest_args);
            foreach ((array) $guest_orders as $order) {
                if (!($order instanceof \WC_Order) || (int) $order->get_customer_id() !== 0) {
                    continue;
                }
                if (self::normalize_email($order->get_billing_email()) === $normalized_email) {
                    $merged[(int) $order->get_id()] = ['order' => $order, 'source' => 'guest_email_match'];
                }
            }
        }

        $merged = array_values($merged);
        usort($merged, static function (array $a, array $b): int {
            $date_a = $a['order']->get_date_created();
            $date_b = $b['order']->get_date_created();
            $time_a = $date_a ? $date_a->getTimestamp() : 0;
            $time_b = $date_b ? $date_b->getTimestamp() : 0;
            if ($time_a !== $time_b) {
                return $time_b <=> $time_a;
            }
            return (int) $b['order']->get_id() <=> (int) $a['order']->get_id();
        });

        return ['items' => array_slice($merged, $offset, $per_page), 'total' => $counts['total']];
    }

    /** Shared visible-status query for both counts and history. */
    private static function base_order_query(): array
    {
        $visible = OrdersQuery::visible_statuses(wc_get_order_statuses());
        return [
            'type' => 'shop_order',
            'status' => OrdersQuery::prefix(array_map('strval', array_keys($visible))),
        ];
    }

    /** Use WooCommerce pagination metadata for a count-only query. */
    private static function count_orders(array $args): int
    {
        $args['limit'] = 1;
        $args['paginate'] = true;
        $args['return'] = 'ids';
        $result = wc_get_orders($args);
        return is_object($result) && isset($result->total) ? max(0, (int) $result->total) : 0;
    }

    private static function normalize_email($email): string
    {
        return strtolower(trim(sanitize_email((string) $email)));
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
        $counts = self::customer_order_counts((int) $customer->get_id(), $customer->get_email());
        $data = [
            'id' => (int) $customer->get_id(),
            'name' => self::clean($customer->get_first_name() . ' ' . $customer->get_last_name(), 160),
            'email' => sanitize_email($customer->get_email()),
            'username' => self::clean($customer->get_username(), 100),
            'date_registered' => $customer->get_date_created() ? $customer->get_date_created()->date('c') : null,
            'orders_count' => $counts['total'],
            'guest_email_orders_count' => $counts['guest'],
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