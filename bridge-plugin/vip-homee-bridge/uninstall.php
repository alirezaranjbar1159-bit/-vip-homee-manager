<?php
// Uninstall: store data is never touched. Bridge's own tables/roles are removed
// ONLY if the site owner explicitly opted in via wp-config.php:
//   define('VIPB_REMOVE_DATA_ON_UNINSTALL', true);
if (!defined('WP_UNINSTALL_PLUGIN')) {
    exit;
}

if (defined('VIPB_REMOVE_DATA_ON_UNINSTALL') && VIPB_REMOVE_DATA_ON_UNINSTALL === true) {
    global $wpdb;
    // phpcs:disable WordPress.DB.DirectDatabaseQuery
    $wpdb->query("DROP TABLE IF EXISTS {$wpdb->prefix}vipb_sessions");
    $wpdb->query("DROP TABLE IF EXISTS {$wpdb->prefix}vipb_audit");
    // phpcs:enable
    remove_role('vipb_seller');
    remove_role('vipb_manager');
    delete_option('vipb_db_version');
    delete_option('vipb_read_only');
    delete_option('vipb_seller_permissions');
}
