<?php
namespace VipHomee\Bridge\Admin;

defined('ABSPATH') || exit;

/** Read-only diagnostics screen. Displays only allow-listed, non-sensitive API error metadata. */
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
        add_options_page('گزارش و عیب‌یابی VIP HOMEE', 'گزارش و عیب‌یابی VIP HOMEE', 'manage_options', self::SLUG, [$this, 'render']);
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
        echo '<p>خطاهای پاسخ API، از جمله احراز هویت و مجوزها، نمایش داده می‌شوند. متن استثنا، IP، توکن و اطلاعات خصوصی مشتریان ذخیره یا نمایش داده نمی‌شوند.</p>';
        echo '<p><a class="button" href="' . esc_url(add_query_arg([])) . '">تازه‌سازی گزارش</a></p>';

        if ($found !== $table) {
            echo '<div class="notice notice-warning"><p>جدول گزارش افزونه پیدا نشد. وضعیت نصب افزونه و نسخه پشتیبان سایت را بررسی کنید.</p></div></div>';
            return;
        }

        $rows = $wpdb->get_results(
            $wpdb->prepare("SELECT created_at, details FROM {$table} WHERE action = %s ORDER BY id DESC LIMIT %d", 'api_error', self::PAGE_SIZE),
            ARRAY_A
        );

        if (!$rows) {
            echo '<div class="notice notice-info"><p>هنوز خطای API ثبت نشده است. پس از رخ دادن خطا، این صفحه را تازه‌سازی کنید.</p></div></div>';
            return;
        }

        echo '<p>آخرین ' . (int) count($rows) . ' خطای ثبت‌شده (حداکثر ' . self::PAGE_SIZE . ').</p>';
        echo '<table class="widefat striped"><thead><tr><th>زمان</th><th>مسیر API</th><th>کد خطا</th><th>وضعیت HTTP</th><th>نوع</th><th>محل</th><th>کلاس ووکامرس</th><th>تابع سفارش‌ها</th><th>کلاس مشتری</th><th>نسخه ووکامرس</th></tr></thead><tbody>';

        foreach ($rows as $row) {
            $details = json_decode((string) $row['details'], true);
            if (!is_array($details)) {
                $details = [];
            }
            $route = isset($details['route']) ? sanitize_text_field((string) $details['route']) : '—';
            $code = isset($details['error_code']) ? sanitize_key((string) $details['error_code']) : '—';
            $status = isset($details['status']) ? absint($details['status']) : '—';
            $type = isset($details['type']) ? sanitize_text_field((string) $details['type']) : '—';
            $where = isset($details['where']) ? sanitize_text_field((string) $details['where']) : '—';
            $wc_class = array_key_exists('wc_class_loaded', $details) ? ($details['wc_class_loaded'] ? 'بارگذاری شده' : 'بارگذاری نشده') : '—';
            $wc_orders = array_key_exists('wc_orders_function_available', $details) ? ($details['wc_orders_function_available'] ? 'موجود' : 'ناموجود') : '—';
            $wc_customer = array_key_exists('wc_customer_class_available', $details) ? ($details['wc_customer_class_available'] ? 'بارگذاری شده' : 'بارگذاری نشده') : '—';
            $wc_version = array_key_exists('wc_version_defined', $details) ? ($details['wc_version_defined'] ? 'تعریف شده' : 'تعریف نشده') : '—';
            $timestamp = (int) $row['created_at'];
            $date = function_exists('wp_date') ? wp_date('Y-m-d H:i:s', $timestamp) : date_i18n('Y-m-d H:i:s', $timestamp);

            echo '<tr><td>' . esc_html($date) . '</td>';
            echo '<td dir="ltr">' . esc_html($route) . '</td>';
            echo '<td dir="ltr">' . esc_html($code) . '</td>';
            echo '<td>' . esc_html((string) $status) . '</td>';
            echo '<td dir="ltr">' . esc_html($type) . '</td>';
            echo '<td dir="ltr">' . esc_html($where) . '</td>';
            echo '<td>' . esc_html($wc_class) . '</td>';
            echo '<td>' . esc_html($wc_orders) . '</td>';
            echo '<td>' . esc_html($wc_customer) . '</td>';
            echo '<td>' . esc_html($wc_version) . '</td></tr>';
        }

        echo '</tbody></table>';
        echo '<p class="description">برای بررسی مدیریت مشتریان، ردیف‌هایی را پیدا کنید که مسیر آن‌ها شامل <code>/customers</code> است.</p>';
        echo '</div>';
    }
}
