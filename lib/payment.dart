import 'dart:async';

import 'package:flutter/material.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'models.dart';
import 'realtime.dart';
import 'theme.dart';

/// SupportKori payment flow, done safely:
///
/// 1. App asks OUR backend to create an order (plan_id or top-up amount).
///    The app never calls SupportKori directly and holds no secret.
/// 2. Backend creates the payment and returns a payment URL.
/// 3. App opens that URL in an in-app WebView (user pays bKash/Nagad/
///    card on the gateway page, inside the app).
/// 4. App intercepts success / failed / cancel redirect URLs, closes
///    the WebView, and shows a native result screen.
/// 5. Redirect alone NEVER credits balance. The app polls the backend
///    order status; backend marks paid only after the signature-
///    verified SupportKori webhook matches amount + tx_id.
Future<void> startPayment(
  BuildContext context, {
  required ApiClient api,
  RealtimeClient? realtime,
  String? planId,
  int? amountBdt,
  String? purpose,
  String? couponCode,
  String? botId,
  required String title,
}) async {
  if (!api.hasBackend) {
    await showServerNotConnected(context);
    return;
  }

  OrderInfo order;
  try {
    order = await api.createOrder(
      planId: planId,
      amountBdt: amountBdt,
      purpose: purpose,
      couponCode: couponCode,
      botId: botId,
    );
    if (order.isPaid) {
      // Fully discounted by coupon: backend already fulfilled it,
      // no gateway page needed.
      if (context.mounted) {
        showMessage(context, 'Done. Coupon covered the full amount.');
      }
      return;
    }
  } on ServerNotConnected {
    if (context.mounted) await showServerNotConnected(context);
    return;
  } on ApiException catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return;
  }

  if (!context.mounted) return;
  final redirect = await Navigator.of(context).push<PaymentRedirect>(
    MaterialPageRoute(
      builder: (_) => PaymentWebViewPage(
        title: title,
        paymentUrl: order.paymentUrl!,
        api: api,
        orderId: order.id,
      ),
    ),
  );

  if (!context.mounted) return;
  await Navigator.of(context).push(
    MaterialPageRoute(
      builder: (_) => PaymentResultPage(
        api: api,
        realtime: realtime,
        orderId: order.id,
        redirect: redirect ?? PaymentRedirect.unknown,
      ),
    ),
  );
}

enum PaymentRedirect { success, failed, cancelled, unknown }

/// Classify a gateway redirect URL by PATH SEGMENTS only.
///
/// Bug fixed 2026-12-26: the old version matched substrings anywhere
/// in the URL ('paid', 'complete', 'success', 'thank'), so the
/// gateway checkout page itself (whose URL/query contains such
/// words) was instantly treated as "payment success" after ~1
/// second, closing the WebView before the user could pay. Now only
/// exact path tokens count, query strings are ignored, and the real
/// result still comes from backend order polling/webhook.
PaymentRedirect classifyRedirect(String url) {
  final uri = Uri.tryParse(url);
  if (uri == null) return PaymentRedirect.unknown;
  final tokens = <String>{};
  for (final seg in uri.pathSegments) {
    tokens.addAll(seg.toLowerCase().split(RegExp(r'[-_]')));
  }
  if (tokens.contains('cancel') ||
      tokens.contains('cancelled') ||
      tokens.contains('canceled')) {
    return PaymentRedirect.cancelled;
  }
  if (tokens.contains('fail') ||
      tokens.contains('failed') ||
      tokens.contains('failure') ||
      tokens.contains('declined')) {
    return PaymentRedirect.failed;
  }
  if (tokens.contains('success') || tokens.contains('successful')) {
    return PaymentRedirect.success;
  }
  return PaymentRedirect.unknown;
}

class PaymentWebViewPage extends StatefulWidget {
  const PaymentWebViewPage({
    super.key,
    required this.title,
    required this.paymentUrl,
    required this.api,
    required this.orderId,
  });

  final String title;
  final String paymentUrl;
  final ApiClient api;
  final String orderId;

  @override
  State<PaymentWebViewPage> createState() => _PaymentWebViewPageState();
}

