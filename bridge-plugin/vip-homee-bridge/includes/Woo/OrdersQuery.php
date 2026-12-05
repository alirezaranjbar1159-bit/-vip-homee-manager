<?php
namespace VipHomee\Bridge\Woo;

/** Pure input validation for GET /orders and the visible-status rules. */
final class OrdersQuery
{
    const DEFAULT_PER_PAGE = 20;
    const MAX_PER_PAGE = 50;
    const MAX_PAGE = 10000;

    /** Statuses that are never shown in the app (unfinished block-checkout drafts etc.). */
    const HIDDEN_STATUSES = ['checkout-draft', 'auto-draft', 'draft', 'trash'];

    /**
     * @param array<string,string> $wc_statuses result of wc_get_order_statuses() ('wc-processing' => label)
     * @return array<string,string> slug (no wc- prefix) => label, hidden statuses removed
     */
    public static function visible_statuses(array $wc_statuses): array
    {
        $out = [];
        foreach ($wc_statuses as $key => $label) {
            $slug = strpos((string) $key, 'wc-') === 0 ? substr((string) $key, 3) : (string) $key;
            if ($slug === '' || in_array($slug, self::HIDDEN_STATUSES, true)) {
                continue;
            }
            $out[$slug] = (string) $label;
        }
        return $out;
    }

    /** @param string[] $slugs @return string[] statuses in the "wc-" form wc_get_orders() expects */
    public static function prefix(array $slugs): array
    {
        $out = [];
        foreach ($slugs as $slug) {
            $out[] = 'wc-' . $slug;
        }
        return $out;
    }

    /**
     * @param array<string,mixed> $raw   query parameters (untrusted)
     * @param string[]            $valid status slugs allowed (keys of visible_statuses)
     * @return array{ok:true,page:int,per_page:int,status:?string,refresh:bool}|array{ok:false,message:string}
     */
    public static function parse(array $raw, array $valid): array
    {
        $page = self::int_param($raw, 'page', 1, 1, self::MAX_PAGE);
        if ($page === null) {
            return ['ok' => false, 'message' => 'Invalid "page".'];
        }
        $per = self::int_param($raw, 'per_page', self::DEFAULT_PER_PAGE, 1, self::MAX_PER_PAGE);
        if ($per === null) {
            return ['ok' => false, 'message' => 'Invalid "per_page".'];
        }

        $status = null;
        if (isset($raw['status']) && $raw['status'] !== '' && $raw['status'] !== 'any') {
            if (!is_string($raw['status'])) {
                return ['ok' => false, 'message' => 'Invalid "status".'];
            }
            $s = strpos($raw['status'], 'wc-') === 0 ? substr($raw['status'], 3) : $raw['status'];
            if (!in_array($s, $valid, true)) {
                return ['ok' => false, 'message' => 'Unknown "status".'];
            }
            $status = $s;
        }

        $refresh = self::refresh_flag($raw);
        if ($refresh === null) {
            return ['ok' => false, 'message' => 'Invalid "refresh".'];
        }
        return ['ok' => true, 'page' => $page, 'per_page' => $per, 'status' => $status, 'refresh' => $refresh];
    }

    /** @param array<string,mixed> $raw @return bool|null null = invalid */
    public static function refresh_flag(array $raw)
    {
        if (!isset($raw['refresh']) || $raw['refresh'] === '' || $raw['refresh'] === '0') {
            return false;
        }
        return $raw['refresh'] === '1' ? true : null;
    }

    /** @param array<string,mixed> $raw @return int|null null = invalid */
    private static function int_param(array $raw, string $key, int $default, int $min, int $max)
    {
        if (!isset($raw[$key]) || $raw[$key] === '') {
            return $default;
        }
        if (!is_string($raw[$key]) || !preg_match('/^\d{1,6}$/', $raw[$key])) {
            return null;
        }
        $n = (int) $raw[$key];
        return ($n < $min || $n > $max) ? null : $n;
    }
}
