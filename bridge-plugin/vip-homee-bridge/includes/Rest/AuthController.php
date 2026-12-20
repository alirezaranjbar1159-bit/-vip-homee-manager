<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\Authenticator;
use VipHomee\Bridge\Auth\RefreshPolicy;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Auth\Throttle;
use VipHomee\Bridge\Auth\TokenService;
use VipHomee\Bridge\Core\Http;
use VipHomee\Bridge\Core\Settings;
use VipHomee\Bridge\Permissions\RoleMapper;

defined('ABSPATH') || exit;

final class AuthController
{
    private const DEVICE_ID_PATTERN = '/^[A-Za-z0-9-]{16,64}$/';

    /** @return \WP_REST_Response|\WP_Error */
    public static function login(\WP_REST_Request $req)
    {
        if (!Http::is_secure()) {
            return new \WP_Error('vipb_insecure_transport', 'HTTPS is required.', ['status' => 400]);
        }
        $username = $req->get_param('username');
        $password = $req->get_param('password');
        $device_id = $req->get_param('device_id');
        $device_name = $req->get_param('device_name');

        if (!is_string($username) || !is_string($password) || $username === '' || $password === ''
            || strlen($username) > 100 || strlen($password) > 256) {
            return new \WP_Error('vipb_invalid_request', 'Invalid request.', ['status' => 400]);
        }
        if (!is_string($device_id) || !preg_match(self::DEVICE_ID_PATTERN, $device_id)) {
            return new \WP_Error('vipb_invalid_request', 'Invalid request.', ['status' => 400]);
        }
        $device_name = is_string($device_name) ? mb_substr(sanitize_text_field($device_name), 0, 80) : '';

        $ip = Http::ip();
        $wait = Throttle::locked_for($ip, $username);
        if ($wait > 0) {
            AuditLogger::log('login', 'throttled', null, null, ['username' => mb_substr($username, 0, 60)]);
            return new \WP_Error('vipb_throttled', 'Too many failed attempts. Try again later.', ['status' => 429, 'retry_after' => $wait]);
        }

        $user = wp_authenticate($username, $password);
        if (is_wp_error($user)) {
            Throttle::fail($ip, $username);
            AuditLogger::log('login', 'failed', null, null, ['username' => mb_substr($username, 0, 60)]);
            // Generic on purpose: never reveal whether the user exists.
            return new \WP_Error('vipb_invalid_credentials', 'Invalid username or password.', ['status' => 401]);
        }

        $role = RoleMapper::resolve($user);
        if (!$role) {
            AuditLogger::log('login', 'denied', (int) $user->ID, null, ['reason' => 'no_app_role']);
            return new \WP_Error('vipb_no_app_access', 'This account has no app access.', ['status' => 403]);
        }

        Throttle::clear($ip, $username);

        try {
            $refresh = self::new_refresh_token();
        } catch (\Exception $e) {
            return new \WP_Error('vipb_server_error', 'Could not create a secure session.', ['status' => 500]);
        }
        $now = time();
        $sid = SessionRepository::create(
            (int) $user->ID, $device_id, $device_name, hash('sha256', $refresh), $now,
            $now + Settings::refresh_ttl(), $ip
        );
        if ($sid <= 0) {
            return new \WP_Error('vipb_server_error', 'Could not create a session.', ['status' => 500]);
        }
        AuditLogger::log('login', 'ok', (int) $user->ID, $sid, ['device' => $device_name]);

        return self::token_response($user, $role, $sid, $refresh, $now + Settings::refresh_ttl(), $now);
    }

