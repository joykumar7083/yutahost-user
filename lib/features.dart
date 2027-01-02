import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'models.dart';
import 'payment.dart';
import 'screens.dart';
import 'theme.dart';

/// Feature screens/widgets added on top of the core app:
/// renew/upgrade/downgrade/trial/coupon, referral, transactions,
/// invoices, announcement, support tickets, telegram linking,
/// password/sessions, file manager, env editor, backup/restore,
/// clone/transfer/schedule/usage, log tools, GitHub import.
/// Every button calls the real backend; demo mode shows the
/// "Server not connected" dialog instead of fake success.

Future<bool> _guard(BuildContext context, Session session) async {
  if (session.isDemo || !session.api.hasBackend) {
    await showServerNotConnected(context);
    return false;
  }
  return true;
}

Future<void> _refreshUser(Session session) async {
  try {
    session.user = await session.api.me();
  } catch (_) {}
}

Future<void> saveBytesToFile(
    BuildContext context, Uint8List bytes, String fileName) async {
  try {
    final path = await FilePicker.saveFile(
      dialogTitle: 'Save file',
      fileName: fileName,
      bytes: bytes,
    );
    if (context.mounted) {
      showMessage(context,
          path == null ? 'Save cancelled.' : 'Saved: $fileName');
    }
  } catch (_) {
    if (context.mounted) showMessage(context, 'Could not save file.');
  }
}

Future<bool> confirmAction(BuildContext context, String title,
    String body, String actionLabel) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: Text(body, style: const TextStyle(height: 1.45)),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: Text(actionLabel)),
      ],
    ),
  );
  return ok ?? false;
}

Future<String?> textDialog(BuildContext context, String title,
    String label,
    {String initial = '', bool obscure = false, String hint = ''}) {
  final controller = TextEditingController(text: initial);
  return showDialog<String>(
    context: context,
    builder: (_) => AlertDialog(
      title: Text(title),
      content: TextField(
        controller: controller,
        obscureText: obscure,
        decoration: InputDecoration(labelText: label, hintText: hint),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel')),
        FilledButton(
            onPressed: () =>
                Navigator.of(context).pop(controller.text.trim()),
            child: const Text('Save')),
      ],
    ),
  );
}

Widget _sectionTitle(String text) => Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Text(text,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
    );

Widget _tile(IconData icon, String title, String subtitle,
    VoidCallback? onTap) {
  return ListTile(
    contentPadding: EdgeInsets.zero,
    leading: IconTile(icon: icon, size: 42),
    title: Text(title, style: const TextStyle(fontWeight: FontWeight.w800)),
    subtitle: Text(subtitle,
        style: const TextStyle(color: AppColors.muted, fontSize: 12.5)),
    trailing: const Icon(Icons.chevron_right_rounded,
        color: Color(0xFFC3C7E2)),
    onTap: onTap,
  );
}

// ---------------------------------------------------------- announcement
class AnnouncementBanner extends StatefulWidget {
  const AnnouncementBanner({super.key, required this.session});
  final Session session;

  @override
  State<AnnouncementBanner> createState() => _AnnouncementBannerState();
}

class _AnnouncementBannerState extends State<AnnouncementBanner> {
  Map<String, dynamic>? _ann;
  bool _dismissed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.session.isDemo) return;
    try {
      final body = await widget.session.api.getJson('/api/announcement');
      final ann = body['announcement'];
      if (mounted && ann is Map<String, dynamic>) {
        setState(() => _ann = ann);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final ann = _ann;
    if (ann == null || _dismissed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Container(
        padding: const EdgeInsets.fromLTRB(14, 12, 6, 12),
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            colors: [Color(0xFFFFF3E0), Color(0xFFFFE9EC)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          borderRadius: BorderRadius.circular(20),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Icon(Icons.campaign_outlined,
                color: AppColors.amber, size: 20),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text('${ann['title'] ?? 'Announcement'}',
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF7A4A12))),
                  const SizedBox(height: 3),
                  Text('${ann['body'] ?? ''}',
                      style: const TextStyle(
                          color: Color(0xFF7A4A12), height: 1.4)),
                ],
              ),
            ),
            IconButton(
              icon: const Icon(Icons.close, size: 18),
              tooltip: 'Dismiss',
              onPressed: () => setState(() => _dismissed = true),
            ),
          ],
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- plan card
/// Renew / auto-renew / trial / coupon / upgrade / downgrade.
/// Used on the Plans screen; bot-specific renew/upgrade lives in
/// BotToolsScreen.
class PlanActionsCard extends StatefulWidget {
  const PlanActionsCard({super.key, required this.session});
  final Session session;

  @override
  State<PlanActionsCard> createState() => _PlanActionsCardState();
}

class _PlanActionsCardState extends State<PlanActionsCard> {
  Map<String, dynamic>? _plan;
  final _coupon = TextEditingController();
  String _targetPlan = 'pro';
  Map<String, dynamic>? _quote;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (widget.session.isDemo) return;
    try {
      final plan = await widget.session.api.getJson('/api/plan');
      final quote = await widget.session.api
          .getJson('/api/plan/upgrade-quote?plan_id=$_targetPlan');
      if (mounted) {
        setState(() {
          _plan = plan;
          _quote = quote;
        });
      }
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (!await _guard(context, widget.session)) return;
    setState(() => _busy = true);
    try {
      await fn();
      await _refreshUser(widget.session);
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Action failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final plan = _plan;
    final trial = (plan?['trial'] as Map<String, dynamic>?) ?? const {};
    final isUpgrade = _quote?['is_upgrade'] == true;
    return GlassCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _sectionTitle('My plan'),
          Text(
            widget.session.isDemo
                ? 'Demo mode - connect the backend to manage your plan.'
                : '${plan?['plan_name'] ?? widget.session.user.planName}'
                    '${plan?['plan_expires_at'] != null ? ' - expires ${plan!['plan_expires_at']} UTC' : ''}'
                    '${plan?['pending_plan_id'] != null ? '\nDowngrade to ${plan!['pending_plan_id']} at next renewal' : ''}',
            style: const TextStyle(color: AppColors.muted, height: 1.45),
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
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () => _run(() async {
                            final r = await widget.session.api.postJson(
                                '/api/plan/renew',
                                {'coupon_code': _coupon.text.trim()});
                            if (mounted) {
                              showMessage(context,
                                  'Renewed. New expiry ${r['plan_expires_at']} UTC.');
                            }
                          }),
                  icon: const Icon(Icons.autorenew, size: 18),
                  label: const Text('Renew (wallet)'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _busy
                      ? null
                      : () async {
                          if (!await _guard(context, widget.session)) {
                            return;
                          }
                          if (!context.mounted) return;
                          await startPayment(
                            context,
                            api: widget.session.api,
                            realtime: widget.session.realtime,
                            purpose: 'renew',
                            couponCode: _coupon.text.trim(),
                            title: 'Renew plan payment',
                          );
                          await _refreshUser(widget.session);
                          await _load();
                        },
                  icon: const Icon(Icons.payments_outlined, size: 18),
                  label: const Text('Renew (pay)'),
                ),
              ),
            ],
          ),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Auto-renew from wallet',
                style: TextStyle(fontWeight: FontWeight.w800)),
            subtitle: const Text(
                'Charges wallet balance before expiry. Turns itself '
                'off if balance is not enough.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
            value: plan?['auto_renew'] == true,
            onChanged: _busy
                ? null
                : (v) => _run(() async {
                      await widget.session.api.postJson(
                          '/api/plan/auto-renew', {'enabled': v});
                    }),
          ),
          if (trial['enabled'] == true && trial['used'] != true)
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        final r = await widget.session.api
                            .postJson('/api/plan/trial');
                        if (mounted) {
                          showMessage(context,
                              'Free trial started (${r['ram_mb']} MB, '
                              'expires ${r['plan_expires_at']} UTC). '
                              'Upload a Trial bot to test.');
                        }
                      }),
              icon: const Icon(Icons.science_outlined, size: 18),
              label: const Text('Start free 1-day trial'),
            ),
          const Divider(height: 28),
          _sectionTitle('Upgrade / downgrade'),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<String>(
                  value: _targetPlan,
                  decoration:
                      const InputDecoration(labelText: 'Target plan'),
                  items: [
                    for (final p in HostingPlan.all)
                      DropdownMenuItem(
                          value: p.id,
                          child: Text('${p.name} - BDT ${p.priceBdt}/mo')),
                  ],
                  onChanged: (v) {
                    if (v == null) return;
                    setState(() => _targetPlan = v);
                    _load();
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            _quote == null
                ? 'Prorated by remaining days; expiry date stays same. '
                    'Downgrade is free and applies at next renewal.'
                : '${_quote!['note'] ?? ''}'
                    '${isUpgrade ? ' Charge: BDT ${_quote!['charge_bdt']}.' : ''}',
            style: const TextStyle(color: AppColors.muted, height: 1.45),
          ),
          const SizedBox(height: 12),
          if (isUpgrade)
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                              final r = await widget.session.api.postJson(
                                  '/api/plan/upgrade', {
                                'plan_id': _targetPlan,
                                'coupon_code': _coupon.text.trim(),
                              });
                              if (mounted) {
                                showMessage(context,
                                    'Upgraded to ${r['plan_name']} '
                                    '(charged BDT ${r['amount']}).');
                              }
                            }),
                    icon: const Icon(Icons.upgrade, size: 18),
                    label: const Text('Upgrade (wallet)'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () async {
                            if (!await _guard(context, widget.session)) {
                              return;
                            }
                            if (!context.mounted) return;
                            await startPayment(
                              context,
                              api: widget.session.api,
                              realtime: widget.session.realtime,
                              planId: _targetPlan,
                              purpose: 'upgrade',
                              couponCode: _coupon.text.trim(),
                              title: 'Upgrade plan payment',
                            );
                            await _refreshUser(widget.session);
                            await _load();
                          },
                    icon: const Icon(Icons.payments_outlined, size: 18),
                    label: const Text('Upgrade (pay)'),
                  ),
                ),
              ],
            )
          else
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () => _run(() async {
                        await widget.session.api.postJson(
                            '/api/plan/downgrade',
                            {'plan_id': _targetPlan});
                        if (mounted) {
                          showMessage(context,
                              'Downgrade set. It applies at next renewal; '
                              'current plan runs until expiry.');
                        }
                      }),
              icon: const Icon(Icons.arrow_downward, size: 18),
              label: const Text('Downgrade at renewal'),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------- wallet extras
