import 'dart:async';
import 'dart:typed_data';
import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'config.dart';
import 'models.dart';

/// Thrown when an action needs the backend but none is configured.
/// UI shows this as a clear "Server not connected" state.
/// Demo mode NEVER returns a fake success for payment/upload/bot actions.
class ServerNotConnected implements Exception {
  const ServerNotConnected();
  @override
  String toString() =>
      'Server not connected. Check your connection and try again.';
}

class ApiException implements Exception {
  const ApiException(this.message, [this.statusCode]);
  final String message;
  final int? statusCode;
  @override
  String toString() => message;
}

/// Backend API client. Full contract is in README.md.
///
/// The app never calls SupportKori directly and holds no secrets:
/// it asks OUR backend to create an order, opens the returned
/// payment URL, and polls order status. The backend webhook
/// (signature-verified) is the only source of truth for "paid".
class ApiClient {
  ApiClient(this.config);

  final AppConfig config;
  String? _token;

  static const String _tokenKey = 'auth_token';
  static const Duration _timeout = Duration(seconds: 20);

  bool get hasBackend => config.hasBackend;

  String? get token => _token;

  /// WebSocket URI for [path] on the same backend (http->ws,
  /// https->wss), with the JWT as ?token= because
  /// web_socket_channel cannot set an Authorization header on all
  /// platforms. WSS/HTTPS only for real users.
  Uri wsUri(String path) {
    final base = Uri.parse(config.baseUrl);
    return base.replace(
      scheme: base.scheme == 'https' ? 'wss' : 'ws',
      path: path,
      queryParameters: {
        if (_token != null && _token!.isNotEmpty) 'token': _token!,
      },
    );
  }

  void _requireBackend() {
    if (!hasBackend) throw const ServerNotConnected();
  }

  Future<void> loadToken() async {
    final prefs = await SharedPreferences.getInstance();
    _token = prefs.getString(_tokenKey);
  }

  Future<void> _saveToken(String? token) async {
    _token = token;
    final prefs = await SharedPreferences.getInstance();
    if (token == null || token.isEmpty) {
      await prefs.remove(_tokenKey);
    } else {
      await prefs.setString(_tokenKey, token);
    }
  }

  Future<void> logout() => _saveToken(null);

  /// Replace the stored token (after change-password the backend
  /// revokes the old one and returns a fresh token).
  Future<void> setToken(String token) => _saveToken(token);

