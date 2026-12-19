<?php
/**
 * Plugin Name:       VIP HOMEE Bridge
 * Description:       Independent, secure API for the VIP HOMEE Manager Android app. Does not modify or depend on the VIP HOMEE Manager plugin or on any Bale bot plugin.
 * Version:           0.2.3
 * Requires at least: 5.8
 * Requires PHP:      7.4
 * Author:            VIP HOMEE
 * License:           GPL-2.0-or-later
 * Text Domain:       vip-homee-bridge
 */

if (!defined('ABSPATH')) {
    exit;
}

define('VIPB_VERSION', '0.2.3');
define('VIPB_DB_VERSION', '1');
define('VIPB_API_VERSION', 1);
define('VIPB_REST_NAMESPACE', 'vipmanager/v1');
define('VIPB_PLUGIN_FILE', __FILE__);
define('VIPB_PLUGIN_DIR', plugin_dir_path(__FILE__));

spl_autoload_register(static function ($class) {
    $prefix = 'VipHomee\\Bridge\\';
    if (strncmp($class, $prefix, strlen($prefix)) !== 0) {
        return;
    }
    $relative = str_replace('\\', '/', substr($class, strlen($prefix)));
    $file = VIPB_PLUGIN_DIR . 'includes/' . $relative . '.php';
    if (is_readable($file)) {
        require_once $file;
    }
});

// HPOS (custom order tables): Bridge only uses wc_get_orders()/wc_get_order() and never touches order tables itself.
add_action('before_woocommerce_init', static function () {
    if (class_exists('Automattic\\WooCommerce\\Utilities\\FeaturesUtil')) {
        \Automattic\WooCommerce\Utilities\FeaturesUtil::declare_compatibility('custom_order_tables', VIPB_PLUGIN_FILE, true);
    }
});

register_activation_hook(__FILE__, ['VipHomee\\Bridge\\Core\\Activator', 'activate']);
register_deactivation_hook(__FILE__, ['VipHomee\\Bridge\\Core\\Activator', 'deactivate']);
add_action('plugins_loaded', ['VipHomee\\Bridge\\Core\\Plugin', 'boot']);
