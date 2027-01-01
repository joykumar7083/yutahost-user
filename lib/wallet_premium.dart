import 'dart:async';

import 'package:flutter/material.dart';

import 'features.dart';
import 'payment.dart';
import 'realtime.dart';
import 'screens.dart';
import 'theme.dart';

/// Premium wallet: dark balance hero, tappable amount tiles, a clear
/// amount field and a secure-payment note. Balance updates live from
/// the realtime socket as soon as the server credits a payment.
class WalletPremiumScreen extends StatefulWidget {
  const WalletPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<WalletPremiumScreen> createState() => _WalletPremiumScreenState();
}

class _WalletPremiumScreenState extends State<WalletPremiumScreen> {
  static const List<int> _quick = [100, 150, 250, 450, 1000];

  final _amount = TextEditingController(text: '150');
  final _coupon = TextEditingController();
  bool _busy = false;
  StreamSubscription<RealtimeEvent>? _eventsSub;

  @override
  void initState() {
    super.initState();
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted) return;
      if (widget.session.applyBalanceEvent(e)) setState(() {});
    });
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    _amount.dispose();
    _coupon.dispose();
    super.dispose();
  }

  int? get _amountValue => int.tryParse(_amount.text.trim());

  Future<void> _addBalance() async {
    final amount = _amountValue;
    if (amount == null || amount < 10 || amount > 50000) {
      showMessage(context, 'Enter an amount between BDT 10 and 50,000.',
          type: ToastType.error);
      return;
    }
    setState(() => _busy = true);
    try {
      await startPayment(
        context,
        api: widget.session.api,
        realtime: widget.session.realtime,
        amountBdt: amount,
        couponCode: _coupon.text.trim(),
        title: 'Add balance',
      );
      if (!mounted) return;
      final user = await widget.session.api.me();
      if (mounted) setState(() => widget.session.user = user);
    } catch (_) {
      // Balance refresh is best-effort; the payment screen explains results.
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    final selected = _amountValue;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 110),
      children: [
        const Text(
          'Wallet',
          style: TextStyle(
              fontSize: 24, fontWeight: FontWeight.w800, color: AppColors.text),
        ),
        const SizedBox(height: 16),
        FadeSlideIn(child: _balanceHero(user.balanceBdt)),
        const SizedBox(height: 26),
        const Text(
          'Add balance',
          style: TextStyle(
              fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.text),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final value in _quick) _amountTile(value, selected == value),
          ],
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _amount,
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(
            labelText: 'Amount (BDT)',
            hintText: '150',
            prefixIcon: Icon(Icons.payments_outlined),
          ),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _coupon,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Coupon code (optional)',
            prefixIcon: Icon(Icons.local_offer_outlined),
          ),
        ),
        const SizedBox(height: 18),
        GradientButton(
          label: 'Pay with bKash, Nagad or card',
          icon: Icons.lock_outline,
          loading: _busy,
          onPressed: _addBalance,
        ),
        const SizedBox(height: 14),
        _secureNote(),
        const SizedBox(height: 22),
        WalletExtras(session: widget.session),
      ],
    );
  }

  Widget _balanceHero(num balance) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        gradient: AppColors.gradient,
        borderRadius: BorderRadius.circular(28),
        boxShadow: [
          BoxShadow(
            color: AppColors.violet.withValues(alpha: 0.35),
            blurRadius: 30,
            offset: const Offset(0, 14),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.account_balance_wallet_outlined,
                  color: Colors.white, size: 18),
              const SizedBox(width: 8),
              Text('Current balance',
                  style: TextStyle(
                      color: Color(0xCCFFFFFF),
                      fontSize: 13,
                      fontWeight: FontWeight.w600)),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'BDT ${balance.toStringAsFixed(0)}',
            style: const TextStyle(
                color: Colors.white,
                fontSize: 36,
                fontWeight: FontWeight.w800,
                letterSpacing: -0.8,
                height: 1.1),
          ),
          const SizedBox(height: 10),
          Text(
            'Balance is credited only after the server confirms your payment.',
            style: TextStyle(
                color: Color(0xCCFFFFFF),
                fontSize: 12,
                height: 1.4),
          ),
        ],
      ),
    );
  }

  Widget _amountTile(int value, bool selected) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => setState(() => _amount.text = '$value'),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
          decoration: BoxDecoration(
            gradient: selected ? AppColors.gradient : null,
            color: selected ? null : AppColors.card,
            borderRadius: BorderRadius.circular(16),
            boxShadow: AppColors.softShadow,
          ),
          child: Text(
            'BDT $value',
            style: TextStyle(
              color: selected ? Colors.white : AppColors.text,
              fontWeight: FontWeight.w800,
              fontSize: 14,
            ),
          ),
        ),
      ),
    );
  }

  Widget _secureNote() {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.shield_outlined, size: 18, color: AppColors.green),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Payment opens on the secure gateway page. Your PIN and OTP are '
              'entered only there, never in this app.',
              style: TextStyle(
                  color: AppColors.muted, fontSize: 12.5, height: 1.45),
            ),
          ),
        ],
      ),
    );
  }
}
