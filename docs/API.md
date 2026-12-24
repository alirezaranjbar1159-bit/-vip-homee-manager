# مستندات API — Bridge نسخه ۰.۲.۶ (api_version = 1)

پایه: `https://<سایت>/wp-json/vipmanager/v1` — همه‌ی پاسخ‌ها JSON و با `Cache-Control: no-store`.
خطاها در قالب استاندارد وردپرس‌اند: `{"code": "...", "message": "...", "data": {"status": N}}`.
احراز هویت: هدر `Authorization: Bearer <access_token>`. همه‌ی مسیرهای احراز‌شده فقط روی HTTPS کار می‌کنند.
مجوزها در **سمت سرور** (`RoleMapper` + `Authenticator`) بررسی می‌شوند؛ مخفی کردن دکمه در اپ فقط راهنمای ظاهری است.

**قفل فقط‌خواندنی:** هر مسیر غیر GET/HEAD/OPTIONS به‌جز چهار مسیر نشست (`/auth/login`, `/auth/refresh`, `/auth/logout`, `/auth/logout-all`) خودکار با `ReadOnlyGuard` پوشانده می‌شود (`Routes::add` + `WritePolicy`). در حالت فقط‌خواندنی پاسخ `503 vipb_read_only` است و تلاش در لاگ ممیزی (`write_blocked`) ثبت می‌شود. مسیرهای POST تغییر وضعیت و یادداشت خصوصی سفارش زیر همین قفل هستند.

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

### GET `/dashboard/summary` — مجوز `dashboard.view` (فقط‌خواندنی)
نیازمند ووکامرس. هر بلوک فقط با مجوز خودش می‌آید و **در غیر این صورت از پاسخ حذف می‌شود** (صفر نمی‌شود):
`orders` + `recent_orders` ← `orders.view`؛ `sales` ← `dashboard.financials`؛ `customers` ← `customers.view`.
پارامتر اختیاری: `refresh=1` (دور زدن کش؛ در بازه‌ی ۱۰ ثانیه‌ی خنک‌سازی مثل خواندن عادی از کش جواب می‌دهد).
خروجی ۲۰۰:
```
generated_at (epoch), currency ("IRT" ...),
orders:  { statuses: [{slug,label,count}], new_today: int }      // سفارش‌های ثبت‌شده‌ی امروز (به وقت فروشگاه)، بدون پیش‌نویس/زباله‌دان
recent_orders: [ <سفارش خلاصه> × ۵ ],
sales:   { decimals, paid_statuses[], today|last_7_days|last_30_days: {orders,gross,refunded,net},
           daily: [{date:"YYYY-MM-DD",orders,net}] × ۷, truncated: bool },
customers: { registered: int }
```
فروش = سفارش‌های با وضعیت «پرداخت‌شده» (`wc_get_is_paid_statuses()`، پیش‌فرض processing و completed) منهای بازگشت وجه. مبالغ **رشته‌ی اعشاری** هستند، نه عدد اعشاری. `truncated=true` یعنی تعداد سفارش‌ها از سقف ۳۰۰۰ بیشتر بود و مبالغ حداقل مقدار واقعی‌اند.
کش سمت سرور ۳۰ ثانیه (هدر `X-VIPB-Cache: HIT|MISS`) و با هر تغییر سفارش ابطال می‌شود؛ کلید کش شامل واریانت مجوز است.
خطاها: 400 `vipb_invalid_request` (refresh نامعتبر)؛ 503 `vipb_woocommerce_missing`؛ 500 `vipb_server_error`.

### GET `/orders` — مجوز `orders.view` (فقط‌خواندنی)
پارامترها: `page` (۱..۱۰۰۰۰، پیش‌فرض ۱)، `per_page` (۱..۵۰، پیش‌فرض ۲۰)، `status` (اسلاگ مثل `processing`، با/بدون `wc-`، یا `any`)، `today=1` (فقط سفارش‌های ثبت‌شده از ابتدای امروز تا انتهای امروز به وقت فروشگاه)، `refresh=1`. مرتب‌سازی: جدیدترین اول. وضعیت‌های `checkout-draft/auto-draft/draft/trash` هرگز نمایش داده نمی‌شوند.
خروجی ۲۰۰: `generated_at, items[<سفارش خلاصه>], pagination{page,per_page,total,total_pages}, statuses[{slug,label,count}]`.
**سفارش خلاصه:** `id, number, status, status_label, date_created (ISO 8601 با اختلاف ساعت فروشگاه، یا null), total (رشته‌ی اعشاری), currency, customer_name, items_count, payment_method_title`. در لیست هیچ تلفن، ایمیل یا آدرسی نیست.
کش سمت سرور ۲۰ ثانیه، با هدر `X-VIPB-Cache`.
خطاها: 400 `vipb_invalid_request` (page/per_page/status/refresh نامعتبر)؛ 503 `vipb_woocommerce_missing`؛ 500 `vipb_server_error`.

