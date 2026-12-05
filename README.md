# VIP HOMEE Manager — اپ اندروید (مرحله ۲: داشبورد و سفارش‌های واقعی، فقط‌خواندنی)

> **مرحله ۲ (Bridge ۰.۲.۰ / اپ ۰.۲.۰):** داشبورد با آمار واقعی ووکامرس، فهرست سفارش‌ها و جزئیات سفارش؛ همه‌ی مسیرها فقط‌خواندنی‌اند و هیچ قابلیت ویرایش/حذف/تغییر وضعیت سفارش اضافه نشده است. گزارش و وضعیت واقعی تست‌ها: `docs/STAGE2_REPORT.md`. مستندات API: `docs/API.md`.

> **مرحله ۰ (نسخه‌ی Bridge ۰.۱.۱ / اپ ۰.۱.۱):** فقط پاکسازی کد مرده، اتصال واقعی قفل فقط‌خواندنی، اصلاح صفحه‌ی تنظیمات افزونه و CI. هیچ قابلیت فروشگاهی جدیدی اضافه نشده. جزئیات و وضعیت واقعی تست‌ها: `docs/STAGE0_REPORT.md`. مستندات API: `docs/API.md`.

> **وضعیت صادقانه:** تمام کدِ این پروژه **نوشته شده ولی هنوز اجرا، کامپایل یا آزمایش نشده است**
> (در محیط ساخت من PHP، Flutter و Dart و دسترسی شبکه وجود نداشت). هیچ مورد این مرحله
> «تست‌شده» نیست تا شما یا CI نتیجه‌ی واقعی را گزارش کنید. نسخه‌ی پکیج‌ها از حافظه انتخاب شده
> و ممکن است در اولین `flutter pub get` / `flutter analyze` نیاز به اصلاح کوچک داشته باشد.

این مخزن **فقط اپ و افزونه‌ی Bridge اپ** است. ربات بله پروژه و مخزن جدا دارد و هیچ کد، API یا
وابستگی مشترکی با این مخزن ندارد.

## ساختار

```
vip-homee-app/
├── app/                      # پروژه‌ی Flutter (پوشه‌ی android/ با اسکریپت تولید می‌شود)
├── bridge-plugin/
│   └── vip-homee-bridge/     # افزونه‌ی وردپرس (API + احراز هویت + لاگ مستقل اپ)
├── docs/                     # PLAN.md, STAGE1_TEST_CHECKLIST.md
├── tool/bootstrap_android.sh
└── .github/workflows/build-apk.yml
```

## ۱) نصب Bridge — فقط روی سایت آزمایشی (staging)

1. پوشه‌ی `vip-homee-bridge` را زیپ کنید (یا از `vip-homee-bridge-0.1.0.zip` استفاده کنید) و در
   وردپرس: افزونه‌ها ← افزودن ← بارگذاری. **قبل از آن از فایل‌ها و دیتابیس بکاپ بگیرید.**
2. فعال‌سازی. افزونه فقط دو جدول جدید (`wp_vipb_sessions`, `wp_vipb_audit`) و دو نقش جدید
   (`vipb_manager`, `vipb_seller`) می‌سازد. به هیچ جدول یا افزونه‌ی دیگری دست نمی‌زند.
3. در `wp-config.php` (بالای خط `That's all, stop editing!`):

```php
// یک کلید تصادفی ۳۲+ کاراکتری مخصوص توکن‌های اپ (برای هر سایت متفاوت)
define('VIPB_SECRET_KEY', 'یک-رشته‌ی-تصادفی-طولانی-انگلیسی-اینجا-بگذارید');
// اختیاری:
// define('VIPB_READ_ONLY', true);          // پیش‌فرض true: نوشتن روی داده‌ی فروشگاه بسته
// define('VIPB_ACCESS_TTL', 60);           // فقط برای تست انقضای توکن (۳۰ تا ۳۶۰۰ ثانیه)
// define('VIPB_TRUST_PROXY', true);        // فقط پشت پروکسی/CDN مورد اعتماد
// define('VIPB_ALLOW_INSECURE_HTTP', true);// فقط روی لوکال؛ هرگز روی سایت واقعی
```

4. اگر `Authorization` به PHP نمی‌رسد (Apache/FastCGI)، قبل از بلاک وردپرس در `.htaccess`:

```apache
RewriteCond %{HTTP:Authorization} ^(.*)
RewriteRule ^(.*) - [E=HTTP_AUTHORIZATION:%1]
```

5. افزونه‌های «غیرفعال‌کردن REST API» یا امنیتی/WAF ممکن است `/wp-json/vipmanager/v1` را ببندند؛
   در صورت خطا آن مسیر را مجاز کنید.

