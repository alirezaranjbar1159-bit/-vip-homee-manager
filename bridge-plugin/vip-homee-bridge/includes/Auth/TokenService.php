<?php
namespace VipHomee\Bridge\Auth;

/**
 * Pure (no WordPress calls): compact HMAC-SHA256 signed access tokens.
 * Format: base64url(json payload) . "." . base64url(hmac)
 */
final class TokenService
{
    /** @var string */
    private $secret;

    public function __construct(string $secret)
    {
        if (strlen($secret) < 32) {
            throw new \InvalidArgumentException('Secret too short');
        }
        $this->secret = $secret;
    }

    /** @return array{0:string,1:int} [token, expiresAt] */
    public function issue(int $user_id, int $session_id, int $now, int $ttl): array
    {
        $exp = $now + $ttl;
        $payload = self::b64e((string) json_encode(['v' => 1, 'uid' => $user_id, 'sid' => $session_id, 'iat' => $now, 'exp' => $exp]));
        return [$payload . '.' . $this->sign($payload), $exp];
    }

    /** @return array{ok:bool,code?:string,uid?:int,sid?:int,exp?:int} */
    public function verify(string $token, int $now): array
    {
        $parts = explode('.', $token);
        if (count($parts) !== 2 || $parts[0] === '' || $parts[1] === '' || strlen($token) > 512) {
            return ['ok' => false, 'code' => 'invalid'];
        }
        if (!hash_equals($this->sign($parts[0]), $parts[1])) {
            return ['ok' => false, 'code' => 'invalid'];
        }
        $json = self::b64d($parts[0]);
        $data = $json === null ? null : json_decode($json, true);
        if (!is_array($data) || ($data['v'] ?? null) !== 1
            || !isset($data['uid'], $data['sid'], $data['exp'])
            || !is_int($data['uid']) || !is_int($data['sid']) || !is_int($data['exp'])) {
            return ['ok' => false, 'code' => 'invalid'];
        }
        if ($data['exp'] <= $now) {
            return ['ok' => false, 'code' => 'expired'];
        }
        return ['ok' => true, 'uid' => $data['uid'], 'sid' => $data['sid'], 'exp' => $data['exp']];
    }

    private function sign(string $payload): string
    {
        return self::b64e(hash_hmac('sha256', $payload, $this->secret, true));
    }

    public static function b64e(string $raw): string
    {
        return rtrim(strtr(base64_encode($raw), '+/', '-_'), '=');
    }

    public static function b64d(string $s): ?string
    {
        $r = base64_decode(strtr($s, '-_', '+/'), true);
        return $r === false ? null : $r;
    }
}
