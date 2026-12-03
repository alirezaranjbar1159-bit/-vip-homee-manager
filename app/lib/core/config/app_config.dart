/// Build-time configuration (no server URL can be typed into the app: safer against phishing).
///
/// flutter build apk --release \
///   --dart-define=VIPB_ENV=staging \
///   --dart-define=VIPB_BASE_URL=https://staging.example.com
class AppConfig {
  static const String env = String.fromEnvironment('VIPB_ENV', defaultValue: 'staging');
  static const String baseUrl = String.fromEnvironment('VIPB_BASE_URL', defaultValue: '');

  static bool get isStaging => env != 'production';
  static bool get isConfigured => baseUrl.startsWith('https://');

  static String get apiRoot {
    final trimmed = baseUrl.replaceAll(RegExp(r'/+$'), '');
    return '$trimmed/wp-json/vipmanager/v1';
  }
}
