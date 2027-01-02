import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api.dart';

/// One server-pushed event: {type, data, ts}.
/// Types: connected, order_paid, order_failed, balance_changed,
/// bot_status, bot_crashed, bot_expired, notification (data =
/// the notification plus unread_count; see notifications.dart).
class RealtimeEvent {
  const RealtimeEvent(this.type, this.data);
  final String type;
  final Map<String, dynamic> data;

  bool get isBotEvent =>
      type == 'bot_status' || type == 'bot_crashed' || type == 'bot_expired';
  bool get isBalanceEvent =>
      type == 'balance_changed' || type == 'order_paid';
}

/// Shared reconnect/backoff plumbing for both WebSocket channels.
/// Backoff: 1s, 2s, 4s ... capped 30s. REST polling in the screens
/// remains the fallback while [connected] is false, and screens
/// re-sync from REST on reconnect, so a missed event loses nothing.
abstract class _ReconnectingSocket {
  _ReconnectingSocket(this.apiOf);

  /// Session owns its ApiClient, so
  /// always read the current one through this callback.
  final ApiClient Function() apiOf;

  final ValueNotifier<bool> connected = ValueNotifier(false);

  WebSocketChannel? _channel;
  StreamSubscription<dynamic>? _sub;
  Timer? _reconnectTimer;
  int _attempt = 0;
  bool _started = false;
  bool _disposed = false;

  Uri? socketUri();
  void onMessage(Map<String, dynamic> msg);

  /// Return false to stop reconnecting (e.g. auth/owner rejection,
  /// log stream ended because the bot stopped).
  bool get shouldReconnect => true;

  void start() {
    if (_started || _disposed) return;
    _started = true;
    _connect();
  }

  /// Force a fresh connection (account changed).
  void restart() {
    _attempt = 0;
    _teardown();
    if (_started && !_disposed) _connect();
  }

  void stop() {
    _started = false;
    _teardown();
  }

  void dispose() {
    _disposed = true;
    stop();
    connected.dispose();
  }

  void _teardown() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _sub?.cancel();
    _sub = null;
    _channel?.sink.close();
    _channel = null;
    if (connected.value) connected.value = false;
  }

  Future<void> _connect() async {
    if (!_started || _disposed) return;
    final uri = socketUri();
    if (uri == null) {
      // No login token yet; check again shortly
      // (login / Settings may provide one without restarting the app).
      _scheduleReconnect(fixed: const Duration(seconds: 5));
      return;
    }
    try {
      final channel = WebSocketChannel.connect(uri);
      _channel = channel;
      await channel.ready;
      if (!_started || _disposed || _channel != channel) {
        channel.sink.close();
        return;
      }
      _attempt = 0;
      connected.value = true;
      onConnected();
      _sub = channel.stream.listen(
        (raw) {
          try {
            final msg = jsonDecode('$raw');
            if (msg is Map<String, dynamic>) {
              if (msg['type'] == 'ping') {
                channel.sink.add(jsonEncode({'type': 'pong'}));
              } else {
                onMessage(msg);
              }
            }
          } catch (_) {
            // Ignore malformed frames; REST state is the truth.
          }
        },
        onError: (_) => _scheduleReconnect(from: channel),
        onDone: () => _scheduleReconnect(from: channel),
        cancelOnError: true,
      );
    } catch (_) {
      _scheduleReconnect(from: _channel);
    }
  }

  void onConnected() {}

  void _scheduleReconnect({Duration? fixed, WebSocketChannel? from}) {
    if (!_started || _disposed) return;
    // A stale socket closing after restart() must not kill the
    // fresh connection that replaced it.
    if (from != null && _channel != null && _channel != from) return;
    if (connected.value) connected.value = false;
    _sub?.cancel();
    _sub = null;
    final code = _channel?.closeCode;
    _channel = null;
    // 4401 = auth failed, 4404 = not owner: retrying will not help
    // until the user logs in again / opens their own bot.
    if (code == 4401 || code == 4404 || !shouldReconnect) return;
    if (_reconnectTimer != null) return;
    final delay = fixed ??
        Duration(seconds: min(30, 1 << min(_attempt, 5)));
    _attempt++;
    _reconnectTimer = Timer(delay, () {
      _reconnectTimer = null;
      _connect();
    });
  }
}

/// User-events channel: order paid/failed, balance changed,
/// bot started/stopped/crashed/expired, pushed by the backend.
class RealtimeClient extends _ReconnectingSocket {
  RealtimeClient(super.apiOf);

  final StreamController<RealtimeEvent> _controller =
      StreamController<RealtimeEvent>.broadcast();

  Stream<RealtimeEvent> get events => _controller.stream;

  @override
  Uri? socketUri() {
    final api = apiOf();
    if (!api.hasBackend || (api.token ?? '').isEmpty) return null;
    return api.wsUri('/api/ws/events');
  }

  @override
  void onMessage(Map<String, dynamic> msg) {
    final data = msg['data'];
    _controller.add(RealtimeEvent(
      '${msg['type'] ?? ''}',
      data is Map<String, dynamic> ? data : const {},
    ));
  }

  @override
  void dispose() {
    super.dispose();
    _controller.close();
  }
}

/// Live log tail for one bot (`docker logs -f` on the server).
/// Emits lines as they arrive. When the bot stops, the server sends
/// log_ended and closes; we do not reconnect until [restart] is
/// called (bot started again / manual refresh).
class LiveLogStream extends _ReconnectingSocket {
  LiveLogStream(super.apiOf, this.botId);

  final String botId;
  final StreamController<String> _lines =
      StreamController<String>.broadcast();
  bool _ended = false;

  Stream<String> get lines => _lines.stream;
  bool get ended => _ended;

  @override
  bool get shouldReconnect => !_ended;

  @override
  Uri? socketUri() {
    final api = apiOf();
    if (!api.hasBackend || (api.token ?? '').isEmpty) return null;
    return api.wsUri('/api/ws/bots/$botId/logs');
  }

  @override
  void onMessage(Map<String, dynamic> msg) {
    final data = msg['data'];
    if (msg['type'] == 'log' && data is Map) {
      _lines.add('${data['line'] ?? ''}');
    } else if (msg['type'] == 'log_ended') {
      _ended = true;
      if (connected.value) connected.value = false;
    }
  }

  @override
  void restart() {
    _ended = false;
    super.restart();
  }

  @override
  void dispose() {
    super.dispose();
    _lines.close();
  }
}
