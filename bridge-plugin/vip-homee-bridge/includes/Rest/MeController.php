<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Auth\Authenticator;

defined('ABSPATH') || exit;

final class MeController
{
    /**
     * @param array{role:string,permissions:string[]} $role
     * @return array<string,mixed>
     */
    public static function user_payload(\WP_User $user, array $role): array
    {
        return [
            'id'           => (int) $user->ID,
            'display_name' => (string) $user->display_name,
            'role'         => $role['role'],
            'permissions'  => array_values($role['permissions']),
        ];
    }

    /** @return \WP_REST_Response */
    public static function show(\WP_REST_Request $req)
    {
        $ctx = Authenticator::context();
        return new \WP_REST_Response([
            'user'    => self::user_payload($ctx['user'], ['role' => $ctx['role'], 'permissions' => $ctx['permissions']]),
            'session' => [
                'id'          => (int) $ctx['session']['id'],
                'device_name' => (string) $ctx['session']['device_name'],
            ],
            'server_time' => time(),
        ], 200);
    }
}
