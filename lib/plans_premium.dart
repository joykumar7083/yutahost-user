import 'package:flutter/material.dart';

import 'api.dart';
import 'bot_detail_premium.dart';
import 'email_verify.dart';
import 'features.dart';
import 'models.dart';
import 'payment.dart';
import 'screens.dart';
import 'server_category.dart';
import 'theme.dart';

/// Premium plan-picker, laid out like a game/VPS panel: one card per
/// server with resource tiles (memory, CPU, disk), a feature checklist
/// and a clear buy action. Replaces the old PlansScreen in the tab bar.
class PlansPremiumScreen extends StatefulWidget {
  const PlansPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<PlansPremiumScreen> createState() => _PlansPremiumScreenState();
}

class _PlansPremiumScreenState extends State<PlansPremiumScreen> {
  final _coupon = TextEditingController();

  @override
  void initState() {
    super.initState();
    _refreshBalance();
    widget.session.realtime.start();
  }

  Future<void> _refreshBalance() async {
    try {
      final user = await widget.session.api.me();
      if (mounted) setState(() => widget.session.user = user);
    } catch (_) {}
  }

  Session get session => widget.session;

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final plans = HostingPlan.all;
    double maxRam = 1;
    for (final p in plans) {
      if (p.ramMb > maxRam) maxRam = p.ramMb.toDouble();
    }

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
      children: [
        const Text(
          'Choose a server',
          style: TextStyle(
              fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.text),
        ),
        const SizedBox(height: 4),
        const Text(
          'Isolated container, auto restart and live logs. '
          'Pay with bKash, Nagad, Rocket or card.',
          style: TextStyle(color: AppColors.muted, height: 1.5),
        ),
        const SizedBox(height: 18),
        if (session.user.emailRequired) ...[
          EmailVerifyBanner(
            session: session,
            onVerified: () {
              _refreshBalance();
              if (mounted) setState(() {});
            },
          ),
          const SizedBox(height: 14),
        ],
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(26),
            boxShadow: AppColors.softShadow,
          ),
          child: Row(
            children: [
              const Icon(Icons.account_balance_wallet_outlined,
                  color: AppColors.blue),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Wallet balance: BDT '
                  '${session.user.balanceBdt.toStringAsFixed(0)}'
                  '${session.user.planName.isEmpty ? '' : ' - Current plan: ${session.user.planName}'}',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: AppColors.text),
                ),
              ),
              IconButton(
                icon: const Icon(Icons.refresh, color: AppColors.muted),
                tooltip: 'Refresh balance',
                onPressed: _refreshBalance,
              ),
            ],
          ),
        ),
        const SizedBox(height: 8),
        const Text(
          'Buy with wallet balance for instant activation, or pay by '
          'bKash / Nagad / card through the payment gateway.',
          style: TextStyle(color: AppColors.muted, fontSize: 12.5),
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _coupon,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Coupon code (optional)',
            prefixIcon: Icon(Icons.local_offer_outlined),
          ),
        ),
        const SizedBox(height: 18),
        for (var i = 0; i < plans.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: FadeSlideIn(
              delayMs: 60 * i,
              child: GestureDetector(
                onTap: () => _buy(context, plans[i]),
                child: _planCard(context, plans[i]),
              ),
            ),
          ),
        // Existing plan management stays reachable here: renew,
        // auto-renew, free trial, coupon, upgrade/downgrade.
        // Buying a plan card above creates a NEW server instead.
        PlanActionsCard(session: session),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(26),
            boxShadow: AppColors.softShadow,
          ),
          child: const Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: AppColors.blue, size: 18),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Prices are monthly. The server confirms the exact price '
                  'when you pay, so the app cannot change it. Your bot '
                  'auto-restarts after a crash or reboot.',
                  style: TextStyle(
                      color: AppColors.muted, fontSize: 12.5, height: 1.45),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _planCard(BuildContext context, HostingPlan plan) {
    final onGradient = plan.popular;
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: onGradient ? AppColors.gradient : null,
        color: onGradient ? null : AppColors.card,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: (onGradient ? AppColors.violet : AppColors.shadow)
                .withValues(alpha: onGradient ? 0.35 : 0.08),
            blurRadius: 28,
            offset: const Offset(0, 12),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  plan.name,
                  style: TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: onGradient ? Colors.white : AppColors.text),
                ),
              ),
              if (plan.popular) _tag('Most popular'),
            ],
          ),
          const SizedBox(height: 14),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                'BDT ${plan.priceBdt}',
                style: TextStyle(
                    fontSize: 30,
                    fontWeight: FontWeight.w800,
                    height: 1,
                    color: onGradient ? Colors.white : AppColors.text),
              ),
              const SizedBox(width: 4),
              const Padding(
                padding: EdgeInsets.only(bottom: 3),
                child: Text('/ month',
                    style: TextStyle(color: AppColors.muted)),
              ),
            ],
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              _specTile(Icons.memory_outlined, '${plan.ramMb} MB', 'Memory', onGradient: onGradient),
              const SizedBox(width: 8),
              _specTile(Icons.speed_outlined, '${plan.cpu}', 'CPU', onGradient: onGradient),
              const SizedBox(width: 8),
              _specTile(Icons.storage_outlined, '${plan.diskGb} GB', 'Disk', onGradient: onGradient),
            ],
          ),
          const SizedBox(height: 16),
          for (final feature in plan.features)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 1),
                    child: Icon(Icons.check_circle_outline,
                        size: 16,
                        color: onGradient ? Colors.white : AppColors.green),
                  ),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      feature,
                      style: const TextStyle(
                          color: AppColors.text, fontSize: 13.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          if (plan.popular)
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => _buy(context, plan),
                icon: const Icon(Icons.shopping_cart_outlined, size: 18),
                label: Text('Buy ${plan.name}'),
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: AppColors.blue,
                  minimumSize: const Size.fromHeight(50),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(
                      fontSize: 14.5, fontWeight: FontWeight.w800),
                ),
              ),
            )
          else
            OutlinedButton.icon(
              onPressed: () => _buy(context, plan),
              icon: const Icon(Icons.shopping_cart_outlined, size: 18),
              label: Text('Buy ${plan.name}'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.blue,
                side: const BorderSide(color: AppColors.cardBorder),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
            ),
        ],
      ),
    );
  }

  /// Tapping a plan opens the new-server purchase sheet:
  /// category/egg, server name, coupon, price summary, then
  /// wallet or online payment. On success the new server's
  /// detail opens; if the bot id is unknown after a paid online
  /// order, a success toast points at the Bots tab instead.
  Future<void> _buy(BuildContext context, HostingPlan plan) async {
    await _refreshBalance();
    if (!context.mounted) return;
    if (session.isDemo || !session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (_) => _PurchaseServerSheet(
        session: session,
        plan: plan,
        initialCoupon: _coupon.text.trim(),
      ),
    );
    await _refreshBalance();
    if (!context.mounted || result == null) return;
    if (result is BotInfo) {
      showMessage(
        context,
        'Server "${result.name}" created on the ${plan.name} plan.',
        type: ToastType.success,
      );
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) =>
              BotDetailPremiumScreen(session: session, bot: result),
        ),
      );
    } else {
      // Paid, but the created server could not be matched from
      // the refreshed list. Honest success, no fake detail page.
      showMessage(
        context,
        'Payment successful. Your new server is in the Bots tab.',
        type: ToastType.success,
      );
    }
  }

  Widget _tag(String text) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: const TextStyle(
            color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800),
      ),
    );
  }

  Widget _specTile(IconData icon, String value, String label,
      {bool onGradient = false}) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 10),
        decoration: BoxDecoration(
          color: onGradient
              ? Colors.white.withValues(alpha: 0.2)
              : AppColors.bg,
          borderRadius: BorderRadius.circular(16),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon,
                size: 17,
                color: onGradient ? Colors.white : AppColors.blue),
            const SizedBox(height: 8),
            Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                  fontWeight: FontWeight.w800,
                  fontSize: 14,
                  color: onGradient ? Colors.white : AppColors.text),
            ),
            Text(label,
                style: TextStyle(
                    color: onGradient
                        ? const Color(0xCCFFFFFF)
                        : AppColors.muted,
                    fontSize: 11)),
          ],
        ),
      ),
    );
  }
}

