# مستندات API — Bridge نسخه ۰.۲.۹ (api_version = 1)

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

### GET `/notifications` — مجوز `orders.view` (فقط‌خواندنی)
فهرست حداکثر ۵۰ رویداد مهم برنامه، جدیدترین اول: ثبت سفارش جدید و لغو سفارش. هر مورد شامل `id, type, order_id, order_number, title, created_at` است. این مسیر هیچ داده‌ی تماس مشتری را برنمی‌گرداند. خوانده‌شدن اعلان در اپ و به‌صورت محلی برای همان حساب نگهداری می‌شود؛ رویدادها در جدول مستقل Bridge ذخیره می‌شوند.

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
پارامترها: `page`، `per_page` (حداکثر ۵۰) و `search` برای جست‌وجوی نام محصول. خروجی: `{items:[{id,name,sku,type,status,regular_price,sale_price,price,currency,stock_quantity,stock_status,manage_stock,permalink}],pagination}`.

### GET `/products/{id}` — مجوز `products.view`
جزئیات محصول ساده/متغیر والد را برمی‌گرداند؛ variation مستقل از این مسیر ویرایش نمی‌شود.

### GET `/products/{id}/variations` — مجوز `products.view`
فقط برای محصول متغیر؛ تنوع‌های قابل‌مشاهده را با شناسه تنوع، شناسه والد، ویژگی‌های انتخاب‌شده، قیمت و وضعیت/موجودی همان تنوع برمی‌گرداند. ثبت فروش باید شناسه تنوع را در `product_id` بفرستد.


### POST `/products/{id}/price` — مجوز `products.edit`
ورودی: `{regular_price}` (عدد اعشاری نامنفی). قیمت عادی به‌روزرسانی می‌شود؛ اگر قیمت فروش از قیمت عادی جدید بیشتر باشد، قیمت فروش پاک می‌شود.

### POST `/products/{id}/sale-price` — مجوز `products.edit`
ورودی: `{sale_price}` (عدد نامنفی کوچک‌تر از قیمت عادی؛ رشته خالی برای حذف قیمت فروش ویژه). تغییر در لاگ ممیزی ثبت می‌شود.

### POST `/products/{id}/stock` — مجوز `products.update_stock`
ورودی: `{stock_quantity}` (عدد صحیح نامنفی). مدیریت موجودی فعال و وضعیت موجود/ناموجود مطابق مقدار تنظیم می‌شود.

### POST `/products/{id}/variations/{variation_id}/price` — مجوز `products.edit`
ورودی: `regular_price` و `sale_price` (رشته خالی برای حذف تخفیف). فقط قیمت همان تنوع تغییر می‌کند؛ شناسه تنوع باید متعلق به محصول والد در مسیر باشد.

### POST `/products/{id}/variations/{variation_id}/stock` — مجوز `products.update_stock`
ورودی: `stock_quantity` (عدد صحیح نامنفی). فقط موجودی همان تنوع تغییر می‌کند؛ این مسیر مستقل از مجوز ویرایش قیمت است. پس از ذخیره، قیمت‌های والد همگام و کش محصول باطل می‌شود.

### POST `/products/{id}/office-code` — مجوز `products.edit`
ثبت، تغییر یا پاک‌کردن کد اختصاصی دفتر برای محصول والد (از جمله محصول متغیر). ورودی JSON: `{office_code}`، رشته حداکثر ۶۴ نویسه؛ رشته‌ی خالی کد را پاک می‌کند. کد در متای خصوصی `_vipb_office_code` ذخیره می‌شود و باید در کل کاتالوگ یکتا باشد؛ کد تکراری با HTTP 409 و `vipb_duplicate_office_code` رد می‌شود. پاسخ محصول شامل `office_code` است. جست‌وجوی `GET /products?search=...` با نام، SKU یا کد دفتر والد مطابقت می‌کند؛ کد دفتر برای هر محصول متغیر یک‌بار ثبت می‌شود و تنوع‌ها همچنان از مسیر variations مدیریت می‌شوند.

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
- `vipb_seller` → فروشنده (پیش‌فرض: `dashboard.view, orders.view, orders.update_status, orders.add_note, orders.create_in_person, products.view, products.update_stock, customers.view, notifications.view` (مجوز ثبت فروش حضوری به‌صورت پیش‌فرض خاموش است و مدیر آن را جداگانه فعال می‌کند)).
- **`shop_manager` ووکامرس خودکار دسترسی ندارد** (۴۰۳ `vipb_no_app_access`) مگر نقش `vipb_manager` یا `vipb_seller` هم به او داده شود.
- نام مجوزها: `dashboard.view, dashboard.financials, orders.view, orders.edit, orders.update_status, orders.add_note, products.view, products.edit, products.update_stock, customers.view, invoices.view, invoices.manage, reports.view, notifications.view, users.manage, settings.manage`.

