import 'dart:math';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';

/// Persistent, secure storage for the refresh token and the device id.
/// The access token is NEVER persisted (memory only).
abstract class TokenStore {
  Future<String?> readRefreshToken();
  Future<void> writeRefreshToken(String token);
  Future<void> clearRefreshToken();
  Future<String> deviceId();
}

class SecureTokenStore implements TokenStore {
  SecureTokenStore([FlutterSecureStorage? storage])
      : _s = storage ?? const FlutterSecureStorage(aOptions: AndroidOptions(encryptedSharedPreferences: true));

  final FlutterSecureStorage _s;
  static const _kRefresh = 'vipb_refresh_token';
  static const _kDevice = 'vipb_device_id';

  @override
  Future<String?> readRefreshToken() => _s.read(key: _kRefresh);

  @override
  Future<void> writeRefreshToken(String token) => _s.write(key: _kRefresh, value: token);

  @override
  Future<void> clearRefreshToken() => _s.delete(key: _kRefresh);

  @override
  Future<String> deviceId() async {
    final existing = await _s.read(key: _kDevice);
    if (existing != null && existing.length >= 16) return existing;
    final r = Random.secure();
    String part() => List.generate(8, (_) => r.nextInt(16).toRadixString(16)).join();
    final id = '${part()}-${part()}-${part()}-${part()}';
    await _s.write(key: _kDevice, value: id);
    return id;
  }
}