class _PaymentWebViewPageState extends State<PaymentWebViewPage> {
  late final WebViewController _controller;
  bool _loading = true;
  bool _finished = false;
  Timer? _pollTimer;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(AppColors.bg)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageStarted: (_) {
            if (mounted) setState(() => _loading = true);
          },
          onPageFinished: (_) {
            if (mounted) setState(() => _loading = false);
          },
          onNavigationRequest: (request) {
            final result = classifyRedirect(request.url);
            // Only intercept once the gateway sends the user back to a
            // result page. The first payment page itself must load.
            final isInitial = request.url == widget.paymentUrl;
            if (!isInitial && result != PaymentRedirect.unknown) {
              _finish(result);
              return NavigationDecision.prevent;
            }
            return NavigationDecision.navigate;
          },
          onWebResourceError: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.paymentUrl));
    // Poll backend order status while the gateway page is open.
    // The webhook is the source of truth: if it confirms payment,
    // close the WebView ourselves. This works no matter what the
    // gateway's redirect URLs look like.
    _pollTimer = Timer.periodic(const Duration(seconds: 5), (_) async {
      if (_finished) return;
      try {
        final order = await widget.api.orderStatus(widget.orderId);
        if (order.isPaid) {
          _finish(PaymentRedirect.success);
        } else if (order.status == 'failed' ||
            order.status == 'expired') {
          _finish(PaymentRedirect.failed);
        }
      } catch (_) {
        // Keep polling; network hiccups must not close payment.
      }
    });
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    super.dispose();
  }

  void _finish(PaymentRedirect result) {
    if (_finished || !mounted) return;
    _finished = true;
    _pollTimer?.cancel();
    Navigator.of(context).pop(result);
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _finish(PaymentRedirect.cancelled);
      },
      child: Scaffold(
      appBar: AppBar(
        title: Text(widget.title),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel payment',
          onPressed: () => _finish(PaymentRedirect.cancelled),
        ),
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading)
            const LinearProgressIndicator(
              color: AppColors.cyan,
              backgroundColor: AppColors.card,
            ),
        ],
      ),
      ),
    );
  }
}

/// Native result screen. The webhook is the source of truth, not
/// the WebView redirect: the backend pushes order_paid over the
/// realtime WebSocket the moment it credits, and REST polling runs
/// alongside as fallback if the socket is disconnected.
class PaymentResultPage extends StatefulWidget {
  const PaymentResultPage({
    super.key,
    required this.api,
    this.realtime,
    required this.orderId,
    required this.redirect,
    this.returnToCaller = false,
    this.successBody,
    this.failedBody,
    this.cancelledBody,
  });

  final ApiClient api;
  final RealtimeClient? realtime;
  final String orderId;
  final PaymentRedirect redirect;

  /// Server purchase flow: Done pops just this page with
  /// true (paid) / false, so the caller can refresh the server
  /// list and open the new server. Default keeps the old
  /// pop-to-first-route behaviour for wallet/plan payments.
  final bool returnToCaller;

  /// Optional result copy overrides (purchase flow talks about
  /// the server, not balance/plan).
  final String? successBody;
  final String? failedBody;
  final String? cancelledBody;

  @override
  State<PaymentResultPage> createState() => _PaymentResultPageState();
}

class _PaymentResultPageState extends State<PaymentResultPage> {
  OrderInfo? _order;
  String? _error;
  bool _polling = true;
  Timer? _timer;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  int _tries = 0;

  // Success/unknown: poll ~2 minutes for the webhook.
  // Cancelled/failed: the user already left the gateway, so only a
  // few quick checks in case they paid right before closing, then
  // show the cancelled/failed screen immediately.
  int get _maxTries =>
      (widget.redirect == PaymentRedirect.cancelled ||
              widget.redirect == PaymentRedirect.failed)
          ? 3
          : 40;

  @override
  void initState() {
    super.initState();
    // Instant finish when the webhook credit event arrives.
    widget.realtime?.start();
    _eventsSub = widget.realtime?.events.listen((e) {
      if (!mounted) return;
      if ('${e.data['order_id'] ?? ''}' != widget.orderId) return;
      if (e.type == 'order_paid' || e.type == 'order_failed') {
        _timer?.cancel();
        setState(() {
          _order = OrderInfo(
            id: widget.orderId,
            status: '${e.data['status'] ??
                (e.type == 'order_paid' ? 'paid' : 'failed')}',
            amountBdt: e.data['amount'] as num?,
          );
          _polling = false;
          _error = null;
        });
      }
    });
    _poll();
    _timer = Timer.periodic(const Duration(seconds: 3), (_) => _poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _eventsSub?.cancel();
    super.dispose();
  }