/// Transaction ledger (Wallet screen) + entry tile to the separate
/// Invoices page, so one page does not contain everything.
class WalletExtras extends StatefulWidget {
  const WalletExtras({super.key, required this.session});
  final Session session;

  @override
  State<WalletExtras> createState() => _WalletExtrasState();
}

class _WalletExtrasState extends State<WalletExtras> {
  List<dynamic> _tx = const [];
  bool _loaded = false;

  /// Latest 10 first; "View all" expands the full ledger.
  bool _showAll = false;
  static const int _collapsedCount = 10;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.session.isDemo) return;
    try {
      final tx = await widget.session.api.getJson('/api/transactions');
      if (mounted) {
        setState(() {
          _tx = (tx['transactions'] as List?) ?? const [];
          _loaded = true;
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (widget.session.isDemo) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text('Transactions',
                      style: TextStyle(
                          fontSize: 17, fontWeight: FontWeight.w900)),
                  if (_loaded && _tx.isNotEmpty)
                    Text(
                      _showAll || _tx.length <= _collapsedCount
                          ? '${_tx.length} total'
                          : 'Latest $_collapsedCount of ${_tx.length}',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12),
                    ),
                ],
              ),
            ),
            IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh',
                onPressed: _load),
          ],
        ),
        const SizedBox(height: 10),
        if (!_loaded)
          _dashedBox(
            child: const Row(
              children: [
                SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                ),
                SizedBox(width: 12),
                Text('Loading transactions...',
                    style: TextStyle(color: AppColors.muted)),
              ],
            ),
          )
        else if (_tx.isEmpty)
          _dashedBox(
            child: const Row(
              children: [
                Icon(Icons.receipt_long_outlined,
                    color: AppColors.muted, size: 20),
                SizedBox(width: 12),
                Expanded(
                  child: Text('No transactions yet.',
                      style: TextStyle(color: AppColors.muted)),
                ),
              ],
            ),
          )
        else ...[
          AnimatedSize(
            duration: const Duration(milliseconds: 260),
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: Column(
              children: [
                for (final t in (_showAll
                    ? _tx
                    : _tx.take(_collapsedCount).toList()))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _transactionCard(t),
                  ),
              ],
            ),
          ),
          if (_tx.length > _collapsedCount)
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: () =>
                    setState(() => _showAll = !_showAll),
                icon: Icon(
                    _showAll
                        ? Icons.expand_less_rounded
                        : Icons.expand_more_rounded,
                    size: 19),
                label: Text(_showAll
                    ? 'Show less'
                    : 'View all ${_tx.length} transactions'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                  textStyle: const TextStyle(
                      fontSize: 13.5, fontWeight: FontWeight.w700),
                ),
              ),
            ),
        ],
        const SizedBox(height: 20),
        GlassCard(
          child: _tile(
            Icons.receipt_long_outlined,
            'Invoices',
            'All orders and downloadable receipts',
            () => Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => InvoicesScreen(session: widget.session),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Soft white card with a dashed border (receipt style).
  Widget _dashedBox({required Widget child}) {
    return CustomPaint(
      foregroundPainter: const _DashedBorderPainter(
        color: AppColors.cardBorder,
        radius: 18,
      ),
      child: Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(
          color: AppColors.card,
          borderRadius: BorderRadius.circular(18),
          boxShadow: AppColors.softShadow,
        ),
        child: child,
      ),
    );
  }

  Widget _transactionCard(dynamic raw) {
    final t = raw is Map ? raw : const {};
    final amount = (t['amount_bdt'] as num?) ?? 0;
    final credit = amount >= 0;
    final color = credit ? AppColors.green : AppColors.red;
    final status = _statusLabel(t);
    final statusColor = status == 'Completed'
        ? AppColors.green
        : (status == 'Pending' ? AppColors.amber : AppColors.red);
    final balanceAfter = t['balance_after'];
    return _dashedBox(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: credit ? AppColors.greenSoft : AppColors.redSoft,
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(
              credit
                  ? Icons.south_west_rounded
                  : Icons.north_east_rounded,
              color: color,
              size: 19,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _titleLabel('${t['reason'] ?? 'Transaction'}'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 13.5,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  balanceAfter == null
                      ? _dateLabel('${t['created_at'] ?? ''}')
                      : '${_dateLabel('${t['created_at'] ?? ''}')}'
                          ' · Balance BDT $balanceAfter',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      color: AppColors.muted, fontSize: 11.5),
                ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Text(
                '${credit ? '+' : '-'}BDT '
                '${_amountLabel(amount.abs())}',
                style: TextStyle(
                  fontWeight: FontWeight.w900,
                  fontSize: 13.5,
                  color: color,
                ),
              ),
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(
                    horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  status,
                  style: TextStyle(
                    color: statusColor,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  String _amountLabel(num amount) =>
      amount == amount.roundToDouble()
          ? '${amount.toInt()}'
          : amount.toStringAsFixed(2);

  /// Ledger rows have no status field (a row exists only once
  /// the balance moved), so they are Completed unless the
  /// backend ever sends an explicit status.
  String _statusLabel(Map<dynamic, dynamic> t) {
    final raw = '${t['status'] ?? ''}'.trim().toLowerCase();
    if (raw.isEmpty || raw == 'paid' || raw == 'success') {
      return 'Completed';
    }
    return raw[0].toUpperCase() + raw.substring(1);
  }

  String _titleLabel(String reason) {
    const known = {
      'wallet_topup': 'Add balance',
      'admin_adjustment': 'Balance adjustment',
      'referral': 'Referral bonus',
      'refund': 'Refund',
      'refund_server_create': 'Server refund',
    };
    final mapped = known[reason.trim().toLowerCase()];
    if (mapped != null) return mapped;
    final words = reason
        .replaceAll(RegExp(r'[_-]+'), ' ')
        .trim()
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .map((w) => w[0].toUpperCase() + w.substring(1));
    final title = words.join(' ');
    return title.isEmpty ? 'Transaction' : title;
  }

  /// Backend timestamps are UTC "yyyy-MM-dd HH:mm:ss".
  String _dateLabel(String raw) {
    final parsed =
        DateTime.tryParse('${raw.trim().replaceFirst(' ', 'T')}Z');
    if (parsed == null) return raw.trim();
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day} ${months[parsed.month - 1]} '
        '${parsed.year} · $hh:$mm UTC';
  }
}

/// Dashed rounded-rectangle border, drawn as a foreground
/// painter so the card fill/shadow stay untouched.
class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({required this.color, required this.radius});
  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4;
    final path = Path()
      ..addRRect(RRect.fromRectAndRadius(
        Offset.zero & size,
        Radius.circular(radius),
      ).deflate(0.7));
    const dash = 6.0;
    const gap = 5.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end =
            distance + dash > metric.length ? metric.length : distance + dash;
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance = end + gap;
      }
    }
  }

  @override
  bool shouldRepaint(_DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}

/// Dedicated Invoices page: order list + receipt download.
/// Moved out of the Wallet screen so one page is not crammed.
class InvoicesScreen extends StatefulWidget {
  const InvoicesScreen({super.key, required this.session});
  final Session session;

  @override
  State<InvoicesScreen> createState() => _InvoicesScreenState();
}

class _InvoicesScreenState extends State<InvoicesScreen> {
  List<dynamic> _orders = const [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.session.isDemo) {
      setState(() => _loading = false);
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final orders = await widget.session.api.getJson('/api/orders');
      if (mounted) {
        setState(() {
          _orders = (orders['orders'] as List?) ?? const [];
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _error = e.message;
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = 'Cannot load invoices.';
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Invoices'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh',
            onPressed: _load,
          ),
        ],
      ),
      body: PageBackground(
        child: RefreshIndicator(
          onRefresh: _load,
          color: AppColors.blue,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
            children: [
              if (widget.session.isDemo) ...[
                demoBanner(),
                const SizedBox(height: 14),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(
                    child: CircularProgressIndicator(color: AppColors.blue),
                  ),
                )
              else if (_error != null)
                GlassCard(
                  child: Row(
                    children: [
                      const Icon(Icons.cloud_off_outlined,
                          color: AppColors.red),
                      const SizedBox(width: 10),
                      Expanded(child: Text(_error!)),
                      TextButton(onPressed: _load, child: const Text('Retry')),
                    ],
                  ),
                )
              else if (_orders.isEmpty)
                const GlassCard(
                  child: Column(
                    children: [
                      Icon(Icons.receipt_long_outlined,
                          size: 40, color: AppColors.muted),
                      SizedBox(height: 12),
                      Text('No invoices yet',
                          style: TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 16,
                              color: AppColors.text)),
                      SizedBox(height: 4),
                      Text(
                        'Plan purchases, renewals and balance top-ups '
                        'will appear here with downloadable receipts.',
                        textAlign: TextAlign.center,
                        style:
                            TextStyle(color: AppColors.muted, height: 1.45),
                      ),
                    ],
                  ),
                )
              else
                GlassCard(
                  child: Column(
                    children: [
                      for (final o in _orders)
                        ListTile(
                          contentPadding: EdgeInsets.zero,
                          dense: true,
                          leading: const Icon(Icons.receipt_long_outlined,
                              color: AppColors.cyan, size: 19),
                          title: Text(
                              '${o['purpose']} - BDT ${o['amount_bdt']} '
                              '(${o['status']})',
                              style:
                                  const TextStyle(fontWeight: FontWeight.w700)),
                          subtitle: Text('${o['id']} - ${o['created_at']} UTC',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12)),
                          trailing: IconButton(
                            icon:
                                const Icon(Icons.download_outlined, size: 19),
                            tooltip: 'Download receipt',
                            onPressed: () async {
                              try {
                                final bytes = await widget.session.api
                                    .downloadBytes(
                                        '/api/orders/${o['id']}/receipt');
                                if (context.mounted) {
                                  await saveBytesToFile(context, bytes,
                                      'receipt-${o['id']}.txt');
                                }
                              } on ApiException catch (e) {
                                if (context.mounted) {
                                  showMessage(context, e.message);
                                }
                              }
                            },
                          ),
                        ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

// --------------------------------------------------------- account extras
/// Referral, Telegram notifications, password, sessions, support.
/// Shown on the Settings screen.
class AccountExtras extends StatefulWidget {
  const AccountExtras({super.key, required this.session});
  final Session session;

  @override
  State<AccountExtras> createState() => _AccountExtrasState();
}

class _AccountExtrasState extends State<AccountExtras> {
  Map<String, dynamic>? _referral;
  Map<String, dynamic>? _telegram;
  List<dynamic> _sessions = const [];
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (widget.session.isDemo) return;
    try {
      final ref = await widget.session.api.getJson('/api/referral');
      final tg = await widget.session.api.getJson('/api/telegram');
      final sess =
          await widget.session.api.getJson('/api/account/sessions');
      if (mounted) {
        setState(() {
          _referral = ref;
          _telegram = tg;
          _sessions = (sess['sessions'] as List?) ?? const [];
        });
      }
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (!await _guard(context, widget.session)) return;
    setState(() => _busy = true);
    try {
      await fn();
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Action failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final ref = _referral;
    final tg = _telegram;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 18),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Referral'),
              Text(
                widget.session.isDemo
                    ? 'Demo mode.'
                    : 'Your code: ${ref?['code'] ?? widget.session.user.referralCode ?? '-'}\n'
                        'Friends who register with it earn you '
                        '${ref?['percent'] ?? 10}% of their plan payments '
                        'as wallet balance.\n'
                        'Referred: ${ref?['referred_count'] ?? 0} - '
                        'earned BDT ${ref?['total_earned_bdt'] ?? 0}',
                style: const TextStyle(color: AppColors.muted, height: 1.5),
              ),
              const SizedBox(height: 10),
              OutlinedButton.icon(
                onPressed: () async {
                  final code = '${ref?['code'] ?? ''}';
                  if (code.isEmpty) return;
                  await Clipboard.setData(ClipboardData(text: code));
                  if (context.mounted) {
                    showMessage(context, 'Referral code copied.');
                  }
                },
                icon: const Icon(Icons.copy_outlined, size: 18),
                label: const Text('Copy referral code'),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Telegram notifications'),
              Text(
                tg == null
                    ? 'Crash, payment and expiry alerts on Telegram.'
                    : tg['configured'] != true
                        ? 'Not configured on the server yet '
                            '(TELEGRAM_BOT_TOKEN missing).'
                        : tg['linked'] == true
                            ? 'Linked. Crash, payment and expiry alerts '
                                'will arrive on Telegram.'
                            : 'Not linked yet. Get a code, then send '
                                '/start CODE to the notification bot.',
                style: const TextStyle(color: AppColors.muted, height: 1.5),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 9,
                runSpacing: 9,
                children: [
                  OutlinedButton.icon(
                    onPressed: _busy
                        ? null
                        : () => _run(() async {
                              final r = await widget.session.api
                                  .postJson('/api/telegram/link-code');
                              if (mounted) {
                                await showDialog<void>(
                                  context: context,
                                  builder: (_) => AlertDialog(
                                    title: const Text('Link Telegram'),
                                    content: SelectableText(
                                        '${r['instructions']}'),
                                    actions: [
                                      TextButton(
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                        child: const Text('Done'),
                                      ),
                                    ],
                                  ),
                                );
                              }
                            }),
                    icon: const Icon(Icons.link_outlined, size: 18),
                    label: const Text('Get link code'),
                  ),
                  if (tg?['linked'] == true) ...[
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                await widget.session.api
                                    .postJson('/api/telegram/test');
                                if (mounted) {
                                  showMessage(
                                      context, 'Test notification sent.');
                                }
                              }),
                      icon: const Icon(Icons.send_outlined, size: 18),
                      label: const Text('Send test'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _busy
                          ? null
                          : () => _run(() async {
                                await widget.session.api
                                    .postJson('/api/telegram/unlink');
                              }),
                      icon: const Icon(Icons.link_off_outlined, size: 18),
                      label: const Text('Unlink'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Security'),
              _tile(Icons.lock_outline, 'Change password',
                  'Other devices will be logged out', () async {
                if (!await _guard(context, widget.session)) return;
                if (!context.mounted) return;
                final current = await textDialog(
                    context, 'Change password', 'Current password',
                    obscure: true);
                if (current == null || !context.mounted) return;
                final next = await textDialog(
                    context, 'Change password', 'New password (6+ chars)',
                    obscure: true);
                if (next == null) return;
                await _run(() async {
                  final r = await widget.session.api
                      .postJson('/api/account/change-password', {
                    'current_password': current,
                    'new_password': next,
                  });
                  await widget.session.api.setToken('${r['token']}');
                  widget.session.realtime.restart();
                  if (mounted) {
                    showMessage(context,
                        'Password changed. Other devices logged out.');
                  }
                });
              }),
              _tile(Icons.devices_outlined, 'Login sessions',
                  '${_sessions.where((s) => s['revoked'] != true && s['revoked'] != 1).length} active',
                  () async {
                if (!await _guard(context, widget.session)) return;
                if (!context.mounted) return;
                await showDialog<void>(
                  context: context,
                  builder: (_) => AlertDialog(
                    title: const Text('Login sessions'),
                    content: SizedBox(
                      width: double.maxFinite,
                      child: ListView(
                        shrinkWrap: true,
                        children: [
                          for (final s in _sessions)
                            ListTile(
                              dense: true,
                              title: Text(
                                  '${(s['device'] as String?)?.isNotEmpty == true ? s['device'] : 'Unknown device'}'
                                  '${s['current'] == true ? ' (this device)' : ''}',
                                  style: const TextStyle(fontSize: 13)),
                              subtitle: Text(
                                  '${s['created_at']} UTC'
                                  '${s['revoked'] == true || s['revoked'] == 1 ? ' - revoked' : ''}',
                                  style: const TextStyle(fontSize: 12)),
                              trailing: (s['revoked'] == true ||
                                      s['revoked'] == 1 ||
                                      s['current'] == true)
                                  ? null
                                  : IconButton(
                                      icon: const Icon(
                                          Icons.logout_outlined,
                                          size: 18),
                                      tooltip: 'Revoke',
                                      onPressed: () async {
                                        await _run(() async {
                                          await widget.session.api.postJson(
                                              '/api/account/sessions/${s['jti']}/revoke');
                                        });
                                        if (context.mounted) {
                                          Navigator.of(context).pop();
                                        }
                                      },
                                    ),
                            ),
                        ],
                      ),
                    ),
                    actions: [
                      TextButton(
                        onPressed: () async {
                          await _run(() async {
                            await widget.session.api.postJson(
                                '/api/account/sessions/revoke-others');
                          });
                          if (context.mounted) {
                            Navigator.of(context).pop();
                            showMessage(
                                context, 'Other sessions logged out.');
                          }
                        },
                        child: const Text('Log out other devices'),
                      ),
                      TextButton(
                        onPressed: () => Navigator.of(context).pop(),
                        child: const Text('Close'),
                      ),
                    ],
                  ),
                );
              }),
              _tile(Icons.support_agent_outlined, 'Support tickets',
                  'Ask for help, admin replies here', () async {
                if (!await _guard(context, widget.session)) return;
                if (!context.mounted) return;
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) => TicketsScreen(session: widget.session)));
              }),
            ],
          ),
        ),
      ],
    );
  }
}

// --------------------------------------------------------------- tickets
class TicketsScreen extends StatefulWidget {
  const TicketsScreen({super.key, required this.session});
  final Session session;

  @override
  State<TicketsScreen> createState() => _TicketsScreenState();
}

class _TicketsScreenState extends State<TicketsScreen> {
  List<dynamic> _tickets = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final body = await widget.session.api.getJson('/api/tickets');
      if (mounted) {
        setState(() {
          _tickets = (body['tickets'] as List?) ?? const [];
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _newTicket() async {
    final subject =
        await textDialog(context, 'New ticket', 'Subject');
    if (subject == null || subject.isEmpty || !mounted) return;
    final body = await textDialog(context, 'New ticket', 'Message');
    if (body == null || body.isEmpty) return;
    try {
      await widget.session.api
          .postJson('/api/tickets', {'subject': subject, 'body': body});
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Support tickets')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _newTicket,
        backgroundColor: AppColors.blue,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add),
        label: const Text('New ticket'),
      ),
      body: PageBackground(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.cyan))
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
                children: [
                  if (_tickets.isEmpty)
                    const GlassCard(
                      child: Text('No tickets yet. Tap New ticket '
                          'if you need help.',
                          style: TextStyle(color: AppColors.muted)),
                    ),
                  for (final t in _tickets)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: GlassCard(
                        child: ListTile(
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.support_agent_outlined,
                              color: AppColors.cyan),
                          title: Text('#${t['id']} ${t['subject']}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800)),
                          subtitle: Text(
                              '${t['status']} - updated ${t['updated_at']} UTC',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12.5)),
                          trailing: const Icon(Icons.chevron_right,
                              color: AppColors.muted),
                          onTap: () async {
                            await Navigator.of(context).push(
                                MaterialPageRoute(
                                    builder: (_) => TicketDetailScreen(
                                        session: widget.session,
                                        ticketId: t['id'] as int)));
                            _load();
                          },
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}

class TicketDetailScreen extends StatefulWidget {
  const TicketDetailScreen(
      {super.key, required this.session, required this.ticketId});
  final Session session;
  final int ticketId;

  @override
  State<TicketDetailScreen> createState() => _TicketDetailScreenState();
}

class _TicketDetailScreenState extends State<TicketDetailScreen> {
  Map<String, dynamic>? _ticket;
  List<dynamic> _messages = const [];
  final _reply = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final body =
          await widget.session.api.getJson('/api/tickets/${widget.ticketId}');
      if (mounted) {
        setState(() {
          _ticket = body['ticket'] as Map<String, dynamic>?;
          _messages = (body['messages'] as List?) ?? const [];
        });
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
          title: Text(_ticket == null
              ? 'Ticket'
              : '#${_ticket!['id']} ${_ticket!['subject']}')),
      body: PageBackground(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(18, 10, 18, 10),
                children: [
                  for (final m in _messages)
                    Align(
                      alignment: m['sender'] == 'admin'
                          ? Alignment.centerLeft
                          : Alignment.centerRight,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 9),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 13, vertical: 10),
                        constraints: const BoxConstraints(maxWidth: 300),
                        decoration: BoxDecoration(
                          color: m['sender'] == 'admin'
                              ? AppColors.card
                              : AppColors.blue.withValues(alpha: 0.35),
                          borderRadius: BorderRadius.circular(24),
                          border:
                              Border.all(color: AppColors.cardBorder),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                                m['sender'] == 'admin' ? 'Support' : 'You',
                                style: const TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w900,
                                    color: AppColors.cyan)),
                            const SizedBox(height: 3),
                            Text('${m['body']}',
                                style: const TextStyle(height: 1.4)),
                            const SizedBox(height: 3),
                            Text('${m['created_at']} UTC',
                                style: const TextStyle(
                                    fontSize: 10.5,
                                    color: AppColors.muted)),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 6, 18, 18),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _reply,
                      decoration:
                          const InputDecoration(hintText: 'Reply...'),
                    ),
                  ),
                  const SizedBox(width: 9),
                  IconButton.filled(
                    onPressed: () async {
                      final text = _reply.text.trim();
                      if (text.isEmpty) return;
                      _reply.clear();
                      try {
                        await widget.session.api.postJson(
                            '/api/tickets/${widget.ticketId}/reply',
                            {'body': text});
                        await _load();
                      } on ApiException catch (e) {
                        if (context.mounted) {
                          showMessage(context, e.message);
                        }
                      }
                    },
                    icon: const Icon(Icons.send_outlined),
                  ),
                  IconButton(
                    tooltip: 'Close ticket',
                    onPressed: () async {
                      await widget.session.api.postJson(
                          '/api/tickets/${widget.ticketId}/close');
                      await _load();
                      if (context.mounted) {
                        showMessage(context, 'Ticket closed.');
                      }
                    },
                    icon: const Icon(Icons.check_circle_outline),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Edit requirements.txt (creates it first if missing). Packages in
/// it auto-install every time the bot container starts.
Future<void> openRequirementsEditor(
    BuildContext context, Session session, BotInfo bot) async {
  if (!await _guard(context, session)) return;
  String content;
  try {
    final body = await session.api.getJson(
        '/api/bots/${bot.id}/files/content?path=requirements.txt');
    content = '${body['content'] ?? ''}';
  } on ApiException catch (e) {
    if (!e.message.toLowerCase().contains('not found')) {
      if (context.mounted) showMessage(context, e.message);
      return;
    }
    try {
      await session.api.postJson('/api/bots/${bot.id}/files/create', {
        'path': 'requirements.txt',
        'content': '# One package per line, e.g.\n# python-telegram-bot\n',
      });
      content = '# One package per line, e.g.\n# python-telegram-bot\n';
    } on ApiException catch (err) {
      if (context.mounted) showMessage(context, err.message);
      return;
    }
  }
  if (!context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => FileEditScreen(
          session: session,
          bot: bot,
          path: 'requirements.txt',
          initialContent: content)));
  if (context.mounted) {
    showMessage(context,
        'Restart the bot so new packages install from requirements.txt.');
  }
}

/// Pick the startup .py file from the bot root and save it on the
/// server (container is recreated with the new start command).
/// Returns the chosen file, or null if cancelled.
Future<String?> showStartupPicker(
    BuildContext context, Session session, BotInfo bot) async {
  if (!await _guard(context, session)) return null;
  List<String> pyFiles;
  try {
    final body = await session.api.getJson('/api/bots/${bot.id}/files');
    pyFiles = [
      for (final e in (body['entries'] as List? ?? const []))
        if (e is Map && e['is_dir'] != true &&
            '${e['name']}'.toLowerCase().endsWith('.py'))
          '${e['path']}',
    ];
  } on ApiException catch (e) {
    if (context.mounted) showMessage(context, e.message);
    return null;
  }
  if (!context.mounted) return null;
  if (pyFiles.isEmpty) {
    showMessage(context,
        'No .py file in the bot root. Upload code first (Files tab).',
        type: ToastType.error);
    return null;
  }
  var selected =
      pyFiles.contains(bot.startupFile) ? bot.startupFile : pyFiles.first;
  final chosen = await showDialog<String>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setLocal) => AlertDialog(
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
        title: const Text('Startup file',
            style: TextStyle(fontWeight: FontWeight.w900)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'This file runs when the bot starts. '
              'requirements.txt installs automatically before it.',
              style: TextStyle(color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 14),
            DropdownButtonFormField<String>(
              value: selected,
              decoration:
                  const InputDecoration(labelText: 'Startup file'),
              items: [
                for (final f in pyFiles)
                  DropdownMenuItem(value: f, child: Text(f)),
              ],
              onChanged: (v) =>
                  setLocal(() => selected = v ?? selected),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(context).pop(selected),
            child: const Text('Save startup file'),
          ),
        ],
      ),
    ),
  );
  if (chosen == null || !context.mounted) return null;
  try {
    await session.api.putJson('/api/bots/${bot.id}/startup',
        {'startup_file': chosen});
    if (context.mounted) {
      showMessage(context,
          'Startup file set to $chosen. Container recreated.',
          type: ToastType.success);
    }
    return chosen;
  } on ApiException catch (e) {
    if (context.mounted) {
      if (isSuspendedError(e.message)) {
        await showSuspendedDialog(context,
            botName: bot.name,
            onSupport: () => Navigator.of(context).push(
                MaterialPageRoute(
                    builder: (_) => TicketsScreen(session: session))));
      } else {
        showMessage(context, e.message, type: ToastType.error);
      }
    }
    return null;
  }
}

// -------------------------------------------------------------- bot tools
/// Everything for one bot beyond start/stop/logs: files, env,
/// usage chart, renew/upgrade, clone, transfer, schedule,
/// backup/restore, delete.
class BotToolsScreen extends StatefulWidget {
  const BotToolsScreen({super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  State<BotToolsScreen> createState() => _BotToolsScreenState();
}

class _BotToolsScreenState extends State<BotToolsScreen> {
  List<dynamic> _samples = const [];
  bool _busy = false;
  final _coupon = TextEditingController();
  String _targetPlan = 'pro';
  late bool _autoRestart = widget.bot.autoRestart;

  @override
  void initState() {
    super.initState();
    _loadUsage();
  }

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  Future<void> _loadUsage() async {
    if (widget.session.isDemo) return;
    try {
      final body = await widget.session.api
          .getJson('/api/bots/${widget.bot.id}/usage?hours=24');
      if (mounted) {
        setState(() => _samples = (body['samples'] as List?) ?? const []);
      }
    } catch (_) {}
  }

  Future<void> _run(Future<void> Function() fn) async {
    if (!await _guard(context, widget.session)) return;
    setState(() => _busy = true);
    try {
      await fn();
      await _refreshUser(widget.session);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Action failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bot = widget.bot;
    return Scaffold(
      appBar: AppBar(title: Text('${bot.name} tools')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 10, 18, 32),
          children: [
            if (widget.session.isDemo) ...[
              demoBanner(),
              const SizedBox(height: 14),
            ],
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _sectionTitle('RAM / CPU - last 24 hours'),
                  if (_samples.isEmpty)
                    const Text(
                      'No usage samples yet. The server samples running '
                      'bots every few minutes.',
                      style: TextStyle(color: AppColors.muted, height: 1.45),
                    )
                  else ...[
                    SizedBox(
                      height: 130,
                      width: double.infinity,
                      child: CustomPaint(
                        painter: _UsagePainter(_samples, bot.ramMb),
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Row(
                      children: [
                        Icon(Icons.show_chart, size: 15,
                            color: AppColors.cyan),
                        SizedBox(width: 6),
                        Text('RAM (cyan)   ',
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12)),
                        Icon(Icons.show_chart, size: 15,
                            color: AppColors.amber),
                        SizedBox(width: 6),
                        Text('CPU % (amber)',
                            style: TextStyle(
                                color: AppColors.muted, fontSize: 12)),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            _sectionTitle('Files'),
            GlassCard(
              child: Column(
                children: [
                  _tile(Icons.folder_outlined, 'File manager',
                      'Create, edit, upload, extract zip, rename, download',
                      () async {
                    if (!await _guard(context, widget.session)) return;
                    if (!context.mounted) return;
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => FileManagerScreen(
                            session: widget.session, bot: bot)));
                  }),
                  _tile(Icons.play_circle_outline, 'Startup file',
                      'Currently: ${bot.startupFile} - tap to change',
                      () async {
                    await showStartupPicker(context, widget.session, bot);
                  }),
                  _tile(Icons.list_alt_outlined, 'Requirements.txt',
                      'Python packages that auto-install on start',
                      () async {
                    await openRequirementsEditor(
                        context, widget.session, bot);
                  }),
                  _tile(Icons.key_outlined, 'Env variables',
                      'Values stay hidden; saving restarts the bot',
                      () async {
                    if (!await _guard(context, widget.session)) return;
                    if (!context.mounted) return;
                    await Navigator.of(context).push(MaterialPageRoute(
                        builder: (_) => EnvEditorScreen(
                            session: widget.session, bot: bot)));
                  }),
                  _tile(Icons.schedule_outlined, 'Scheduled restart',
                      bot.restartSchedule == null
                          ? 'Daily restart at a set time (UTC)'
                          : 'Daily at ${bot.restartSchedule} UTC',
                      () => _scheduleDialog()),
                  _tile(Icons.copy_all_outlined, 'Clone bot',
                      'Copy code + env; clone shares expiry date',
                      () => _run(() async {
                            final r = await widget.session.api
                                .postJson('/api/bots/${bot.id}/clone');
                            if (mounted) {
                              showMessage(context,
                                  'Cloned as ${(r['bot'] as Map)['name']}. '
                                  '${r['note']}');
                            }
                          })),
                  _tile(Icons.swap_horiz_outlined, 'Transfer bot',
                      'Give this bot to another user by email', () async {
                    if (!await _guard(context, widget.session)) return;
                    if (!context.mounted) return;
                    final email = await textDialog(context, 'Transfer bot',
                        'Receiver email or username');
                    if (email == null || email.isEmpty || !mounted) return;
                    final ok = await confirmAction(
                        context,
                        'Transfer ${bot.name}?',
                        'The bot, its files and env vars will belong to '
                            '$email. You will lose access.',
                        'Transfer');
                    if (!ok) return;
                    await _run(() async {
                      final r = await widget.session.api.postJson(
                          '/api/bots/${bot.id}/transfer',
                          {'email': email, 'confirm': true});
                      if (mounted) {
                        showMessage(context, 'Transferred to ${r['to']}.');
                        Navigator.of(context).pop();
                      }
                    });
                  }),
                  _tile(Icons.backup_outlined, 'Download backup',
                      'Code zip (env secrets are NOT included)',
                      () => _run(() async {
                            final bytes = await widget.session.api
                                .downloadBytes('/api/bots/${bot.id}/backup');
                            if (mounted) {
                              await saveBytesToFile(
                                  context, bytes, '${bot.name}-backup.zip');
                            }
                          })),
                  _tile(Icons.restore_outlined, 'Restore from backup',
                      'Replace code from a backup zip', () async {
                    if (!await _guard(context, widget.session)) return;
                    final picked = await FilePicker.pickFiles(
                      type: FileType.custom,
                      allowedExtensions: ['zip'],
                    );
                    final file = picked.firstOrNull;
                    if (file?.path == null || !mounted) return;
                    final ok = await confirmAction(
                        context,
                        'Restore backup?',
                        'Current code will be replaced by the backup. '
                            'Env vars stay as they are.',
                        'Restore');
                    if (!ok) return;
                    await _run(() async {
                      await widget.session.api.uploadFiles(
                        '/api/bots/${bot.id}/restore',
                        files: [(path: file!.path!, name: file.name)],
                        field: 'file',
                      );
                      if (mounted) {
                        showMessage(context, 'Backup restored.');
                      }
                    });
                  }),
                ],
              ),
            ),
            const SizedBox(height: 14),
            _sectionTitle('Settings & billing'),
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Auto-start on crash',
                        style: TextStyle(fontWeight: FontWeight.w800)),
                    subtitle: const Text(
                        'If the server crashes, it will start again by '
                        'itself (max 3 restarts per hour). When off, a '
                        'crashed server stays stopped.',
                        style:
                            TextStyle(color: AppColors.muted, fontSize: 12.5)),
                    value: _autoRestart,
                    onChanged: _busy
                        ? null
                        : (v) async {
                            setState(() => _autoRestart = v);
                            await _run(() async {
                              final r = await widget.session.api.postJson(
                                  '/api/bots/${bot.id}/schedule',
                                  {'auto_restart': v});
                              if (mounted) {
                                setState(() =>
                                    _autoRestart = r['auto_restart'] == true);
                                showMessage(
                                    context,
                                    v
                                        ? 'Auto-start on crash is ON.'
                                        : 'Auto-start on crash is OFF. A crashed server will stay stopped.');
                              }
                            });
                          },
                  ),
                  const Divider(height: 28),
                  if (bot.isAdminSuspended)
                    const Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(Icons.lock_outline_rounded,
                            color: AppColors.red, size: 19),
                        SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'This server is suspended. Renew and '
                            'upgrade are unavailable — contact '
                            'support to lift the suspension.',
                            style: TextStyle(
                                color: AppColors.muted, height: 1.45),
                          ),
                        ),
                      ],
                    )
                  else ...[
                    if (bot.isExpiredSuspended) ...[
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.timer_off_outlined,
                              color: Color(0xFFC77400), size: 19),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'Server expired. Renew within '
                              '${bot.deletionTimeLeft} or it will '
                              'be deleted.',
                              style: const TextStyle(
                                  color: Color(0xFF9A5A12),
                                  fontWeight: FontWeight.w600,
                                  height: 1.45),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                    ],
                    _sectionTitle('Renew / upgrade this bot'),
                  TextField(
                    controller: _coupon,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Coupon code (optional)',
                      prefixIcon: Icon(Icons.local_offer_outlined),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  final matches = HostingPlan.all
                                      .where((pl) => pl.id == bot.planId);
                                  final price = matches.isEmpty
                                      ? null
                                      : matches.first.priceBdt;
                                  final ok = await confirmAction(
                                    context,
                                    'Renew ${bot.name}?',
                                    price == null
                                        ? 'Your wallet will be charged '
                                            'the ${bot.planName} plan '
                                            'price for 30 more days.'
                                        : 'BDT $price will be charged '
                                            'from your wallet for 30 '
                                            'more days.',
                                    'Confirm renew',
                                  );
                                  if (!ok || !mounted) return;
                                  await _run(() async {
                                    final r = await widget.session.api
                                        .postJson('/api/plan/renew', {
                                      'coupon_code': _coupon.text.trim(),
                                      'bot_id': bot.id,
                                    });
                                    if (mounted) {
                                      showMessage(context,
                                          'Renewed until ${r['plan_expires_at']} UTC.');
                                    }
                                  });
                                },
                          icon: const Icon(Icons.autorenew, size: 18),
                          label: const Text('Renew (wallet)'),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (!await _guard(
                                      context, widget.session)) {
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  await startPayment(
                                    context,
                                    api: widget.session.api,
                                    realtime: widget.session.realtime,
                                    purpose: 'renew',
                                    couponCode: _coupon.text.trim(),
                                    botId: bot.id,
                                    title: 'Renew ${bot.name}',
                                  );
                                  await _refreshUser(widget.session);
                                },
                          icon: const Icon(Icons.payments_outlined,
                              size: 18),
                          label: const Text('Renew (pay)'),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<String>(
                    value: _targetPlan,
                    decoration:
                        const InputDecoration(labelText: 'Upgrade to'),
                    items: [
                      for (final p in HostingPlan.all)
                        DropdownMenuItem(
                            value: p.id,
                            child: Text(
                                '${p.name} - ${p.ramMb} MB - BDT ${p.priceBdt}/mo')),
                    ],
                    onChanged: (v) =>
                        setState(() => _targetPlan = v ?? _targetPlan),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Upgrade charge is prorated by remaining days; '
                    'expiry stays the same and the container is '
                    'recreated with the new limits.',
                    style: TextStyle(color: AppColors.muted, height: 1.45),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () => _run(() async {
                                    final q = await widget.session.api
                                        .getJson(
                                            '/api/plan/upgrade-quote?plan_id=$_targetPlan');
                                    if (q['is_upgrade'] != true) {
                                      if (mounted) {
                                        showMessage(context,
                                            'That is not an upgrade for your current plan.');
                                      }
                                      return;
                                    }
                                    if (!mounted) return;
                                    final ok = await confirmAction(
                                        context,
                                        'Upgrade bot?',
                                        'Prorated charge: BDT '
                                            '${q['charge_bdt']} from wallet.',
                                        'Upgrade');
                                    if (!ok) return;
                                    final r = await widget.session.api
                                        .postJson('/api/plan/upgrade', {
                                      'plan_id': _targetPlan,
                                      'coupon_code': _coupon.text.trim(),
                                      'bot_id': bot.id,
                                    });
                                    if (mounted) {
                                      showMessage(context,
                                          'Upgraded to ${r['plan_name']} '
                                          '(charged BDT ${r['amount']}).');
                                    }
                                  }),
                          icon: const Icon(Icons.upgrade, size: 18),
                          label: const Text('Upgrade (wallet)'),
                        ),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (!await _guard(
                                      context, widget.session)) {
                                    return;
                                  }
                                  if (!context.mounted) return;
                                  await startPayment(
                                    context,
                                    api: widget.session.api,
                                    realtime: widget.session.realtime,
                                    planId: _targetPlan,
                                    purpose: 'upgrade',
                                    couponCode: _coupon.text.trim(),
                                    botId: bot.id,
                                    title: 'Upgrade ${bot.name}',
                                  );
                                  await _refreshUser(widget.session);
                                },
                          icon: const Icon(Icons.payments_outlined,
                              size: 18),
                          label: const Text('Upgrade (pay)'),
                        ),
                      ),
                    ],
                  ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            OutlinedButton.icon(
              onPressed: _busy
                  ? null
                  : () async {
                      if (!await _guard(context, widget.session)) return;
                      if (!context.mounted) return;
                      final ok = await confirmAction(
                          context,
                          'Delete ${bot.name}?',
                          'Container, code and env vars will be deleted '
                              'forever. Download a backup first if needed.',
                          'Delete');
                      if (!ok) return;
                      await _run(() async {
                        await widget.session.api
                            .deleteJson('/api/bots/${bot.id}');
                        if (mounted) {
                          showMessage(context, 'Bot deleted.');
                          Navigator.of(context).pop();
                        }
                      });
                    },
              icon: const Icon(Icons.delete_outline),
              label: const Text('Delete bot'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.red,
                side: BorderSide(
                    color: AppColors.red.withValues(alpha: 0.55)),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _scheduleDialog() async {
    if (!await _guard(context, widget.session)) return;
    if (!mounted) return;
    final autoRestart = _autoRestart;
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay.now(),
      helpText: 'Daily restart time (UTC)',
    );
    if (picked == null || !mounted) return;
    final hh = picked.hour.toString().padLeft(2, '0');
    final mm = picked.minute.toString().padLeft(2, '0');
    await _run(() async {
      final r = await widget.session.api.postJson(
          '/api/bots/${widget.bot.id}/schedule',
          {'time': '$hh:$mm', 'auto_restart': autoRestart});
      if (mounted) {
        showMessage(context,
            'Daily restart at ${r['restart_schedule']} UTC. '
            'Crash auto-restart: ${r['auto_restart'] == true ? 'on' : 'off'} '
            '(max 3 restarts/hour, then it stays crashed).');
      }
    });
  }
}

class _UsagePainter extends CustomPainter {
  _UsagePainter(this.samples, this.ramLimitMb);
  final List<dynamic> samples;
  final int ramLimitMb;

  @override
  void paint(Canvas canvas, Size size) {
    if (samples.isEmpty) return;
    final grid = Paint()
      ..color = AppColors.cardBorder
      ..strokeWidth = 1;
    for (var i = 0; i <= 3; i++) {
      final y = size.height * i / 3;
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }
    void line(double Function(dynamic) value, double max, Color color) {
      if (max <= 0) max = 1;
      final paint = Paint()
        ..color = color
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      final path = Path();
      for (var i = 0; i < samples.length; i++) {
        final x = samples.length == 1
            ? size.width / 2
            : size.width * i / (samples.length - 1);
        final frac = (value(samples[i]) / max).clamp(0.0, 1.0);
        final y = size.height - frac * size.height;
        if (i == 0) {
          path.moveTo(x, y);
        } else {
          path.lineTo(x, y);
        }
      }
      canvas.drawPath(path, paint);
    }

    line((s) => (s['ram_mb'] as num).toDouble(),
        ramLimitMb.toDouble(), AppColors.cyan);
    line((s) => (s['cpu_percent'] as num).toDouble(), 100,
        AppColors.amber);
  }

  @override
  bool shouldRepaint(_UsagePainter old) =>
      old.samples != samples || old.ramLimitMb != ramLimitMb;
}

// ------------------------------------------------------------ log tools
/// Search / download / clear logs. [onShowLogs] replaces the log
/// view text (used for search results).
class LogTools extends StatelessWidget {
  const LogTools({
    super.key,
    required this.session,
    required this.bot,
    required this.onShowLogs,
  });
  final Session session;
  final BotInfo bot;
  final void Function(String logs) onShowLogs;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        IconButton(
          icon: const Icon(Icons.search),
          tooltip: 'Search logs',
          onPressed: () async {
            if (!await _guard(context, session)) return;
            if (!context.mounted) return;
            final q = await textDialog(
                context, 'Search logs', 'Text to find',
                hint: 'error');
            if (q == null || q.isEmpty) return;
            try {
              final r = await session.api.getJson(
                  '/api/bots/${bot.id}/logs/search?q=${Uri.encodeQueryComponent(q)}');
              onShowLogs('${r['logs']}');
              if (context.mounted) {
                showMessage(context, '${r['lines']} matching lines.');
              }
            } on ApiException catch (e) {
              if (context.mounted) showMessage(context, e.message);
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.download_outlined),
          tooltip: 'Download logs',
          onPressed: () async {
            if (!await _guard(context, session)) return;
            try {
              final bytes = await session.api
                  .downloadBytes('/api/bots/${bot.id}/logs/download');
              if (context.mounted) {
                await saveBytesToFile(context, bytes, '${bot.name}-logs.txt');
              }
            } on ApiException catch (e) {
              if (context.mounted) showMessage(context, e.message);
            }
          },
        ),
        IconButton(
          icon: const Icon(Icons.delete_sweep_outlined),
          tooltip: 'Clear logs',
          onPressed: () async {
            if (!await _guard(context, session)) return;
            if (!context.mounted) return;
            final ok = await confirmAction(context, 'Clear logs?',
                'All current log lines will be removed.', 'Clear');
            if (!ok) return;
            try {
              await session.api.postJson('/api/bots/${bot.id}/logs/clear');
              onShowLogs('(logs cleared)');
              if (context.mounted) showMessage(context, 'Logs cleared.');
            } on ApiException catch (e) {
              if (context.mounted) showMessage(context, e.message);
            }
          },
        ),
      ],
    );
  }
}

