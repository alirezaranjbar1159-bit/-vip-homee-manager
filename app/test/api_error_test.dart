import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/network/api_error.dart';

DioException _http(int status, Object? body) {
  final ro = RequestOptions(path: '/x');
  return DioException(requestOptions: ro, response: Response(requestOptions: ro, statusCode: status, data: body));
}

void main() {
  test('401 with WP error body maps to unauthorized + code', () {
    final e = ApiError.fromDio(_http(401, {'code': 'vipb_invalid_credentials', 'message': 'x', 'data': {'status': 401}}));
    expect(e.kind, ApiErrorKind.unauthorized);
    expect(e.code, 'vipb_invalid_credentials');
    expect(e.isAuthRejection, isTrue);
    expect(e.userMessage, contains('رمز عبور'));
  });

  test('429 carries retry_after', () {
    final e = ApiError.fromDio(_http(429, {'code': 'vipb_throttled', 'message': 'x', 'data': {'status': 429, 'retry_after': 600}}));
    expect(e.kind, ApiErrorKind.throttled);
    expect(e.retryAfterSeconds, 600);
    expect(e.userMessage, contains('10'));
  });

  test('HTML / non-JSON error body does not crash', () {
    final e = ApiError.fromDio(_http(503, '<html>maintenance</html>'));
    expect(e.kind, ApiErrorKind.server);
    expect(e.code, 'bad_response');
    expect(e.isAuthRejection, isFalse);
  });

  test('connection error is connectivity, not auth rejection', () {
    final e = ApiError.fromDio(DioException(requestOptions: RequestOptions(path: '/x'), type: DioExceptionType.connectionError));
    expect(e.isConnectivity, isTrue);
    expect(e.isAuthRejection, isFalse);
  });

  test('timeout is connectivity', () {
    final e = ApiError.fromDio(DioException(requestOptions: RequestOptions(path: '/x'), type: DioExceptionType.receiveTimeout));
    expect(e.kind, ApiErrorKind.timeout);
    expect(e.isConnectivity, isTrue);
  });

  test('wrapped ApiError is unwrapped', () {
    const inner = ApiError(kind: ApiErrorKind.network, code: 'network', message: 'n');
    final e = ApiError.fromDio(DioException(requestOptions: RequestOptions(path: '/x'), error: inner));
    expect(identical(e, inner), isTrue);
  });
}
