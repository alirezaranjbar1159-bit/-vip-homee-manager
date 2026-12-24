=== VIP HOMEE Bridge ===
Requires at least: 5.8
Requires PHP: 7.4
Stable tag: 0.2.6
License: GPLv2 or later

API امن مخصوص اپلیکیشن اندروید VIP HOMEE Manager (ورود، توکن، سلامت، حالت فقط‌خواندنی، صفحه‌ی تنظیمات مدیر).
مستقل از ربات بله و افزونه‌ی VIP HOMEE Manager. به جدول‌های ووکامرس چیزی اضافه یا از آن‌ها تغییر نمی‌دهد.

== Changelog ==
= 0.2.6 =
* Separate variable-product price and stock update routes with matching permissions.
* Add WooCommerce thumbnail URLs and correct variation stock display when stock is inherited from the parent.
* Fix fully qualified WooCommerce variation synchronization call.

= 0.2.0 =
* مسیرهای فقط‌خواندنی فروشگاه: GET /dashboard/summary، GET /orders، GET /orders/{id} (نیازمند ووکامرس؛ سازگار با HPOS).
* کنترل دسترسی سمت سرور (dashboard.view / dashboard.financials / orders.view / customers.view)، اعتبارسنجی ورودی، کش کوتاه‌مدت با ابطال خودکار هنگام تغییر سفارش.
* هیچ مسیر نوشتن/ویرایش/حذف سفارش اضافه نشده است.

= 0.1.1 =
* پاکسازی کدهای مرده‌ی نسخه‌ی قبلی (بدون تغییر رفتار ورود/توکن/دسترسی).
* قفل فقط‌خواندنی به‌صورت خودکار روی هر مسیر نوشتنی اعمال می‌شود (Routes::add + WritePolicy).
* صفحه‌ی «تنظیمات > VIP HOMEE Bridge» اصلاح و فعال شد (کلید اضطراری و ابطال نشست‌ها، با ثبت در لاگ ممیزی).
