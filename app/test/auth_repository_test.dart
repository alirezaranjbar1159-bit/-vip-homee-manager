import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:vip_homee_manager/core/network/api_error.dart';
import 'package:vip_homee_manager/core/storage/token_store.dart';
import 'package:vip_homee_manager/features/auth/data/auth_api.dart';
import 'package:vip_homee_manager/features/auth/data/auth_repository.dart';
import 'package:vip_homee_manager/features/auth/domain/session.dart';

class MemoryTokenStore implements TokenStore {
  String? refresh;
  @override
  Future<String?> readRefreshToken() async => refresh;
  @override
  Future<void> writeRefreshToken(String token) async => refresh = token;
  @override
  Future<void> clearRefreshToken() async => refresh = null;
  @override
  Future<String> deviceId() async => 'test-device-id-0001';
}

class FakeAuthApi implements AuthApi {
  int refreshCalls = 0;
  int successfulRefreshes = 0;
  int logoutAllCalls = 0;
  Object? refreshError; // ApiError to throw
  Completer<void>? gate; // lets a test hold the refresh in flight

  static AuthResult result(String refresh, {int ttl = 900}) => AuthResult(
        refreshToken: refresh,
        session: Session(
          accessToken: 'access-$refresh',
          accessExpiresAt: DateTime.now().add(Duration(seconds: ttl)),
          user: const AppUser(id: 1, displayName: 'A', role: 'manager', permissions: {'dashboard.view'}),
        ),
      );

  @override
  Future<AuthResult> login({required String username, required String password, required String deviceId, required String deviceName}) async => result('r1');

  @override
  Future<AuthResult> refresh({required String refreshToken, required String deviceId}) async {
    refreshCalls++;
    if (gate != null) await gate!.future;
    final err = refreshError;
    if (err != null) throw err;
    successfulRefreshes++;
    return result('r${successfulRefreshes + 1}');
  }

  @override
  Future<void> logout(String accessToken) async {}

  @override
  Future<void> logoutAll(String accessToken) async {
    logoutAllCalls++;
  }
}

const _unauthorized = ApiError(kind: ApiErrorKind.unauthorized, code: 'vipb_invalid_refresh', message: '', statusCode: 401);
const _offline = ApiError(kind: ApiErrorKind.network, code: 'network', message: 'n');

void main() {
  late FakeAuthApi api;
  late MemoryTokenStore store;
  late AuthRepository repo;

  setUp(() {
    api = FakeAuthApi();
    store = MemoryTokenStore();
    repo = AuthRepository(api, store);
  });

  test('login stores the refresh token and keeps the access token in memory', () async {
    final s = await repo.login('u', 'p');
    expect(store.refresh, 'r1');
    expect(repo.session?.accessToken, s.accessToken);
  });

  test('concurrent refresh calls share ONE request (single-flight)', () async {
    store.refresh = 'r1';
    api.gate = Completer<void>();
    final a = repo.refresh();
    final b = repo.refresh();
    final c = repo.refresh();
    api.gate!.complete();
    await Future.wait([a, b, c]);
    expect(api.refreshCalls, 1);
    expect(store.refresh, 'r2');
  });

  test('connection loss during refresh keeps the stored session (no logout)', () async {
    store.refresh = 'r1';
    api.refreshError = _offline;
    var lost = false;
    repo.onSessionLost = () => lost = true;
    await expectLater(repo.refresh(), throwsA(isA<ApiError>()));
    expect(store.refresh, 'r1');
    expect(lost, isFalse);
  });

  test('connection recovers: next refresh succeeds with the same stored token', () async {
    store.refresh = 'r1';
    api.refreshError = _offline;
    await expectLater(repo.refresh(), throwsA(isA<ApiError>()));
    api.refreshError = null;
    final s = await repo.refresh();
    expect(s, isNotNull);
    expect(store.refresh, 'r2');
  });

  test('server rejection clears credentials and signals session loss', () async {
    store.refresh = 'r1';
    api.refreshError = _unauthorized;
    var lost = false;
    repo.onSessionLost = () => lost = true;
    final s = await repo.refresh();
    expect(s, isNull);
    expect(store.refresh, isNull);
    expect(lost, isTrue);
  });

  test('restore returns null without a stored token and does not call the server', () async {
    expect(await repo.restore(), isNull);
    expect(api.refreshCalls, 0);
  });

  test('validAccessToken refreshes an expiring token', () async {
    await repo.login('u', 'p');
    final expiring = AuthRepository(api, store, clock: () => DateTime.now().add(const Duration(minutes: 20)));
    await expiring.login('u', 'p');
    final token = await expiring.validAccessToken();
    expect(api.refreshCalls, 1);
    expect(token, isNotNull);
  });

  test('logoutAll requires server confirmation', () async {
    await repo.login('u', 'p');
    await repo.logoutAll();
    expect(api.logoutAllCalls, 1);
    expect(store.refresh, isNull);
  });
}
