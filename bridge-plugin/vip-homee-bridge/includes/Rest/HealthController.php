<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Core\Http;
use VipHomee\Bridge\Core\Settings;

defined('ABSPATH') || exit;

final class HealthController
{
    /** Public: reveals nothing sensitive (no versions). */
    public static function basic(\WP_REST_Request $req): \WP_REST_Response
    {
        return new \WP_REST_Response([
            'status'      => 'ok',
            'api_version' => VIPB_API_VERSION,
            'secure'      => is_ssl(),
        ], 200);
    }

    /** Manager only. */
    public static function details(\WP_REST_Request $req): \WP_REST_Response
    {
        global $wpdb;
        $tables_ok = true;
        foreach (['vipb_sessions', 'vipb_audit'] as $t) {
            $name = $wpdb->prefix . $t;
            if ($wpdb->get_var($wpdb->prepare('SHOW TABLES LIKE %s', $name)) !== $name) {
                $tables_ok = false;
            }
        }
        return new \WP_REST_Response([
            'plugin_version'   => VIPB_VERSION,
            'api_version'      => VIPB_API_VERSION,
            'php_version'      => PHP_VERSION,
            'wp_version'       => get_bloginfo('version'),
            'woocommerce'      => class_exists('WooCommerce') && function_exists('WC') ? (string) WC()->version : null,
            'tables_ok'        => $tables_ok,
            'read_only'        => Settings::read_only(),
            'dedicated_secret' => Settings::has_dedicated_secret(),
            'https'            => is_ssl(),
            'insecure_http_allowed' => Settings::allow_insecure_http(),
            'trust_proxy'      => Settings::trust_proxy(),
            'client_ip_seen'   => Http::ip() !== '',
        ], 200);
    }
}
