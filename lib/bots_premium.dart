import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'bot_detail_premium.dart';
import 'features.dart';
import 'models.dart';
import 'realtime.dart';
import 'screens.dart';
import 'theme.dart';
import 'upload_premium.dart';

/// Premium bots list: each bot is a card with status pill and RAM bar.
/// Long-press (or the select icon) enters bulk mode; a floating action
/// bar then starts, stops, restarts, renews or deletes the selection.
class BotsPremiumScreen extends StatefulWidget {
  const BotsPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<BotsPremiumScreen> createState() => _BotsPremiumScreenState();
}

class _BotsPremiumScreenState extends State<BotsPremiumScreen> {
  static const _navy = Color(0xFF0F172A);

  List<BotInfo> _bots = const [];
  bool _loading = true;
  String? _error;
  bool _selectMode = false;
  bool _busyBulk = false;
  final Set<String> _selected = {};
  StreamSubscription<RealtimeEvent>? _eventsSub;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _load();
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted || !e.isBotEvent) return;
      // Instant status flip, then a silent REST re-sync for stats.
      final botId = '${e.data['bot_id'] ?? ''}';
      final status = '${e.data['status'] ?? ''}';
      if (status.isNotEmpty) {
        setState(() {
          _bots = [
            for (final b in _bots)
              if (b.id == botId) b.copyWith(status: status) else b,
          ];
        });
      }
      _load(silent: true);
    });
    // Status changes arrive by WebSocket instantly; poll keeps
    // CPU/RAM bars live and covers missed events.
    _fallbackTimer = Timer.periodic(const Duration(seconds: 5), (_) {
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
      final bots = await widget.session.api.listBots();
      if (!mounted) return;
      setState(() {
        _bots = bots;
        _loading = false;
        _error = null;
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
        if (!silent || _bots.isEmpty) _error = 'Cannot load bots.';
        _loading = false;
      });
    }
  }

  void _toggleSelect(String id) {
    setState(() {
      _selected.contains(id) ? _selected.remove(id) : _selected.add(id);
      if (_selected.isEmpty) _selectMode = false;
    });
  }

  void _exitSelect() {
    setState(() {
      _selectMode = false;
      _selected.clear();
    });
  }

  Future<bool> _confirm(String title, String message, String action,
      {bool danger = false}) async {
    final result = await showGeneralDialog<bool>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss',
      barrierColor: _navy.withValues(alpha: 0.35),
      transitionDuration: const Duration(milliseconds: 240),
      pageBuilder: (ctx, _, __) => Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 360),
            child: Material(
              color: Colors.transparent,
              child: Container(
                padding: const EdgeInsets.fromLTRB(22, 26, 22, 20),
                decoration: BoxDecoration(
                  color: AppColors.card,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: AppColors.cardBorder),
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 56,
                      height: 56,
                      decoration: BoxDecoration(
                        color: (danger ? AppColors.red : AppColors.blue)
                            .withValues(alpha: 0.12),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(
                        danger
                            ? Icons.delete_outline
                            : Icons.help_outline_rounded,
                        color: danger ? AppColors.red : AppColors.blue,
                        size: 28,
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(title,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppColors.text,
                            fontSize: 18,
                            fontWeight: FontWeight.w800)),
                    const SizedBox(height: 8),
                    Text(message,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            color: AppColors.muted, height: 1.5)),
                    const SizedBox(height: 22),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => Navigator.of(ctx).pop(false),
                            style: OutlinedButton.styleFrom(
                              foregroundColor: AppColors.text,
                              side: const BorderSide(
                                  color: AppColors.cardBorder),
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: FilledButton(
                            onPressed: () => Navigator.of(ctx).pop(true),
                            style: FilledButton.styleFrom(
                              backgroundColor:
                                  danger ? AppColors.red : AppColors.blue,
                              minimumSize: const Size.fromHeight(48),
                              shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16)),
                            ),
                            child: Text(action,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      transitionBuilder: (ctx, anim, _, child) {
        final curved =
            CurvedAnimation(parent: anim, curve: Curves.easeOutBack);
        return FadeTransition(
          opacity: anim,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.9, end: 1).animate(curved),
            child: child,
          ),
        );
      },
    );
    return result ?? false;
  }

  Future<void> _bulk(String action) async {
    if (_selected.isEmpty || _busyBulk) return;
    final count = _selected.length;
    if (action == 'delete' || action == 'renew') {
      final ok = await _confirm(
        action == 'delete'
            ? 'Delete $count bot${count == 1 ? '' : 's'}?'
            : 'Renew $count bot${count == 1 ? '' : 's'}?',
        action == 'delete'
            ? 'Selected bots will be deleted permanently. This cannot be undone.'
            : 'Each selected bot renews from your wallet at its plan price.',
        action == 'delete' ? 'Delete' : 'Renew',
        danger: action == 'delete',
      );
      if (!ok) return;
    }
    setState(() => _busyBulk = true);
    try {
      final r = await widget.session.api.postJson('/api/bots/bulk', {
        'action': action,
        'bot_ids': _selected.toList(),
      });
      final results = (r['results'] as List?) ?? const [];
      final okCount = results.where((x) => x['ok'] == true).length;
      if (mounted) {
        showMessage(
          context,
          '${_title(action)}: $okCount of ${results.length} succeeded.',
          type: okCount == results.length
              ? ToastType.success
              : ToastType.warning,
        );
        _exitSelect();
      }
      await _load(silent: true);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } finally {
      if (mounted) setState(() => _busyBulk = false);
    }
  }

  Future<void> _openBot(BotInfo bot) async {
    if (bot.status == 'suspended') {
      await showSuspendedDialog(
        context,
        botName: bot.name,
        onSupport: () => Navigator.of(context).push(MaterialPageRoute(
            builder: (_) => TicketsScreen(session: widget.session))),
      );
      if (!mounted) return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) =>
            BotDetailPremiumScreen(session: widget.session, bot: bot),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final running = _bots.where((b) => b.isRunning).length;
    final hasBar = _selectMode && _selected.isNotEmpty;
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: () => _load(),
          color: AppColors.blue,
          child: ListView(
            padding: EdgeInsets.fromLTRB(18, 12, 18, hasBar ? 200 : 110),
            children: [
              FadeSlideIn(child: _header()),
              const SizedBox(height: 14),
              FadeSlideIn(delayMs: 40, child: _summary(running)),
              const SizedBox(height: 18),
              _body(),
            ],
          ),
        ),
        if (hasBar)
          Positioned(
            left: 14,
            right: 14,
            bottom: 14,
            child: _bulkBar(),
          )
        else
          Positioned(
            right: 18,
            bottom: 96,
            child: FloatingActionButton.extended(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
              elevation: 2,
              icon: const Icon(Icons.upload_file_outlined),
              label: const Text('Upload Bot',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        UploadBotPremiumScreen(session: widget.session),
                  ),
                );
                _load(silent: true);
              },
            ),
          ),
      ],
    );
  }

  Widget _header() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'My bots',
                style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text),
              ),
              Text(
                _selectMode
                    ? '${_selected.length} selected'
                    : '${_bots.length} total',
                style: const TextStyle(color: AppColors.muted, fontSize: 13),
              ),
            ],
          ),
        ),
        LiveBadge(connected: widget.session.realtime.connected),
        const SizedBox(width: 4),
        IconButton(
          tooltip: _selectMode ? 'Cancel selection' : 'Select bots',
          icon: Icon(
            _selectMode ? Icons.close : Icons.checklist_rtl,
            color: AppColors.blue,
          ),
          onPressed: _selectMode
              ? _exitSelect
              : () => setState(() => _selectMode = true),
        ),
      ],
    );
  }

  Widget _summary(int running) {
    final total = _bots.length;
    final frac = total == 0 ? 0.0 : running / total;
    return _card(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Text('Running',
                  style: TextStyle(color: AppColors.muted, fontSize: 13)),
              const Spacer(),
              Text(
                '$running of $total',
                style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: AppColors.text),
              ),
            ],
          ),
          const SizedBox(height: 10),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 6,
              backgroundColor: AppColors.cardBorder,
              color: AppColors.green,
            ),
          ),
        ],
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Padding(
        padding: EdgeInsets.all(30),
        child: Center(
          child: CircularProgressIndicator(color: AppColors.blue),
        ),
      );
    }
    if (_error != null) {
      return _card(
        child: Row(
          children: [
            const Icon(Icons.cloud_off_outlined, color: AppColors.red),
            const SizedBox(width: 10),
            Expanded(
              child: Text(_error!,
                  style: const TextStyle(color: AppColors.text)),
            ),
            TextButton(onPressed: _load, child: const Text('Retry')),
          ],
        ),
      );
    }
    if (_bots.isEmpty) {
      return _card(
        child: const Column(
          children: [
            Icon(Icons.smart_toy_outlined, size: 40, color: AppColors.muted),
            SizedBox(height: 12),
            Text('No bots yet',
                style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 16,
                    color: AppColors.text)),
            SizedBox(height: 4),
            Text(
              'Tap Upload Bot to add your .py or .zip file.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, height: 1.45),
            ),
          ],
        ),
      );
    }
    return Column(
      children: [
        for (var i = 0; i < _bots.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: FadeSlideIn(
              delayMs: 40 * i,
              child: _botCard(_bots[i]),
            ),
          ),
      ],
    );
  }

  Widget _botCard(BotInfo bot) {
    final selected = _selected.contains(bot.id);
    final color = statusColor(bot.status);
    final ramFrac = bot.ramMb == 0
        ? 0.0
        : (bot.ramUsedMb / bot.ramMb).clamp(0, 1).toDouble();
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: () {
          if (_selectMode) {
            _toggleSelect(bot.id);
          } else {
            _openBot(bot);
          }
        },
        onLongPress: () {
          if (_selectMode) return;
          setState(() {
            _selectMode = true;
            _selected.add(bot.id);
          });
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.blue.withValues(alpha: 0.05)
                : AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: selected ? AppColors.blue : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (_selectMode) ...[
                    AnimatedContainer(
                      duration: const Duration(milliseconds: 180),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: selected ? AppColors.blue : AppColors.card,
                        border: Border.all(
                          color: selected
                              ? AppColors.blue
                              : AppColors.cardBorder,
                          width: 1.5,
                        ),
                      ),
                      child: selected
                          ? const Icon(Icons.check,
                              color: Colors.white, size: 14)
                          : null,
                    ),
                    const SizedBox(width: 12),
                  ],
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: AppColors.blue.withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Icon(Icons.terminal_outlined,
                        color: AppColors.blue, size: 21),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          bot.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              color: AppColors.text),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          '${bot.planName} - expires ${bot.expiresAt}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  _statusPill(bot.status, color),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  const Text('RAM',
                      style: TextStyle(color: AppColors.muted, fontSize: 11)),
                  const Spacer(),
                  Text('${bot.ramUsedMb} / ${bot.ramMb} MB',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 11)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: ramFrac,
                  minHeight: 6,
                  backgroundColor: AppColors.cardBorder,
                  color: AppColors.blue,
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  const Text('CPU',
                      style: TextStyle(color: AppColors.muted, fontSize: 11)),
                  const Spacer(),
                  Text('${bot.cpuPercent.toStringAsFixed(1)}%',
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 11)),
                ],
              ),
              const SizedBox(height: 6),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  value: (bot.cpuPercent / 100).clamp(0, 1).toDouble(),
                  minHeight: 6,
                  backgroundColor: AppColors.cardBorder,
                  color: AppColors.green,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _statusPill(String status, Color color) {
    final label = status.isEmpty
        ? 'Unknown'
        : status[0].toUpperCase() + status.substring(1);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 6,
            height: 6,
            decoration: BoxDecoration(shape: BoxShape.circle, color: color),
          ),
          const SizedBox(width: 6),
          Text(label,
              style: TextStyle(
                  color: color, fontSize: 11, fontWeight: FontWeight.w800)),
        ],
      ),
    );
  }

  Widget _bulkBar() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder),
        boxShadow: [
          BoxShadow(
            color: _navy.withValues(alpha: 0.12),
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('${_selected.length} selected',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.text)),
              const Spacer(),
              TextButton(onPressed: _exitSelect, child: const Text('Clear')),
            ],
          ),
          const SizedBox(height: 6),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _actionChip('Start', 'start', Icons.play_arrow_rounded),
                _actionChip('Stop', 'stop', Icons.stop_rounded),
                _actionChip('Restart', 'restart', Icons.restart_alt_rounded),
                _actionChip('Renew', 'renew', Icons.autorenew_rounded),
                _actionChip('Delete', 'delete', Icons.delete_outline_rounded,
                    danger: true),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _actionChip(String label, String action, IconData icon,
      {bool danger = false}) {
    final color = danger ? AppColors.red : AppColors.blue;
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: OutlinedButton.icon(
        onPressed: _busyBulk ? null : () => _bulk(action),
        icon: Icon(icon, size: 17),
        label: Text(label),
        style: OutlinedButton.styleFrom(
          foregroundColor: color,
          side: BorderSide(color: color.withValues(alpha: 0.4)),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          minimumSize: const Size(0, 40),
          shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12)),
        ),
      ),
    );
  }

  Widget _card({required Widget child, EdgeInsets? padding}) {
    return Container(
      width: double.infinity,
      padding: padding ?? const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: child,
    );
  }

  String _title(String action) {
    if (action.isEmpty) return action;
    return action[0].toUpperCase() + action.substring(1);
  }
}