// ----------------------------------------------------------- file manager
/// Full-screen file manager (Bot Tools entry). The actual manager
/// is [FileManagerView], which the bot detail Files tab embeds
/// directly so there is no intermediate "Open File Manager" card.
class FileManagerScreen extends StatelessWidget {
  const FileManagerScreen(
      {super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text('Files · ${bot.name}')),
      body: PageBackground(
        child: FileManagerView(session: session, bot: bot),
      ),
    );
  }
}

/// Embeddable file manager: toolbar (new file/folder, upload,
/// bulk select, refresh), search, folder navigation and the file
/// list. Needs a bounded height from its parent (the list is an
/// [Expanded] [ListView] that scrolls inside the tab/screen).
class FileManagerView extends StatefulWidget {
  const FileManagerView(
      {super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  State<FileManagerView> createState() => _FileManagerViewState();
}

class _FileManagerViewState extends State<FileManagerView> {
  String _path = '';
  List<dynamic> _entries = const [];
  bool _loading = true;
  final Set<String> _selected = {};
  bool _selectMode = false;
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load({String? path, String query = ''}) async {
    setState(() => _loading = true);
    try {
      final p = path ?? _path;
      final body = await widget.session.api.getJson(
          '/api/bots/${widget.bot.id}/files?path=${Uri.encodeQueryComponent(p)}'
          '&q=${Uri.encodeQueryComponent(query)}');
      if (mounted) {
        setState(() {
          _path = '${body['path'] ?? p}';
          _entries = (body['entries'] as List?) ?? const [];
          _loading = false;
          _selected.clear();
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showMessage(context, e.message);
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _parent {
    if (_path.isEmpty) return '';
    final parts = _path.split('/')..removeLast();
    return parts.join('/');
  }

  Future<void> _entryActions(Map<String, dynamic> e) async {
    final path = '${e['path']}';
    final isDir = e['is_dir'] == true;
    await showModalBottomSheet<void>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(path,
                  style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: Color(0xFF7A4A12))),
              subtitle:
                  Text(isDir ? 'Folder' : _sizeLabel(e['size'])),
            ),
            if (!isDir)
              ListTile(
                leading: const Icon(Icons.edit_outlined),
                title: const Text('Edit'),
                onTap: () async {
                  Navigator.of(context).pop();
                  await _editFile(path);
                },
              ),
            if (!isDir && path.toLowerCase().endsWith('.zip'))
              ListTile(
                leading: const Icon(Icons.folder_zip_outlined),
                title: const Text('Extract here (unzip)'),
                subtitle: const Text(
                    'Unzip into this folder on the server'),
                onTap: () async {
                  Navigator.of(context).pop();
                  try {
                    final r = await widget.session.api.postJson(
                        '/api/bots/${widget.bot.id}/files/extract',
                        {'path': path});
                    await _load();
                    if (mounted) {
                      showMessage(context,
                          'Extracted. ${r['note'] ?? ''}',
                          type: ToastType.success);
                    }
                  } on ApiException catch (err) {
                    if (mounted) showMessage(context, err.message);
                  }
                },
              ),
            if (!isDir)
              ListTile(
                leading: const Icon(Icons.download_outlined),
                title: const Text('Download'),
                onTap: () async {
                  Navigator.of(context).pop();
                  try {
                    final bytes = await widget.session.api.downloadBytes(
                        '/api/bots/${widget.bot.id}/files/download'
                        '?path=${Uri.encodeQueryComponent(path)}');
                    if (mounted) {
                      await saveBytesToFile(
                          context, bytes, path.split('/').last);
                    }
                  } on ApiException catch (err) {
                    if (mounted) showMessage(context, err.message);
                  }
                },
              ),
            ListTile(
              leading: const Icon(Icons.drive_file_rename_outline),
              title: const Text('Rename'),
              onTap: () async {
                Navigator.of(context).pop();
                final name = await textDialog(
                    context, 'Rename', 'New name',
                    initial: path.split('/').last);
                if (name == null || name.isEmpty) return;
                try {
                  await widget.session.api.postJson(
                      '/api/bots/${widget.bot.id}/files/rename',
                      {'path': path, 'new_name': name});
                  await _load();
                  if (mounted) {
                    showMessage(context,
                        'Renamed. Restart the bot to apply changes.');
                  }
                } on ApiException catch (err) {
                  if (mounted) showMessage(context, err.message);
                }
              },
            ),
            ListTile(
              leading:
                  const Icon(Icons.delete_outline, color: AppColors.red),
              title: const Text('Delete',
                  style: TextStyle(color: AppColors.red)),
              onTap: () async {
                Navigator.of(context).pop();
                final ok = await confirmAction(context, 'Delete $path?',
                    isDir
                        ? 'Folder and everything inside will be deleted.'
                        : 'This file will be deleted.',
                    'Delete');
                if (!ok) return;
                try {
                  await widget.session.api.deleteJson(
                      '/api/bots/${widget.bot.id}/files'
                      '?path=${Uri.encodeQueryComponent(path)}');
                  await _load();
                } on ApiException catch (err) {
                  if (mounted) showMessage(context, err.message);
                }
              },
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editFile(String path) async {
    try {
      final body = await widget.session.api.getJson(
          '/api/bots/${widget.bot.id}/files/content'
          '?path=${Uri.encodeQueryComponent(path)}');
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => FileEditScreen(
              session: widget.session,
              bot: widget.bot,
              path: path,
              initialContent: '${body['content'] ?? ''}')));
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _newFile() async {
    final name =
        await textDialog(context, 'New file', 'File name (e.g. main.py)');
    if (name == null || name.trim().isEmpty) return;
    final rel = _path.isEmpty ? name.trim() : '$_path/${name.trim()}';
    try {
      await widget.session.api.postJson(
          '/api/bots/${widget.bot.id}/files/create',
          {'path': rel, 'content': ''});
      await _load();
      if (mounted) await _editFile(rel);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _newFolder() async {
    final name = await textDialog(context, 'New folder', 'Folder name');
    if (name == null || name.isEmpty) return;
    try {
      await widget.session.api.postJson(
          '/api/bots/${widget.bot.id}/files/folder',
          {'path': _path.isEmpty ? name : '$_path/$name'});
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    }
  }

  Future<void> _uploadFiles() async {
    final picked = await FilePicker.pickFiles();
    final files = picked
        .where((f) => f.path != null)
        .map((f) => (path: f.path!, name: f.name))
        .toList();
    if (files.isEmpty) return;
    try {
      final r = await widget.session.api.uploadFiles(
        '/api/bots/${widget.bot.id}/files/upload',
        files: files,
        fields: {'path': _path},
      );
      await _load();
      if (mounted) {
        showMessage(
            context,
            'Uploaded ${(r['saved'] as List).length} file(s). '
            'Restart the bot to apply changes.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    }
  }

  /// Icon + colour per file type so rows scan quickly.
  ({IconData icon, Color color}) _fileStyle(String name, bool isDir) {
    if (isDir) {
      return (icon: Icons.folder_rounded, color: const Color(0xFFC77400));
    }
    final n = name.toLowerCase();
    if (n == 'requirements.txt') {
      return (icon: Icons.list_alt_outlined, color: AppColors.blue);
    }
    if (n.endsWith('.py')) {
      return (icon: Icons.code_rounded, color: AppColors.blue);
    }
    if (n.endsWith('.zip') || n.endsWith('.tar') || n.endsWith('.gz')) {
      return (
        icon: Icons.folder_zip_outlined,
        color: const Color(0xFF6D5CFF)
      );
    }
    if (n.endsWith('.json')) {
      return (icon: Icons.data_object_outlined, color: AppColors.green);
    }
    if (n.endsWith('.txt') || n.endsWith('.md') || n.endsWith('.log')) {
      return (icon: Icons.article_outlined, color: const Color(0xFF555A7D));
    }
    if (n.endsWith('.js') || n.endsWith('.ts')) {
      return (icon: Icons.javascript_outlined, color: AppColors.amber);
    }
    if (n.endsWith('.html') || n.endsWith('.css')) {
      return (icon: Icons.html_outlined, color: const Color(0xFFC77400));
    }
    if (n.endsWith('.png') ||
        n.endsWith('.jpg') ||
        n.endsWith('.jpeg') ||
        n.endsWith('.gif') ||
        n.endsWith('.webp')) {
      return (icon: Icons.image_outlined, color: const Color(0xFFFF6B9D));
    }
    if (n.endsWith('.mp3') || n.endsWith('.wav') || n.endsWith('.ogg')) {
      return (icon: Icons.audiotrack_outlined, color: AppColors.cyan);
    }
    if (n.endsWith('.mp4') || n.endsWith('.mkv') || n.endsWith('.webm')) {
      return (icon: Icons.movie_outlined, color: AppColors.cyan);
    }
    if (n.endsWith('.db') || n.endsWith('.sqlite') || n.endsWith('.sqlite3')) {
      return (icon: Icons.storage_outlined, color: const Color(0xFF555A7D));
    }
    if (n == '.env' ||
        n.endsWith('.env') ||
        n.endsWith('.ini') ||
        n.endsWith('.cfg') ||
        n.endsWith('.toml') ||
        n.endsWith('.yaml') ||
        n.endsWith('.yml')) {
      return (icon: Icons.tune_rounded, color: const Color(0xFF555A7D));
    }
    if (n.endsWith('.sh')) {
      return (icon: Icons.terminal_rounded, color: const Color(0xFF5050A0));
    }
    return (icon: Icons.description_outlined, color: AppColors.muted);
  }

  String _sizeLabel(dynamic size) {
    final bytes = size is num ? size.toDouble() : double.tryParse('$size');
    if (bytes == null) return '';
    if (bytes < 1024) return '${bytes.toStringAsFixed(0)} B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  String _modifiedLabel(dynamic modified) {
    if (modified == null) return '';
    final raw = '$modified'.trim();
    if (raw.isEmpty) return '';
    final parsed = BotInfo.parseBackendUtc(raw);
    if (parsed == null) return raw;
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    final hh = parsed.hour.toString().padLeft(2, '0');
    final mm = parsed.minute.toString().padLeft(2, '0');
    return '${parsed.day} ${months[parsed.month - 1]} ${parsed.year}, '
        '$hh:$mm UTC';
  }

  Widget _toolbarButton(IconData icon, String label, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: onTap,
      icon: Icon(icon, size: 16),
      label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
      style: OutlinedButton.styleFrom(
        foregroundColor: AppColors.text,
        backgroundColor: AppColors.card,
        side: const BorderSide(color: AppColors.cardBorder),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        minimumSize: const Size(0, 38),
        textStyle:
            const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.folder_open_outlined,
                      size: 17, color: AppColors.muted),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      _path.isEmpty ? '/ (server root)' : '/$_path',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12.5,
                        color: AppColors.muted,
                      ),
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.refresh_rounded, size: 19),
                    tooltip: 'Refresh files',
                    visualDensity: VisualDensity.compact,
                    onPressed: _loading ? null : () => _load(),
                  ),
                  IconButton(
                    icon: Icon(
                        _selectMode
                            ? Icons.check_box_outlined
                            : Icons.check_box_outline_blank,
                        size: 19),
                    tooltip: 'Bulk select',
                    visualDensity: VisualDensity.compact,
                    onPressed: () => setState(() {
                      _selectMode = !_selectMode;
                      _selected.clear();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: _toolbarButton(
                        Icons.note_add_outlined, 'New file', _newFile),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _toolbarButton(Icons.create_new_folder_outlined,
                        'New folder', _newFolder),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _toolbarButton(
                        Icons.upload_file_outlined, 'Upload', _uploadFiles),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              TextField(
                controller: _search,
                decoration: InputDecoration(
                  hintText: 'Search files...',
                  prefixIcon: const Icon(Icons.search, size: 19),
                  isDense: true,
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear, size: 18),
                    onPressed: () {
                      _search.clear();
                      _load();
                    },
                  ),
                ),
                onSubmitted: (q) => _load(query: q.trim()),
              ),
            ],
          ),
        ),
        if (_path.isNotEmpty)
          ListTile(
            dense: true,
            leading:
                const Icon(Icons.arrow_upward, color: AppColors.cyan, size: 19),
            title: const Text('.. (up one folder)'),
            onTap: () => _load(path: _parent),
          ),
        Expanded(
          child: _loading
              ? const Center(
                  child: CircularProgressIndicator(color: AppColors.blue))
              : _entries.isEmpty
                  ? _emptyState()
                  : ListView(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 20),
                      children: [
                        for (final raw in _entries)
                          Builder(builder: (context) {
                            final e = raw as Map<String, dynamic>;
                            final path = '${e['path']}';
                            final isDir = e['is_dir'] == true;
                            final style = _fileStyle('${e['name']}', isDir);
                            final size = _sizeLabel(e['size']);
                            final modified = _modifiedLabel(e['modified']);
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 10),
                              child: GlassCard(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 4),
                                child: ListTile(
                                  contentPadding:
                                      const EdgeInsets.symmetric(
                                          horizontal: 8),
                                  leading: _selectMode
                                      ? Checkbox(
                                          value: _selected.contains(path),
                                          onChanged: (v) => setState(() {
                                            if (v == true) {
                                              _selected.add(path);
                                            } else {
                                              _selected.remove(path);
                                            }
                                          }),
                                        )
                                      : Container(
                                          width: 40,
                                          height: 40,
                                          decoration: BoxDecoration(
                                            color: style.color
                                                .withValues(alpha: 0.1),
                                            borderRadius:
                                                BorderRadius.circular(16),
                                          ),
                                          child: Icon(style.icon,
                                              color: style.color, size: 20),
                                        ),
                                  title: Text(
                                      _search.text.isEmpty
                                          ? '${e['name']}'
                                          : path,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          fontWeight: FontWeight.w700,
                                          fontSize: 14)),
                                  subtitle: Text(
                                      isDir
                                          ? 'Folder'
                                          : [
                                              if (size.isNotEmpty) size,
                                              if (modified.isNotEmpty)
                                                modified,
                                            ].join(' · '),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: AppColors.muted,
                                          fontSize: 12)),
                                  trailing: _selectMode
                                      ? null
                                      : IconButton(
                                          icon: const Icon(Icons.more_vert),
                                          onPressed: () =>
                                              _entryActions(e),
                                        ),
                                  onTap: () {
                                    if (_selectMode) {
                                      setState(() {
                                        _selected.contains(path)
                                            ? _selected.remove(path)
                                            : _selected.add(path);
                                      });
                                    } else if (isDir) {
                                      _load(path: path);
                                    } else {
                                      _entryActions(e);
                                    }
                                  },
                                  onLongPress: () => setState(() {
                                    _selectMode = true;
                                    _selected.add(path);
                                  }),
                                ),
                              ),
                            );
                          }),
                      ],
                    ),
        ),
        if (_selectMode && _selected.isNotEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      try {
                        final bytes =
                            await widget.session.api.downloadBytes(
                          '/api/bots/${widget.bot.id}/files/bulk-download',
                          postData: {'paths': _selected.toList()},
                        );
                        if (mounted) {
                          await saveBytesToFile(
                              context, bytes, '${widget.bot.name}-files.zip');
                        }
                      } on ApiException catch (e) {
                        if (mounted) showMessage(context, e.message);
                      }
                    },
                    icon: const Icon(Icons.download_outlined, size: 18),
                    label: Text('Download (${_selected.length})'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      final ok = await confirmAction(
                          context,
                          'Delete ${_selected.length} item(s)?',
                          'Selected files/folders will be deleted.',
                          'Delete');
                      if (!ok) return;
                      try {
                        await widget.session.api.postJson(
                            '/api/bots/${widget.bot.id}/files/bulk-delete',
                            {'paths': _selected.toList()});
                        await _load();
                      } on ApiException catch (e) {
                        if (mounted) showMessage(context, e.message);
                      }
                    },
                    icon: const Icon(Icons.delete_outline, size: 18),
                    label: Text('Delete (${_selected.length})'),
                    style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.red),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _emptyState() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              width: 54,
              height: 54,
              decoration: BoxDecoration(
                color: AppColors.blue.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(24),
              ),
              child: const Icon(Icons.folder_open_outlined,
                  size: 27, color: AppColors.blue),
            ),
            const SizedBox(height: 12),
            const Text(
              'No files here yet',
              style: TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15.5,
                  color: AppColors.text),
            ),
            const SizedBox(height: 4),
            const Text(
              'Upload your bot files or create main.py to get started.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                FilledButton.icon(
                  onPressed: _uploadFiles,
                  icon: const Icon(Icons.upload_file_outlined, size: 17),
                  label: const Text('Upload files'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: _newFile,
                  icon: const Icon(Icons.note_add_outlined, size: 17),
                  label: const Text('New file'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

}

class FileEditScreen extends StatefulWidget {
  const FileEditScreen({
    super.key,
    required this.session,
    required this.bot,
    required this.path,
    required this.initialContent,
  });
  final Session session;
  final BotInfo bot;
  final String path;
  final String initialContent;

  @override
  State<FileEditScreen> createState() => _FileEditScreenState();
}

class _FileEditScreenState extends State<FileEditScreen> {
  late final _controller =
      TextEditingController(text: widget.initialContent);
  bool _saving = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.path),
        actions: [
          IconButton(
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
            tooltip: 'Save',
            onPressed: _saving
                ? null
                : () async {
                    setState(() => _saving = true);
                    try {
                      await widget.session.api.putJson(
                          '/api/bots/${widget.bot.id}/files/content',
                          {'path': widget.path, 'content': _controller.text});
                      if (mounted) {
                        showMessage(context,
                            'Saved. Restart the bot to apply changes.');
                        Navigator.of(context).pop();
                      }
                    } on ApiException catch (e) {
                      if (mounted) showMessage(context, e.message);
                    } finally {
                      if (mounted) setState(() => _saving = false);
                    }
                  },
          ),
        ],
      ),
      body: PageBackground(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: TextField(
            controller: _controller,
            expands: true,
            maxLines: null,
            minLines: null,
            textAlignVertical: TextAlignVertical.top,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            decoration: const InputDecoration(
              hintText: 'File content',
              alignLabelWithHint: true,
            ),
          ),
        ),
      ),
    );
  }
}

