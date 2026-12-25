<?php
namespace VipHomee\\Bridge\\Rest;

defined('ABSPATH') || exit;

/** Read-only in-app event feed. Events contain order references only, never customer contact data. */
final class NotificationsController
{
    /** @return \\WP_REST_Response|\\WP_Error */
    public static function index(\\WP_REST_Request $request)
    {
        return ApiGuard::run($request, static function () {
            global $wpdb;
            $table = $wpdb->prefix . 'vipb_notifications';
            $rows = $wpdb->get_results(
                "SELECT id, event_type, order_id, order_number, title, created_at
                 FROM {$table} ORDER BY id DESC LIMIT 50",
                ARRAY_A
            );
            $items = [];
            foreach ((array) $rows as $row) {
                $items[] = [
                    'id' => (int) $row['id'],
                    'type' => (string) $row['event_type'],
                    'order_id' => (int) $row['order_id'],
                    'order_number' => (string) $row['order_number'],
                    'title' => (string) $row['title'],
                    'created_at' => (int) $row['created_at'],
                ];
            }
            return ApiGuard::ok(['items' => $items, 'generated_at' => time()], false);
        });
    }
}
