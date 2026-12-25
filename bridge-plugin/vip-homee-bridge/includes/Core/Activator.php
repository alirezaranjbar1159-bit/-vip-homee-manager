<?php
namespace VipHomee\Bridge\Core;

defined('ABSPATH') || exit;

final class Activator
{
    public static function activate(): void
    {
        if (version_compare(PHP_VERSION, '7.4', '<') || version_compare(get_bloginfo('version'), '5.8', '<')) {
            deactivate_plugins(plugin_basename(VIPB_PLUGIN_FILE));
            wp_die('VIP HOMEE Bridge requires PHP 7.4+ and WordPress 5.8+.');
        }
        self::install_tables();
        self::add_roles();
        if (!wp_next_scheduled('vipb_daily_cleanup')) {
            wp_schedule_event(time() + 3600, 'daily', 'vipb_daily_cleanup');
        }
        update_option('vipb_db_version', VIPB_DB_VERSION, false);
    }

    public static function deactivate(): void
    {
        // Deactivation changes NO data. Only our scheduled job is removed.
        wp_clear_scheduled_hook('vipb_daily_cleanup');
    }

    public static function maybe_upgrade(): void
    {
        if (get_option('vipb_db_version') !== VIPB_DB_VERSION) {
            self::install_tables();
            update_option('vipb_db_version', VIPB_DB_VERSION, false);
        }
    }

    private static function install_tables(): void
    {
        global $wpdb;
        require_once ABSPATH . 'wp-admin/includes/upgrade.php';
        $charset = $wpdb->get_charset_collate();

        dbDelta("CREATE TABLE {$wpdb->prefix}vipb_sessions (
  id bigint(20) unsigned NOT NULL AUTO_INCREMENT,
  user_id bigint(20) unsigned NOT NULL,
  device_id varchar(64) NOT NULL,
  device_name varchar(80) NOT NULL DEFAULT '',
  refresh_hash char(64) NOT NULL,
  prev_refresh_hash char(64) DEFAULT NULL,
  rotated_at bigint(20) unsigned NOT NULL DEFAULT 0,
  created_at bigint(20) unsigned NOT NULL,
  last_used_at bigint(20) unsigned NOT NULL,
  expires_at bigint(20) unsigned NOT NULL,
  revoked_at bigint(20) unsigned DEFAULT NULL,
  last_ip varchar(45) NOT NULL DEFAULT '',
  PRIMARY KEY  (id),
  KEY user_id (user_id),
  KEY refresh_hash (refresh_hash),
  KEY prev_refresh_hash (prev_refresh_hash),
  KEY user_device (user_id,device_id)
) {$charset};");

        dbDelta("CREATE TABLE {$wpdb->prefix}vipb_notifications (
  id bigint(20) unsigned NOT NULL AUTO_INCREMENT,
  event_key varchar(100) NOT NULL,
  event_type varchar(24) NOT NULL,
  order_id bigint(20) unsigned NOT NULL,
  order_number varchar(64) NOT NULL DEFAULT '',
  title varchar(190) NOT NULL,
  created_at bigint(20) unsigned NOT NULL,
  PRIMARY KEY  (id),
  UNIQUE KEY event_key (event_key),
  KEY created_at (created_at),
  KEY order_id (order_id)
) {$charset};");

        dbDelta("CREATE TABLE {$wpdb->prefix}vipb_audit (
  id bigint(20) unsigned NOT NULL AUTO_INCREMENT,
  created_at bigint(20) unsigned NOT NULL,
  user_id bigint(20) unsigned DEFAULT NULL,
  session_id bigint(20) unsigned DEFAULT NULL,
  action varchar(64) NOT NULL,
  result varchar(16) NOT NULL,
  ip varchar(45) NOT NULL DEFAULT '',
  details text DEFAULT NULL,
  PRIMARY KEY  (id),
  KEY created_at (created_at),
  KEY user_id (user_id),
  KEY action (action)
) {$charset};");
    }

    private static function add_roles(): void
    {
        // New, harmless roles (read-only capability). Existing roles are NOT modified.
        add_role('vipb_manager', 'VIP HOMEE Manager (App)', ['read' => true]);
        add_role('vipb_seller', 'VIP HOMEE Seller (App)', ['read' => true]);
    }
}
