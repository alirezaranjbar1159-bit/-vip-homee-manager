import 'package:dio/dio.dart';

import '../../features/auth/data/auth_repository.dart';
import 'api_error.dart';

class AuthInterceptor extends Interceptor {
  AuthInterceptor(this._dio, this._repo);

  final Dio _dio;
  final AuthRepository _repo;

  @override
  Future<void> onRequest(RequestOptions options, RequestInterceptorHandler handler) async {
    try {
      final token = await _repo.validAccessToken();
      if (token != null) options.headers['Authorization'] = 'Bearer $token';
      handler.next(options);
    } on ApiError catch (e) {
      handler.reject(DioException(requestOptions: options, error: e, type: DioExceptionType.connectionError));
    }
  }

  @override
  Future<void> onError(DioException err, ErrorInterceptorHandler handler) async {
    final retried = err.requestOptions.extra['vipb_retried'] == true;
    if (err.response?.statusCode == 401 && !retried) {
      try {
        final session = await _repo.refresh();
        if (session != null) {
          final opts = err.requestOptions;
          opts.headers['Authorization'] = 'Bearer ${session.accessToken}';
          opts.extra['vipb_retried'] = true;
          final res = await _dio.fetch<dynamic>(opts);
          handler.resolve(res);
          return;
        }
      } on ApiError catch (e) {
        handler.next(DioException(requestOptions: err.requestOptions, error: e, type: DioExceptionType.connectionError));
        return;
      } on DioException catch (e) {
        handler.next(e);
        return;
      }
    }
    handler.next(err);
  }
}
