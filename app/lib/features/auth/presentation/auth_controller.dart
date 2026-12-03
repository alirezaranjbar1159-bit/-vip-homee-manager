import 'package:dio/dio.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/network/api_error.dart';
import '../../../core/network/auth_interceptor.dart';
import '../../../core/network/dio_factory.dart';
import '../../../core/storage/token_store.dart';
import '../data/auth_api.dart';
import '../data/auth_repository.dart';
import '../domain/session.dart';

sealed class AuthState {
  const AuthState();
}

class AuthLoading extends AuthState {
  const AuthLoading();
}

class Unauthenticated extends AuthState {
  const Unauthenticated({this.message});
  final String? message;
}

class Authenticated extends AuthState {
  const Authenticated(this.session);
  final Session session;
}

/// Session exists on the device, but the server could not be reached to confirm it.
class Offline extends AuthState {
  const Offline(this.error);
  final ApiError error;
}

final tokenStoreProvider = Provider<TokenStore>((ref) => SecureTokenStore());

final _publicDioProvider = Provider<Dio>((ref) => buildDio());

final authRepositoryProvider = Provider<AuthRepository>((ref) {
  return AuthRepository(HttpAuthApi(ref.watch(_publicDioProvider)), ref.watch(tokenStoreProvider));
});

/// Dio for authenticated calls (adds the token, refreshes it, retries once on 401).
final authedDioProvider = Provider<Dio>((ref) {
  final dio = buildDio();
  dio.interceptors.add(AuthInterceptor(dio, ref.watch(authRepositoryProvider)));
  return dio;
});

final authControllerProvider = NotifierProvider<AuthController, AuthState>(AuthController.new);

class AuthController extends Notifier<AuthState> {
  AuthRepository get _repo => ref.read(authRepositoryProvider);

  @override
  AuthState build() {
    _repo.onSessionLost = () => state = const Unauthenticated(message: 'نشست شما پایان یافته است. دوباره وارد شوید.');
    Future.microtask(restore);
    return const AuthLoading();
  }

  Future<void> restore() async {
    state = const AuthLoading();
    try {
      final session = await _repo.restore();
      state = session == null ? const Unauthenticated() : Authenticated(session);
    } on ApiError catch (e) {
      state = Offline(e);
    }
  }

  /// Throws [ApiError]; the login page shows [ApiError.userMessage].
  Future<void> login(String username, String password) async {
    final session = await _repo.login(username, password);
    state = Authenticated(session);
  }

  Future<void> logout() async {
    await _repo.logout();
    state = const Unauthenticated();
  }

  /// Throws [ApiError] if the server could not confirm.
  Future<void> logoutAll() async {
    await _repo.logoutAll();
    state = const Unauthenticated();
  }
}