/// New-server purchase sheet for one plan. Pops with the created
/// [BotInfo] on success, the string 'paid' when payment succeeded
/// but the server could not be matched, or null on cancel.
class _PurchaseServerSheet extends StatefulWidget {
  const _PurchaseServerSheet({
    required this.session,
    required this.plan,
    this.initialCoupon = '',
  });

  final Session session;
  final HostingPlan plan;
  final String initialCoupon;

  @override
  State<_PurchaseServerSheet> createState() => _PurchaseServerSheetState();
}

class _PurchaseServerSheetState extends State<_PurchaseServerSheet> {
  final _name = TextEditingController();
  late final TextEditingController _coupon =
      TextEditingController(text: widget.initialCoupon);
  String _category = 'bot';
  String _egg = 'python_bot';
  bool _busy = false;
  String? _error;

  /// Explicit pay-method choice. Null = automatic (wallet when
  /// the balance covers the price, online otherwise). A wallet
  /// 402 sets this to true so the primary button pays online.
  bool? _onlineOverride;

  @override
  void dispose() {
    _name.dispose();
    _coupon.dispose();
    super.dispose();
  }

  Session get session => widget.session;
  HostingPlan get plan => widget.plan;

  bool get _canWallet => session.user.balanceBdt >= plan.priceBdt;
  bool get _payOnline => _onlineOverride ?? !_canWallet;
  bool get _needsVerify => session.user.emailRequired;

