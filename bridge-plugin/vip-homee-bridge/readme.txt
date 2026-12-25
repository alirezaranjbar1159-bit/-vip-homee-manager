=== VIP HOMEE Bridge ===
Requires at least: 5.8
Requires PHP: 7.4
Stable tag: 0.2.9
License: GPLv2 or later

API امن مخصوص اپلیکیشن اندروید VIP HOMEE Manager (ورود، توکن، سلامت، حالت فقط‌خواندنی، صفحه‌ی تنظیمات مدیر).
مستقل از ربات بله و افزونه‌ی VIP HOMEE Manager. به جدول‌های ووکامرس چیزی اضافه یا از آن‌ها تغییر نمی‌دهد.

== Changelog ==
= 0.2.9 =
* Add a persistent, read-only in-app notification feed for new and cancelled WooCommerce orders.
* Keep notification records free of customer contact details and deduplicate each event per order.

= 0.2.7 =
* Add a unique manual office code to each product and search the catalogue by that code.
* Allow authorized managers to set, update, or clear the office code from product details.

= 0.2.6 =
* Add WooCommerce thumbnail URLs for product list images.
* Report inherited variation stock accurately and include every variation in management lists.
* Keep variation price and stock endpoints independent.

= 0.2.4 =
* Include registered customer and subscriber accounts in the customer directory.
* Restrict customer account deletion to the configured owner WordPress user ID.
* Show a prominent completed-order warning and require server-side confirmation before deletion.
* Preserve WooCommerce order records; deleting a WordPress user can detach the order's customer account link.

= 0.2.3 =
* انتخاب تنوع‌های محصول متغیر بر اساس ویژگی‌ها با قیمت و موجودی همان تنوع.
* امکان ثبت فروش کالای ناموجود با تأیید صریح در اپ و ثبت یادداشت خصوصی و لاگ ممیزی.
* رفع خطای تحلیل کد Flutter در صفحه فروش حضوری.

= 0.2.2 =
* فروش حضوری سه‌مرحله‌ای با فهرست صفحه‌بندی‌شده محصولات و پرداخت کارت‌خوان یا کارت‌به‌کارت.
* مدیریت فروشندگان: حذف امن حساب و گزینه مدیر داخلی بدون دسترسی مدیریت فروشندگان.
* ثبت یادداشت دقیق افزایش یا کاهش موجودی هر محصول پس از لغو سفارش.

= 0.2.1 =
* مسیرهای مدیریت فروشندگان و ثبت فروش حضوری/تلفنی در بسته‌ی نصب تازه؛ اصلاح دسترسی مدیر به فروش حضوری در اپ.
* نسخه‌ی افزونه برای تشخیص نصب به‌روزرسانی‌شده افزایش یافت.

= 0.2.0 =
* مسیرهای فقط‌خواندنی فروشگاه: GET /dashboard/summary، GET /orders، GET /orders/{id} (نیازمند ووکامرس؛ سازگار با HPOS).
* کنترل دسترسی سمت سرور (dashboard.view / dashboard.financials / orders.view / customers.view)، اعتبارسنجی ورودی، کش کوتاه‌مدت با ابطال خودکار هنگام تغییر سفارش.
* هیچ مسیر نوشتن/ویرایش/حذف سفارش اضافه نشده است.

= 0.1.1 =
* پاکسازی کدهای مرده‌ی نسخه‌ی قبلی (بدون تغییر رفتار ورود/توکن/دسترسی).
* قفل فقط‌خواندنی به‌صورت خودکار روی هر مسیر نوشتنی اعمال می‌شود (Routes::add + WritePolicy).
* صفحه‌ی «تنظیمات > VIP HOMEE Bridge» اصلاح و فعال شد (کلید اضطراری و ابطال نشست‌ها، با ثبت در لاگ ممیزی).
