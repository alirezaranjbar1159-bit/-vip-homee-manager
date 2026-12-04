# گزارش مرحله ۰ — پاکسازی و پایه‌ی آزمون

نسخه‌ها: Bridge **۰.۱.۱** (از ۰.۱.۰)، اپ **۰.۱.۱+۲**. هیچ قابلیت فروشگاهی جدیدی اضافه نشده است.

## ۱) بکاپ
دو ZIP اصلی دست‌نخورده‌اند و کپی‌شان با همان SHA-256 در `original-backup/` تحویل شده است:
- `vip-homee-app-stage1.zip` → `f081974585e3a72971e324230d3ef7adf6932488dd78d9bfada4a147d9b64f6d`
- `vip-homee-bridge-0_1_0.zip` → `a88e1039228ff6c8f09ce222ce7c7049554e6c816ea600bdbd125b7dc2af8998`

همه‌ی تغییرات روی یک کپی کاری انجام شد. نسخه‌ی مستقل Bridge در ZIP اصلی با نسخه‌ی داخل ZIP اپ **بایت‌به‌بایت یکسان** بود.

## ۲) آنچه حذف شد و دلیلش
قبل از حذف، وابستگی هر فایل با جست‌وجو در `lib/`، `test/` و کل افزونه بررسی شد. همه‌ی موارد زیر **فقط توسط یکدیگر** استفاده می‌شدند و از `main.dart`/نقطه‌ی ورود افزونه و از تست‌ها در دسترس نبودند. اثر حذف روی رفتار فعلی: صفر.

| فایل | دلیل |
|---|---|
| Dart: `core/network/api_client.dart`, `api_exception.dart`, `core/storage/secure_store.dart`, `features/auth/data/auth_providers.dart`, `features/auth/domain/models.dart`, `features/auth/presentation/login_screen.dart`, `status_views.dart` | نسل قدیمی احراز هویت؛ با نسل زنده (`auth_repository`, `token_store`, `session`, `api_error`, `auth_interceptor`, `login_page`) نام‌های تکراری داشت (`AuthState, AuthController, AppUser, AuthInterceptor, ApiErrorKind`) و به `AppConfig.restPrefix/lockedSiteUrl/allowInsecure/versionLabel` ارجاع می‌داد که وجود ندارند؛ کدهای خطایش با سرور نمی‌خواند (`vipb_refresh_invalid` ↔ `vipb_invalid_refresh` ...). |
| Dart: `core/widgets/widgets.dart` | فقط توسط دو فایل مرده استفاده می‌شد؛ `GoldCard` تکراری و ارجاع به `AppColors.bg/goldA/goldDeep` که وجود ندارند (هرگز با رنگ‌های فعلی کامپایل نمی‌شد). (طرح `MarbleHeader/GoldButton/StatusPill` در بکاپ موجود است؛ ظاهر زنده‌ی اپ از آن‌ها استفاده نمی‌کرد.) |
| PHP: `Permissions/Capabilities.php` | نقشه‌ی دسترسی دوم که shop_manager را **مدیر** می‌کرد؛ هیچ‌جا اجرا نمی‌شد (نک. بخش ۴). |
| PHP: `Auth/TokenCodec.php`, `Auth/Context.php`, `Auth/RateLimiter.php`, `Core/Cleanup.php`, `Rest/UserPresenter.php`, `Rest/BaseController.php` | نسل قدیمی؛ بدون مرجع یا مرجع به متدها/ثابت‌های ناموجود (`Plugin::REST_NAMESPACE`, `tokens->authenticate_request`, `SessionRepository->cleanup`). `Plugin::cleanup` (زنده) کار پاک‌سازی را انجام می‌دهد. |
| فایل‌های `bridge-plugin/readme.txt`, `uninstall.php`, `vip-homee-bridge.php` (بیرون پوشه‌ی افزونه) | نسخه‌های قدیمی‌تر و اضافی. |

**عمداً نگه داشته شد:** `core/utils/persian_digits.dart` (برای نمایش اعداد فارسی لازم است)، `bale_link.dart` (میانبر بله، برنامه‌ی مرحله‌ی ۷؛ بدون هیچ API)، `site_url.dart` (بی‌ضرر، فعلاً استفاده نمی‌شود چون آدرس سایت هنگام ساخت ثابت می‌شود). این‌ها در لیست مجاز `tool/static_checks.py` ثبت شده‌اند.

