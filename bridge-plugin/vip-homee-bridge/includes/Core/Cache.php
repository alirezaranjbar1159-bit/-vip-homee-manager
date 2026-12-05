<?php
namespace VipHomee\Bridge\Core;

defined('ABSPATH') || exit;

/**
 * Short-lived server-side cache (WordPress transients) for expensive, user-independent reads.
 * Entries are versioned: bumping the version (any order change) retires all of them at once.
 * Callers put everything that changes the result - including permission variants - in $parts.
 */
final class Cache
{
    const VERSION_OPTION = 'vipb_cache_ver';

    /** A forced refresh of the same entry is honoured at most once per this many seconds. */
    const REFRESH_COOLDOWN = 10;

    /**
     * @param array<string,mixed> $parts
     * @param callable            $producer returns an array
     * @return array{data:array<string,mixed>,cached:bool}
     */
    public static function remember(string $name, array $parts, int $ttl, callable $producer, bool $refresh = false): array
    {
        $key = self::key($name, $parts);
        if ($refresh) {
            // Anti-hammering: inside the cooldown a "refresh" is served from cache like a normal read.
            $lock = 'vipb_rf_' . substr($key, 7);
            if (get_transient($lock) !== false) {
                $refresh = false;
            } else {
                set_transient($lock, 1, self::REFRESH_COOLDOWN);
            }
        }
        if (!$refresh) {
            $hit = get_transient($key);
            if (is_array($hit)) {
                return ['data' => $hit, 'cached' => true];
            }
        }
        $data = $producer();
        set_transient($key, $data, $ttl);
        return ['data' => $data, 'cached' => false];
    }

    /** Hooked to WooCommerce order events: the next request recomputes. */
    public static function invalidate(): void
    {
        update_option(self::VERSION_OPTION, self::version() + 1, false);
    }

    public static function version(): int
    {
        return (int) get_option(self::VERSION_OPTION, 1);
    }

    /** @param array<string,mixed> $parts */
    public static function key(string $name, array $parts): string
    {
        ksort($parts);
        return 'vipb_c_' . substr(hash('sha256', self::version() . '|' . $name . '|' . json_encode($parts)), 0, 32);
    }
}
