<?php
namespace VipHomee\Bridge\Core;

use VipHomee\Bridge\Admin\SettingsPage;
use VipHomee\Bridge\Admin\DiagnosticsPage;
use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Rest\Routes;

defined('ABSPATH') || exit;

final class Plugin
{
    public static function boot(): void
    {
        if (!self::compatible()) {
            add_action('admin_notices', [self::class, 'incompatible_notice']);
            return;
        }

        Activator::maybe_upgrade();
        add_action('rest_api_init', [Routes::class, 'register']);
        add_filter('rest_post_dispatch', [self::class, 'harden_headers'], 10, 3);
        add_action('vipb_daily_cleanup', [self::class, 'cleanup']);
        add_action('admin_notices', [self::class, 'woocommerce_notice']);

        foreach (['woocommerce_new_order', 'woocommerce_update_order', 'woocommerce_order_status_changed', 'woocommerce_trash_order', 'woocommerce_delete_order'] as $hook) {
            add_action($hook, [Cache::class, 'invalidate']);
        }
        if (is_admin()) {
            (new SettingsPage())->hook();
            (new DiagnosticsPage())->hook();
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
        echo '<div class="notice notice-warning"><p>VIP HOMEE Bridge: WooCommerce is not active. Login works, but store data endpoints need WooCommerce.</p></div>';
    }

    /** @param mixed $result */
    public static function harden_headers($result, $server, $request)
    {
        $route = (string) $request->get_route();
        if ($result instanceof \WP_HTTP_Response && strpos($route, '/' . VIPB_REST_NAMESPACE) === 0) {
            $result->header('Cache-Control', 'no-store');
            $result->header('Pragma', 'no-cache');
            $result->header('X-Content-Type-Options', 'nosniff');

            // Record failed REST responses too (permission/authentication/validation errors).
            // ApiGuard already records thrown exceptions as vipb_server_error; skip those to avoid duplicates.
            $status = (int) $result->get_status();
            $data = $result->get_data();
            if ($status >= 400 && is_array($data)) {
                $error_code = isset($data['code']) ? sanitize_key((string) $data['code']) : 'rest_error';
                if ($error_code !== 'vipb_server_error') {
                    AuditLogger::log(
                        'api_error',
                        'http_error',
                        null,
                        null,
                        [
                            'route' => $route,
                            'type' => 'WP_REST_Error',
                            'where' => 'rest_response',
                            'status' => $status,
                            'error_code' => $error_code,
                            // Attach WooCommerce runtime checks to this same visible error row.
                            // This avoids relying on a separate internal ApiGuard audit entry.
                            'wc_class_loaded' => $error_code === 'vipb_woocommerce_missing' ? class_exists('WooCommerce') : null,
                            'wc_orders_function_available' => $error_code === 'vipb_woocommerce_missing' ? function_exists('wc_get_orders') : null,
                            'wc_customers_function_available' => $error_code === 'vipb_woocommerce_missing' ? function_exists('wc_get_customers') : null,
                            'wc_version_defined' => $error_code === 'vipb_woocommerce_missing' ? defined('WC_VERSION') : null,
                        ]
                    );
                }
            }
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
