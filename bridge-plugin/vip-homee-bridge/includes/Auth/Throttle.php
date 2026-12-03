<?php
namespace VipHomee\Bridge\Auth;

defined('ABSPATH') || exit;

/**
 * Failed-login throttling (fixed window, transient based).
 * Best-effort: under heavy parallel abuse a few extra attempts may slip through.
 */
final class Throttle
{
    private const WINDOW = 900;      // 15 minutes
    private const MAX_PER_USER = 5;  // per IP + username
    private const MAX_PER_IP = 20;

    /** @return int seconds to wait, 0 if allowed */
    public static function locked_for(string $ip, string $username): int
    {
        $u = self::read(self::key_user($ip, $username));
        $i = self::read(self::key_ip($ip));
        $wait = 0;
        if ($u['n'] >= self::MAX_PER_USER) {
            $wait = max($wait, $u['until'] - time());
        }
        if ($i['n'] >= self::MAX_PER_IP) {
            $wait = max($wait, $i['until'] - time());
        }
        return max(0, $wait);
    }

    public static function fail(string $ip, string $username): void
    {
        self::bump(self::key_user($ip, $username));
        self::bump(self::key_ip($ip));
    }

    public static function clear(string $ip, string $username): void
    {
        delete_transient(self::key_user($ip, $username));
    }

    private static function key_user(string $ip, string $username): string
    {
        return 'vipb_thr_u_' . md5($ip . '|' . strtolower($username));
    }

    private static function key_ip(string $ip): string
    {
        return 'vipb_thr_i_' . md5($ip);
    }

    /** @return array{n:int,until:int} */
    private static function read(string $key): array
    {
        $v = get_transient($key);
        return is_array($v) && isset($v['n'], $v['until']) ? ['n' => (int) $v['n'], 'until' => (int) $v['until']] : ['n' => 0, 'until' => 0];
    }

    private static function bump(string $key): void
    {
        $v = self::read($key);
        if ($v['until'] <= time()) {
            $v = ['n' => 0, 'until' => time() + self::WINDOW];
        }
        $v['n']++;
        set_transient($key, $v, max(1, $v['until'] - time()));
    }
}
