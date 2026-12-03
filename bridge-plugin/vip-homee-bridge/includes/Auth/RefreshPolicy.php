<?php
namespace VipHomee\Bridge\Auth;

/**
 * Pure decision logic for refresh-token rotation with reuse detection.
 *
 * Decisions: revoked | expired | rotate | rotate_grace | reuse | invalid
 *  - rotate:       presented token is the session's current token
 *  - rotate_grace: presented token is the PREVIOUS one, used within the grace window
 *                  (the app lost the response of the last refresh) -> issue a fresh one
 *  - reuse:        previous token used after the grace window -> possible theft, revoke session
 */
final class RefreshPolicy
{
    /** @param array<string,mixed> $s session row */
    public static function decide(array $s, string $presented_hash, int $now, int $grace, int $absolute_max): string
    {
        if (!empty($s['revoked_at'])) {
            return 'revoked';
        }
        if ((int) $s['expires_at'] <= $now || (int) $s['created_at'] + $absolute_max <= $now) {
            return 'expired';
        }
        if (hash_equals((string) $s['refresh_hash'], $presented_hash)) {
            return 'rotate';
        }
        $prev = isset($s['prev_refresh_hash']) ? (string) $s['prev_refresh_hash'] : '';
        if ($prev !== '' && hash_equals($prev, $presented_hash)) {
            return ($now - (int) $s['rotated_at']) <= $grace ? 'rotate_grace' : 'reuse';
        }
        return 'invalid';
    }
}
