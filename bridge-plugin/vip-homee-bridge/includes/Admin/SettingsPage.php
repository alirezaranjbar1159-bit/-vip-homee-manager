<?php
namespace VipHomee\Bridge\Admin;

use VipHomee\Bridge\Audit\AuditLogger;
use VipHomee\Bridge\Auth\SessionRepository;
use VipHomee\Bridge\Core\Http;
use VipHomee\Bridge\Core\Settings;

defined('ABSPATH') || exit;

/**
 * Admin screen (Settings > VIP HOMEE Bridge): status, emergency read-only switch,
 * and "revoke all app sessions". Every change is checked (capability + nonce) and audit-logged.
 */
final class SettingsPage
{
    const SLUG = 'vip-homee-bridge';

    public function hook(): void
    {
        add_action('admin_menu', [$this, 'menu']);
        add_action('admin_post_vipb_save_settings', [$this, 'save']);
        add_action('admin_post_vipb_revoke_all', [$this, 'revoke_all']);
    }

    public function menu(): void
    {
        add_options_page('VIP HOMEE Bridge', 'VIP HOMEE Bridge', 'manage_options', self::SLUG, [$this, 'render']);
    }

    private function back(string $notice, int $n = 0): void
    {
        wp_safe_redirect(add_query_arg(
            ['page' => self::SLUG, 'vipb_notice' => $notice, 'vipb_n' => $n],
            admin_url('options-general.php')
        ));
        exit;
    }

    public function save(): void
    {
        if (!current_user_can('manage_options')) {
            wp_die('دسترسی ندارید.');
        }
        check_admin_referer('vipb_save_settings');

        if (Settings::read_only_locked()) {
            $this->back('locked');
        }

        $was_read_only = Settings::read_only();
        $want_read_only = !empty($_POST['vipb_read_only']);

        // Turning read-only OFF allows the app to change store data: explicit confirmation required.
        if ($was_read_only && !$want_read_only && empty($_POST['vipb_confirm_write'])) {
            $this->back('confirm_needed');
        }

        if ($was_read_only !== $want_read_only) {
            update_option(Settings::OPT_READ_ONLY, $want_read_only ? 1 : 0, false);
            AuditLogger::log(
                'settings_read_only',
                'ok',
                get_current_user_id(),
                null,
                ['from' => $was_read_only ? 'on' : 'off', 'to' => $want_read_only ? 'on' : 'off']
            );
        }
        $this->back('saved');
    }

    public function revoke_all(): void
    {
        if (!current_user_can('manage_options')) {
            wp_die('دسترسی ندارید.');
        }
        check_admin_referer('vipb_revoke_all');
        $count = SessionRepository::revoke_everything(time());
        AuditLogger::log('admin_revoke_all', 'ok', get_current_user_id(), null, ['sessions' => $count]);
        $this->back('revoked', $count);
    }

    public function render(): void
    {
        if (!current_user_can('manage_options')) {
            return;
        }
        $active = SessionRepository::count_active(time());
        $secretOk = Settings::secret_source() === 'constant';
        $notice = isset($_GET['vipb_notice']) ? sanitize_key((string) wp_unslash($_GET['vipb_notice'])) : '';
        $n = isset($_GET['vipb_n']) ? absint($_GET['vipb_n']) : 0;
        $messages = [
            'saved'          => ['success', 'تنظیمات ذخیره شد.'],
            'revoked'        => ['success', 'نشست‌های فعال ابطال شد: ' . $n],
            'locked'         => ['warning', 'این تنظیم با ثابت VIPB_READ_ONLY در wp-config.php قفل شده و از اینجا قابل تغییر نیست.'],
            'confirm_needed' => ['error', 'برای غیرفعال کردن حالت فقط‌خواندنی باید تأیید صریح را علامت بزنید. تغییری ذخیره نشد.'],
        ];
        ?>
        <div class="wrap" dir="rtl">
            <h1>VIP HOMEE Bridge</h1>
            <?php if (isset($messages[$notice])) : ?>
                <div class="notice notice-<?php echo esc_attr($messages[$notice][0]); ?>"><p><?php echo esc_html($messages[$notice][1]); ?></p></div>
            <?php endif; ?>

            <table class="widefat striped" style="max-width:720px">
                <tr><td>نسخه‌ی افزونه</td><td><?php echo esc_html(VIPB_VERSION); ?></td></tr>
                <tr><td>HTTPS</td><td><?php echo Http::is_secure() ? 'فعال' : 'غیرفعال (ورود اپ رد می‌شود)'; ?></td></tr>
                <tr><td>کلید امضای توکن</td><td><?php echo $secretOk ? 'ثابت VIPB_SECRET_KEY تنظیم شده' : 'مشتق از saltهای وردپرس. توصیه می‌شود VIPB_SECRET_KEY را در wp-config.php تعریف کنید (حداقل ۳۲ نویسه).'; ?></td></tr>
                <tr><td>نشست‌های فعال اپ</td><td><?php echo (int) $active; ?></td></tr>
                <tr><td>ووکامرس</td><td><?php echo defined('WC_VERSION') ? esc_html(WC_VERSION) : 'فعال نیست'; ?></td></tr>
                <tr><td>حالت فقط‌خواندنی</td><td><?php echo Settings::read_only() ? 'روشن (تغییر داده‌ی فروشگاه بسته است)' : 'خاموش (اپ مجاز به تغییر داده است)'; ?></td></tr>
            </table>

            <form method="post" action="<?php echo esc_url(admin_url('admin-post.php')); ?>" style="margin-top:24px">
                <input type="hidden" name="action" value="vipb_save_settings">
                <?php wp_nonce_field('vipb_save_settings'); ?>
                <h2>حالت فقط‌خواندنی (کلید اضطراری)</h2>
                <p>
                    <label>
                        <input type="checkbox" name="vipb_read_only" value="1" <?php checked(Settings::read_only()); ?> <?php disabled(Settings::read_only_locked()); ?>>
                        هیچ تغییری روی اطلاعات فروشگاه از طریق اپ ثبت نشود
                    </label>
                    <?php if (Settings::read_only_locked()) : ?><br><em>با ثابت VIPB_READ_ONLY در wp-config.php قفل شده است.</em><?php endif; ?>
                </p>
                <?php if (!Settings::read_only_locked()) : ?>
                <p>
                    <label>
                        <input type="checkbox" name="vipb_confirm_write" value="1">
                        تأیید می‌کنم: با خاموش کردن این گزینه، کاربران مجاز اپ می‌توانند اطلاعات فروشگاه را تغییر دهند.
                    </label>
                </p>
                <?php submit_button('ذخیره'); ?>
                <?php endif; ?>
            </form>

            <form method="post" action="<?php echo esc_url(admin_url('admin-post.php')); ?>" style="margin-top:24px">
                <input type="hidden" name="action" value="vipb_revoke_all">
                <?php wp_nonce_field('vipb_revoke_all'); ?>
                <h2>ابطال نشست‌ها</h2>
                <p>همه‌ی دستگاه‌هایی که با اپ وارد شده‌اند خارج می‌شوند.</p>
                <?php submit_button('ابطال همه‌ی نشست‌های اپ', 'delete'); ?>
            </form>
        </div>
        <?php
    }
}
