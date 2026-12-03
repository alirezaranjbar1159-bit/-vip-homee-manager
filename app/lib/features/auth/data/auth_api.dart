import 'package:dio/dio.dart';

import '../../../core/network/api_error.dart';
import '../domain/session.dart';

class AuthResult {
  const AuthResult({required this.refreshToken, required this.session});
  final String refreshToken;
  final Session session;
}

abstract class AuthApi {
  Future<AuthResult> login({required String username, required String password, required String deviceId, required String deviceName});
  Future<AuthResult> refresh({required String refreshToken, required String deviceId});
  Future<void> logout(String accessToken);
  Future<void> logoutAll(String accessToken);
}

class HttpAuthApi implements AuthApi {
  HttpAuthApi(this._dio);
  final Dio _dio; // plain Dio: no auth interceptor (avoids refresh loops)

  @override
  Future<AuthResult> login({required String username, required String password, required String deviceId, required String deviceName}) async {
    final res = await _call(() => _dio.post('/auth/login', data: {
          'username': username,
          'password': password,
          'device_id': deviceId,
          'device_name': deviceName,
        }));
    return _parse(res);
  }

  @override
  Future<AuthResult> refresh({required String refreshToken, required String deviceId}) async {
    final res = await _call(() => _dio.post('/auth/refresh', data: {
          'refresh_token': refreshToken,
          'device_id': deviceId,
        }));
    return _parse(res);
  }

  @override
  Future<void> logout(String accessToken) async {
    await _call(() => _dio.post('/auth/logout', options: _bearer(accessToken)));
  }

  @override
  Future<void> logoutAll(String accessToken) async {
    await _call(() => _dio.post('/auth/logout-all', options: _bearer(accessToken)));
  }

  Options _bearer(String t) => Options(headers: {'Authorization': 'Bearer $t'});

  Future<Response<dynamic>> _call(Future<Response<dynamic>> Function() run) async {
    try {
      final res = await run();
      final status = res.statusCode ?? 0;
      if (status >= 200 && status < 300) return res;
      throw DioException.badResponse(statusCode: status, requestOptions: res.requestOptions, response: res);
    } on DioException catch (e) {
      throw ApiError.fromDio(e);
    }
  }

  AuthResult _parse(Response<dynamic> res) {
    final d = res.data;
    if (d is! Map) {
      throw const ApiError(kind: ApiErrorKind.unknown, code: 'bad_response', message: 'unexpected response');
    }
    try {
      final expiresIn = (d['access_expires_in'] as num).toInt();
      return AuthResult(
        refreshToken: d['refresh_token'] as String,
        session: Session(
          accessToken: d['access_token'] as String,
          // Relative expiry: robust against a wrong phone clock.
          accessExpiresAt: DateTime.now().add(Duration(seconds: expiresIn)),
          user: AppUser.fromJson(Map<String, dynamic>.from(d['user'] as Map)),
        ),
      );
    } catch (_) {
      throw const ApiError(kind: ApiErrorKind.unknown, code: 'bad_response', message: 'unexpected response');
    }
  }
}
