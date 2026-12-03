import 'dart:async';

import '../../../core/network/api_error.dart';
import '../../../core/storage/token_store.dart';
import '../domain/session.dart';
import 'auth_api.dart';

class AuthRepository {
  AuthRepository(this._api, this._store, {DateTime Function()? clock}) : _now = clock ?? DateTime.now;

  final AuthApi _api;
  final TokenStore _store;
  final DateTime Function() _now;

  Session? _session;
  Completer<Session?>? _refreshing;

  /// Called when the server definitively rejected the session (not on connectivity problems).
  void Function()? onSessionLost;

  Session? get session => _session;

  Future<Session> login(String username, String password) async {
    final res = await _api.login(
      username: username,
      password: password,
      deviceId: await _store.deviceId(),
      deviceName: 'Android',
    );
    await _store.writeRefreshToken(res.refreshToken);
    _session = res.session;
    return res.session;
  }

  /// Returns null when there is no stored session. Throws [ApiError] on connectivity problems
  /// (the stored session is kept so the user can simply retry).
  Future<Session?> restore() async {
    if (await _store.readRefreshToken() == null) return null;
    return refresh();
  }

  /// Single-flight: concurrent callers share one refresh request.
  Future<Session?> refresh() {
    final inflight = _refreshing;
    if (inflight != null) return inflight.future;

    final completer = Completer<Session?>();
    _refreshing = completer;
    () async {
      try {
        final token = await _store.readRefreshToken();
        if (token == null) {
          completer.complete(null);
          return;
        }
        final res = await _api.refresh(refreshToken: token, deviceId: await _store.deviceId());
        await _store.writeRefreshToken(res.refreshToken);
        _session = res.session;
        completer.complete(res.session);
      } on ApiError catch (e) {
        if (e.isAuthRejection) {
          await _store.clearRefreshToken();
          _session = null;
          completer.complete(null);
          onSessionLost?.call();
        } else {
          completer.completeError(e); // connectivity / server error: keep the session
        }
      } catch (_) {
        completer.completeError(const ApiError(kind: ApiErrorKind.unknown, code: 'unknown', message: 'unknown'));
      } finally {
        _refreshing = null;
      }
    }();
    return completer.future;
  }

  /// Valid access token, refreshing first when it is (about to be) expired.
  Future<String?> validAccessToken() async {
    final s = _session;
    if (s == null) return null;
    if (s.isExpiring(_now())) {
      final refreshed = await refresh();
      return refreshed?.accessToken;
    }
    return s.accessToken;
  }

  /// Best effort on the server; local credentials are always cleared.
  Future<void> logout() async {
    final token = _session?.accessToken;
    _session = null;
    try {
      if (token != null) await _api.logout(token);
    } on ApiError {
      // server unreachable: local sign-out still happens; the server session expires on its own
    } finally {
      await _store.clearRefreshToken();
    }
  }

  /// Requires the server to confirm (otherwise the user would think other devices are signed out).
  Future<void> logoutAll() async {
    final token = await validAccessToken();
    if (token == null) {
      throw const ApiError(kind: ApiErrorKind.unauthorized, code: 'no_session', message: 'no session');
    }
    await _api.logoutAll(token);
    _session = null;
    await _store.clearRefreshToken();
  }
}
