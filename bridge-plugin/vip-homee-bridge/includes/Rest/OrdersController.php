<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Core\Cache;
use VipHomee\Bridge\Audit\AuditLogger;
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
            $today = isset($request->get_query_params()['today']) && $request->get_param('today') === '1';
            if (isset($request->get_query_params()['today']) && !$today) {
                return new \WP_Error('vipb_invalid_request', 'Invalid today filter.', ['status' => 400]);
            }
            $q['today'] = $today;
            $parts = ['page' => $q['page'], 'per_page' => $q['per_page'], 'status' => $q['status'], 'today' => $today];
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

        $query_args = [
            'type'     => 'shop_order',
            'status'   => $status_arg,
            'limit'    => $q['per_page'],
            'page'     => $q['page'],
            'paginate' => true,
            'orderby'  => 'date',
            'order'    => 'DESC',
        ];
        if (!empty($q['today'])) {
            $window = \VipHomee\Bridge\Woo\Periods::windows(new \DateTimeImmutable('now', wp_timezone()))['today'];
            $query_args['date_created'] = $window['start'] . '...' . $window['end'];
        }
        $res = wc_get_orders($query_args);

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
    /** @return \WP_REST_Response|\WP_Error */
    public static function statuses(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () {
            $statuses = OrdersQuery::visible_statuses(wc_get_order_statuses());
            $items = [];
            foreach ($statuses as $slug => $label) {
                $items[] = ['slug' => (string) $slug, 'label' => (string) $label];
            }
            return ApiGuard::ok(['statuses' => $items], false);
        });
    }

    /** @return \WP_REST_Response|\WP_Error */
    public static function update_status(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = (int) $request->get_param('id');
            $raw = $request->get_param('status');
            $statuses = OrdersQuery::visible_statuses(wc_get_order_statuses());
            if ($id < 1 || !is_string($raw) || $raw === '' || strlen($raw) > 64) {
                return new \WP_Error('vipb_invalid_request', 'Invalid order status request.', ['status' => 400]);
            }
            $slug = sanitize_key(preg_replace('/^wc-/', '', trim($raw)));
            if (!array_key_exists($slug, $statuses)) {
                return new \WP_Error('vipb_invalid_status', 'Invalid order status.', ['status' => 400]);
            }
            $order = wc_get_order($id);
            if (!($order instanceof \WC_Order) || $order->get_type() !== 'shop_order'
                || in_array($order->get_status(), OrdersQuery::HIDDEN_STATUSES, true)) {
                return new \WP_Error('vipb_not_found', 'Order not found.', ['status' => 404]);
            }
            $before = (string) $order->get_status();
            if ($before !== $slug) {
                $order->update_status($slug, '', true);
            }
            $ctx = Authenticator::context();
            AuditLogger::log('order_status_updated', 'ok', (int) $ctx['user']->ID, (int) $ctx['session']['id'],
                ['order_id' => $id, 'from' => $before, 'to' => $slug]);
            Cache::invalidate();
            return ApiGuard::ok(['order_id' => $id, 'status' => $slug,
                'status_label' => wc_get_order_status_name($slug)], false);
        });
    }

    /** @return \WP_REST_Response|\WP_Error */
    /** GET /orders/{id}/notes: private notes only. */
    public static function notes(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = (int) $request->get_param('id');
            $order = $id > 0 ? wc_get_order($id) : false;
            if (!($order instanceof \WC_Order) || $order->get_type() !== 'shop_order'
                || in_array($order->get_status(), OrdersQuery::HIDDEN_STATUSES, true)) {
                return new \WP_Error('vipb_not_found', 'Order not found.', ['status' => 404]);
            }
            if (!function_exists('wc_get_order_notes')) {
                return new \WP_Error('vipb_notes_unavailable', 'Order notes are unavailable.', ['status' => 503]);
            }
            $rows = wc_get_order_notes(['order_id' => $id, 'type' => 'internal', 'limit' => 50, 'orderby' => 'date_created', 'order' => 'DESC']);
            $items = [];
            foreach ((array) $rows as $note) {
                $date = isset($note->date_created) && is_object($note->date_created) ? $note->date_created->date('c') : null;
                $items[] = [
                    'id' => isset($note->id) ? (int) $note->id : 0,
                    'content' => OrderPresenter::text($note->content ?? '', 2000),
                    'date_created' => $date,
                    'added_by' => OrderPresenter::text($note->added_by ?? '', 120),
                ];
            }
            return ApiGuard::ok(['order_id' => $id, 'items' => $items], false);
        });
    }

    public static function add_private_note(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $id = (int) $request->get_param('id');
            $raw = $request->get_param('note');
            if ($id < 1 || !is_string($raw)) {
                return new \WP_Error('vipb_invalid_request', 'Invalid order note request.', ['status' => 400]);
            }
            $note = sanitize_textarea_field($raw);
            if ($note === '' || strlen($note) > 2000) {
                return new \WP_Error('vipb_invalid_request', 'Note must contain 1 to 2000 characters.', ['status' => 400]);
            }
            $order = wc_get_order($id);
            if (!($order instanceof \WC_Order) || $order->get_type() !== 'shop_order'
                || in_array($order->get_status(), OrdersQuery::HIDDEN_STATUSES, true)) {
                return new \WP_Error('vipb_not_found', 'Order not found.', ['status' => 404]);
            }
            $order->add_order_note($note, false);
            $ctx = Authenticator::context();
            AuditLogger::log('order_private_note_added', 'ok', (int) $ctx['user']->ID, (int) $ctx['session']['id'],
                ['order_id' => $id, 'length' => strlen($note)]);
            return ApiGuard::ok(['order_id' => $id, 'note_added' => true], false);
        });
    }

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
