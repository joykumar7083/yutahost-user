import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'bot_detail_premium.dart';
import 'create_server.dart';
import 'email_verify.dart';
import 'features.dart';
import 'models.dart';
import 'notifications.dart';
import 'realtime.dart';
import 'screens.dart';
import 'server_row.dart';
import 'theme.dart';
import 'upload_premium.dart';

/// Crisp porcelain-white home dashboard matching the YutaHost console redesign.
/// Preserves live WebSocket updates, suspended-server alerts, and real API reads.
class DashboardPremiumScreen extends StatefulWidget {
  const DashboardPremiumScreen({
    super.key,
    required this.session,
    required this.goTo,
  });
  final Session session;
  final void Function(int tab) goTo;

  @override
  State<DashboardPremiumScreen> createState() =>
      _DashboardPremiumScreenState();
}

class _DashboardPremiumScreenState extends State<DashboardPremiumScreen> {
  List<BotInfo> _bots = const [];
  bool _loading = true;
  String? _error;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _load();
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted) return;
      if (widget.session.applyBalanceEvent(e)) setState(() {});
      if (e.isBotEvent || e.type == 'order_paid') _load(silent: true);
    });
    _fallbackTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      _load(silent: true);
    });
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    _fallbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (!silent) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final user = await widget.session.api.me();
      final bots = await widget.session.api.listBots();
      if (!mounted) return;
      setState(() {
        widget.session.user = user;
        _bots = bots;
        _loading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (isSuspendedError(e.message) && !silent) {
        await showAccountSuspendedDialog(context);
      }
      if (!mounted) return;
      setState(() {
        if (!silent || _bots.isEmpty) _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        if (!silent || _bots.isEmpty) _error = 'Cannot load dashboard.';
        _loading = false;
      });
    }
  }

  bool _isSuspended(BotInfo bot) => bot.isSuspended;

  Future<void> _createServer() async {
    await showCreateServerSheet(
      context,
      session: widget.session,
      onGoPlans: () => widget.goTo(3),
      onCreated: () => _load(silent: true),
    );
    _load(silent: true);
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    final running = _bots.where((b) => b.isRunning).length;
    final suspendedBots = _bots.where(_isSuspended).toList();

    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.blue,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 110),
        children: [
          FadeSlideIn(child: _header(user.name)),
          const SizedBox(height: 16),
          if (user.emailRequired) ...[
            FadeSlideIn(
              delayMs: 20,
              child: EmailVerifyBanner(
                session: widget.session,
                onVerified: () => _load(silent: true),
              ),
            ),
            const SizedBox(height: 14),
          ],
          AnnouncementBanner(session: widget.session),
          if (suspendedBots.isNotEmpty) ...[
            FadeSlideIn(
              delayMs: 30,
              child: _suspendedBanner(suspendedBots),
            ),
            const SizedBox(height: 14),
          ],
          FadeSlideIn(delayMs: 50, child: _balanceCard(user)),
          const SizedBox(height: 12),
          FadeSlideIn(
            delayMs: 90,
            child: Row(
              children: [
                Expanded(child: _stat('Servers', '${_bots.length}')),
                const SizedBox(width: 10),
                Expanded(child: _stat('Running', '$running')),
                const SizedBox(width: 10),
                Expanded(child: _stat('Plan', user.planName)),
              ],
            ),
          ),
          const SizedBox(height: 18),
          const Text(
            'Quick actions',
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
              letterSpacing: -0.1,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _quickAction(Icons.add_rounded, 'Create Server',
                  _createServer,
                  primary: true),
              const SizedBox(width: 8),
              _quickAction(Icons.upload_file_outlined, 'Upload Bot', () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        UploadBotPremiumScreen(session: widget.session),
                  ),
                );
                _load(silent: true);
              }),
              const SizedBox(width: 8),
              _quickAction(
                  Icons.dns_outlined, 'Servers', () => widget.goTo(1)),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              _quickAction(Icons.account_balance_wallet_outlined, 'Add Funds',
                  () => widget.goTo(4)),
              const SizedBox(width: 8),
              _quickAction(Icons.layers_outlined, 'Plans', () => widget.goTo(3)),
              const SizedBox(width: 8),
              _quickAction(Icons.support_agent_outlined, 'Support', () {
                Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        TicketsScreen(session: widget.session)));
              }),
            ],
          ),
          const SizedBox(height: 22),
          Row(
            children: [
              const Expanded(
                child: Text(
                  'Your servers',
                  style: TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                    letterSpacing: -0.2,
                  ),
                ),
              ),
              TextButton(
                onPressed: () => widget.goTo(1),
                child: const Text('View all'),
              ),
            ],
          ),
          const SizedBox(height: 4),
          _botsSection(),
        ],
      ),
    );
  }

  Widget _header(String name) {
    final initial = name.trim().isEmpty ? '?' : name.trim()[0].toUpperCase();
    return Row(
      children: [
        Container(
          width: 42,
          height: 42,
          decoration: const BoxDecoration(
            gradient: AppColors.gradient,
            shape: BoxShape.circle,
          ),
          alignment: Alignment.center,
          child: Text(
            initial,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 16,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Welcome back',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                  color: AppColors.text,
                  letterSpacing: -0.3,
                ),
              ),
            ],
          ),
        ),
        LiveBadge(connected: widget.session.realtime.connected),
        NotificationBell(session: widget.session, goTo: widget.goTo),
        const SizedBox(width: 4),
        IconButton(
          icon: const Icon(Icons.refresh_rounded,
              color: AppColors.muted, size: 20),
          tooltip: 'Refresh',
          onPressed: _load,
        ),
      ],
    );
  }

  Widget _suspendedBanner(List<BotInfo> suspended) {
    final first = suspended.first;
    final expiredOnly =
        suspended.every((b) => b.isExpiredSuspended);
    final title = expiredOnly
        ? (suspended.length == 1
            ? '${first.name} expired'
            : '${suspended.length} servers expired')
        : (suspended.length == 1
            ? '${first.name} is suspended'
            : '${suspended.length} servers are suspended');
    final accent =
        expiredOnly ? const Color(0xFFC77400) : AppColors.red;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: expiredOnly
            ? const Color(0xFFFFF3E0)
            : const Color(0xFFFFEEF0),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: expiredOnly
                ? const Color(0xFFFFE0B8)
                : const Color(0xFFFFD3DB)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(
              expiredOnly
                  ? Icons.timer_off_outlined
                  : Icons.lock_outline_rounded,
              color: accent,
              size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    color: expiredOnly
                        ? const Color(0xFF8A4E0E)
                        : const Color(0xFF9E2438),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  expiredOnly
                      ? 'Renew within ${first.deletionTimeLeft} or '
                          'the server will be deleted.'
                      : 'Console & power controls are locked until unsuspended.',
                  style: TextStyle(
                      color: expiredOnly
                          ? const Color(0xFF9A5A12)
                          : const Color(0xFFC22E47),
                      fontSize: 12),
                ),
              ],
            ),
          ),
          TextButton(
            onPressed: expiredOnly
                ? () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => BotDetailPremiumScreen(
                            session: widget.session, bot: first),
                      ),
                    )
                : () => showSuspendedDialog(
                      context,
                      botName: first.name,
                      onSupport: () => widget.goTo(5),
                    ),
            style: TextButton.styleFrom(
              foregroundColor: accent,
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            child: Text(expiredOnly ? 'Renew' : 'Details'),
          ),
        ],
      ),
    );
  }

  Widget _balanceCard(UserInfo user) {
    return Container(
      padding: const EdgeInsets.all(20),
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
          const Text(
            'Wallet balance',
            style: TextStyle(
              color: Color(0xCCFFFFFF),
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            '৳${user.balanceBdt.toStringAsFixed(0)}',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 36,
              fontWeight: FontWeight.w800,
              letterSpacing: -0.8,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'Active plan: ${user.planName}',
            style: const TextStyle(color: Color(0xCCFFFFFF), fontSize: 12.5),
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: () => widget.goTo(4),
                  icon: const Icon(Icons.add_card_outlined, size: 17),
                  label: const Text('Add balance'),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: AppColors.blue,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: () => widget.goTo(3),
                  icon: const Icon(Icons.layers_outlined, size: 17),
                  label: const Text('Buy plan'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    backgroundColor: Colors.white.withValues(alpha: 0.22),
                    side: BorderSide.none,
                    minimumSize: const Size.fromHeight(44),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _stat(String label, String value) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 13),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 11.5,
              fontWeight: FontWeight.w500,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
              letterSpacing: -0.2,
            ),
          ),
        ],
      ),
    );
  }

  Widget _quickAction(IconData icon, String label, VoidCallback go,
      {bool primary = false}) {
    return Expanded(
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: go,
          child: Container(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            decoration: BoxDecoration(
              gradient: primary ? AppColors.gradient : null,
              color: primary ? null : AppColors.card,
              borderRadius: BorderRadius.circular(20),
              boxShadow: AppColors.softShadow,
            ),
            child: Column(
              children: [
                Icon(icon,
                    color: primary ? Colors.white : AppColors.blue,
                    size: 19),
                const SizedBox(height: 6),
                Text(
                  label,
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                    color: primary ? Colors.white : AppColors.text,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _botsSection() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(28),
        child: Center(
          child: CircularProgressIndicator(
            color: AppColors.blue,
            strokeWidth: 2.4,
          ),
        ),
      );
    }
    if (_error != null) {
      return _card(
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined,
                color: AppColors.red, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Text(
                _error!,
                style: const TextStyle(color: AppColors.text, fontSize: 13.5),
              ),
            ),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_bots.isEmpty) {
      return _card(
        child: Column(
          children: [
            Container(
              width: 48,
              height: 48,
              decoration: BoxDecoration(
                color: AppColors.blue.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(16),
              ),
              child: const Icon(
                Icons.dns_outlined,
                size: 24,
                color: AppColors.blue,
              ),
            ),
            const SizedBox(height: 12),
            const Text(
              'No servers yet',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 15.5,
                color: AppColors.text,
              ),
            ),
            const SizedBox(height: 4),
            const Text(
              'Create an empty server and upload your files, or '
              'upload a bot file directly.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 14),
            GradientButton(
              label: 'Create Server',
              icon: Icons.add_rounded,
              onPressed: _createServer,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        UploadBotPremiumScreen(session: widget.session),
                  ),
                );
                _load(silent: true);
              },
              icon: const Icon(Icons.upload_file_outlined, size: 17),
              label: const Text('Upload Bot'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
        ),
      );
    }

    return Column(
      children: [
        for (var i = 0; i < _bots.length && i < 4; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: ServerRow(
              bot: _bots[i],
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => BotDetailPremiumScreen(
                      session: widget.session, bot: _bots[i]),
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _card({required Widget child}) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: child,
    );
  }
}
