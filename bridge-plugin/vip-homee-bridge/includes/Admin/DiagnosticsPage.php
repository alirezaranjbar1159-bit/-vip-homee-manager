<?php
namespace VipHomee\\Bridge\\Admin;

defined('ABSPATH') || exit;

/**
 * Read-only diagnostics screen. Shows only safe, allow-listed fields from API error audit rows.
 * Never renders exception messages, IP addresses, tokens, or customer data.
 */
final class DiagnosticsPage
{
    const SLUG = 'vip-homee-bridge-diagnostics';
    const PAGE_SIZE = 50;

    public function hook(): void
    {
        add_action('admin_menu', [$this, 'menu']);
    }

    public function menu(): void
    {
        add_options_page(
            'گزارش و عیب‌یابی VIP HOMEE',
            'گزارش و عیب‌یابی VIP HOMEE',
            'manage_options',
            self::SLUG,
            [$this, 'render']
        );
    }

    public function render(): void
    {
        if (!current_user_can('manage_options')) {
            wp_die('دسترسی ندارید.');
        }

        global $wpdb;
        $table = $wpdb->prefix . 'vipb_audit';
        $found = $wpdb->get_var($wpdb->prepare('SHOW TABLES LIKE %s', $wpdb->esc_like($table)));

        echo '<div class="wrap" dir="rtl">';
        echo '<h1>گزارش و عیب‌یابی VIP HOMEE Bridge</h1>';
        echo '<p>در این صفحه فقط خطاهای API نمایش داده می‌شوند. متن استثنا، نشانی IP، توکن و اطلاعات خصوصی مشتریان نمایش داده نمی‌شوند.</p>';

        if ($found !== $table) {
            echo '<div class="notice notice-warning"><p>جدول گزارش افزونه پیدا نشد. یک بار افزونه را از بخش افزونه‌ها غیرفعال و دوباره فعال کنید؛ اگر مشکل باقی ماند، پیش از هر اقدامی از سایت نسخه پشتیبان بگیرید.</p></div>';
            echo '</div>';
            return;
        }

        $rows = $wpdb->get_results(
            $wpdb->prepare(
                "SELECT created_at, details FROM {$table} WHERE action = %s ORDER BY id DESC LIMIT %d",
                'api_error',
                self::PAGE_SIZE
            ),
            ARRAY_A
        );

        if (!$rows) {
            echo '<div class="notice notice-success"><p>خطای ثبت‌شده‌ای برای API پیدا نشد.</p></div>';
            echo '</div>';
            return;
        }

        echo '<p>آخرین ' . (int) count($rows) . ' خطای ثبت‌شده (حداکثر ' . self::PAGE_SIZE . ').</p>';
        echo '<table class="widefat striped"><thead><tr>';
        echo '<th>زمان</th><th>مسیر API</th><th>نوع خطا</th><th>محل وقوع</th>';
        echo '</tr></thead><tbody>';

        foreach ($rows as $row) {
            $details = json_decode((string) $row['details'], true);
            if (!is_array($details)) {
                $details = [];
            }

            // Strict allow-list: do not expose arbitrary audit details.
            $route = isset($details['route']) ? sanitize_text_field((string) $details['route']) : '—';
            $type = isset($details['type']) ? sanitize_text_field((string) $details['type']) : '—';
            $where = isset($details['where']) ? sanitize_text_field((string) $details['where']) : '—';
            $timestamp = (int) $row['created_at'];
            $date = function_exists('wp_date') ? wp_date('Y-m-d H:i:s', $timestamp) : date_i18n('Y-m-d H:i:s', $timestamp);

            echo '<tr>';
            echo '<td>' . esc_html($date) . '</td>';
            echo '<td dir="ltr">' . esc_html($route) . '</td>';
            echo '<td dir="ltr">' . esc_html($type) . '</td>';
            echo '<td dir="ltr">' . esc_html($where) . '</td>';
            echo '</tr>';
        }

        echo '</tbody></table>';
        echo '<p class="description">برای بررسی خطای مدیریت مشتریان، ردیفی را پیدا کنید که مسیر آن شامل <code>/customers</code> است و مقادیر «نوع خطا» و «محل وقوع» را ارسال کنید.</p>';
        echo '</div>';
    }
}
