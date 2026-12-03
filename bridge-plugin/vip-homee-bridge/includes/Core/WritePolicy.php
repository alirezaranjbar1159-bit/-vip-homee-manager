<?php
namespace VipHomee\Bridge\Core;

/**
 * Pure (WordPress-free) rules deciding which REST routes must pass the read-only guard.
 *
 * Deny by default: every route that is not strictly read-only (GET/HEAD/OPTIONS) is guarded,
 * except the four session routes below, which write only to Bridge's own session tables
 * and never to store data. A future store-writing route can therefore not skip the guard
 * by accident: the exemption list is by exact path, not a flag a route author can set.
 */
final class WritePolicy
{
    private const SAFE_METHODS = ['GET', 'HEAD', 'OPTIONS'];

    private const SESSION_ROUTES = ['/auth/login', '/auth/refresh', '/auth/logout', '/auth/logout-all'];

    /** @param string|string[] $methods e.g. 'GET', 'POST, PUT', ['GET','POST'] */
    public static function is_write_method($methods): bool
    {
        if (is_array($methods)) {
            $methods = implode(',', array_map('strval', $methods));
        }
        $list = preg_split('/[\s,|]+/', strtoupper((string) $methods), -1, PREG_SPLIT_NO_EMPTY);
        if (!$list) {
            return true; // unknown / empty: treat as a write
        }
        foreach ($list as $m) {
            if (!in_array($m, self::SAFE_METHODS, true)) {
                return true;
            }
        }
        return false;
    }

    public static function is_session_route(string $path): bool
    {
        return in_array($path, self::SESSION_ROUTES, true);
    }

    /** @param string|string[] $methods */
    public static function requires_guard($methods, string $path): bool
    {
        return self::is_write_method($methods) && !self::is_session_route($path);
    }
}