## رویدادهای لاگ ممیزی (`wp_vipb_audit`)
`login (ok/failed/throttled/denied)`, `refresh (ok/ok_grace/invalid/reuse/revoked/expired/denied)`, `logout`, `logout_all`, `write_blocked`, `settings_read_only`, `admin_revoke_all`, `api_error` (استثنای غیرمنتظره‌ی مسیرهای فروشگاه؛ فقط نوع و محل خطا، بدون پیام و بدون داده‌ی مشتری). رمز و توکن هرگز ثبت نمی‌شوند.


## Stage 5 — فروش حضوری

### GET `/sales/payment-methods` — مجوز `orders.create_in_person`
فقط دو روش پرداخت «کارت‌خوان» (`vipb_card_reader`) و «کارت به کارت» (`vipb_card_to_card`) را برمی‌گرداند.

### POST `/sales/in-person` — مجوز `orders.create_in_person`
در هر سطر `items`، `product_id` می‌تواند شناسه محصول ساده یا شناسه تنوع باشد. برای کالای ناموجود فقط پس از تأیید هشدار در اپ و داشتن مجوز `products.update_stock`، `allow_out_of_stock: true` ارسال می‌شود؛ Bridge این استثنا را روی آیتم سفارش، یادداشت خصوصی سفارش و لاگ ممیزی ثبت می‌کند. کالاهای ناموجودِ بدون این تأیید رد می‌شوند؛ برای کالاهای موجود، کنترل موجودی ووکامرس همچنان برقرار است.
ورودی JSON:
`items` شامل ۱ تا ۵۰ ردیف یکتای `{product_id, quantity}`؛
`discount` مبلغ تخفیف به واحد پول فروشگاه؛
`payment_method` یکی از `vipb_card_reader` یا `vipb_card_to_card`؛
`paid` وضعیت دریافت وجه؛
اطلاعات اختیاری مشتری: `first_name, last_name, phone`؛
اطلاعات اختیاری ارسال: `address_1, city, postcode, country`.

محصول باید قابل‌خرید، موجود و دارای نوع پشتیبانی‌شده باشد. محصولات والد متغیر، گروهی و خارجی در نسخه‌ی نخست پذیرفته نمی‌شوند؛ برای محصولات متغیر باید variation مشخص انتخاب شود. موجودی پیش از ساخت سفارش بررسی می‌شود. سفارش بومی ووکامرس ساخته می‌شود و کاهش/بازگشت موجودی به چرخه‌ی وضعیت سفارش ووکامرس سپرده شده است: فروش پرداخت‌شده تکمیل پرداخت می‌شود و فروش پرداخت‌نشده در وضعیت «در انتظار بررسی» (on-hold) قرار می‌گیرد؛ لغو سفارش از مسیر استاندارد ووکامرس موجودی را بازمی‌گرداند و یادداشت خصوصی مقدار دقیق افزایش/کاهش موجودی هر محصول را ثبت می‌کند. سفارش دارای کانال فروش و شناسه‌ی فروشنده است و رویداد ممیزی ثبت می‌شود.

تمام مسیرهای نوشتنی زیر ReadOnlyGuard هستند؛ پیش از استفاده‌ی واقعی باید قفل فقط‌خواندنی Bridge توسط مدیر به‌صورت آگاهانه غیرفعال شود. مجوز `orders.create_in_person` برای مدیر فعال است؛ برای هر فروشنده مدیر باید آن را جداگانه در تنظیمات مجوزها فعال کند.

