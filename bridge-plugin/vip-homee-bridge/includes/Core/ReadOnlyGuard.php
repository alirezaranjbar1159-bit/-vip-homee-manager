<?php
namespace VipHomee\Bridge\Core;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\Authenticator;

defined('ABSPATH') || exit;

/**
 * Emergency switch for every operation that changes store data.
 *
 * Routes::add() wraps the permission callback of every guarded route (see WritePolicy) with
 * wrap(), so the check cannot be forgotten by a new endpoint. Order: authentication and
 * permission first (an anonymous caller learns nothing about the switch), then read-only.
 */
final class ReadOnlyGuard
{
    /** @return \WP_Error|null */
    public static function check()
    {
        if (Settings::read_only()) {
            return new \WP_Error('vipb_read_only', 'Write operations are disabled on this server (read-only mode).', ['status' => 503]);
        }
        return null;
    }

    /**
     * @param callable $permission the route's normal permission callback
     * @return callable permission callback that additionally enforces read-only mode
     */
    public static function wrap(callable $permission): callable
    {
        return static function (\WP_REST_Request $request) use ($permission) {
            $auth = $permission($request);
            if ($auth !== true) {
                return $auth;
            }
            $blocked = ReadOnlyGuard::check();
            if ($blocked !== null) {
                $ctx = Authenticator::context();
                AuditLogger::log(
                    'write_blocked',
                    'read_only',
                    $ctx ? (int) $ctx['user']->ID : null,
                    $ctx ? (int) $ctx['session']['id'] : null,
                    ['route' => (string) $request->get_route(), 'method' => (string) $request->get_method()]
                );
                return $blocked;
            }
            return true;
        };
    }
}
