<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Core\Cache;
use VipHomee\Bridge\Woo\OrderPresenter;
use VipHomee\Bridge\Woo\OrdersQuery;

defined('ABSPATH') || exit;

/** GET /orders and GET /orders/{id} - read-only. Uses wc_get_orders()/wc_get_order() only (HPOS-safe). */
final class OrdersController
{
    const TTL = 20;

    /** @return \WP_REST_Response|\WP_Error */
    public static function index(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $statuses = OrdersQuery::visible_statuses(wc_get_order_statuses());
            $q = OrdersQuery::parse($request->get_query_params(), array_map('strval', array_keys($statuses)));
            if (!$q['ok']) {
                return new \WP_Error('vipb_invalid_request', $q['message'], ['status' => 400]);
            }
            $parts = ['page' => $q['page'], 'per_page' => $q['per_page'], 'status' => $q['status']];
            $result = Cache::remember('orders', $parts, self::TTL, static function () use ($q, $statuses) {
                return OrdersController::collect($q, $statuses);
            }, $q['refresh']);
            return ApiGuard::ok($result['data'], $result['cached']);
        });
    }

    /**
     * @param array<string,mixed>  $q        validated by OrdersQuery::parse()
     * @param array<string,string> $statuses visible slug => label
     * @return array<string,mixed>
     */
    public static function collect(array $q, array $statuses): array
    {
        $status_arg = $q['status'] !== null
            ? ['wc-' . $q['status']]
            : OrdersQuery::prefix(array_map('strval', array_keys($statuses)));

        $res = wc_get_orders([
            'type'     => 'shop_order',
            'status'   => $status_arg,
            'limit'    => $q['per_page'],
            'page'     => $q['page'],
            'paginate' => true,
            'orderby'  => 'date',
            'order'    => 'DESC',
        ]);

        $items = [];
        foreach ($res->orders as $order) {
            if ($order instanceof \WC_Order) {
                $items[] = OrderPresenter::summary($order, wc_get_order_status_name($order->get_status()));
            }
        }
        $counts = [];
        foreach ($statuses as $slug => $label) {
            $counts[] = ['slug' => (string) $slug, 'label' => $label, 'count' => (int) wc_orders_count((string) $slug)];
        }

        return [
            'generated_at' => time(),
            'items'        => $items,
            'pagination'   => [
                'page'        => (int) $q['page'],
                'per_page'    => (int) $q['per_page'],
                'total'       => (int) $res->total,
                'total_pages' => (int) $res->max_num_pages,
            ],
            'statuses'     => $counts,
        ];
    }

    /** @return \WP_REST_Response|\WP_Error */
    public static function show(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $raw = (string) $request->get_param('id');
            if (!preg_match('/^\d{1,12}$/', $raw) || (int) $raw < 1) {
                return new \WP_Error('vipb_invalid_request', 'Invalid order id.', ['status' => 400]);
            }
            $order = wc_get_order((int) $raw);
            // Same 404 for "missing", "not a real order" (refund, other post type) and hidden drafts.
            if (!($order instanceof \WC_Order)
                || $order->get_type() !== 'shop_order'
                || in_array($order->get_status(), OrdersQuery::HIDDEN_STATUSES, true)) {
                return new \WP_Error('vipb_not_found', 'Order not found.', ['status' => 404]);
            }

            $countries = (function_exists('WC') && WC()) ? WC()->countries : null;
            $labels = [
                'country' => static function ($code) use ($countries) {
                    $all = $countries ? $countries->get_countries() : [];
                    return is_array($all) && isset($all[$code]) ? $all[$code] : $code;
                },
                'state'   => static function ($country, $state) use ($countries) {
                    $all = $countries ? $countries->get_states($country) : [];
                    return is_array($all) && isset($all[$state]) ? $all[$state] : $state;
                },
            ];

            // Contact data (e-mail, phones, billing address) needs customers.view as well as orders.view.
            $ctx = Authenticator::context();
            $contact = in_array('customers.view', (array) ($ctx['permissions'] ?? []), true);

            return ApiGuard::ok([
                'generated_at' => time(),
                'order'        => OrderPresenter::detail($order, wc_get_order_status_name($order->get_status()), $labels, $contact),
            ], false);
        });
    }
}