// ------------------------------------------------------------- env editor
class EnvEditorScreen extends StatefulWidget {
  const EnvEditorScreen(
      {super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  State<EnvEditorScreen> createState() => _EnvEditorScreenState();
}

class _EnvEditorScreenState extends State<EnvEditorScreen> {
  // key -> controller; existing values start as masked '***' which
  // the backend treats as "keep current value".
  final Map<String, TextEditingController> _rows = {};
  final Set<String> _removed = {};
  bool _loading = true;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final c in _rows.values) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final body =
          await widget.session.api.getJson('/api/bots/${widget.bot.id}/env');
      if (mounted) {
        setState(() {
          for (final v in (body['vars'] as List?) ?? const []) {
            _rows['${v['key']}'] = TextEditingController(text: '***');
          }
          _loading = false;
        });
      }
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _addVar() async {
    final key = await textDialog(context, 'Add env variable', 'KEY name',
        hint: 'BOT_TOKEN');
    if (key == null || key.isEmpty) return;
    final upper = key.toUpperCase();
    if (_rows.containsKey(upper)) {
      if (mounted) showMessage(context, 'That key already exists.');
      return;
    }
    setState(() => _rows[upper] = TextEditingController());
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final vars = <String, dynamic>{
        for (final e in _rows.entries)
          if (!_removed.contains(e.key)) e.key: e.value.text,
        for (final k in _removed) k: null,
      };
      final r = await widget.session.api.putJson(
          '/api/bots/${widget.bot.id}/env', {'vars': vars, 'apply': true});
      if (mounted) {
        showMessage(context,
            r['applied'] == true
                ? 'Env saved and bot container recreated.'
                : 'Env saved. Restart the bot to apply.');
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Env variables'),
        actions: [
          IconButton(
            icon: const Icon(Icons.add),
            tooltip: 'Add variable',
            onPressed: _addVar,
          ),
          IconButton(
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.save_outlined),
            tooltip: 'Save',
            onPressed: _saving ? null : _save,
          ),
        ],
      ),
      body: PageBackground(
        child: _loading
            ? const Center(
                child: CircularProgressIndicator(color: AppColors.cyan))
            : ListView(
                padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
                children: [
                  const Text(
                    'Existing values are hidden (***) and stay unchanged '
                    'unless you type a new value. Saving recreates the '
                    'bot container so new values apply.',
                    style: TextStyle(color: AppColors.muted, height: 1.45),
                  ),
                  const SizedBox(height: 16),
                  if (_rows.isEmpty)
                    const GlassCard(
                      child: Text('No env variables. Tap + to add one, '
                          'for example BOT_TOKEN.',
                          style: TextStyle(color: AppColors.muted)),
                    ),
                  for (final entry in _rows.entries)
                    if (!_removed.contains(entry.key))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: entry.value,
                                obscureText: entry.value.text == '***',
                                onChanged: (_) => setState(() {}),
                                decoration: InputDecoration(
                                  labelText: entry.key,
                                  hintText: 'New value',
                                ),
                              ),
                            ),
                            IconButton(
                              icon: const Icon(Icons.delete_outline,
                                  color: AppColors.red),
                              tooltip: 'Remove ${entry.key}',
                              onPressed: () =>
                                  setState(() => _removed.add(entry.key)),
                            ),
                          ],
                        ),
                      ),
                  const SizedBox(height: 8),
                  GradientButton(
                    label: 'Save env variables',
                    icon: Icons.save_outlined,
                    loading: _saving,
                    onPressed: _save,
                  ),
                ],
              ),
      ),
    );
  }
}