### GET `/orders/statuses` — مجوز `orders.view`
فهرست وضعیت‌های قابل‌استفاده‌ی ووکامرس برای فرم تغییر وضعیت.

### POST `/orders/{id}/status` — مجوز `orders.update_status`
ورودی JSON: `status` (اسلاگ وضعیت ووکامرس، با/بدون پیشوند `wc-`). فقط وضعیت‌های فعال فروشگاه پذیرفته می‌شوند. رویداد ممیزی `order_status_updated` ثبت می‌شود.

### POST `/orders/{id}/notes` — مجوز مستقل `orders.add_note`
ورودی JSON: `note`، متن ساده ۱ تا ۲۰۰۰ نویسه. یادداشت با `customer_note=false` ثبت می‌شود و برای مشتری ارسال نمی‌شود. لاگ فقط شناسه سفارش و طول یادداشت را نگه می‌دارد، نه متن آن. فروشنده و مدیر به‌صورت پیش‌فرض مجازند.

هر دو POST خودکار زیر ReadOnlyGuard قرار می‌گیرند؛ در حالت فقط‌خواندنی پاسخ `503 vipb_read_only` است.

### GET `/orders/{id}/notes` — مجوز `orders.view`
فقط یادداشت‌های داخلی کارکنان را برمی‌گرداند (حداکثر ۵۰ مورد، جدیدترین اول). یادداشت‌های قابل‌مشاهده برای مشتری در این مسیر برگردانده نمی‌شوند. خروجی: `{order_id, items:[{id,content,date_created,added_by}]}`.

### GET `/products` — مجوز `products.view`
پارامترها: `page`، `per_page` (حداکثر ۵۰) و `search` برای جست‌وجوی نام محصول. خروجی: `{items:[{id,name,sku,type,status,regular_price,sale_price,price,currency,stock_quantity,stock_status,manage_stock,permalink,image_url}],pagination}`. `image_url` points to the WooCommerce `woocommerce_thumbnail` size; clients should render it as a small lazy-loaded thumbnail, not as a full-size product image.

### GET `/products/{id}` — مجوز `products.view`
جزئیات محصول ساده/متغیر والد را برمی‌گرداند؛ در محصول متغیر، هر variation شامل `id, attributes, sku, regular_price, sale_price, price, stock_quantity, stock_status, manage_stock` است. اگر variation موجودی مستقل نداشته باشد و محصول مادر موجودی را مدیریت کند، مقدار موجودی مشترک مادر نمایش داده می‌شود و `manage_stock=false` مشخص می‌کند که موجودی هنوز مستقل نیست.

### POST `/products/{id}/price` — مجوز `products.edit`
ورودی: `{regular_price}` (عدد اعشاری نامنفی). قیمت عادی به‌روزرسانی می‌شود؛ اگر قیمت فروش از قیمت عادی جدید بیشتر باشد، قیمت فروش پاک می‌شود.

### POST `/products/{id}/sale-price` — مجوز `products.edit`
ورودی: `{sale_price}` (عدد نامنفی کوچک‌تر از قیمت عادی؛ رشته خالی برای حذف قیمت فروش ویژه). تغییر در لاگ ممیزی ثبت می‌شود.

### POST `/products/{id}/variations/{variation_id}` — مجوز `products.edit` (سازگاری عقب‌رو)
مسیر قدیمی برای ورودی ترکیبی `regular_price`، `sale_price` و/یا `stock_quantity` حفظ شده است. شناسه تنوع باید متعلق به محصول والد در مسیر باشد.

### POST `/products/{id}/variations/{variation_id}/price` — مجوز `products.edit`
فقط `regular_price` و `sale_price` را تغییر می‌دهد؛ رشته خالی برای `sale_price` تخفیف را حذف می‌کند. موجودی این تنوع تغییر نمی‌کند.

### POST `/products/{id}/variations/{variation_id}/stock` — مجوز `products.update_stock`
فقط `stock_quantity` (عدد صحیح نامنفی) را تغییر می‌دهد و مدیریت موجودی مستقل همان variation را فعال می‌کند. قیمت عادی و ویژه تغییر نمی‌کنند.

