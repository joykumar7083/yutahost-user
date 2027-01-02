import 'package:flutter/services.dart';

import 'push.dart';

/// yutahost:// deep links, handled over a small platform channel
/// (MainActivity) instead of a plugin: no extra dependency to
/// resolve against this app's SDK / Android Gradle setup.
///
/// Supported links:
/// - yutahost://home
/// - yutahost://wallet
/// - yutahost://notifications
/// - yutahost://server/{id}  (opens that server's detail)
///
/// A link only ever queues a [NotificationTarget] on
/// [PushService.pendingTarget], exactly like a push tap. HomeShell
/// consumes the queue once the user is logged in, so a link that
/// opens the app onto the login screen still lands on the right
/// screen after login. Unknown links are ignored.
class DeepLinkService {
  DeepLinkService._();

  static final DeepLinkService instance = DeepLinkService._();

  static const MethodChannel _channel =
      MethodChannel('yutahost/deep_links');

  bool _started = false;

  /// Cold-start setup, called from main() before runApp. The
  /// handler is registered before asking for the launch link, so
  /// a warm link can never arrive before Dart is listening.
  Future<void> initEarly() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') _queue(call.arguments);
      return null;
    });
    try {
      final initial =
          await _channel.invokeMethod<String>('getInitialLink');
      _queue(initial);
    } catch (_) {
      // No native handler (tests / non-Android): deep links stay
      // off and the app works exactly as before.
    }
  }

  void _queue(Object? raw) {
    if (raw is! String) return;
    final target = NotificationTarget.fromDeepLink(raw);
    if (target != null) {
      PushService.instance.pendingTarget.value = target;
    }
  }
}
