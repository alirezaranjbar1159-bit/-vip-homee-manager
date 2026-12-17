import 'package:dio/dio.dart';

enum ApiErrorKind { network, timeout, unauthorized, forbidden, throttled, invalid, notFound, server, unknown }

class ApiError implements Exception {
  const ApiError({
    required this.kind,
    required this.code,
    required this.message,
    this.statusCode,
    this.retryAfterSeconds,
  });

  final ApiErrorKind kind;
  final String code;
  final String message;
  final int? statusCode;
  final int? retryAfterSeconds;

  /// True when the server was not reached or did not answer: the session must be kept.
  bool get isConnectivity => kind == ApiErrorKind.network || kind == ApiErrorKind.timeout;

  /// True when the server definitively rejected the credentials/session.
  bool get isAuthRejection => kind == ApiErrorKind.unauthorized || kind == ApiErrorKind.forbidden;

  factory ApiError.fromDio(DioException e) {
    final inner = e.error;
    if (inner is ApiError) return inner;

    final res = e.response;
    if (res != null) {
      final status = res.statusCode ?? 0;
      String code = 'bad_response';
      String message = '';
      int? retry;
      final data = res.data;
      if (data is Map) {
        code = (data['code'] ?? code).toString();
        message = (data['message'] ?? '').toString();
        final extra = data['data'];
        if (extra is Map && extra['retry_after'] is num) {
          retry = (extra['retry_after'] as num).toInt();
        }
      }
      return ApiError(
        kind: _kindForStatus(status, code),
        code: code,
        message: message,
        statusCode: status,
        retryAfterSeconds: retry,
      );
    }

    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.sendTimeout:
      case DioExceptionType.receiveTimeout:
        return const ApiError(kind: ApiErrorKind.timeout, code: 'timeout', message: 'timeout');
      case DioExceptionType.connectionError:
      case DioExceptionType.unknown:
        return const ApiError(kind: ApiErrorKind.network, code: 'network', message: 'network');
      default:
        return const ApiError(kind: ApiErrorKind.unknown, code: 'unknown', message: 'unknown');
    }
  }

  static ApiErrorKind _kindForStatus(int status, String code) {
    if (status == 401) return ApiErrorKind.unauthorized;
    if (status == 403) return ApiErrorKind.forbidden;
    if (status == 429) return ApiErrorKind.throttled;
    if (status == 404) return ApiErrorKind.notFound;
    if (status >= 500) return ApiErrorKind.server;
    if (status >= 400) return ApiErrorKind.invalid;
    return ApiErrorKind.unknown;
  }

  /// Persian, user-facing message. Never exposes server internals.
  String get userMessage {
    switch (code) {
      case 'vipb_invalid_credentials':
        return 'نام کاربری یا رمز عبور درست نیست.';
      case 'vipb_no_app_access':
        return 'این حساب به اپلیکیشن دسترسی ندارد. با مدیر فروشگاه تماس بگیرید.';
      case 'vipb_throttled':
        final minutes = ((retryAfterSeconds ?? 900) / 60).ceil();
        return 'تلاش‌های ناموفق زیاد بود. $minutes دقیقه‌ی دیگر دوباره امتحان کنید.';
      case 'vipb_insecure_transport':
        return 'اتصال امن (HTTPS) برقرار نیست.';
      case 'vipb_invalid_status':
        return 'وضعیت انتخاب‌شده معتبر نیست.';
      case 'vipb_invalid_price':
        return 'قیمت واردشده معتبر نیست.';
      case 'vipb_invalid_stock':
        return 'موجودی باید عدد صحیح و غیرمنفی باشد.';
      case 'vipb_variable_price_unsupported':
        return 'برای محصول متغیر باید قیمت هر تنوع جداگانه ویرایش شود.';
      case 'vipb_read_only':
        return 'سرور در حالت فقط‌خواندنی است و تغییرات پذیرفته نمی‌شود.';
      case 'rest_no_route':
        return 'افزونه‌ی Bridge روی سایت فعال نیست یا آدرس سرور اشتباه است.';
    }
    switch (kind) {
      case ApiErrorKind.network:
        return 'اتصال به سرور برقرار نشد. اینترنت خود را بررسی کنید.';
      case ApiErrorKind.timeout:
        return 'سرور دیر پاسخ داد. دوباره تلاش کنید.';
      case ApiErrorKind.notFound:
        return 'آدرس سرور یا افزونه‌ی Bridge درست تنظیم نشده است.';
      case ApiErrorKind.server:
        return 'خطای سرور. چند لحظه بعد دوباره تلاش کنید.';
      case ApiErrorKind.unauthorized:
        return 'نشست شما معتبر نیست. دوباره وارد شوید.';
      case ApiErrorKind.forbidden:
        return 'اجازه‌ی این کار را ندارید.';
      default:
        return 'خطای نامشخص رخ داد.';
    }
  }

  @override
  String toString() => 'ApiError($kind, $code, $statusCode)';
}