  Map<String, String> get _headers => {
        'Content-Type': 'application/json',
        'Accept': 'application/json',
        if (_token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
      };

  Uri _uri(String path) => Uri.parse('${config.baseUrl}$path');

  dynamic _decode(http.Response res) {
    dynamic body;
    try {
      body = res.body.isEmpty ? null : jsonDecode(res.body);
    } catch (_) {
      body = null;
    }
    if (res.statusCode >= 200 && res.statusCode < 300) return body;
    // Backend errors arrive as {"message": ...} on most routes and
    // FastAPI-style {"detail": ...} on others; surface either so
    // messages like the missing-startup-file 400 are never hidden
    // behind a generic "Server error".
    final raw = body is Map ? (body['message'] ?? body['detail']) : null;
    final msg = (raw is String && raw.isNotEmpty)
        ? raw
        : 'Server error (${res.statusCode}). Try again.';
    throw ApiException(msg, res.statusCode);
  }

  Future<dynamic> _get(String path) async {
    _requireBackend();
    try {
      return _decode(
          await http.get(_uri(path), headers: _headers).timeout(_timeout));
    } on TimeoutException {
      throw const ApiException('Server took too long. Check connection.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Cannot reach server. Check your connection and try again.');
    }
  }

  Future<dynamic> _post(String path, [Map<String, dynamic>? data]) async {
    _requireBackend();
    try {
      return _decode(await http
          .post(_uri(path),
              headers: _headers, body: jsonEncode(data ?? const {}))
          .timeout(_timeout));
    } on TimeoutException {
      throw const ApiException('Server took too long. Check connection.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Cannot reach server. Check your connection and try again.');
    }
  }

  Future<dynamic> _send(String method, String path,
      [Map<String, dynamic>? data]) async {
    _requireBackend();
    try {
      final req = http.Request(method, _uri(path))
        ..headers.addAll(_headers)
        ..body = jsonEncode(data ?? const {});
      final streamed = await req.send().timeout(_timeout);
      return _decode(await http.Response.fromStream(streamed));
    } on TimeoutException {
      throw const ApiException('Server took too long. Check connection.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Cannot reach server. Check your connection and try again.');
    }
  }

  /// Generic JSON calls for feature screens. Returns decoded body.
  Future<Map<String, dynamic>> getJson(String path) async {
    final body = await _get(path);
    return body is Map<String, dynamic> ? body : {'data': body};
  }

  Future<Map<String, dynamic>> postJson(String path,
      [Map<String, dynamic>? data]) async {
    final body = await _post(path, data);
    return body is Map<String, dynamic> ? body : {'data': body};
  }

  Future<Map<String, dynamic>> putJson(String path,
      Map<String, dynamic> data) async {
    final body = await _send('PUT', path, data);
    return body is Map<String, dynamic> ? body : {'data': body};
  }

  Future<Map<String, dynamic>> deleteJson(String path) async {
    final body = await _send('DELETE', path);
    return body is Map<String, dynamic> ? body : {'data': body};
  }

  /// Download raw bytes (backup zip, file, logs, receipt).
  Future<Uint8List> downloadBytes(String path,
      {Map<String, dynamic>? postData}) async {
    _requireBackend();
    try {
      final http.Response res;
      if (postData != null) {
        res = await http
            .post(_uri(path), headers: _headers, body: jsonEncode(postData))
            .timeout(const Duration(minutes: 2));
      } else {
        res = await http
            .get(_uri(path), headers: _headers)
            .timeout(const Duration(minutes: 2));
      }
      if (res.statusCode >= 200 && res.statusCode < 300) {
        return res.bodyBytes;
      }
      _decode(res); // throws ApiException with server message
      throw const ApiException('Download failed.');
    } on TimeoutException {
      throw const ApiException('Download timed out.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Download failed. Cannot reach server.');
    }
  }

  /// Multipart upload of several files under field name [field].
  Future<Map<String, dynamic>> uploadFiles(
    String path, {
    required List<({String path, String name})> files,
    String field = 'files',
    Map<String, String> fields = const {},
  }) async {
    _requireBackend();
    final req = http.MultipartRequest('POST', _uri(path))
      ..headers.addAll({
        'Accept': 'application/json',
        if (_token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
      })
      ..fields.addAll(fields);
    for (final f in files) {
      req.files.add(await http.MultipartFile.fromPath(field, f.path,
          filename: f.name));
    }
    try {
      final streamed = await req.send().timeout(const Duration(minutes: 2));
      final body = _decode(await http.Response.fromStream(streamed));
      return body is Map<String, dynamic> ? body : {'data': body};
    } on TimeoutException {
      throw const ApiException('Upload timed out. Check connection.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Upload failed. Cannot reach server.');
    }
  }

  // ---- Auth -------------------------------------------------------------
  Future<UserInfo> login(String email, String password) async {
    final body = await _post('/api/auth/login', {
      'email': email,
      'password': password,
    }) as Map<String, dynamic>;
    await _saveToken(body['token'] as String?);
    return UserInfo.fromJson(
        (body['user'] as Map<String, dynamic>?) ?? body);
  }

  Future<UserInfo> register(String name, String email, String password,
      {String referralCode = ''}) async {
    final body = await _post('/api/auth/register', {
      'name': name,
      'email': email,
      'password': password,
      if (referralCode.trim().isNotEmpty)
        'referral_code': referralCode.trim(),
    }) as Map<String, dynamic>;
    await _saveToken(body['token'] as String?);
    return UserInfo.fromJson(
        (body['user'] as Map<String, dynamic>?) ?? body);
  }

  Future<UserInfo> me() async {
    final body = await _get('/api/me') as Map<String, dynamic>;
    return UserInfo.fromJson(
        (body['user'] as Map<String, dynamic>?) ?? body);
  }

  // ---- Bots -------------------------------------------------------------
  Future<List<BotInfo>> listBots() async {
    final body = await _get('/api/bots');
    final list = body is List ? body : (body['bots'] as List? ?? const []);
    return list
        .whereType<Map<String, dynamic>>()
        .map(BotInfo.fromJson)
        .toList();
  }

  /// Multipart upload: .py or .zip file + name + env vars (KEY=VALUE lines).
  Future<BotInfo> uploadBot({
    required String name,
    required String filePath,
    required String fileName,
    required String planId,
    required Map<String, String> env,
    String startupFile = '',
  }) async {
    _requireBackend();
    final req = http.MultipartRequest('POST', _uri('/api/bots'))
      ..headers.addAll({
        'Accept': 'application/json',
        if (_token != null && _token!.isNotEmpty)
          'Authorization': 'Bearer $_token',
      })
      ..fields['name'] = name
      ..fields['plan_id'] = planId
      ..fields['env'] = jsonEncode(env)
      ..fields['startup_file'] = startupFile
      ..files.add(await http.MultipartFile.fromPath('file', filePath,
          filename: fileName));
    try {
      final streamed = await req.send().timeout(const Duration(minutes: 2));
      final body = _decode(await http.Response.fromStream(streamed));
      final map = body as Map<String, dynamic>;
      return BotInfo.fromJson(
          (map['bot'] as Map<String, dynamic>?) ?? map);
    } on TimeoutException {
      throw const ApiException('Upload timed out. Check connection.');
    } on ApiException {
      rethrow;
    } catch (_) {
      throw const ApiException('Upload failed. Cannot reach server.');
    }
  }

  /// Create an empty server (Pterodactyl style): name only, runs on
  /// the account's active plan, starts stopped with startup
  /// main.py. The user then uploads files in the Files tab.
  /// Throws [ApiException] 402 when there is no active plan.
  Future<BotInfo> createEmptyBot(
    String name, {
    String category = 'bot',
    String egg = 'python_bot',
  }) async {
    final body = await postJson('/api/bots/create-empty', {
      'name': name,
      'category': category,
      'egg': egg,
    });
    final bot = body['bot'];
    return BotInfo.fromJson(
        bot is Map<String, dynamic> ? bot : body);
  }

  // ---- Websites (PHP/Laravel web hosting) ---------------------------
  Future<List<BotInfo>> listWebsites() async {
    final body = await _get('/api/websites');
    final list =
        body is List ? body : (body['websites'] as List? ?? const []);
    return list
        .whereType<Map<String, dynamic>>()
        .map(BotInfo.fromJson)
        .toList();
  }

  /// Create a website by name only, on the account's active plan.
  /// Returns the website plus the backend proxy setup message.
  Future<({BotInfo site, String proxyMessage})> createWebsite(
      String name) async {
    final body = await postJson('/api/websites/create', {'name': name});
    final site = body['website'];
    return (
      site: BotInfo.fromJson(
          site is Map<String, dynamic> ? site : body),
      proxyMessage: '${body['proxy_message'] ?? ''}',
    );
  }

  Future<void> websiteAction(String siteId, String action) async {
    await _post('/api/websites/$siteId/$action');
  }

  /// Enable/disable the Flask/FastAPI web port for a bot.
  /// POST /api/bots/{id}/web-port {"enabled":bool,"container_port":int}
  /// Returns the decoded body: either {"bot": {...}} or the bot /
  /// web-port fields flat, depending on the backend build.
  Future<Map<String, dynamic>> setBotWebPort(
    String botId, {
    required bool enabled,
    required int containerPort,
  }) {
    return postJson('/api/bots/$botId/web-port', {
      'enabled': enabled,
      'container_port': containerPort,
    });
  }

  Future<void> botAction(String botId, String action) async {
    // action: start | stop | restart
    await _post('/api/bots/$botId/$action');
  }

  Future<String> botLogs(String botId) async {
    final body = await _get('/api/bots/$botId/logs');
    if (body is Map && body['logs'] != null) return '${body['logs']}';
    return '$body';
  }

  // ---- Email verification -------------------------------------------------
  /// Send (or resend) the 6-digit verification code to the
  /// account email. POST /api/auth/email/send-code {}
  Future<Map<String, dynamic>> sendEmailCode() {
    return postJson('/api/auth/email/send-code');
  }

  /// Verify the 6-digit code. Returns the updated user.
  /// POST /api/auth/email/verify {code} -> {user}
  Future<UserInfo> verifyEmail(String code) async {
    final body = await postJson('/api/auth/email/verify', {
      'code': code.trim(),
    });
    final user = body['user'];
    return UserInfo.fromJson(
        user is Map<String, dynamic> ? user : body);
  }

  /// Change the account email. The new address starts unverified.
  /// POST /api/auth/email/change {email}
  /// Returns the updated user when the backend sends one.
  Future<UserInfo?> changeEmail(String email) async {
    final body = await postJson('/api/auth/email/change', {
      'email': email.trim(),
    });
    final user = body['user'];
    return user is Map<String, dynamic> ? UserInfo.fromJson(user) : null;
  }

  /// Email notifications on/off.
  /// PUT /api/account/email-notifications {enabled}
  /// Returns the updated user when the backend sends one.
  Future<UserInfo?> setEmailNotifications(bool enabled) async {
    final body = await putJson('/api/account/email-notifications', {
      'enabled': enabled,
    });
    final user = body['user'];
    return user is Map<String, dynamic> ? UserInfo.fromJson(user) : null;
  }

  // ---- Server purchase ----------------------------------------------------
  /// Buy a NEW server on [planId] in [category] ('bot' |
  /// 'flask_api') with runtime [egg] ('python_bot' | 'flask' |
  /// 'fastapi'), paid from wallet ('wallet') or through the
  /// gateway ('online'). The backend sets the real price from
  /// the plan id and applies [couponCode]; the app never sends a
  /// price.
  ///
  /// Wallet success: {ok, bot, balance, order_id, status:'paid'}.
  /// Wallet with not enough balance: 402 with a message.
  /// Online: {order_id, payment_url, amount, discount,
  /// status:'pending'}; a fully discounted order can come back
  /// amount 0 / status 'paid' with the server already created.
  /// Unverified account while email is configured: 403.
  /// POST /api/servers/purchase
  Future<PurchaseResult> purchaseServer({
    required String planId,
    required String category,
    required String egg,
    required String name,
    String couponCode = '',
    required String payWith,
  }) async {
    final body = await postJson('/api/servers/purchase', {
      'plan_id': planId,
      'category': category,
      'egg': egg,
      'name': name,
      'coupon_code': couponCode.trim(),
      'pay_with': payWith,
    });
    return PurchaseResult.fromJson(body);
  }

  // ---- Orders / payment ---------------------------------------------------
  /// Ask OUR backend to create an order. For a plan, only [planId] is
  /// sent and the backend sets the price. For wallet top-up, [amountBdt]
  /// is the user-chosen amount (backend validates min/max).
  /// Returns order id + payment URL to open in the in-app WebView.
  Future<OrderInfo> createOrder({
    String? planId,
    int? amountBdt,
    String? purpose,
    String? couponCode,
    String? botId,
  }) async {
    final body = await _post('/api/orders', {
      if (planId != null) 'plan_id': planId,
      if (amountBdt != null) 'amount': amountBdt,
      'purpose': purpose ?? (planId != null ? 'plan' : 'wallet_topup'),
      if (couponCode != null && couponCode.trim().isNotEmpty)
        'coupon_code': couponCode.trim(),
      if (botId != null) 'bot_id': botId,
    }) as Map<String, dynamic>;
    final order = OrderInfo.fromJson(
        (body['order'] as Map<String, dynamic>?) ?? body);
    // A 100% coupon order comes back already paid with no payment URL.
    if (order.id.isEmpty ||
        (!order.isPaid && (order.paymentUrl ?? '').isEmpty)) {
      throw const ApiException(
          'Server did not return a payment link. Try again.');
    }
    return order;
  }

  Future<OrderInfo> orderStatus(String orderId) async {
    final body = await _get('/api/orders/$orderId') as Map<String, dynamic>;
    return OrderInfo.fromJson(
        (body['order'] as Map<String, dynamic>?) ?? body);
  }

  // ---- Notifications ------------------------------------------------------
  // Every method degrades safely on an older backend without these
  // routes (404 -> empty / 0 / false, never a crash), so the bell
  // and badge simply stay quiet until the backend ships them.
  bool _isNotFound(Object e) => e is ApiException && e.statusCode == 404;

  /// GET /api/notifications?limit=50&offset=0
  /// -> {notifications: [...], unread_count}
  Future<({List<AppNotification> items, int unreadCount})>
      listNotifications({int limit = 50, int offset = 0}) async {
    try {
      final body = await _get('/api/notifications?limit=$limit&offset=$offset');
      final map = body is Map<String, dynamic> ? body : const {};
      final list = map['notifications'];
      return (
        items: list is List
            ? list
                .whereType<Map<String, dynamic>>()
                .map(AppNotification.fromJson)
                .toList()
            : <AppNotification>[],
        unreadCount: (map['unread_count'] as num?)?.toInt() ?? 0,
      );
    } catch (e) {
      if (_isNotFound(e) || e is ServerNotConnected) {
        return (items: <AppNotification>[], unreadCount: 0);
      }
      rethrow;
    }
  }

  /// GET /api/notifications/unread-count -> {unread_count}
  /// Badge refresh must never crash the shell: any failure is 0
  /// only for 404/no-backend; other errors also return the safe
  /// default here because callers treat this as best-effort.
  Future<int> notificationUnreadCount() async {
    try {
      final body = await _get('/api/notifications/unread-count');
      final map = body is Map<String, dynamic> ? body : const {};
      return (map['unread_count'] as num?)?.toInt() ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// POST /api/notifications/{id}/read
  Future<bool> markNotificationRead(String id) async {
    try {
      await _post('/api/notifications/${Uri.encodeComponent(id)}/read');
      return true;
    } catch (e) {
      if (_isNotFound(e) || e is ServerNotConnected) return false;
      rethrow;
    }
  }

  /// POST /api/notifications/read-all
  Future<bool> markAllNotificationsRead() async {
    try {
      await _post('/api/notifications/read-all');
      return true;
    } catch (e) {
      if (_isNotFound(e) || e is ServerNotConnected) return false;
      rethrow;
    }
  }

  /// DELETE /api/notifications/{id}
  Future<bool> deleteNotification(String id) async {
    try {
      await _send('DELETE', '/api/notifications/${Uri.encodeComponent(id)}');
      return true;
    } catch (e) {
      if (_isNotFound(e) || e is ServerNotConnected) return false;
      rethrow;
    }
  }

  /// DELETE /api/notifications (clear all)
  Future<bool> clearNotifications() async {
    try {
      await _send('DELETE', '/api/notifications');
      return true;
    } catch (e) {
      if (_isNotFound(e) || e is ServerNotConnected) return false;
      rethrow;
    }
  }

  // ---- Push device registration -------------------------------------------
  /// POST /api/devices/register {token, platform}
  /// -> {ok, push_configured}. push_configured is false when the
  /// server has no Firebase service account yet; the token is
  /// still stored server-side for when it is configured.
  Future<({bool ok, bool pushConfigured})> registerDevice(String token,
      {String platform = 'android'}) async {
    try {
      final body = await _post('/api/devices/register', {
        'token': token,
        'platform': platform,
      });
      final map = body is Map<String, dynamic> ? body : const {};
      return (
        ok: map['ok'] != false,
        pushConfigured: map['push_configured'] == true,
      );
    } catch (_) {
      // Best-effort: an old backend (404) or a network blip must
      // never break login. Next login / token refresh retries.
      return (ok: false, pushConfigured: false);
    }
  }

  /// POST /api/devices/unregister {token}
  Future<bool> unregisterDevice(String token) async {
    try {
      await _post('/api/devices/unregister', {'token': token});
      return true;
    } catch (_) {
      return false;
    }
  }
}

/// Result of POST /api/servers/purchase. Wallet purchases (and
/// fully discounted online ones) come back already paid with the
/// created [bot]; online purchases come back pending with a
/// [paymentUrl] to open in the payment WebView, after which the
/// order status is polled like every other payment.
class PurchaseResult {
  const PurchaseResult({
    required this.status,
    this.orderId = '',
    this.paymentUrl,
    this.amountBdt,
    this.discountBdt,
    this.balanceBdt,
    this.bot,
  });

  /// 'paid' | 'pending' | other backend order status.
  final String status;
  final String orderId;
  final String? paymentUrl;
  final num? amountBdt;
  final num? discountBdt;

  /// Wallet balance after a wallet purchase, when sent.
  final num? balanceBdt;

  /// The created server, when the backend returns it.
  final BotInfo? bot;

  bool get isPaid => status == 'paid';

  factory PurchaseResult.fromJson(Map<String, dynamic> j) {
    final bot = j['bot'];
    final url = (j['payment_url'] ?? j['checkout_url']) as String?;
    return PurchaseResult(
      status: '${j['status'] ?? 'pending'}',
      orderId: '${j['order_id'] ?? j['id'] ?? ''}',
      paymentUrl: (url == null || url.trim().isEmpty) ? null : url.trim(),
      amountBdt: j['amount'] as num?,
      discountBdt: j['discount'] as num?,
      balanceBdt: j['balance'] as num?,
      bot: bot is Map<String, dynamic> ? BotInfo.fromJson(bot) : null,
    );
  }
}