// ----------------------------------------------------------- github import
class GithubImportScreen extends StatefulWidget {
  const GithubImportScreen({super.key, required this.session});
  final Session session;

  @override
  State<GithubImportScreen> createState() => _GithubImportScreenState();
}

class _GithubImportScreenState extends State<GithubImportScreen> {
  final _name = TextEditingController();
  final _repo = TextEditingController();
  final _branch = TextEditingController();
  final _token = TextEditingController();
  final _env = TextEditingController();
  String _planId = 'starter';
  bool _busy = false;

  @override
  void dispose() {
    for (final c in [_name, _repo, _branch, _token, _env]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _import() async {
    if (!await _guard(context, widget.session)) return;
    if (_name.text.trim().isEmpty || _repo.text.trim().isEmpty) {
      if (mounted) showMessage(context, 'Bot name and repo URL needed.');
      return;
    }
    final env = <String, String>{};
    for (final line in _env.text.split('\n')) {
      final i = line.indexOf('=');
      if (i > 0) env[line.substring(0, i).trim()] = line.substring(i + 1).trim();
    }
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.postJson('/api/bots/github', {
        'name': _name.text.trim(),
        'plan_id': _planId,
        'repo_url': _repo.text.trim(),
        'branch': _branch.text.trim(),
        'env': env,
        if (_token.text.trim().isNotEmpty) 'token': _token.text.trim(),
      });
      _token.clear(); // never keep the GitHub token around
      if (mounted) {
        showMessage(context,
            'Imported ${(r['bot'] as Map)['name']} from GitHub.');
        Navigator.of(context).pop();
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Import failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Import from GitHub')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 12, 18, 32),
          children: [
            const Text(
              'Public repo with main.py in the root. Private repos need '
              'a GitHub token - it is used once for the download and '
              'never stored on the server or in the app.',
              style: TextStyle(color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Bot name',
                prefixIcon: Icon(Icons.smart_toy_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _repo,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Repo URL',
                hintText: 'https://github.com/owner/repo',
                prefixIcon: Icon(Icons.code_outlined),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _branch,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Branch (optional)',
                prefixIcon: Icon(Icons.account_tree_outlined),
              ),
            ),
            const SizedBox(height: 12),
            DropdownButtonFormField<String>(
              value: _planId,
              decoration: const InputDecoration(labelText: 'Plan'),
              items: [
                for (final p in HostingPlan.all)
                  DropdownMenuItem(
                      value: p.id,
                      child: Text(
                          '${p.name} - ${p.ramMb} MB - BDT ${p.priceBdt}/mo')),
              ],
              onChanged: (v) => setState(() => _planId = v ?? _planId),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _env,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Env variables (KEY=VALUE, one per line)',
                hintText: 'BOT_TOKEN=...',
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _token,
              obscureText: true,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'GitHub token (private repo only)',
                prefixIcon: Icon(Icons.key_outlined),
              ),
            ),
            const SizedBox(height: 20),
            GradientButton(
              label: 'Import bot',
              icon: Icons.download_outlined,
              loading: _busy,
              onPressed: _import,
            ),
          ],
        ),
      ),
    );
  }
}
