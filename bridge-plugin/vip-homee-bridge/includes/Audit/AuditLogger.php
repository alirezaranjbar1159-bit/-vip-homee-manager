<?php
namespace VipHomee\Bridge\Audit;

use VipHomee\Bridge\Core\Http;

defined('ABSPATH') || exit;

/** Never pass passwords or tokens in $details. */
final class AuditLogger
{
    /** @param array<string,mixed> $details */
    public static function log(string $action, string $result, ?int $user_id = null, ?int $session_id = null, array $details = []): void
    {
        global $wpdb;
        $json = $details ? wp_json_encode($details) : null;
        if (is_string($json) && strlen($json) > 2000) {
            $json = substr($json, 0, 2000);
        }
        // Logging must never break a request.
        $wpdb->insert(
            $wpdb->prefix . 'vipb_audit',
            [
                'created_at' => time(),
                'user_id'    => $user_id,
                'session_id' => $session_id,
                'action'     => substr($action, 0, 64),
                'result'     => substr($result, 0, 16),
                'ip'         => Http::ip(),
                'details'    => $json,
            ],
            ['%d', '%d', '%d', '%s', '%s', '%s', '%s']
        );
    }

    public static function prune(int $now): void
    {
        global $wpdb;
        $wpdb->query($wpdb->prepare("DELETE FROM {$wpdb->prefix}vipb_audit WHERE created_at < %d", $now - 180 * DAY_IN_SECONDS));
    }
}