### POST `/products/{id}/stock` — مجوز `products.update_stock`
ورودی: `{stock_quantity}` (عدد صحیح نامنفی). مدیریت موجودی فعال و وضعیت موجود/ناموجود مطابق مقدار تنظیم می‌شود.

### POST `/products/{id}/status` — مجوز `products.edit`
ورودی: `{status}` فقط یکی از `publish`، `draft` یا `private`.

تمام مسیرهای POST محصول به‌صورت خودکار زیر `ReadOnlyGuard` قرار می‌گیرند. هر تغییر موفق، رویداد ممیزی شامل شناسه محصول و مقادیر قبل/بعد (بدون داده محرمانه) ثبت می‌کند. هیچ endpoint نوشتنی از قفل فقط‌خواندنی مستثنا نیست.

### GET `/orders/{id}` — مجوز `orders.view` (فقط‌خواندنی)
`id` فقط رقم (۱ تا ۱۲ رقم). کش نمی‌شود.
خروجی ۲۰۰: `generated_at` و `order` شامل فیلدهای خلاصه به‌علاوه‌ی:
`is_paid, date_paid, date_completed, payment_method, shipping_methods[], coupons[], customer_note, customer_id, contact_visible,`
`customer{name, email?, phone?}, shipping{first_name,last_name,company,address_1,address_2,city,state,state_label,postcode,country,country_label,phone},`
`billing{...}? , totals{subtotal,discount,shipping,tax,total,refunded}, items[{id,name,sku,product_id,variation_id,quantity,subtotal,total,discount}]`.
**حریم خصوصی:** بدون مجوز `customers.view` فیلدهای `customer.email`، `customer.phone`، `shipping.phone` و کل بلوک `billing` **حذف** می‌شوند (`contact_visible=false`)؛ نام و آدرس ارسال می‌مانند چون برای ارسال لازم‌اند.
**هرگز در پاسخ نیست:** کلید سفارش، IP و user-agent مشتری، شناسه‌ی تراکنش، cart hash، توکن پرداخت، متای خام.
خطاها: 400 `vipb_invalid_request` (شناسه‌ی نامعتبر)؛ 404 `vipb_not_found` (سفارش وجود ندارد، بازگشت‌وجه/نوع دیگر است، یا پیش‌نویس/زباله‌دان است؛ پیام یکسان)؛ 503 `vipb_woocommerce_missing`؛ 500 `vipb_server_error`.

## نقش‌ها و مجوزها
- `administrator` و `vipb_manager` → مدیر (همه‌ی مجوزها).
- `vipb_seller` → فروشنده (پیش‌فرض: `dashboard.view, orders.view, orders.update_status, orders.add_note, products.view, products.update_stock, customers.view, notifications.view`).
- **`shop_manager` ووکامرس خودکار دسترسی ندارد** (۴۰۳ `vipb_no_app_access`) مگر نقش `vipb_manager` یا `vipb_seller` هم به او داده شود.
- نام مجوزها: `dashboard.view, dashboard.financials, orders.view, orders.edit, orders.update_status, orders.add_note, products.view, products.edit, products.update_stock, customers.view, invoices.view, invoices.manage, reports.view, notifications.view, users.manage, settings.manage`.

## رویدادهای لاگ ممیزی (`wp_vipb_audit`)
`login (ok/failed/throttled/denied)`, `refresh (ok/ok_grace/invalid/reuse/revoked/expired/denied)`, `logout`, `logout_all`, `write_blocked`, `settings_read_only`, `admin_revoke_all`, `api_error` (استثنای غیرمنتظره‌ی مسیرهای فروشگاه؛ فقط نوع و محل خطا، بدون پیام و بدون داده‌ی مشتری). رمز و توکن هرگز ثبت نمی‌شوند.


## Stage 5 — Customers (read-only)

### GET `/customers` — `customers.view`
Parameters: `page` (1..10000), `per_page` (1..50), `search` (name, username or email). Returns customer summaries and pagination. Uses WooCommerce customer CRUD APIs; no direct SQL.

### GET `/customers/{id}` — `customers.view`
Returns customer profile and limited billing summary (phone, company, city, postcode, country). Missing IDs return `vipb_not_found`.

### GET `/customers/{id}/orders` — `customers.view`
Returns paginated customer order summaries, newest first, using `wc_get_orders()`.

All Stage 5 routes are GET-only. No customer mutation routes are introduced. Optional invoice/quote support is deferred and is not required by the core app.