### کاربران آزمایشی
در وردپرس دو کاربر تست بسازید: یکی با نقش «VIP HOMEE Manager (App)» و یکی با «VIP HOMEE Seller (App)».
مدیر کل وردپرس (administrator) هم خودکار نقش «مدیر» در اپ می‌گیرد. هر نقش دیگر (از جمله
shop_manager) **بدون** نقش‌های بالا دسترسی ندارد.

## ۲) تست مستقیم API (بدون اپ)

```bash
B=https://STAGING-SITE/wp-json/vipmanager/v1
curl -s $B/health
curl -s -X POST $B/auth/login -H 'Content-Type: application/json' \
  -d '{"username":"TEST_USER","password":"TEST_PASS","device_id":"curl-test-device-0001","device_name":"curl"}'
# access_token را در TOKEN بگذارید:
curl -s $B/me -H "Authorization: Bearer $TOKEN"
```
چک‌لیست کامل در `docs/STAGE1_TEST_CHECKLIST.md`.

آزمون منطق خالص (بدون وردپرس): `php bridge-plugin/vip-homee-bridge/tests/run.php`

آزمون شبیه‌سازی‌شده‌ی سفارش‌ها و داشبورد (ووکامرس با نمونه‌ی ساختگی جایگزین شده؛ **تست روی فروشگاه واقعی نیست**): `php bridge-plugin/vip-homee-bridge/tests/orders_test.php`

آزمون شبیه‌سازی‌شده‌ی قفل فقط‌خواندنی و ثبت مسیرها (وردپرس با stub جایگزین شده؛ **تست واقعی روی وردپرس نیست**): `php bridge-plugin/vip-homee-bridge/tests/guard_test.php`

بررسی‌های ایستا (بدون نیاز به PHP/Flutter؛ جایگزین کامپایل و تست نیست): `python3 tool/static_checks.py`

در GitHub، workflow با نام `CI` روی هر push اجرا می‌شود (php -l روی PHP 7.4 و 8.3، تست‌های PHP، `flutter analyze` و `flutter test`) و لاگ هر کدام در Artifacts ذخیره می‌شود.

## ۳) ساخت APK آزمایشی

**روش الف — GitHub Actions (بدون نصب چیزی روی کامپیوتر):** مخزن را در GitHub قرار دهید ←
Actions ← «Build test APK» ← Run workflow ← `env=staging` و `base_url=https://سایت-آزمایشی`.
خروجی APK در Artifacts همان اجرا. اگر `analyze` یا `test` خطا داد، متن خطا را برای من بفرستید.

**روش ب — لوکال (Linux/WSL/Git Bash، Flutter stable و JDK 17):**
```bash
bash tool/bootstrap_android.sh
cd app && flutter pub get && flutter analyze && flutter test
flutter build apk --release --dart-define=VIPB_ENV=staging --dart-define=VIPB_BASE_URL=https://سایت-آزمایشی
# خروجی: app/build/app/outputs/flutter-apk/app-release.apk
```
آدرس سرور هنگام ساخت ثابت می‌شود و داخل اپ قابل تایپ نیست (ایمن‌تر در برابر فیشینگ).
APK مرحله‌ی ۱ با کلید debug امضا می‌شود (برای تست؛ نه برای انتشار).

## فونت
وزیرمتن (متن‌باز) را از مخزن رسمی دانلود کنید و `Vazirmatn-Regular/Medium/Bold.ttf` را در
`app/assets/fonts/` بگذارید، سپس بخش `fonts:` در `app/pubspec.yaml` را از حالت کامنت خارج کنید.
بدون آن، اپ با فونت سیستم کار می‌کند (فارسی درست نمایش داده می‌شود).

## محدودیت‌های شناخته‌شده‌ی این مرحله
- لوگوی رسمی هنوز در دسترس نیست؛ آیکن موقت استفاده شده.
- داشبورد عمداً داده‌ی فروش ندارد (مرحله ۲). اعداد «—» یعنی هنوز متصل نیست.
- اگر برنامه درست بین دریافت پاسخ refresh و ذخیره‌ی آن بسته شود و بیش از ۶۰ ثانیه بگذرد،
  نشست رد می‌شود و ورود دوباره لازم است (پیامد عمدی تشخیص سرقت توکن).
- «خروج» وقتی سرور در دسترس نیست فقط محلی انجام می‌شود؛ نشست سروری تا انقضا می‌ماند.
  «خروج از همه‌ی دستگاه‌ها» فقط با تأیید سرور انجام می‌شود.
- محدودیت نرخ ورود با transient وردپرس است (best-effort).
