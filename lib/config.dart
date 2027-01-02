import 'package:shared_preferences/shared_preferences.dart';

/// App configuration. The backend address is baked into the app
/// and is never shown in the UI or editable by users.
class AppConfig {
  AppConfig._(this.baseUrl);

  final String baseUrl;

  static const String _envUrl = String.fromEnvironment('API_BASE_URL',
      defaultValue: 'https://yutahost.duckdns.org');

  bool get hasBackend => baseUrl.trim().isNotEmpty;
  bool get isDemo => !hasBackend;

  static Future<AppConfig> load() async {
    // Migration: older versions let users save a custom server
    // address and an admin token on the phone. Both are removed
    // from the user app, so clear them and always use the
    // baked-in backend.
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('api_base_url');
    await prefs.remove('admin_token');
    return AppConfig._(_stripTrailingSlash(_envUrl.trim()));
  }

  static String _stripTrailingSlash(String url) =>
      url.endsWith('/') ? url.substring(0, url.length - 1) : url;
}
