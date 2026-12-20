<?php
namespace VipHomee\Bridge\Auth;

defined('ABSPATH') || exit;

final class SessionRepository
{
    private const MAX_ACTIVE_PER_USER = 10;

    private static function table(): string
    {
        global $wpdb;
        return $wpdb->prefix . 'vipb_sessions';
    }

    public static function create(int $user_id, string $device_id, string $device_name, string $refresh_hash, int $now, int $expires_at, string $ip): int
    {
        global $wpdb;
        $t = self::table();

        // One active session per device.
        $wpdb->query($wpdb->prepare("UPDATE {$t} SET revoked_at = %d WHERE user_id = %d AND device_id = %s AND revoked_at IS NULL", $now, $user_id, $device_id));

        // Cap active sessions per user: revoke the least recently used beyond the limit.
        $stale = $wpdb->get_col($wpdb->prepare(
            "SELECT id FROM {$t} WHERE user_id = %d AND revoked_at IS NULL AND expires_at > %d ORDER BY last_used_at DESC LIMIT 100 OFFSET %d",
            $user_id, $now, self::MAX_ACTIVE_PER_USER - 1
        ));
        foreach ($stale as $id) {
            self::revoke((int) $id, $now);
        }

        $wpdb->insert($t, [
            'user_id'      => $user_id,
            'device_id'    => $device_id,
            'device_name'  => $device_name,
            'refresh_hash' => $refresh_hash,
            'created_at'   => $now,
            'last_used_at' => $now,
            'expires_at'   => $expires_at,
            'last_ip'      => $ip,
        ], ['%d', '%s', '%s', '%s', '%d', '%d', '%d', '%s']);

        return (int) $wpdb->insert_id;
    }

    /** @return array<string,mixed>|null */
    public static function find(int $id): ?array
    {
        global $wpdb;
        $row = $wpdb->get_row($wpdb->prepare('SELECT * FROM ' . self::table() . ' WHERE id = %d', $id), ARRAY_A);
        return is_array($row) ? $row : null;
    }

    /** @return array<string,mixed>|null */
    public static function find_by_hash(string $hash): ?array
    {
        global $wpdb;
        $row = $wpdb->get_row($wpdb->prepare(
            'SELECT * FROM ' . self::table() . ' WHERE refresh_hash = %s OR prev_refresh_hash = %s LIMIT 1',
            $hash, $hash
        ), ARRAY_A);
        return is_array($row) ? $row : null;
    }

    /**
     * Optimistic rotation: succeeds only if the session still holds the same current hash
     * we read (protects against two simultaneous refreshes).
     *
     * @param array<string,mixed> $session row as read
     */
    public static function rotate(array $session, string $new_hash, int $now, int $new_expires_at, string $ip): bool
    {
        global $wpdb;
        $affected = $wpdb->query($wpdb->prepare(
            'UPDATE ' . self::table() . ' SET prev_refresh_hash = refresh_hash, refresh_hash = %s, rotated_at = %d, last_used_at = %d, expires_at = %d, last_ip = %s'
            . ' WHERE id = %d AND refresh_hash = %s AND revoked_at IS NULL',
            $new_hash, $now, $now, $new_expires_at, $ip, (int) $session['id'], (string) $session['refresh_hash']
        ));
        return $affected === 1;
    }

    public static function revoke(int $id, int $now): void
    {
        global $wpdb;
        $wpdb->query($wpdb->prepare('UPDATE ' . self::table() . ' SET revoked_at = %d WHERE id = %d AND revoked_at IS NULL', $now, $id));
    }

    /**
     * @return int|null Number of revoked sessions, or null on database failure.
     */
    public static function revoke_all_for_user(int $user_id, int $now): ?int
    {
        global $wpdb;
        $result = $wpdb->query($wpdb->prepare(
            'UPDATE ' . self::table() . ' SET revoked_at = %d WHERE user_id = %d AND revoked_at IS NULL',
            $now,
            $user_id
        ));

        return $result === false ? null : (int) $result;
    }

    /** Emergency: ends every app session of every user. @return int number of sessions revoked */
    public static function revoke_everything(int $now): int
    {
        global $wpdb;
        return (int) $wpdb->query($wpdb->prepare('UPDATE ' . self::table() . ' SET revoked_at = %d WHERE revoked_at IS NULL', $now));
    }

    public static function count_active(int $now): int
    {
        global $wpdb;
        return (int) $wpdb->get_var($wpdb->prepare(
            'SELECT COUNT(*) FROM ' . self::table() . ' WHERE revoked_at IS NULL AND expires_at > %d',
            $now
        ));
    }

    public static function prune(int $now): void
    {
        global $wpdb;
        $wpdb->query($wpdb->prepare(
            'DELETE FROM ' . self::table() . ' WHERE (revoked_at IS NOT NULL AND revoked_at < %d) OR expires_at < %d',
            $now - 30 * DAY_IN_SECONDS, $now - 7 * DAY_IN_SECONDS
        ));
    }
}