    /** @return \WP_REST_Response|\WP_Error */
    public static function refresh(\WP_REST_Request $req)
    {
        if (!Http::is_secure()) {
            return new \WP_Error('vipb_insecure_transport', 'HTTPS is required.', ['status' => 400]);
        }
        $token = $req->get_param('refresh_token');
        $device_id = $req->get_param('device_id');
        if (!is_string($token) || !preg_match('/^[A-Za-z0-9_-]{20,200}$/', $token)
            || !is_string($device_id) || !preg_match(self::DEVICE_ID_PATTERN, $device_id)) {
            return new \WP_Error('vipb_invalid_request', 'Invalid request.', ['status' => 400]);
        }

        $hash = hash('sha256', $token);
        $ip = Http::ip();
        $invalid = new \WP_Error('vipb_invalid_refresh', 'Please sign in again.', ['status' => 401]);

        for ($attempt = 0; $attempt < 2; $attempt++) {
            $now = time();
            $s = SessionRepository::find_by_hash($hash);
            if (!$s || !hash_equals((string) $s['device_id'], $device_id)) {
                AuditLogger::log('refresh', 'invalid', $s ? (int) $s['user_id'] : null, $s ? (int) $s['id'] : null);
                return $invalid;
            }
            $sid = (int) $s['id'];
            $uid = (int) $s['user_id'];
            $decision = RefreshPolicy::decide($s, $hash, $now, Settings::refresh_grace(), Settings::refresh_absolute_max());

            if ($decision === 'reuse') {
                SessionRepository::revoke($sid, $now);
                AuditLogger::log('refresh', 'reuse', $uid, $sid, ['note' => 'session revoked']);
                return $invalid;
            }
            if ($decision !== 'rotate' && $decision !== 'rotate_grace') {
                AuditLogger::log('refresh', $decision, $uid, $sid);
                return $invalid;
            }

            $user = get_userdata($uid);
            $role = $user ? RoleMapper::resolve($user) : null;
            if (!$user || !$role) {
                SessionRepository::revoke($sid, $now);
                AuditLogger::log('refresh', 'denied', $uid, $sid, ['reason' => 'no_app_role']);
                return new \WP_Error('vipb_no_app_access', 'This account has no app access.', ['status' => 403]);
            }

            try {
                $new = self::new_refresh_token();
            } catch (\Exception $e) {
                return new \WP_Error('vipb_server_error', 'Could not refresh the session.', ['status' => 500]);
            }
            $expires = min($now + Settings::refresh_ttl(), (int) $s['created_at'] + Settings::refresh_absolute_max());

            if (SessionRepository::rotate($s, hash('sha256', $new), $now, $expires, $ip)) {
                AuditLogger::log('refresh', $decision === 'rotate_grace' ? 'ok_grace' : 'ok', $uid, $sid);
                return self::token_response($user, $role, $sid, $new, $expires, $now);
            }
            // Lost an optimistic-concurrency race: re-read and decide again.
        }
        return new \WP_Error('vipb_refresh_conflict', 'Please retry.', ['status' => 409]);
    }

    /** @return \WP_REST_Response */
    public static function logout(\WP_REST_Request $req)
    {
        $ctx = Authenticator::context();
        $sid = (int) $ctx['session']['id'];
        SessionRepository::revoke($sid, time());
        AuditLogger::log('logout', 'ok', (int) $ctx['user']->ID, $sid);
        return new \WP_REST_Response(['ok' => true], 200);
    }

    /** @return \WP_REST_Response */
    public static function logout_all(\WP_REST_Request $req)
    {
        $ctx = Authenticator::context();
        $count = SessionRepository::revoke_all_for_user((int) $ctx['user']->ID, time());

        if ($count === null) {
            AuditLogger::log(
                'logout_all',
                'database_error',
                (int) $ctx['user']->ID,
                (int) $ctx['session']['id']
            );

            return new \WP_Error(
                'vipb_logout_all_failed',
                'لغو نشست‌ها انجام نشد. لطفاً دوباره تلاش کنید.',
                ['status' => 500]
            );
        }

        AuditLogger::log(
            'logout_all',
            'ok',
            (int) $ctx['user']->ID,
            (int) $ctx['session']['id'],
            ['sessions' => $count]
        );

        return new \WP_REST_Response(['ok' => true, 'revoked' => $count], 200);
    }

    /** @throws \Exception */
    private static function new_refresh_token(): string
    {
        return TokenService::b64e(random_bytes(32));
    }

    /**
     * @param array{role:string,permissions:string[]} $role
     */
    private static function token_response(\WP_User $user, array $role, int $sid, string $refresh, int $refresh_expires, int $now): \WP_REST_Response
    {
        $ttl = Settings::access_ttl();
        [$access] = Authenticator::token_service()->issue((int) $user->ID, $sid, $now, $ttl);
        return new \WP_REST_Response([
            'access_token'       => $access,
            'access_expires_in'  => $ttl,
            'refresh_token'      => $refresh,
            'refresh_expires_in' => max(0, $refresh_expires - $now),
            'user'               => MeController::user_payload($user, $role),
        ], 200);
    }
}