## ۳) تغییرات رفتاری/کدی (غیر از حذف)
- **قفل فقط‌خواندنی واقعی شد.** `Routes::add()` تنها راه ثبت مسیر است؛ هر مسیر غیر GET/HEAD/OPTIONS به‌جز چهار مسیر نشست، خودکار با `ReadOnlyGuard::wrap()` پوشانده می‌شود (فهرست استثنا بر اساس مسیر دقیق، نه پرچمی که نویسنده‌ی مسیر بتواند بزند). ترتیب: اول احراز هویت/مجوز، بعد قفل (کاربر ناشناس چیزی درباره‌ی قفل نمی‌فهمد). تلاش مسدودشده با `write_blocked` در لاگ ممیزی ثبت می‌شود. فایل‌ها: `Core/WritePolicy.php` (جدید، خالص)، `Core/ReadOnlyGuard.php`، `Rest/Routes.php`.
- **صفحه‌ی تنظیمات افزونه** (تنظیمات › VIP HOMEE Bridge) که قبلاً خراب و بدون اتصال بود، با کلاس‌های واقعی بازنویسی و وصل شد: وضعیت، کلید اضطراری فقط‌خواندنی، ابطال همه‌ی نشست‌ها. دسترسی `manage_options` + nonce؛ **خاموش کردن** فقط‌خواندنی نیاز به تأیید صریح دارد و در لاگ (`settings_read_only`) ثبت می‌شود؛ اگر `VIPB_READ_ONLY` در wp-config باشد قفل است. (گزینه‌ی حذف داده هنگام حذف افزونه فقط با ثابت wp-config باقی ماند، مثل قبل.)
- `readme.txt` افزونه با هدر هماهنگ شد (Requires at least ۵.۸). `docs/API.md` برای همه‌ی ۷ مسیر موجود نوشته شد.
- ورود، توکن‌ها، refresh، خروج، ظاهر، RTL، صفحه‌ی ورود: **بدون تغییر**.

## ۴) shop_manager
رفتار فعلی حفظ شد: `RoleMapper` (زنده) shop_manager را **رد** می‌کند (۴۰۳ `vipb_no_app_access`) مگر نقش `vipb_manager`/`vipb_seller` هم داشته باشد؛ مطابق README و PLAN. نسخه‌ی مرده‌ی `Capabilities` که مدیر خودکار می‌داد حذف شد تا هرگز به‌طور ناخواسته فعال نشود.

## ۵) CI
- `.github/workflows/ci.yml` (جدید): روی هر push/PR/دستی: بررسی‌های ایستا، `php -l` روی همه‌ی فایل‌ها + `tests/run.php` + `tests/guard_test.php` روی PHP 7.4 و 8.3، و `flutter analyze` + `flutter test`. لاگ‌ها در Artifacts و خلاصه‌ی موفق/ناموفق در صفحه‌ی اجرا.
- `build-apk.yml`: پیش از ساخت APK همان بررسی‌های ایستا و PHP را اجرا می‌کند؛ خطا ساخت را متوقف می‌کند.

## ۶) وضعیت واقعی تست‌ها (صادقانه)
| مورد | وضعیت |
|---|---|
| `tool/static_checks.py` (۱۱ بررسی: import، فایل مرده، نام تکراری، اعضای AppConfig/AppColors، `use`/متدهای PHP، کدهای خطا و نام مجوزها بین اپ و سرور، یکسانی نسخه، نبود کلید ثابت) | **اجرا شد؛ ۱۱ از ۱۱ موفق** روی نسخه‌ی تمیز. همین ابزار روی ZIP اصلی **شکست خورد** و ۷ دسته مشکل واقعی را نشان داد (همان‌هایی که بالا حذف/اصلاح شدند). |
| تعادل پرانتز/آکولاد همه‌ی فایل‌های Dart و PHP | اجرا شد؛ ۰ مشکل (فقط بررسی لغوی، نه parser) |
| YAML هر دو workflow | parse شد |
| `php -l` | **اجرا نشد** (PHP در این محیط نیست) |
| `tests/run.php` (توکن، refresh) | **اجرا نشد** |
| `tests/guard_test.php` (جدید؛ ۲۸ بررسی قفل و مسیرها، شبیه‌سازی‌شده با stub) | **اجرا نشد** |
| `flutter analyze` / `flutter test` | **اجرا نشد** (Flutter/Dart در این محیط نیست) |
| اجرای CI در GitHub | **اجرا نشد** — نتیجه‌ی واقعی باید از اجرای شما بیاید |
| تست روی WordPress/WooCommerce واقعی (از جمله صفحه‌ی تنظیمات) | **انجام نشد** |

> هیچ‌کدام از موارد «اجرا نشد» موفق اعلام نمی‌شوند. کد PHP تازه (به‌ویژه `guard_test.php` و `SettingsPage`) فقط با خواندن دقیق بازبینی شده است؛ ممکن است اولین اجرای CI یک خطای کوچک نشان دهد.

## ۷) آنچه برای تأیید شما لازم است
۱. یک بار workflow با نام `CI` را در GitHub اجرا کنید (یا `php -l`/`php tests/*.php`/`flutter analyze`/`flutter test` را لوکال) و خروجی/لاگ را بفرستید.
۲. بدون آن، مرحله‌ی بعد را شروع نمی‌کنم (طبق دستور شما).

