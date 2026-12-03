<?php
namespace VipHomee\Bridge\Core;

defined('ABSPATH') || exit;

final class Http
{
    public static function is_secure(): bool
    {
        return is_ssl() || Settings::allow_insecure_http();
    }

    public static function ip(): string
    {
        $ip = isset($_SERVER['REMOTE_ADDR']) ? (string) $_SERVER['REMOTE_ADDR'] : '';
        if (Settings::trust_proxy() && !empty($_SERVER['HTTP_X_FORWARDED_FOR'])) {
            // Behind ONE trusted proxy: the rightmost entry is the one the proxy appended.
            $parts = array_map('trim', explode(',', (string) $_SERVER['HTTP_X_FORWARDED_FOR']));
            $candidate = end($parts);
            if (is_string($candidate) && filter_var($candidate, FILTER_VALIDATE_IP)) {
                $ip = $candidate;
            }
        }
        return filter_var($ip, FILTER_VALIDATE_IP) ? $ip : '';
    }
}