**محدودیت‌های باقی‌مانده:** فاکتور PDF/چاپی، اتصال سفارش مهمان به پرونده‌ی واحد مشتری با شماره تلفن، و اعمال پاداش خرید پنجم هنوز پیاده‌سازی نشده‌اند. مقدار و قواعد پاداش باید پیش از فعال‌سازی توسط مدیر تنظیم شوند؛ هیچ درصد تخفیف فرضی در کد ثابت نشده است.

### مدیریت مستقل مشتریان
فهرست و صفحه‌ی مستقل مدیریت مشتریان در این نسخه حذف شده است. مجوز `customers.view` حفظ شده، چون کنترل نمایش شماره تماس، ایمیل و نشانی صورتحساب در جزئیات سفارش به آن وابسته است.

## Stage 7 — مدیریت فروشندگان (فقط مدیر)

نسخه ۰.۲.۲ علاوه بر مسیرهای زیر، امکان DELETE `/staff/{id}` برای حذف حساب فروشنده (پس از لغو نشست‌ها) را اضافه می‌کند. در مسیر POST `/staff/{id}/permissions` می‌توان `internal_manager:true` فرستاد؛ این حالت تمام مجوزهای مدیر به‌جز `users.manage` را فعال می‌کند.

ثبت فروش حضوری فقط دو روش `vipb_card_reader` و `vipb_card_to_card` دارد. هنگام لغو سفارش، یادداشت خصوصی شامل تغییر واقعی موجودی هر محصول ثبت می‌شود.

همه مسیرهای این بخش فقط برای حساب دارای مجوز `users.manage` هستند. رمز عبور در هیچ پاسخ یا لاگ ممیزی برگردانده نمی‌شود.

### GET `/staff` — مجوز `users.manage`
فهرست حداکثر ۱۰۰ حساب با نقش `vipb_seller` را برمی‌گرداند.
خروجی: `{items:[{id,username,display_name,email,active,permissions}],count}`.

### POST `/staff` — مجوز `users.manage`
ساخت حساب فروشنده مستقل.
ورودی JSON: `username` (حداقل ۳ نویسه)، `display_name` (الزامی)، `email` (اختیاری و یکتا)، `password` (حداقل ۸ نویسه).
خروجی: `{item:{id,username,display_name,email,active,permissions}}`. مجوزهای پیش‌فرض فروشنده اعمال می‌شوند. رمز عبور هرگز بازگردانده نمی‌شود.

### POST `/staff/{id}/permissions` — مجوز `users.manage`
ورودی JSON: `{permissions:[...]}`. فقط مجوزهای غیرمدیریتی تعریف‌شده در `RoleMapper` پذیرفته می‌شوند؛ مجوزهای مدیریتی مانند `users.manage`، `settings.manage` و `orders.edit` قابل واگذاری به فروشنده نیستند. پس از تغییر مجوزها، تمام نشست‌های قبلی فروشنده لغو می‌شوند.
خروجی: `{item:{...}}`.

### POST `/staff/{id}/status` — مجوز `users.manage`
ورودی JSON: `{active:true|false}`. فعال‌سازی و غیرفعال‌سازی حساب فروشنده؛ نشست‌های قبلی نیز لغو می‌شوند.
خروجی: `{item:{...}}`.

هر سه مسیر POST زیر قفل فقط‌خواندنی `ReadOnlyGuard` هستند. پیش از استفاده عملی، مدیر باید قفل را آگاهانه و از تنظیمات امن Bridge غیرفعال کند.


## مدیریت مشتریان — نسخه نخست بازنویسی

این نسخه فقط مشتریان ثبت‌نام‌شده با نقش WooCommerce `customer` را فهرست می‌کند. یکی‌کردن هویت سفارش‌های مهمان با مشتری ثبت‌نام‌شده عمداً در این مرحله انجام نمی‌شود؛ این کار باید در لایه هویت اعضای باشگاه با قواعد تطبیق و جلوگیری از ادغام اشتباه شماره تلفن/ایمیل پیاده شود.

### GET `/customers` — مجوز `customers.view`
پارامترها: `page` (۱..۱۰۰۰۰)، `per_page` (۱..۵۰)، `search` (حداکثر ۱۰۰ نویسه). جست‌وجوی متنی روی نام نمایشی، نام کاربری و ایمیل انجام می‌شود؛ اگر عبارت حداقل ۴ رقم داشته باشد جست‌وجو روی شماره تلفن صورتحساب انجام می‌شود. مرتب‌سازی جدیدترین حساب ثبت‌شده اول است.
خروجی: `items[{id,name,first_name,last_name,email,phone,city,date_registered}]` و `pagination{page,per_page,total,total_pages}`.

