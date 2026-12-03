<?php
namespace VipHomee\Bridge\Auth;

use VipHomee\Bridge\Core\Http;
use VipHomee\Bridge\Core\Settings;
use VipHomee\Bridge\Permissions\RoleMapper;

defined('ABSPATH') || exit;

final class Authenticator
{
    /** @var array<string,mixed>|null */
    private static $context = null;

    public static function token_service(): TokenService
    {
        return new TokenService(Settings::secret());
    }

    public static function bearer_token(\WP_REST_Request $request): ?string
    {
        $header = $request->get_header('authorization');
        if (!$header) {
            foreach (['HTTP_AUTHORIZATION', 'REDIRECT_HTTP_AUTHORIZATION'] as $k) {
                if (!empty($_SERVER[$k])) {
                    $header = (string) $_SERVER[$k];
                    break;
                }
            }
        }
        if (!$header && function_exists('getallheaders')) {
            foreach ((array) getallheaders() as $name => $value) {
                if (strtolower((string) $name) === 'authorization') {
                    $header = (string) $value;
                    break;
                }
            }
        }
        if (!is_string($header) || stripos($header, 'Bearer ') !== 0) {
            return null;
        }
        $token = trim(substr($header, 7));
        return $token === '' ? null : $token;
    }

    /** @return callable permission_callback for a route; $permission '' = any authenticated app user */
    public static function guard(string $permission = ''): callable
    {
        return static function (\WP_REST_Request $request) use ($permission) {
            return Authenticator::authorize($request, $permission);
        };
    }

    /** @return true|\WP_Error */
    public static function authorize(\WP_REST_Request $request, string $permission = '')
    {
        if (!Http::is_secure()) {
            return new \WP_Error('vipb_insecure_transport', 'HTTPS is required.', ['status' => 400]);
        }
        $token = self::bearer_token($request);
        if ($token === null) {
            return new \WP_Error('vipb_missing_token', 'Authentication required.', ['status' => 401]);
        }
        $now = time();
        $v = self::token_service()->verify($token, $now);
        if (!$v['ok']) {
            $code = ($v['code'] ?? '') === 'expired' ? 'vipb_token_expired' : 'vipb_invalid_token';
            return new \WP_Error($code, 'Invalid or expired token.', ['status' => 401]);
        }
        $session = SessionRepository::find((int) $v['sid']);
        if (!$session || !empty($session['revoked_at']) || (int) $session['user_id'] !== (int) $v['uid'] || (int) $session['expires_at'] <= $now) {
            return new \WP_Error('vipb_session_revoked', 'Session is no longer valid.', ['status' => 401]);
        }
        $user = get_userdata((int) $v['uid']);
        $role = $user ? RoleMapper::resolve($user) : null;
        if (!$user || !$role) {
            return new \WP_Error('vipb_no_app_access', 'This account has no app access.', ['status' => 403]);
        }
        if ($permission !== '' && !in_array($permission, $role['permissions'], true)) {
            return new \WP_Error('vipb_forbidden', 'You do not have permission for this action.', ['status' => 403]);
        }

        wp_set_current_user($user->ID);
        self::$context = [
            'user'        => $user,
            'role'        => $role['role'],
            'permissions' => $role['permissions'],
            'session'     => $session,
            'exp'         => (int) $v['exp'],
        ];
        return true;
    }

    /** @return array<string,mixed>|null */
    public static function context(): ?array
    {
        return self::$context;
    }
}