## ۸) تصمیم‌هایی که در مراحل بعد از شما می‌پرسم (فقط اطلاع)
- جدول‌های جدید Bridge برای Idempotency و تاریخچه‌ی تغییر قیمت/موجودی (بالا رفتن `VIPB_DB_VERSION`).
- «حذف محصول» در فهرست عملیات حساس آمده ولی در فهرست قابلیت‌ها نیست؛ در مرحله‌ی محصولات می‌پرسم که لازم است یا نه.
- فاکتور: ساختار فعلی سایت (قالب فاکتور/افزونه‌ی PDF) برای اینکه «بدون وابستگی به ربات» ساخته شود.

---

## پیوست — رفع شکست `flutter analyze` در CI (Flutter 3.50)

**گزارش CI:** ۱۱ هشدار `deprecated_member_use` (۹ import از `package:flutter/material.dart` + `GlobalMaterialLocalizations` + `GlobalCupertinoLocalizations`)، exit code 1.

**علت (بر اساس مستندات رسمی Flutter، docs.flutter.dev › breaking-changes › material-ui-and-cupertino-ui):**
- Flutter 3.50 (انتشار ۱۱ نوامبر ۲۰۲۶، Dart 3.14) کتابخانه‌های داخل SDK یعنی `package:flutter/material.dart` و `cupertino.dart` و delegateهای متناظرشان در `flutter_localizations` را رسماً **منسوخ** کرد. جایگزین رسمی: پکیج‌های مستقل `material_ui` و `cupertino_ui` (نسخه‌ی 1.0 از Flutter 3.47).
- workflow ما `channel: stable` را بدون پین‌کردن نسخه داشت، پس CI بی‌صدا به ۳.۵۰ رفت. **این نسخه‌ی آزمایشی/غیرمنتظره نیست؛ نسخه‌ی stable است.** عدد دقیق نسخه‌ی اجرای شما را من ندیدم (لاگ کامل نرسید)؛ از این به بعد مرحله‌ی «Toolchain versions» آن را در Artifact (`toolchain-versions.log`) ثبت می‌کند.

**تصمیم:** مهاجرت واقعی به `material_ui` (مسیر رسمی، API یکسان؛ کد اولیه‌ی ۱.۰.۰ با کد فریز‌شده‌ی فریم‌ورک یکی است)، نه ignore و نه خاموش کردن lint. معماری، RTL، تم، رنگ‌ها و UI دست نخورد.

**فایل‌های تغییرکرده:**
- `app/pubspec.yaml`: افزودن `material_ui: ^1.11.0`، حذف `flutter_localizations` (دیگر لازم نیست)، `environment` به Dart ≥ 3.13 / Flutter ≥ 3.47 (حداقل لازم material_ui از ۱.۴.۰)، نسخه‌ی build به `0.1.1+3`.
- ۹ فایل Dart: فقط خط import عوض شد (و ترتیب import‌های package الفبایی شد): `lib/main.dart`, `lib/app.dart`, `lib/core/theme/app_theme.dart`, `lib/core/theme/app_colors.dart`, `lib/core/widgets/gold_card.dart`, `lib/core/widgets/state_views.dart`, `lib/features/auth/presentation/login_page.dart`, `offline_page.dart`, `lib/features/dashboard/presentation/dashboard_page.dart`.
- `lib/app.dart`: `localizationsDelegates` از سه delegate منسوخ به `GlobalMaterialLocalizations.delegates` (شامل Material، Cupertino و Widgets) تغییر کرد. locale فارسی (`fa_IR`) و RTL همان قبلی است.
- `.github/workflows/ci.yml` و `build-apk.yml`: Flutter روی `3.50.x` پین شد و نسخه‌ها در لاگ ثبت می‌شوند.
- `tool/static_checks.py`: دو بررسی تازه (نبودن importهای منسوخ؛ اعلام‌شدن هر پکیج import‌شده در pubspec). روی تحویل قبلی شکست می‌خورد و روی نسخه‌ی جدید موفق است.

**نامطمئن‌ها (صادقانه):**
- `flutter pub get` اینجا اجرا نشد، پس `pubspec.lock` ساخته نشده و نسخه‌ی دقیق‌ حل‌شده‌ی `material_ui` را نمی‌دانم. وجود نسخه‌ی ۱.۱۱.۰ را از pub.dev تأیید کردم، ولی سازگاری کامل با ۳.۵۰.x با اجرای CI معلوم می‌شود.
- فرض من (از مستندات): `material_ui.dart` خودش widgets/painting را export می‌کند و فونت آیکون با `uses-material-design: true` همچنان کار می‌کند. اگر `flutter analyze` خطای دیگری داد، لاگ را بفرستید.
- Commit و Push **انجام نشد** (در این محیط مخزن git، شبکه و دسترسی به GitHub نیست). فایل patch و دستورها همراه این تحویل است.
