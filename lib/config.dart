import 'package:shared_preferences/shared_preferences.dart';

/// App configuration.
///
/// Backend base URL resolution order:
/// 1. Value saved in-app (Settings -> Server URL)
/// 2. Compile-time: --dart-define=API_BASE_URL=https://api.example.com
/// 3. Empty  -> DEMO mode. Demo mode never fakes a successful
///    payment, upload, or bot action; those show "Server not connected".
class AppConfig {
  AppConfig._(this.baseUrl);

  final String baseUrl;

  static const String _prefKey = 'api_base_url';
  static const String _envUrl = String.fromEnvironment('API_BASE_URL',
      defaultValue: 'https://yutahost.duckdns.org');

  bool get hasBackend => baseUrl.trim().isNotEmpty;
  bool get isDemo => !hasBackend;

  static Future<AppConfig> load() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_prefKey) ?? '';
    final url = saved.trim().isNotEmpty ? saved.trim() : _envUrl.trim();
    return AppConfig._(_stripTrailingSlash(url));
  }

  Future<AppConfig> saveBaseUrl(String url) async {
    final clean = _stripTrailingSlash(url.trim());
    final prefs = await SharedPreferences.getInstance();
    if (clean.isEmpty) {
      await prefs.remove(_prefKey);
    } else {
      await prefs.setString(_prefKey, clean);
    }
    return AppConfig._(clean);
  }

  static String _stripTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}
