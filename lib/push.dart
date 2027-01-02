import 'dart:async';
import 'dart:convert';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';

/// Honest push state for the Settings row.
/// - [notConfigured]: this build has no google-services.json (or
///   Firebase failed to start), so push is off. In-app
///   notifications still work.
/// - [denied]: Firebase is configured but the OS notification
///   permission is denied (or not granted yet).
/// - [disabled]: the user turned the Settings toggle off; the
///   device token is unregistered from the backend.
/// - [enabled]: permission granted and token registered.
enum PushState { unknown, notConfigured, denied, disabled, enabled }

/// Where a tapped push notification wants to go.
/// FCM data is flat strings: {screen, bot_id?, ticket_id?}.
class NotificationTarget {
  const NotificationTarget({
    this.screen = 'home',
    this.botId,
    this.ticketId,
    this.notificationId,
  });

  final String screen;
  final String? botId;
  final String? ticketId;

  /// In-app notification id when the payload carries one, so the
  /// tap can also mark it read. Null when not sent.
  final String? notificationId;

  bool get isTabTarget =>
      screen == 'wallet' || screen == 'plans' || screen == 'home';

  /// Targets that must reveal the shell first: the tab targets,
  /// plus notifications, which is pushed fresh on top of the
  /// shell instead of stacking over a detail/settings screen.
  bool get isRootTarget => isTabTarget || screen == 'notifications';

  /// Parse a yutahost:// deep link into a target, or null when
  /// the link is not one of the supported shapes:
  /// yutahost://home, yutahost://wallet,
  /// yutahost://notifications, yutahost://server/{id}.
  /// A server link reuses the push 'bot' target, so it fetches
  /// and opens the same detail screen a push tap opens (and
  /// falls back to the Bots tab when the id is not found).
  static NotificationTarget? fromDeepLink(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null || uri.scheme.toLowerCase() != 'yutahost') {
      return null;
    }
    // yutahost://wallet puts the route in the host;
    // yutahost:///wallet puts it in the path. Accept both, and
    // ignore empty segments so a trailing slash still works.
    final segments = <String>[
      if (uri.host.isNotEmpty) uri.host,
      ...uri.pathSegments.where((segment) => segment.isNotEmpty),
    ];
    if (segments.isEmpty) return null;
    final route = segments.first.toLowerCase();
    if (segments.length == 1) {
      switch (route) {
        case 'home':
          return const NotificationTarget(screen: 'home');
        case 'wallet':
          return const NotificationTarget(screen: 'wallet');
        case 'notifications':
          return const NotificationTarget(screen: 'notifications');
        default:
          return null;
      }
    }
    if (segments.length == 2 && route == 'server') {
      // Keep the id exactly as given; ids are case-sensitive.
      final id = segments[1].trim();
      if (id.isNotEmpty) {
        return NotificationTarget(screen: 'bot', botId: id);
      }
    }
    return null;
  }

  factory NotificationTarget.fromData(Map<String, dynamic> data) {
    String? clean(Object? value) {
      if (value == null) return null;
      final text = '$value'.trim();
      return text.isEmpty ? null : text;
    }

    return NotificationTarget(
      screen: clean(data['screen']) ?? 'home',
      botId: clean(data['bot_id']),
      ticketId: clean(data['ticket_id']),
      notificationId:
          clean(data['notification_id']) ?? clean(data['id']),
    );
  }
}

/// Background/terminated FCM handler. Must be a top-level
/// function. Notification payloads are shown by the system while
/// the app is in the background, so there is nothing to render
/// here; taps arrive via onMessageOpenedApp / getInitialMessage.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(
    RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {
    // No Firebase config in this build; nothing to do.
  }
}

/// FCM push, fully optional: without google-services.json every
/// entry point below is a silent no-op and the app (including
/// in-app notifications) works exactly as before.
class PushService {
  PushService._();

  static final PushService instance = PushService._();

  static const String channelId = 'yutahost_default';
  static const String _enabledKey = 'push_notifications_enabled';
  static const String _tokenKey = 'push_device_token';

  final ValueNotifier<PushState> state =
      ValueNotifier<PushState>(PushState.unknown);

  /// Queued deep-link target from a notification tap. HomeShell
  /// consumes it once the user is logged in and home is ready;
  /// until then it stays queued (e.g. tap opened the app onto
  /// the login screen).
  final ValueNotifier<NotificationTarget?> pendingTarget =
      ValueNotifier<NotificationTarget?>(null);

  final FlutterLocalNotificationsPlugin _local =
      FlutterLocalNotificationsPlugin();

  bool _firebaseReady = false;
  bool _earlyInitDone = false;
  bool _loggedIn = false;
  bool _userEnabled = true;
  ApiClient? _api;
  String? _token;
  StreamSubscription<String>? _tokenRefreshSub;

  bool get isConfigured => _firebaseReady;

  String get _platform =>
      defaultTargetPlatform == TargetPlatform.iOS ? 'ios' : 'android';

