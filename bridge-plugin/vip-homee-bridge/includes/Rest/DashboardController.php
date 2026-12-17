<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Core\Cache;
use VipHomee\Bridge\Woo\Aggregate;
use VipHomee\Bridge\Woo\DashboardData;
use VipHomee\Bridge\Woo\OrderPresenter;
use VipHomee\Bridge\Woo\OrdersQuery;
use VipHomee\Bridge\Woo\Periods;

defined('ABSPATH') || exit;

/** GET /dashboard/summary - read-only. Uses only official WooCommerce / WordPress functions. */
final class DashboardController
{
    const TTL = 120; // Expensive sales aggregation is reused; order hooks invalidate the cache.
    const MAX_SALES_ORDERS = 3000;

    /** @return \WP_REST_Response|\WP_Error */
    public static function summary(\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () use ($request) {
            $refresh = OrdersQuery::refresh_flag($request->get_query_params());
            if ($refresh === null) {
                return new \WP_Error('vipb_invalid_request', 'Invalid "refresh".', ['status' => 400]);
            }
            $ctx = Authenticator::context();
            $permissions = (array) $ctx['permissions'];
            $need = DashboardData::needs($permissions);

            // The permission variant is part of the cache key: a seller never receives a manager's entry.
            $result = Cache::remember('dashboard', $need, self::TTL, static function () use ($need, $permissions) {
                return DashboardController::collect($need, $permissions);
            }, $refresh);

            return ApiGuard::ok($result['data'], $result['cached']);
        });
    }

    /**
     * @param array{orders:bool,sales:bool,customers:bool} $need
     * @param string[]                                     $permissions
     * @return array<string,mixed>
     */
    public static function collect(array $need, array $permissions): array
    {
        $tz = wp_timezone();
        $now = new \DateTimeImmutable('now', $tz);
        $decimals = (int) wc_get_price_decimals();
        $raw = ['currency' => (string) get_woocommerce_currency(), 'decimals' => $decimals];

        if ($need['orders']) {
            $statuses = OrdersQuery::visible_statuses(wc_get_order_statuses());
            $counts = [];
            foreach ($statuses as $slug => $label) {
                $counts[] = ['slug' => (string) $slug, 'label' => $label, 'count' => (int) wc_orders_count((string) $slug)];
            }
            $raw['order_statuses'] = $counts;

            $window = Periods::windows($now)['today'];
            $today = wc_get_orders([
                'type'         => 'shop_order',
                'status'       => OrdersQuery::prefix(array_map('strval', array_keys($statuses))),
                'limit'        => 1,
                'paginate'     => true,
                'return'       => 'ids',
                'date_created' => $window['start'] . '...' . $window['end'],
            ]);
            $raw['new_today'] = (int) $today->total;

            $recent = [];
            $latest = wc_get_orders([
                'type'    => 'shop_order',
                'status'  => OrdersQuery::prefix(array_map('strval', array_keys($statuses))),
                'limit'   => 5,
                'orderby' => 'date',
                'order'   => 'DESC',
            ]);
            foreach ($latest as $order) {
                if ($order instanceof \WC_Order) {
                    $recent[] = OrderPresenter::summary($order, wc_get_order_status_name($order->get_status()));
                }
            }
            $raw['recent_orders'] = $recent;
        }

        if ($need['sales']) {
            $raw['sales'] = self::sales($now, $tz, $decimals);
        }
        if ($need['customers']) {
            $users = count_users();
            $raw['customers'] = (int) ($users['avail_roles']['customer'] ?? 0);
        }

        return DashboardData::shape($raw, $permissions, time());
    }

    /**
     * Sales = orders in a "paid" status (wc_get_is_paid_statuses(), default processing + completed),
     * net of refunds. One scan of the last 30 days feeds today / 7 days / 30 days / daily chart.
     *
     * @return array<string,mixed>
     */
    private static function sales(\DateTimeImmutable $now, \DateTimeZone $tz, int $decimals): array
    {
        $windows = Periods::windows($now);
        $state = new \stdClass();
        $state->truncated = false;
        $agg = Aggregate::build(self::paid_orders($windows['last_30_days'], $state), $windows, Periods::last_dates($now, 7), $tz, $decimals);

        return [
            'decimals'      => $decimals,
            'paid_statuses' => array_values(array_map('strval', wc_get_is_paid_statuses())),
            'today'         => $agg['windows']['today'],
            'last_7_days'   => $agg['windows']['last_7_days'],
            'last_30_days'  => $agg['windows']['last_30_days'],
            'daily'         => $agg['daily'],
            'truncated'     => (bool) $state->truncated,
        ];
    }

    /**
     * Streams paid orders page by page (never all in memory), capped by MAX_SALES_ORDERS.
     *
     * @param array{start:int,end:int} $window
     * @return \Generator<int,\WC_Order>
     */
    private static function paid_orders(array $window, \stdClass $state): \Generator
    {
        $page = 1;
        $seen = 0;
        do {
            $res = wc_get_orders([
                'type'         => 'shop_order',
                'status'       => OrdersQuery::prefix(array_map('strval', wc_get_is_paid_statuses())),
                'limit'        => 200,
                'page'         => $page,
                'paginate'     => true,
                'orderby'      => 'date',
                'order'        => 'DESC',
                'date_created' => $window['start'] . '...' . $window['end'],
            ]);
            $pages = (int) $res->max_num_pages;
            foreach ($res->orders as $order) {
                if ($order instanceof \WC_Order) {
                    $seen++;
                    yield $order;
                }
            }
            if ($seen >= self::MAX_SALES_ORDERS && $page < $pages) {
                $state->truncated = true;
                return;
            }
            $page++;
        } while ($page <= $pages);
    }
}
