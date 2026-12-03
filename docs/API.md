# مستندات API — Bridge نسخه ۰.۱.۱ (api_version = 1)

پایه: `https://<سایت>/wp-json/vipmanager/v1` — همه‌ی پاسخ‌ها JSON و با `Cache-Control: no-store`.
خطاها در قالب استاندارد وردپرس‌اند: `{"code": "...", "message": "...", "data": {"status": N}}`.
احراز هویت: هدر `Authorization: Bearer <access_token>`. همه‌ی مسیرهای احراز‌شده فقط روی HTTPS کار می‌کنند.
مجوزها در **سمت سرور** (`RoleMapper` + `Authenticator`) بررسی می‌شوند؛ مخفی کردن دکمه در اپ فقط راهنمای ظاهری است.

**قفل فقط‌خواندنی:** هر مسیر غیر GET/HEAD/OPTIONS به‌جز چهار مسیر نشست (`/auth/login`, `/auth/refresh`, `/auth/logout`, `/auth/logout-all`) خودکار با `ReadOnlyGuard` پوشانده می‌شود (`Routes::add` + `WritePolicy`). در حالت فقط‌خواندنی پاسخ `503 vipb_read_only` است و تلاش در لاگ ممیزی (`write_blocked`) ثبت می‌شود. فعلاً هیچ مسیر نوشتنی روی داده‌ی فروشگاه وجود ندارد.

## خطاهای عمومی مسیرهای احراز‌شده
| کد HTTP | code | معنی |
|---|---|---|
| 400 | `vipb_insecure_transport` | اتصال HTTPS نیست |
| 401 | `vipb_missing_token` | هدر Bearer نیست |
| 401 | `vipb_token_expired` | توکن دسترسی منقضی شده → `/auth/refresh` |
| 401 | `vipb_invalid_token` | توکن خراب/جعلی |
| 401 | `vipb_session_revoked` | نشست ابطال/منقضی شده |
| 403 | `vipb_no_app_access` | حساب نقش مجاز اپ ندارد |
| 403 | `vipb_forbidden` | مجوز این مسیر را ندارد |
| 503 | `vipb_read_only` | (فقط مسیرهای نوشتنی آینده) حالت فقط‌خواندنی |

## مسیرها
### GET `/health` — عمومی
خروجی: `{"status":"ok","api_version":1,"secure":bool}`

### GET `/health/details` — مجوز `settings.manage` (فقط مدیر)
خروجی: `plugin_version, api_version, php_version, wp_version, woocommerce (نسخه یا null), tables_ok, read_only, dedicated_secret, https, insecure_http_allowed, trust_proxy, client_ip_seen`.

### POST `/auth/login` — عمومی (HTTPS)
ورودی: `username` (≤۱۰۰)، `password` (≤۲۵۶)، `device_id` (`[A-Za-z0-9-]{16,64}`)، `device_name` (اختیاری، ≤۸۰).
خروجی ۲۰۰: `access_token, access_expires_in, refresh_token, refresh_expires_in, user{id, display_name, role, permissions[]}`.
خطاها: 400 `vipb_invalid_request` | `vipb_insecure_transport`؛ 401 `vipb_invalid_credentials`؛ 403 `vipb_no_app_access`؛ 429 `vipb_throttled` (`data.retry_after` ثانیه)؛ 500 `vipb_server_error`.

### POST `/auth/refresh` — عمومی (HTTPS)
ورودی: `refresh_token` (`[A-Za-z0-9_-]{20,200}`)، `device_id`. خروجی مانند login (توکن refresh جدید؛ قبلی باطل می‌شود).
خطاها: 400 `vipb_invalid_request`؛ 401 `vipb_invalid_refresh` (نشست باید دوباره وارد شود؛ استفاده‌ی مجدد از توکن قدیمی بعد از ۶۰ ثانیه نشست را ابطال می‌کند)؛ 403 `vipb_no_app_access`؛ 409 `vipb_refresh_conflict` (دوباره تلاش کنید؛ نشست حفظ می‌شود)؛ 500 `vipb_server_error`.

### POST `/auth/logout` — هر کاربر وارد‌شده
خروجی: `{"ok":true}`. فقط نشست همین دستگاه ابطال می‌شود.

### POST `/auth/logout-all` — هر کاربر وارد‌شده
خروجی: `{"ok":true,"revoked":N}`.

### GET `/me` — هر کاربر وارد‌شده
خروجی: `user{id, display_name, role, permissions[]}`, `session{id, device_name}`, `server_time`.

## نقش‌ها و مجوزها
- `administrator` و `vipb_manager` → مدیر (همه‌ی مجوزها).
- `vipb_seller` → فروشنده (پیش‌فرض: `dashboard.view, orders.view, orders.update_status, products.view, products.update_stock, customers.view, notifications.view`).
- **`shop_manager` ووکامرس خودکار دسترسی ندارد** (۴۰۳ `vipb_no_app_access`) مگر نقش `vipb_manager` یا `vipb_seller` هم به او داده شود.
- نام مجوزها: `dashboard.view, dashboard.financials, orders.view, orders.edit, orders.update_status, products.view, products.edit, products.update_stock, customers.view, invoices.view, invoices.manage, reports.view, notifications.view, users.manage, settings.manage`.

## رویدادهای لاگ ممیزی (`wp_vipb_audit`)
`login (ok/failed/throttled/denied)`, `refresh (ok/ok_grace/invalid/reuse/revoked/expired/denied)`, `logout`, `logout_all`, `write_blocked`, `settings_read_only`, `admin_revoke_all`. رمز و توکن هرگز ثبت نمی‌شوند.