  /// Cold-start setup, called from main() before runApp.
  /// Never requests permission here: that happens after login in
  /// [onLoggedIn], so a first-open login screen stays clean.
  Future<void> initEarly() async {
    if (_earlyInitDone) return;
    _earlyInitDone = true;
    try {
      final prefs = await SharedPreferences.getInstance();
      _userEnabled = prefs.getBool(_enabledKey) ?? true;
      _token = prefs.getString(_tokenKey);
    } catch (_) {}

    // Local notifications power the foreground display. They are
    // harmless without Firebase, so set them up either way.
    try {
      await _local.initialize(
        settings: const InitializationSettings(
          android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        ),
        onDidReceiveNotificationResponse: (response) {
          final payload = response.payload;
          if (payload == null || payload.isEmpty) return;
          try {
            final decoded = jsonDecode(payload);
            if (decoded is Map<String, dynamic>) {
              pendingTarget.value =
                  NotificationTarget.fromData(decoded);
            }
          } catch (_) {}
        },
      );
      await _local
          .resolvePlatformSpecificImplementation<
              AndroidFlutterLocalNotificationsPlugin>()
          ?.createNotificationChannel(
            const AndroidNotificationChannel(
              channelId,
              'YutaHost notifications',
              description:
                  'Payment, server and support alerts from YutaHost.',
              importance: Importance.high,
            ),
          );
    } catch (_) {}

    try {
      await Firebase.initializeApp();
      _firebaseReady = true;
    } catch (_) {
      // google-services.json absent (or Firebase otherwise not
      // configured in this build): push stays silently disabled.
      _firebaseReady = false;
      state.value = PushState.notConfigured;
      return;
    }

    try {
      FirebaseMessaging.onBackgroundMessage(
          firebaseMessagingBackgroundHandler);
      FirebaseMessaging.onMessage.listen(_showForeground);
      FirebaseMessaging.onMessageOpenedApp.listen(
        (message) =>
            pendingTarget.value = NotificationTarget.fromData(message.data),
      );
      final initial =
          await FirebaseMessaging.instance.getInitialMessage();
      if (initial != null) {
        pendingTarget.value =
            NotificationTarget.fromData(initial.data);
      }
      await refreshState();
    } catch (_) {
      // A messaging failure must never block app start.
    }
  }

  /// Foreground pushes are not shown by the system on Android,
  /// so render them through flutter_local_notifications on the
  /// same channel background pushes use.
  Future<void> _showForeground(RemoteMessage message) async {
    final notification = message.notification;
    final title = notification?.title ?? '${message.data['title'] ?? ''}';
    final body = notification?.body ?? '${message.data['body'] ?? ''}';
    if (title.isEmpty && body.isEmpty) return;
    try {
      await _local.show(
        id: message.hashCode & 0x7fffffff,
        title: title.isEmpty ? 'YutaHost' : title,
        body: body.isEmpty ? null : body,
        notificationDetails: const NotificationDetails(
          android: AndroidNotificationDetails(
            channelId,
            'YutaHost notifications',
            channelDescription:
                'Payment, server and support alerts from YutaHost.',
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
        payload: jsonEncode(message.data),
      );
    } catch (_) {}
  }

  bool _isGranted(AuthorizationStatus status) =>
      status == AuthorizationStatus.authorized ||
      status == AuthorizationStatus.provisional;

  /// Re-read the OS permission without prompting (Settings row).
  Future<void> refreshState() async {
    if (!_firebaseReady) {
      state.value = PushState.notConfigured;
      return;
    }
    if (!_userEnabled) {
      state.value = PushState.disabled;
      return;
    }
    try {
      final settings =
          await FirebaseMessaging.instance.getNotificationSettings();
      state.value = _isGranted(settings.authorizationStatus)
          ? PushState.enabled
          : PushState.denied;
    } catch (_) {
      state.value = PushState.denied;
    }
  }

  /// After login (or session restore): ask for the Android 13+
  /// permission, then register the device token with the
  /// backend and keep it fresh on rotation.
  Future<void> onLoggedIn(ApiClient api) async {
    _api = api;
    _loggedIn = true;
    if (!_firebaseReady) {
      state.value = PushState.notConfigured;
      return;
    }
    if (!_userEnabled) {
      state.value = PushState.disabled;
      return;
    }
    try {
      final settings =
          await FirebaseMessaging.instance.requestPermission(
        alert: true,
        badge: true,
        sound: true,
      );
      if (!_isGranted(settings.authorizationStatus)) {
        state.value = PushState.denied;
        return;
      }
      state.value = PushState.enabled;
      final token = await FirebaseMessaging.instance.getToken();
      if (token != null && token.isNotEmpty) {
        await _register(token);
      }
      _tokenRefreshSub ??=
          FirebaseMessaging.instance.onTokenRefresh.listen((token) {
        if (_loggedIn && _userEnabled) _register(token);
      });
    } catch (_) {
      // Permission/token failures never block using the app.
      await refreshState();
    }
  }

  Future<void> _register(String token) async {
    _token = token;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, token);
    } catch (_) {}
    final api = _api;
    if (api == null) return;
    await api.registerDevice(token, platform: _platform);
  }

  /// Settings toggle. Turning off unregisters the device token
  /// (the backend stops sending); the OS permission itself can
  /// only be changed in system settings. Turning on re-runs the
  /// permission + registration flow. Returns the resulting state.
  Future<PushState> setEnabled(bool enabled, ApiClient api) async {
    _api = api;
    _userEnabled = enabled;
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_enabledKey, enabled);
    } catch (_) {}
    if (!enabled) {
      await _unregister(api);
      state.value =
          _firebaseReady ? PushState.disabled : PushState.notConfigured;
      return state.value;
    }
    await onLoggedIn(api);
    return state.value;
  }

  Future<void> _unregister(ApiClient api) async {
    var token = _token;
    if ((token == null || token.isEmpty) && _firebaseReady) {
      try {
        token = await FirebaseMessaging.instance.getToken();
      } catch (_) {}
    }
    if (token != null && token.isNotEmpty) {
      await api.unregisterDevice(token);
    }
  }

  /// Logout: stop this device receiving the previous account's
  /// pushes, and drop any queued deep link.
  Future<void> onLogout(ApiClient api) async {
    _loggedIn = false;
    pendingTarget.value = null;
    try {
      await _unregister(api);
    } catch (_) {}
  }
}