### GET `/customers/{id}` — مجوز `customers.view`
خروجی: `customer` شامل اطلاعات پروفایل، تعداد سفارش‌ها، مجموع خرید، واحد پول و حداکثر ۱۰ سفارش اخیر. شناسه باید متعلق به کاربر دارای نقش `customer` باشد؛ سایر کاربران با پاسخ یکسان 404 پنهان می‌شوند.

### GET `/customers/{id}/orders` — مجوز `customers.view`
پارامترها: `page` و `per_page` (حداکثر ۵۰). تاریخچه سفارش‌ها با `wc_get_orders()` خوانده می‌شود و با HPOS سازگار است. خروجی شامل شناسه/شماره سفارش، وضعیت، تاریخ، مبلغ، ارز و تعداد اقلام به‌همراه صفحه‌بندی است.

این مسیرها فقط خواندنی‌اند؛ هیچ داده‌ای در وردپرس تغییر نمی‌کنند. داده‌های تماس فقط به کاربری می‌رسند که مجوز سمت سرور `customers.view` دارد. اطلاعات شخصی مشتری در لاگ ممیزی یا کلید کش قرار نمی‌گیرد.


## حذف امن حساب مشتریان — Bridge 0.2.4
- فهرست مشتریان ثبت‌نام‌شده شامل نقش‌های `customer` و `subscriber` است؛ خریدار مهمان حساب کاربری ندارد و از این endpoint حذف نمی‌شود.
- مجوز `customers.delete` فقط به حساب WordPress احراز هویت‌شده‌ای داده می‌شود که نام کاربری دقیق آن `Mr.alireza.1159` باشد. بررسی روی حساب کاربری متصل به نشست معتبر انجام می‌شود، نه متن واردشده در فرم ورود؛ مقایسه به بزرگی/کوچکی حروف حساس است. سایر مدیران و فروشندگان مجوز حذف ندارند.
- پیش از حذف، Bridge تعداد سفارش‌های با وضعیت `completed` را دوباره از WooCommerce محاسبه می‌کند. اگر وجود داشته باشند و `confirm_completed_orders=true` ارسال نشده باشد، پاسخ 409 با کد `vipb_completed_orders_confirmation_required` و جزئیات هشدار برمی‌گردد.
- اپلیکیشن هشدار قرمز و برجسته نشان می‌دهد و تأیید صریح را می‌فرستد. سفارش‌ها و مبالغ آن‌ها حذف نمی‌شوند؛ با حذف حساب WordPress، WooCommerce می‌تواند شناسه‌ی مشتری سفارش را از حساب حذف‌شده جدا کند و سفارش را به‌صورت مهمان نگه دارد.

برای این سیاست نیازی به افزودن ثابت یا شناسه عددی در `wp-config.php` نیست.


## افزودن و مدیریت محصولات — افزونه آزمایشی 0.2.8

### GET `/product-categories` — مجوز `products.view`
فهرست دسته‌بندی‌های ووکامرس برای انتخاب هنگام ساخت محصول. خروجی: `items[{id,name,parent}]`.

### POST `/products/media` — مجوز `products.edit`
ورودی JSON شامل `filename` و `image_base64`. فقط تصویر JPG، PNG یا WebP تا حداکثر ۵ مگابایت پذیرفته می‌شود. فایل به کتابخانه رسانه وردپرس افزوده شده و `image_id` و `url` برگردانده می‌شود.

### POST `/products` — مجوز `products.edit`
علاوه بر نام، نوع، قیمت، موجودی و تنوع‌ها، فیلدهای اختیاری `description`، `category_ids`، `image_id`، `slug`، `seo_title`، `seo_description` و `seo_focus_keyphrase` را می‌پذیرد. فیلدهای سئو در کلیدهای متای سازگار با Yoast ذخیره می‌شوند.

### DELETE `/products/{id}` — مجوز `products.edit`
محصول را به زباله‌دان وردپرس منتقل می‌کند؛ حذف دائمی انجام نمی‌شود. خروجی: `deleted` و `product_id`.
