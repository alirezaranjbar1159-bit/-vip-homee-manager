<?php
namespace VipHomee\Bridge\Rest;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\Authenticator;

defined('ABSPATH') || exit;

/** Common wrapper for store-data endpoints: WooCommerce check + safe error handling + error log. */
final class ApiGuard
{
    /**
     * @param callable $fn returns WP_REST_Response|WP_Error
     * @return \WP_REST_Response|\WP_Error
     */
    public static function run(\WP_REST_Request $request, callable $fn)
    {
        if (!class_exists('WooCommerce') || !function_exists('wc_get_orders')) {
            return new \WP_Error('vipb_woocommerce_missing', 'WooCommerce is not active on this site.', ['status' => 503]);
        }
        try {
            return $fn();
        } catch (\Throwable $e) {
            $ctx = Authenticator::context();
            // No exception message (it can contain customer data), only where it happened.
            AuditLogger::log(
                'api_error',
                'exception',
                $ctx ? (int) $ctx['user']->ID : null,
                $ctx ? (int) $ctx['session']['id'] : null,
                [
                    'route' => (string) $request->get_route(),
                    'type'  => get_class($e),
                    'where' => basename($e->getFile()) . ':' . $e->getLine(),
                ]
            );
            return new \WP_Error('vipb_server_error', 'Unexpected server error.', ['status' => 500]);
        }
    }

    /** @param array<string,mixed> $data */
    public static function ok(array $data, bool $cached): \WP_REST_Response
    {
        $res = new \WP_REST_Response($data, 200);
        $res->header('X-VIPB-Cache', $cached ? 'HIT' : 'MISS');
        return $res;
    }
}
