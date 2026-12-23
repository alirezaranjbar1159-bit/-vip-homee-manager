<?php
namespace VipHomee\Bridge\Core;

use VipHomee\Bridge\Permissions\RoleMapper;

defined('ABSPATH') || exit;

/**
 * Security-relevant settings come from wp-config.php constants only (no admin UI in stage 1).
 */
final class Settings
{
    /** Option that stores the read-only switch when VIPB_READ_ONLY is not defined in wp-config.php. */
    const OPT_READ_ONLY = 'vipb_read_only';

    /** Only this WordPress account may delete customer accounts; set in wp-config.php. */
    public static function customer_delete_owner_id(): int
    {
        return defined('VIPB_CUSTOMER_DELETE_OWNER_ID') ? max(0, (int) VIPB_CUSTOMER_DELETE_OWNER_ID) : 0;
    }

    public static function is_customer_delete_owner(int $user_id): bool
    {
        $owner_id = self::customer_delete_owner_id();
        return $owner_id > 0 && $user_id === $owner_id;
    }

    public static function read_only(): bool
    {
        if (defined('VIPB_READ_ONLY')) {
            return (bool) VIPB_READ_ONLY;
        }
        return (bool) get_option(self::OPT_READ_ONLY, true); // default: write operations blocked
    }

    /** True when wp-config.php pins the switch (the admin screen cannot change it). */
    public static function read_only_locked(): bool
    {
        return defined('VIPB_READ_ONLY');
    }

    public static function allow_insecure_http(): bool
    {
        return defined('VIPB_ALLOW_INSECURE_HTTP') && VIPB_ALLOW_INSECURE_HTTP === true;
    }

    public static function trust_proxy(): bool
    {
        return defined('VIPB_TRUST_PROXY') && VIPB_TRUST_PROXY === true;
    }

    public static function access_ttl(): int
    {
        if (defined('VIPB_ACCESS_TTL')) {
            return max(30, min(3600, (int) VIPB_ACCESS_TTL)); // test override, bounded
        }
        return 900; // 15 minutes
    }

    public static function refresh_ttl(): int
    {
        return 30 * DAY_IN_SECONDS; // sliding
    }

    public static function refresh_absolute_max(): int
    {
        return 90 * DAY_IN_SECONDS; // hard cap since login
    }

    public static function refresh_grace(): int
    {
        return 60; // seconds during which a just-rotated token may be retried (lost response)
    }

    public static function has_dedicated_secret(): bool
    {
        return defined('VIPB_SECRET_KEY') && is_string(VIPB_SECRET_KEY) && strlen(VIPB_SECRET_KEY) >= 32;
    }

    /** @return string 'constant' (VIPB_SECRET_KEY) or 'salts' (derived from WordPress salts) */
    public static function secret_source(): string
    {
        return self::has_dedicated_secret() ? 'constant' : 'salts';
    }

    public static function secret(): string
    {
        if (self::has_dedicated_secret()) {
            return (string) VIPB_SECRET_KEY;
        }
        // Fallback derived from WordPress salts. Changing the salts invalidates access tokens.
        return hash_hmac('sha256', 'vipb-access-v1', wp_salt('auth'));
    }

    /** @return string[] */
    public static function seller_permissions(int $user_id = 0): array
    {
        $configured = $user_id > 0 ? get_user_meta($user_id, 'vipb_seller_permissions', true) : null;
        if (!is_array($configured)) {
            $configured = get_option('vipb_seller_permissions', null);
        }
        if (!is_array($configured)) {
            return RoleMapper::default_seller_permissions();
        }
        // Only known permissions, and never manager-only ones.
        $allowed = array_diff(RoleMapper::all_permissions(), RoleMapper::manager_only_permissions());
        return array_values(array_intersect($configured, $allowed));
    }
}
