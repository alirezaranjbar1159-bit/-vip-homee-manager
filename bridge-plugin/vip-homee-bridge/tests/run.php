<?php
// Dependency-free tests for the pure classes (no WordPress needed):
//   php tests/run.php
declare(strict_types=1);

require __DIR__ . '/../includes/Auth/TokenService.php';
require __DIR__ . '/../includes/Auth/RefreshPolicy.php';

use VipHomee\Bridge\Auth\RefreshPolicy;
use VipHomee\Bridge\Auth\TokenService;

$failures = 0;
function check(string $name, bool $cond): void
{
    global $failures;
    echo ($cond ? 'PASS  ' : 'FAIL  ') . $name . PHP_EOL;
    if (!$cond) {
        $failures++;
    }
}

$secret = str_repeat('k', 40);
$svc = new TokenService($secret);
$now = 1_700_000_000;

// --- access tokens
[$tok, $exp] = $svc->issue(5, 9, $now, 900);
$v = $svc->verify($tok, $now + 10);
check('valid token verifies', $v['ok'] === true && $v['uid'] === 5 && $v['sid'] === 9 && $exp === $now + 900);
check('expired token is reported as expired', $svc->verify($tok, $now + 901) === ['ok' => false, 'code' => 'expired']);
check('exact expiry second is expired', $svc->verify($tok, $now + 900)['code'] === 'expired');

[$p, $s] = explode('.', $tok);
$forged = TokenService::b64e((string) json_encode(['v' => 1, 'uid' => 1, 'sid' => 9, 'iat' => $now, 'exp' => $now + 99999])) . '.' . $s;
check('payload tampering is rejected', $svc->verify($forged, $now)['ok'] === false);
check('signature tampering is rejected', $svc->verify($p . '.' . strrev($s), $now)['ok'] === false);
check('token signed with another secret is rejected', (new TokenService(str_repeat('z', 40)))->verify($tok, $now)['ok'] === false);
check('garbage is rejected', $svc->verify('abc', $now)['ok'] === false && $svc->verify('', $now)['ok'] === false && $svc->verify('a.b.c', $now)['ok'] === false);
check('oversized token is rejected', $svc->verify(str_repeat('a', 600) . '.x', $now)['ok'] === false);

$threw = false;
try {
    new TokenService('short');
} catch (\InvalidArgumentException $e) {
    $threw = true;
}
check('short secret refused', $threw);

// --- refresh policy
$cur = hash('sha256', 'current');
$prev = hash('sha256', 'previous');
$base = ['refresh_hash' => $cur, 'prev_refresh_hash' => $prev, 'rotated_at' => $now, 'expires_at' => $now + 1000, 'created_at' => $now - 100, 'revoked_at' => null];
$grace = 60;
$abs = 90 * 86400;

check('current token rotates', RefreshPolicy::decide($base, $cur, $now + 5, $grace, $abs) === 'rotate');
check('previous token inside grace window re-issues', RefreshPolicy::decide($base, $prev, $now + 30, $grace, $abs) === 'rotate_grace');
check('previous token after grace = reuse detected', RefreshPolicy::decide($base, $prev, $now + 61, $grace, $abs) === 'reuse');
check('unknown token invalid', RefreshPolicy::decide($base, hash('sha256', 'x'), $now, $grace, $abs) === 'invalid');
check('revoked session', RefreshPolicy::decide(array_merge($base, ['revoked_at' => $now]), $cur, $now, $grace, $abs) === 'revoked');
check('expired session', RefreshPolicy::decide($base, $cur, $now + 1000, $grace, $abs) === 'expired');
check('absolute lifetime cap', RefreshPolicy::decide(array_merge($base, ['created_at' => $now - $abs, 'expires_at' => $now + 5000]), $cur, $now, $grace, $abs) === 'expired');
check('no previous token stored', RefreshPolicy::decide(array_merge($base, ['prev_refresh_hash' => null]), $prev, $now, $grace, $abs) === 'invalid');

echo PHP_EOL . ($failures === 0 ? 'ALL PASSED' : "$failures FAILED") . PHP_EOL;
exit($failures === 0 ? 0 : 1);