  Future<void> _poll() async {
    if (_tries >= _maxTries) {
      _timer?.cancel();
      if (mounted) setState(() => _polling = false);
      return;
    }
    _tries++;
    try {
      final order = await widget.api.orderStatus(widget.orderId);
      if (!mounted) return;
      setState(() {
        _order = order;
        _error = null;
        if (order.isFinal) _polling = false;
      });
      if (order.isFinal) _timer?.cancel();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) setState(() => _error = 'Checking payment status...');
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = _order?.status;
    final paid = status == 'paid';
    final failed = status == 'failed' || status == 'expired';
    final cancelled = status == 'cancelled' ||
        (!paid && widget.redirect == PaymentRedirect.cancelled);

    // Cancelled screen shows after 2 quick checks even while the
    // last poll finishes in the background.
    final done = !_polling || paid || failed || (cancelled && _tries >= 2);

    final IconData icon;
    final Color color;
    final String title;
    final String body;

    if (paid) {
      icon = Icons.check_circle_outline;
      color = AppColors.green;
      title = 'Payment successful';
      body = widget.successBody ??
          'Your balance / plan has been updated. '
              'Order ${widget.orderId} is confirmed by the server.';
    } else if (failed) {
      icon = Icons.error_outline;
      color = AppColors.red;
      title = 'Payment failed';
      body = widget.failedBody ??
          'No balance was added. You can try again from Wallet. '
              'Order ${widget.orderId}.';
    } else if (cancelled && (!_polling || _tries >= 2)) {
      icon = Icons.cancel_outlined;
      color = AppColors.amber;
      title = 'Payment cancelled';
      body = widget.cancelledBody ??
          'You closed the payment page. No balance was added.';
    } else if (_polling) {
      icon = Icons.hourglass_top_outlined;
      color = AppColors.cyan;
      title = 'Confirming payment...';
      body = widget.redirect == PaymentRedirect.success
          ? 'The gateway reported success. Waiting for the server '
              'webhook to confirm before crediting your account. '
              'This usually takes a few seconds.'
          : 'Waiting for the server to confirm this payment. '
              'Do not pay again for the same order.';
    } else {
      icon = Icons.info_outline;
      color = AppColors.amber;
      title = 'Still confirming';
      body = 'The server has not confirmed yet. If you paid, your '
          'balance will update automatically once the webhook arrives. '
          'Order ${widget.orderId}.';
    }

    return Scaffold(
      body: PageBackground(
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                FadeSlideIn(
                  child: Container(
                    width: 92,
                    height: 92,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: color.withValues(alpha: 0.14),
                      border: Border.all(color: color.withValues(alpha: 0.5)),
                    ),
                    child: !done
                        ? const Padding(
                            padding: EdgeInsets.all(26),
                            child: CircularProgressIndicator(
                                color: AppColors.cyan, strokeWidth: 3),
                          )
                        : Icon(icon, color: color, size: 46),
                  ),
                ),
                const SizedBox(height: 22),
                Text(title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        fontSize: 23, fontWeight: FontWeight.w900)),
                const SizedBox(height: 10),
                Text(body,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                        color: AppColors.muted, height: 1.5, fontSize: 14)),
                if (_error != null && _polling) ...[
                  const SizedBox(height: 10),
                  Text(_error!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                          color: AppColors.amber, fontSize: 12.5)),
                ],
                const SizedBox(height: 30),
                GradientButton(
                  label: done ? 'Done' : 'Checking...',
                  icon: Icons.check,
                  onPressed: !done
                      ? null
                      : () {
                          if (widget.returnToCaller) {
                            Navigator.of(context).pop(paid);
                          } else {
                            Navigator.of(context)
                                .popUntil((route) => route.isFirst);
                          }
                        },
                ),
                if (!done)
                  TextButton(
                    onPressed: () {
                      if (widget.returnToCaller) {
                        Navigator.of(context).pop(false);
                      } else {
                        Navigator.of(context)
                            .popUntil((route) => route.isFirst);
                      }
                    },
                    child: Text(widget.returnToCaller
                        ? 'Close, check later in Bots'
                        : 'Close, check later in Wallet'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
