<?php
namespace VipHomee\Bridge\Core;

use VipHomee\Bridge\Admin\SettingsPage;
use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Rest\Routes;

defined('ABSPATH') || exit;

final class Plugin
{
    /** @var array<int,array<string,mixed>> */
    private static $cancel_stock_before = [];

    public static function boot(): void
    {
        if (!self::compatible()) {
            add_action('admin_notices', [self::class, 'incompatible_notice']);
            return; // quietly disable ourselves; never break the site
        }

        Activator::maybe_upgrade();

        add_action('rest_api_init', [Routes::class, 'register']);
        add_filter('rest_post_dispatch', [self::class, 'harden_headers'], 10, 3);
        add_action('vipb_daily_cleanup', [self::class, 'cleanup']);
        add_action('admin_notices', [self::class, 'woocommerce_notice']);
        // Persist only the two important in-app events: newly-created and cancelled orders.
        add_action('woocommerce_new_order', [self::class, 'record_new_order_notification'], 20, 2);
        add_action('woocommerce_order_status_cancelled', [self::class, 'record_cancelled_order_notification'], 20, 2);
        // Any order change retires the short-lived server-side caches of the dashboard / order list.
        foreach (['woocommerce_new_order', 'woocommerce_update_order', 'woocommerce_order_status_changed', 'woocommerce_trash_order', 'woocommerce_delete_order'] as $hook) {
            add_action($hook, [Cache::class, 'invalidate']);
        }
        // Capture inventory immediately before WooCommerce restores it on cancellation,
        // then record the exact per-product delta after WooCommerce's stock callback.
        add_action('woocommerce_order_status_cancelled', [self::class, 'capture_cancelled_stock'], 1, 2);
        add_action('woocommerce_order_status_cancelled', [self::class, 'report_cancelled_stock'], 99, 2);
        if (is_admin()) {
            (new SettingsPage())->hook();
        }
    }

    /** Save a deduplicated event; no customer contact data is stored in the notification feed. */
    private static function save_order_notification(string $type, $order_id, $order = null): void
    {
        global $wpdb;
        $id = absint($order_id);
        $order = $order instanceof \\WC_Order ? $order : wc_get_order($id);
        if ($id < 1 || !$order instanceof \\WC_Order || $order->get_type() !== 'shop_order') {
            return;
        }
        $cancelled = $type === 'cancelled';
        $wpdb->insert(
            $wpdb->prefix . 'vipb_notifications',
            [
                'event_key' => $type . ':' . $id,
                'event_type' => $type,
                'order_id' => $id,
                'order_number' => (string) $order->get_order_number(),
                'title' => $cancelled ? 'لغو سفارش' : 'سفارش جدید',
                'created_at' => time(),
            ],
            ['%s', '%s', '%d', '%s', '%s', '%d']
        );
    }

    public static function record_new_order_notification($order_id, $order = null): void
    {
        self::save_order_notification('new_order', $order_id, $order);
    }

    public static function record_cancelled_order_notification($order_id, $order = null): void
    {
        self::save_order_notification('cancelled', $order_id, $order);
    }

    /** Capture product quantities before WooCommerce restores cancelled-order stock. */
    public static function capture_cancelled_stock($order_id, $order = null): void
    {
        $order = $order instanceof \WC_Order ? $order : wc_get_order((int) $order_id);
        if (!$order instanceof \WC_Order) {
            return;
        }
        $snapshot = [];
        foreach ($order->get_items('line_item') as $item) {
            $product = $item->get_product();
            if (!$product || !$product->managing_stock()) {
                continue;
            }
            $product_id = (int) $product->get_id();
            $snapshot[$product_id] = [
                'name' => (string) $product->get_name(),
                'before' => (int) $product->get_stock_quantity(),
            ];
        }
        self::$cancel_stock_before[(int) $order_id] = $snapshot;
    }

    /** Add a private order note with the actual stock increase/decrease after cancellation. */
    public static function report_cancelled_stock($order_id, $order = null): void
    {
        $order = $order instanceof \WC_Order ? $order : wc_get_order((int) $order_id);
        if (!$order instanceof \WC_Order) {
            return;
        }
        $snapshot = self::$cancel_stock_before[(int) $order_id] ?? [];
        unset(self::$cancel_stock_before[(int) $order_id]);
        if (!$snapshot) {
            return;
        }
        $lines = ['گزارش تغییر موجودی هنگام لغو سفارش:'];
        foreach ($snapshot as $product_id => $before) {
            $product = wc_get_product((int) $product_id);
            if (!$product || !$product->managing_stock()) {
                continue;
            }
            $after = (int) $product->get_stock_quantity();
            $delta = $after - (int) $before['before'];
            if ($delta > 0) {
                $description = 'موجودی افزایش یافت ' . $delta . ' عدد';
            } elseif ($delta < 0) {
                $description = 'موجودی کم شد ' . abs($delta) . ' عدد';
            } else {
                $description = 'موجودی تغییر نکرد';
            }
            $lines[] = sanitize_text_field((string) $before['name']) . ': ' . $description
                . ' (قبل: ' . (int) $before['before'] . '، بعد: ' . $after . ')';
        }
        if (count($lines) > 1) {
            $order->add_order_note(implode("\n", $lines), false);
        }
    }

    public static function compatible(): bool
    {
        return version_compare(PHP_VERSION, '7.4', '>=')
            && version_compare(get_bloginfo('version'), '5.8', '>=');
    }

    public static function incompatible_notice(): void
    {
        echo '<div class="notice notice-error"><p>VIP HOMEE Bridge: requires PHP 7.4+ and WordPress 5.8+. The plugin is inactive.</p></div>';
    }

    public static function woocommerce_notice(): void
    {
        if (!current_user_can('activate_plugins') || class_exists('WooCommerce')) {
            return;
        }
        echo '<div class="notice notice-warning"><p>VIP HOMEE Bridge: WooCommerce is not active. Login works, but store data endpoints (later stages) need WooCommerce.</p></div>';
    }

    /** @param mixed $result */
    public static function harden_headers($result, $server, $request)
    {
        if ($result instanceof \WP_HTTP_Response && strpos($request->get_route(), '/' . VIPB_REST_NAMESPACE) === 0) {
            $result->header('Cache-Control', 'no-store');
            $result->header('Pragma', 'no-cache');
            $result->header('X-Content-Type-Options', 'nosniff');
        }
        return $result;
    }

    public static function cleanup(): void
    {
        $now = time();
        SessionRepository::prune($now);
        AuditLogger::prune($now);
    }
}
