import 'package:flutter/material.dart';

import 'api.dart';
import 'models.dart';
import 'payment.dart';
import 'screens.dart';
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
  bool _buying = false;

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
              child: _planCard(context, plans[i]),
            ),
          ),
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

  Future<void> _buy(BuildContext context, HostingPlan plan) async {
    await _refreshBalance();
    if (!context.mounted) return;
    final balance = session.user.balanceBdt;
    final canWallet = balance >= plan.priceBdt;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('Buy ${plan.name} - BDT ${plan.priceBdt}/month',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              subtitle: Text(
                  'Wallet balance: BDT ${balance.toStringAsFixed(0)}'),
            ),
            ListTile(
              leading: Icon(Icons.account_balance_wallet_outlined,
                  color: canWallet ? AppColors.green : AppColors.muted),
              title: Text(canWallet
                  ? 'Pay from wallet balance (BDT ${balance.toStringAsFixed(0)})'
                  : 'Wallet balance is not enough'),
              subtitle: Text(canWallet
                  ? 'Instant activation, no gateway page'
                  : 'Need BDT ${(plan.priceBdt - balance).toStringAsFixed(0)} more. '
                      'Add balance in the Wallet tab, or pay by gateway.'),
              enabled: canWallet && !_buying,
              onTap: () => Navigator.of(context).pop('wallet'),
            ),
            ListTile(
              leading: const Icon(Icons.payments_outlined,
                  color: AppColors.blue),
              title: const Text('Pay by bKash / Nagad / Card'),
              subtitle:
                  const Text('Opens the secure payment gateway page'),
              onTap: () => Navigator.of(context).pop('gateway'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!context.mounted || choice == null) return;
    if (choice == 'gateway') {
      await startPayment(
        context,
        api: session.api,
        realtime: session.realtime,
        planId: plan.id,
        couponCode: _coupon.text.trim(),
        title: '${plan.name} plan payment',
      );
      await _refreshBalance();
      return;
    }
    setState(() => _buying = true);
    try {
      final r = await session.api.postJson('/api/plan/buy-wallet', {
        'plan_id': plan.id,
        'coupon_code': _coupon.text.trim(),
      });
      await _refreshBalance();
      if (mounted) {
        showMessage(
            context,
            '${plan.name} plan active until ${r['plan_expires_at']} UTC. '
            'Wallet balance: BDT ${r['balance']}.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) {
        if (isSuspendedError(e.message)) {
          await showAccountSuspendedDialog(context);
        } else {
          showMessage(context, e.message, type: ToastType.error);
        }
      }
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Purchase failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _buying = false);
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