  Future<void> _refreshUser() async {
    try {
      session.user = await session.api.me();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  Future<void> _verifyFirst() async {
    final verified = await openVerifyEmail(context, session: session);
    await _refreshUser();
    if (!mounted) return;
    if (verified && !session.user.emailRequired) {
      setState(() => _error = null);
      showMessage(context, 'Email verified. You can buy now.',
          type: ToastType.success);
    }
  }

  /// After a paid order, find the created server: the bot the
  /// backend returned, else the newest list entry matching the
  /// name we bought. Null when it cannot be matched.
  Future<BotInfo?> _findCreatedBot(PurchaseResult? result) async {
    if (result?.bot != null) return result!.bot;
    try {
      final bots = await session.api.listBots();
      final wanted = _name.text.trim().toLowerCase();
      final matches =
          bots.where((b) => b.name.toLowerCase() == wanted).toList();
      if (matches.isNotEmpty) return matches.last;
    } catch (_) {}
    return null;
  }

  Future<void> _finishPaid(PurchaseResult? result) async {
    await _refreshUser();
    final bot = await _findCreatedBot(result);
    if (!mounted) return;
    Navigator.of(context).pop(bot ?? 'paid');
  }

  Future<void> _purchase() async {
    if (_busy) return;
    if (_needsVerify) {
      await _verifyFirst();
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Give your server a name first.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await session.api.purchaseServer(
        planId: plan.id,
        category: _category,
        egg: _egg,
        name: name,
        couponCode: _coupon.text.trim(),
        payWith: _payOnline ? 'online' : 'wallet',
      );
      if (!mounted) return;
      if (result.isPaid) {
        // Wallet purchase, or a coupon covered the full amount:
        // the server already exists, no gateway page.
        await _finishPaid(result);
        return;
      }
      final paymentUrl = result.paymentUrl;
      if (paymentUrl == null || result.orderId.isEmpty) {
        setState(() => _error =
            'Server did not return a payment link. No server was '
            'created. Try again.');
        return;
      }
      await _payOnlineFlow(result, paymentUrl);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 403) {
        // Unverified while email is configured: show the backend
        // message and route to verification.
        setState(() => _error = e.message);
        await _refreshUser();
        if (mounted && _needsVerify) await _verifyFirst();
      } else if (e.statusCode == 402) {
        // Wallet balance not enough (after any coupon): keep the
        // sheet open and switch the primary button to online.
        setState(() {
          _error = e.message;
          _onlineOverride = true;
        });
      } else if (isSuspendedError(e.message)) {
        await showAccountSuspendedDialog(context);
      } else {
        setState(() => _error = e.message);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Purchase failed. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Online payment: gateway WebView, then the result page polls
  /// the backend order status (webhook is the source of truth),
  /// exactly like wallet/plan payments. Paid -> the server
  /// exists, refresh and open it. Cancelled/failed -> honest
  /// inline message, no server created, sheet stays for retry.
  Future<void> _payOnlineFlow(
      PurchaseResult result, String paymentUrl) async {
    final redirect = await Navigator.of(context).push<PaymentRedirect>(
      MaterialPageRoute(
        builder: (_) => PaymentWebViewPage(
          title: '${plan.name} server payment',
          paymentUrl: paymentUrl,
          api: session.api,
          orderId: result.orderId,
        ),
      ),
    );
    if (!mounted) return;
    final paid = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => PaymentResultPage(
          api: session.api,
          realtime: session.realtime,
          orderId: result.orderId,
          redirect: redirect ?? PaymentRedirect.unknown,
          returnToCaller: true,
          successBody: 'Your server has been created. '
              'Order ${result.orderId} is confirmed by the server.',
          failedBody: 'Payment failed, so no server was created. '
              'You can try again. Order ${result.orderId}.',
          cancelledBody: 'You closed the payment page, so no '
              'server was created. You can try again.',
        ),
      ),
    );
    if (!mounted) return;
    if (paid == true) {
      await _finishPaid(result);
    } else {
      await _refreshUser();
      if (!mounted) return;
      setState(() => _error =
          redirect == PaymentRedirect.cancelled
              ? 'Payment cancelled, so no server was created. '
                  'You can try again.'
              : 'Payment was not completed, so no server was '
                  'created. If you did pay, check the Bots tab in '
                  'a minute before paying again.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = session.user;
    final balance = user.balanceBdt;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      gradient: AppColors.gradient,
                      borderRadius: BorderRadius.circular(16),
                    ),
                    child: const Icon(Icons.dns_outlined,
                        color: Colors.white, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Buy ${plan.name} server',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                            color: AppColors.text,
                          ),
                        ),
                        Text(
                          'BDT ${plan.priceBdt}/month - '
                          '${plan.ramMb} MB RAM - ${plan.cpu} - '
                          '${plan.diskGb} GB disk',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12.5),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              if (_needsVerify) ...[
                EmailVerifyBanner(
                  session: session,
                  onVerified: _refreshUser,
                ),
                const SizedBox(height: 14),
              ],
              CategoryEggSelector(
                category: _category,
                egg: _egg,
                enabled: !_busy,
                onChanged: (category, egg) => setState(() {
                  _category = category;
                  _egg = egg;
                }),
              ),
              const SizedBox(height: 6),
              TextField(
                controller: _name,
                enabled: !_busy,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: 'Server name',
                  hintText: 'e.g. my-telegram-bot',
                  prefixIcon: Icon(Icons.smart_toy_outlined, size: 19),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _coupon,
                enabled: !_busy,
                textCapitalization: TextCapitalization.characters,
                autocorrect: false,
                decoration: const InputDecoration(
                  labelText: 'Coupon code (optional)',
                  prefixIcon: Icon(Icons.local_offer_outlined),
                ),
              ),
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.bg,
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  children: [
                    _summaryRow(
                        '${plan.name} plan (1 month)', 'BDT ${plan.priceBdt}'),
                    _summaryRow('Wallet balance',
                        'BDT ${balance.toStringAsFixed(0)}'),
                    _summaryRow(
                      'Pay with',
                      _needsVerify
                          ? 'Verify email first'
                          : _payOnline
                              ? 'Online (bKash / Nagad / Card)'
                              : 'Wallet balance',
                    ),
                    const SizedBox(height: 4),
                    const Text(
                      'A coupon discount, if valid, is applied by '
                      'the server at payment. The server confirms '
                      'the exact price, so the app cannot change it.',
                      style: TextStyle(
                          color: AppColors.muted,
                          fontSize: 11.5,
                          height: 1.4),
                    ),
                  ],
                ),
              ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: AppColors.redSoft,
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Icon(Icons.error_outline,
                          color: AppColors.red, size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: const TextStyle(
                            color: AppColors.red,
                            fontSize: 12.5,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 18),
              GradientButton(
                label: _needsVerify
                    ? 'Verify email to buy'
                    : _busy
                        ? 'Processing...'
                        : _payOnline
                            ? 'Pay online - BDT ${plan.priceBdt}'
                            : 'Buy with wallet - BDT ${plan.priceBdt}',
                icon: _needsVerify
                    ? Icons.mark_email_read_outlined
                    : _payOnline
                        ? Icons.payments_outlined
                        : Icons.account_balance_wallet_outlined,
                loading: _busy,
                onPressed: _busy ? null : _purchase,
              ),
              if (!_needsVerify)
                Center(
                  child: TextButton.icon(
                    onPressed: _busy
                        ? null
                        : () => setState(() {
                              _onlineOverride = !_payOnline;
                              _error = null;
                            }),
                    icon: Icon(
                      _payOnline
                          ? Icons.account_balance_wallet_outlined
                          : Icons.payments_outlined,
                      size: 17,
                    ),
                    label: Text(_payOnline
                        ? (_canWallet
                            ? 'Buy with wallet instead'
                            : 'Try wallet anyway (coupon may cover it)')
                        : 'Pay online instead'),
                  ),
                ),
              Center(
                child: TextButton(
                  onPressed:
                      _busy ? null : () => Navigator.of(context).pop(),
                  child: const Text('Cancel'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.text,
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
            ),
          ),
        ],
      ),
    );
  }
}
