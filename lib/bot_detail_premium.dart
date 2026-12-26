import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'features.dart';
import 'models.dart';
import 'payment.dart';
import 'realtime.dart';
import 'screens.dart';
import 'theme.dart';

/// Full Pterodactyl-style white-theme server panel for YutaHost.
/// Keeps 100% real backend wiring: live WebSocket console, power actions,
/// suspended lock screen, Files, Startup/requirements, Env, Backups/Tools.
class BotDetailPremiumScreen extends StatefulWidget {
  const BotDetailPremiumScreen({
    super.key,
    required this.session,
    required this.bot,
  });
  final Session session;
  final BotInfo bot;

  @override
  State<BotDetailPremiumScreen> createState() =>
      _BotDetailPremiumScreenState();
}

enum _PanelTab { console, files, startup, env, tools, support }

class _BotDetailPremiumScreenState extends State<BotDetailPremiumScreen> {
  static const _terminalBg = Color(0xFF0B1220);
  static const _terminalBorder = Color(0xFF1F2937);
  static const _terminalText = Color(0xFFE2E8F0);

  late BotInfo _bot = widget.bot;
  _PanelTab _tab = _PanelTab.console;
  final List<String> _logLines = [];
  bool _logsLoading = false;
  String? _busyAction;
  Timer? _logTimer;
  Timer? _statsTimer;
  bool _suspendedShown = false;
  bool _renewBusy = false;
  bool _autoBusy = false;
  LiveLogStream? _live;
  StreamSubscription<String>? _lineSub;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  final ScrollController _logScroll = ScrollController();

  bool get _isSuspended => _bot.status.toLowerCase().contains('suspend');

  @override
  void initState() {
    super.initState();
    _live = LiveLogStream(() => widget.session.api, _bot.id);
    _lineSub = _live!.lines.listen(_appendLine);
    _live!.start();
    _logTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!(_live?.connected.value ?? false) && !_isSuspended) {
        _loadLogs(silent: true);
      }
    });
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted || !e.isBotEvent) return;
      if ('${e.data['bot_id'] ?? ''}' != _bot.id) return;
      final status = '${e.data['status'] ?? ''}';
      if (status.isNotEmpty) {
        setState(() => _bot = _bot.copyWith(status: status));
      }
      if (status == 'running' && (_live?.ended ?? false)) {
        _restartLive();
      }
      if (status == 'suspended') _showSuspendedOnce();
    });
    _statsTimer =
        Timer.periodic(const Duration(seconds: 3), (_) => _refreshStats());
    _refreshStats();
    if (_isSuspended) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _showSuspendedOnce());
    }
  }

  @override
  void dispose() {
    _logTimer?.cancel();
    _statsTimer?.cancel();
    _lineSub?.cancel();
    _eventsSub?.cancel();
    _live?.dispose();
    _logScroll.dispose();
    super.dispose();
  }

  Future<void> _refreshStats() async {
    if (!mounted || widget.session.isDemo) return;
    try {
      final bots = await widget.session.api.listBots();
      final updated = bots.where((b) => b.id == _bot.id);
      if (mounted && updated.isNotEmpty) {
        setState(() => _bot = updated.first);
      }
    } catch (_) {}
  }

  void _showSuspendedOnce() {
    if (_suspendedShown || !mounted) return;
    _suspendedShown = true;
    showSuspendedDialog(
      context,
      botName: _bot.name,
      onSupport: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => TicketsScreen(session: widget.session),
        ),
      ),
    ).then((_) => _suspendedShown = false);
  }

  void _appendLine(String line) {
    if (!mounted) return;
    setState(() {
      _logLines.add(line);
      if (_logLines.length > 500) {
        _logLines.removeRange(0, _logLines.length - 500);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScroll.hasClients) {
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      }
    });
  }

  void _restartLive() {
    setState(() => _logLines.clear());
    _live?.restart();
  }

  Future<void> _loadLogs({bool silent = false}) async {
    if (!silent) setState(() => _logsLoading = true);
    try {
      final logs = await widget.session.api.botLogs(_bot.id);
      if (!mounted) return;
      setState(() {
        _logLines
          ..clear()
          ..addAll(logs.isEmpty ? const ['No logs yet.'] : logs.split('\n'));
        _logsLoading = false;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        if (!silent) {
          _logLines
            ..clear()
            ..add(e.message);
        }
        _logsLoading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _logsLoading = false);
    }
  }

  Future<void> _refreshLogs() async {
    if (_live != null) {
      _restartLive();
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted && !(_live?.connected.value ?? false)) {
        await _loadLogs();
      }
    } else {
      await _loadLogs();
    }
  }

  Future<void> _action(String action) async {
    if (_isSuspended) {
      _showSuspendedOnce();
      return;
    }
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    setState(() => _busyAction = action);
    try {
      await widget.session.api.botAction(_bot.id, action);
      if (!mounted) return;
      showMessage(
        context,
        'Server $action request sent.',
        type: ToastType.success,
      );
      await Future<void>.delayed(const Duration(seconds: 2));
      await _refreshStats();
      if (!mounted) return;
      if (action == 'stop') {
        await _loadLogs(silent: true);
      } else {
        _restartLive();
      }
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) {
        if (isSuspendedError(e.message)) {
          setState(() => _bot = _bot.copyWith(status: 'suspended'));
          _showSuspendedOnce();
        } else {
          showMessage(context, e.message, type: ToastType.error);
        }
      }
    } catch (_) {
      if (mounted) {
        showMessage(
          context,
          'Action failed. Try again.',
          type: ToastType.error,
        );
      }
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  Future<void> _openTools() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BotToolsScreen(session: widget.session, bot: _bot),
      ),
    );
    await _refreshStats();
  }

  Future<void> _openFiles() async {
    if (_isSuspended) {
      _showSuspendedOnce();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FileManagerScreen(session: widget.session, bot: _bot),
      ),
    );
    await _refreshStats();
  }

  Future<void> _openEnv() async {
    if (_isSuspended) {
      _showSuspendedOnce();
      return;
    }
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EnvEditorScreen(session: widget.session, bot: _bot),
      ),
    );
    await _refreshStats();
  }

  Future<void> _copy(String value, String label) async {
    await Clipboard.setData(ClipboardData(text: value));
    if (mounted) {
      showMessage(context, 'Copied $label.', type: ToastType.success);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = _isSuspended ? AppColors.red : statusColor(_bot.status);
    final statusLabel = _bot.status.isEmpty
        ? 'Unknown'
        : _bot.status[0].toUpperCase() + _bot.status.substring(1);

    return Scaffold(
      backgroundColor: AppColors.bg,
      appBar: AppBar(
        title: Text(
          _bot.name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
        ),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh_rounded, size: 20),
            tooltip: 'Refresh server',
            onPressed: _refreshStats,
          ),
          IconButton(
            icon: const Icon(Icons.build_outlined, size: 20),
            tooltip: 'Backups, schedule, renew',
            onPressed: _openTools,
          ),
        ],
      ),
      body: PageBackground(
        child: Column(
          children: [
            _panelHeader(color, statusLabel),
            _tabStrip(),
            Expanded(
              child: RefreshIndicator(
                color: AppColors.blue,
                onRefresh: _refreshStats,
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
                  children: [
                    if (_isSuspended) ...[
                      _suspendedBanner(),
                      const SizedBox(height: 14),
                    ],
                    _renewCard(),
                    const SizedBox(height: 14),
                    _buildActiveTab(),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _panelHeader(Color statusCol, String statusLabel) {
    final shortId = _bot.id.length > 8 ? _bot.id.substring(0, 8) : _bot.id;
    return Container(
      width: double.infinity,
      color: AppColors.card,
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isSuspended
                    ? Icons.lock_outline_rounded
                    : _bot.isRunning
                        ? Icons.check_circle_outline_rounded
                        : Icons.pause_circle_outline_rounded,
                color: statusCol,
                size: 16,
              ),
              const SizedBox(width: 6),
              Text(
                statusLabel,
                style: TextStyle(
                  color: statusCol,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '· ${_bot.planName} · ${_bot.expiryCountdown}',
                style: const TextStyle(color: AppColors.muted, fontSize: 12),
                overflow: TextOverflow.ellipsis,
              ),
              const Spacer(),
              if (_live != null && !_isSuspended)
                LiveBadge(connected: _live!.connected),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            children: [
              GestureDetector(
                onTap: () => _copy(_bot.id, 'server ID'),
                child: Text(
                  'ID: $shortId',
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: AppColors.muted,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                'Entrypoint: ${_bot.startupFile}',
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 11.5,
                  color: AppColors.muted,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          // Pterodactyl Power Controls
          Row(
            children: [
              Expanded(
                child: _powerBtn(
                  label: 'Start',
                  icon: Icons.play_arrow_rounded,
                  action: 'start',
                  primary: true,
                  enabled: !_isSuspended && !_bot.isRunning,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _powerBtn(
                  label: 'Restart',
                  icon: Icons.restart_alt_rounded,
                  action: 'restart',
                  enabled: !_isSuspended,
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _powerBtn(
                  label: 'Stop',
                  icon: Icons.stop_rounded,
                  action: 'stop',
                  danger: true,
                  enabled: !_isSuspended && _bot.isRunning,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _powerBtn({
    required String label,
    required IconData icon,
    required String action,
    bool primary = false,
    bool danger = false,
    bool enabled = true,
  }) {
    final busy = _busyAction == action;
    final bg = !enabled
        ? const Color(0xFFF2F4F7)
        : primary
            ? AppColors.blue
            : danger
                ? const Color(0xFFFEF2F2)
                : AppColors.card;
    final fg = !enabled
        ? const Color(0xFF9CA3AF)
        : primary
            ? Colors.white
            : danger
                ? AppColors.red
                : AppColors.text;
    final border = !enabled
        ? const Color(0xFFE5E7EB)
        : primary
            ? AppColors.blue
            : danger
                ? const Color(0xFFFECACA)
                : AppColors.cardBorder;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: (busy || (_busyAction != null))
            ? null
            : enabled
                ? () => _action(action)
                : _isSuspended
                    ? _showSuspendedOnce
                    : null,
        child: Container(
          height: 40,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: border),
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (busy)
                SizedBox(
                  width: 14,
                  height: 14,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: fg,
                  ),
                )
              else
                Icon(icon, size: 17, color: fg),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tabStrip() {
    const items = [
      (_PanelTab.console, 'Console', Icons.terminal_rounded),
      (_PanelTab.files, 'Files', Icons.folder_outlined),
      (_PanelTab.startup, 'Startup', Icons.bolt_outlined),
      (_PanelTab.env, 'Env', Icons.tune_rounded),
      (_PanelTab.tools, 'Backups & Tools', Icons.archive_outlined),
      (_PanelTab.support, 'Support', Icons.support_agent_outlined),
    ];
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: AppColors.card,
        border: Border(
          top: BorderSide(color: Color(0xFFEEF0F3)),
          bottom: BorderSide(color: AppColors.cardBorder),
        ),
      ),
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        children: [
          for (final item in items)
            InkWell(
              onTap: () => setState(() => _tab = item.$1),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  border: Border(
                    bottom: BorderSide(
                      color: _tab == item.$1
                          ? AppColors.blue
                          : Colors.transparent,
                      width: 2,
                    ),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      item.$3,
                      size: 16,
                      color:
                          _tab == item.$1 ? AppColors.blue : AppColors.muted,
                    ),
                    const SizedBox(width: 6),
                    Text(
                      item.$2,
                      style: TextStyle(
                        fontSize: 13,
                        fontWeight: _tab == item.$1
                            ? FontWeight.w600
                            : FontWeight.w500,
                        color:
                            _tab == item.$1 ? AppColors.blue : AppColors.muted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }


  /// Per-server renew: expiry countdown with the date small below,
  /// and a Renew button offering wallet or gateway payment. Reuses
  /// the same backend renew calls the old Plans "My plan" card used
  /// (POST /api/plan/renew with bot_id, gateway purpose 'renew').
  Widget _renewCard() {
    final expired = _bot.isExpired;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
            color: expired ? const Color(0xFFFECACA) : AppColors.cardBorder),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: (expired ? AppColors.red : AppColors.blue)
                  .withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(Icons.schedule_outlined,
                color: expired ? AppColors.red : AppColors.blue, size: 21),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _bot.expiryCountdown,
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15,
                    color: expired ? AppColors.red : AppColors.text,
                  ),
                ),
                if (_bot.expiryDateLabel.isNotEmpty)
                  Text(
                    '${_bot.planName} plan · ${_bot.expiryDateLabel}',
                    style:
                        const TextStyle(color: AppColors.muted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 10),
          FilledButton.icon(
            onPressed: _renewBusy ? null : _renewSheet,
            icon: _renewBusy
                ? const SizedBox(
                    width: 15,
                    height: 15,
                    child: CircularProgressIndicator(
                        strokeWidth: 2, color: Colors.white),
                  )
                : const Icon(Icons.autorenew_rounded, size: 17),
            label: const Text('Renew'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
              elevation: 0,
              minimumSize: const Size(0, 44),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12)),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _renewSheet() async {
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    try {
      widget.session.user = await widget.session.api.me();
    } catch (_) {}
    if (!mounted) return;
    final balance = widget.session.user.balanceBdt;
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (_) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text('Renew ${_bot.name}',
                  style: const TextStyle(fontWeight: FontWeight.w900)),
              subtitle: Text(
                  '${_bot.expiryCountdown} · Wallet balance: '
                  'BDT ${balance.toStringAsFixed(0)}'),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined,
                  color: AppColors.green),
              title: const Text('Renew from wallet balance'),
              subtitle:
                  const Text('Instant, no gateway page'),
              onTap: () => Navigator.of(context).pop('wallet'),
            ),
            ListTile(
              leading: const Icon(Icons.payments_outlined,
                  color: AppColors.blue),
              title: const Text('Renew by bKash / Nagad / Card'),
              subtitle:
                  const Text('Opens the secure payment gateway page'),
              onTap: () => Navigator.of(context).pop('gateway'),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'gateway') {
      await startPayment(
        context,
        api: widget.session.api,
        realtime: widget.session.realtime,
        purpose: 'renew',
        botId: _bot.id,
        title: 'Renew ${_bot.name}',
      );
      await _refreshStats();
      return;
    }
    setState(() => _renewBusy = true);
    try {
      final r = await widget.session.api.postJson('/api/plan/renew', {
        'coupon_code': '',
        'bot_id': _bot.id,
      });
      try {
        widget.session.user = await widget.session.api.me();
      } catch (_) {}
      await _refreshStats();
      if (mounted) {
        showMessage(
          context,
          'Renewed until ${r['plan_expires_at']} UTC.',
          type: ToastType.success,
        );
      }
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Renew failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _renewBusy = false);
    }
  }

  /// Auto-start on crash toggle, wired to the backend auto_restart
  /// setting (POST /api/bots/{id}/schedule). On: a crashed server
  /// starts again by itself (max 3 restarts/hour). Off: a crashed
  /// server stays stopped until started manually.
  Widget _autoStartCard() {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 8, 8, 8),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.blue.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(Icons.restart_alt_rounded,
              color: AppColors.blue, size: 21),
        ),
        title: const Text(
          'Auto-start on crash',
          style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15,
              color: AppColors.text),
        ),
        subtitle: const Text(
          'If the server crashes, it will start again by itself. '
          'When off, a crashed server stays stopped.',
          style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4),
        ),
        value: _bot.autoRestart,
        onChanged: _autoBusy ? null : _setAutoRestart,
      ),
    );
  }

  Future<void> _setAutoRestart(bool value) async {
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    setState(() {
      _autoBusy = true;
      _bot = _bot.copyWith(autoRestart: value);
    });
    try {
      final r = await widget.session.api
          .postJson('/api/bots/${_bot.id}/schedule', {'auto_restart': value});
      if (mounted) {
        setState(
            () => _bot = _bot.copyWith(autoRestart: r['auto_restart'] == true));
        showMessage(
          context,
          value
              ? 'Auto-start on crash is ON.'
              : 'Auto-start on crash is OFF. A crashed server will stay stopped.',
          type: ToastType.success,
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _bot = _bot.copyWith(autoRestart: !value));
        showMessage(context, e.message, type: ToastType.error);
      }
    } catch (_) {
      if (mounted) {
        setState(() => _bot = _bot.copyWith(autoRestart: !value));
        showMessage(context, 'Could not save. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _autoBusy = false);
    }
  }

  Widget _suspendedBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFEF2F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFFECACA)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: const Color(0xFFFECACA)),
                ),
                child: const Icon(
                  Icons.lock_outline_rounded,
                  color: AppColors.red,
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'This server is suspended',
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 15,
                        color: Color(0xFF7F1D1D),
                      ),
                    ),
                    Text(
                      'Console, power controls, and file edits are locked',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFF991B1B),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          const Text(
            'Your server was suspended by the administrator or billing system. '
            'Your files and backups are preserved safely. Renew your plan or contact support to lift the suspension.',
            style: TextStyle(
              color: Color(0xFF7F1D1D),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) =>
                          TicketsScreen(session: widget.session),
                    ),
                  ),
                  icon: const Icon(Icons.support_agent_outlined, size: 17),
                  label: const Text('Contact support'),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.red,
                    foregroundColor: Colors.white,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _openTools,
                icon: const Icon(Icons.autorenew_rounded, size: 17),
                label: const Text('Renew'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTab() {
    switch (_tab) {
      case _PanelTab.console:
        return _consoleTab();
      case _PanelTab.files:
        return _actionCard(
          icon: Icons.folder_outlined,
          title: 'File Manager',
          subtitle:
              'Browse container files, create new scripts, edit code, upload files, rename, delete, or extract .zip archives.',
          buttonLabel: _isSuspended ? 'Locked while suspended' : 'Open File Manager',
          onPressed: _openFiles,
          disabled: _isSuspended,
        );
      case _PanelTab.startup:
        return _startupCard();
      case _PanelTab.env:
        return _actionCard(
          icon: Icons.tune_rounded,
          title: 'Environment Variables',
          subtitle:
              'Configure BOT_TOKEN, API_ID, API_HASH, and custom runtime secrets injected into your container on startup.',
          buttonLabel: _isSuspended ? 'Locked while suspended' : 'Manage Variables',
          onPressed: _openEnv,
          disabled: _isSuspended,
        );
      case _PanelTab.tools:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _autoStartCard(),
            const SizedBox(height: 14),
            _actionCard(
          icon: Icons.archive_outlined,
          title: 'Backups, Schedules & Billing',
          subtitle:
              'Create and restore backups, inspect CPU/RAM usage history, schedule auto-restarts, clone, transfer, or renew from wallet.',
              buttonLabel: 'Open Server Tools',
              onPressed: _openTools,
            ),
          ],
        );
      case _PanelTab.support:
        return _actionCard(
          icon: Icons.support_agent_outlined,
          title: 'Support Tickets',
          subtitle:
              'Need help with "${_bot.name}"? Open a ticket and include server ID: ${_bot.id}',
          buttonLabel: 'Open Tickets',
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => TicketsScreen(session: widget.session),
            ),
          ),
        );
    }
  }

  Widget _consoleTab() {
    final ramFrac = _bot.ramMb == 0
        ? 0.0
        : (_bot.ramUsedMb / _bot.ramMb).clamp(0.0, 1.0).toDouble();
    final cpuFrac = (_bot.cpuPercent / 100).clamp(0.0, 1.0).toDouble();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (_isSuspended)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 42, horizontal: 20),
            decoration: BoxDecoration(
              color: AppColors.card,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: const Column(
              children: [
                Icon(Icons.lock_outline_rounded,
                    size: 32, color: AppColors.muted),
                SizedBox(height: 10),
                Text(
                  'Console unavailable while suspended',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                SizedBox(height: 4),
                Text(
                  'Renew your server or contact support to restore console access.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
              ],
            ),
          )
        else ...[
          // Pterodactyl Dark Console Container
          Container(
            decoration: BoxDecoration(
              color: _terminalBg,
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: _terminalBorder),
            ),
            clipBehavior: Clip.antiAlias,
            child: Column(
              children: [
                Container(
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  decoration: const BoxDecoration(
                    color: Color(0xFF111827),
                    border: Border(
                      bottom: BorderSide(color: _terminalBorder),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Text(
                        'container@yutahost~',
                        style: TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: Color(0xFF93C5FD),
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const Spacer(),
                      LogTools(
                        session: widget.session,
                        bot: _bot,
                        onShowLogs: (logs) => setState(() {
                          _logLines
                            ..clear()
                            ..addAll(logs.split('\n'));
                        }),
                      ),
                      IconButton(
                        icon: const Icon(Icons.copy_rounded,
                            size: 16, color: Color(0xFF9CA3AF)),
                        tooltip: 'Copy logs',
                        onPressed: () =>
                            _copy(_logLines.join('\n'), 'console logs'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded,
                            size: 17, color: Color(0xFF9CA3AF)),
                        tooltip: 'Refresh logs',
                        onPressed: _logsLoading ? null : _refreshLogs,
                      ),
                    ],
                  ),
                ),
                Container(
                  width: double.infinity,
                  height: 290,
                  padding: const EdgeInsets.all(12),
                  child: _logsLoading && _logLines.isEmpty
                      ? const Center(
                          child: CircularProgressIndicator(
                            color: Color(0xFF60A5FA),
                            strokeWidth: 2.2,
                          ),
                        )
                      : SingleChildScrollView(
                          controller: _logScroll,
                          child: SelectableText(
                            _logLines.isEmpty
                                ? 'Waiting for live console output...'
                                : _logLines.join('\n'),
                            style: const TextStyle(
                              fontFamily: 'monospace',
                              fontSize: 11.5,
                              height: 1.5,
                              color: _terminalText,
                            ),
                          ),
                        ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 14),
        // Pterodactyl Resource Cards
        Row(
          children: [
            Expanded(
              child: _meterCard(
                label: 'CPU Load',
                value: '${_bot.cpuPercent.toStringAsFixed(1)}%',
                progress: _isSuspended ? 0 : cpuFrac,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _meterCard(
                label: 'Memory',
                value: '${_bot.ramUsedMb} / ${_bot.ramMb} MB',
                progress: _isSuspended ? 0 : ramFrac,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _infoCard('Uptime', _isSuspended ? '—' : _bot.uptime),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _infoCard('Expires', _bot.expiryCountdown,
                  subtitle: _bot.expiryDateLabel),
            ),
          ],
        ),
      ],
    );
  }

  Widget _meterCard({
    required String label,
    required String value,
    required double progress,
  }) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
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
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 14,
              fontWeight: FontWeight.w700,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: progress,
              minHeight: 4,
              color: AppColors.blue,
              backgroundColor: const Color(0xFFEEF0F3),
            ),
          ),
        ],
      ),
    );
  }

  Widget _infoCard(String label, String value, {String subtitle = ''}) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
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
          const SizedBox(height: 4),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontFamily: 'monospace',
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.text,
            ),
          ),
          if (subtitle.isNotEmpty) ...[
            const SizedBox(height: 2),
            Text(
              subtitle,
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _startupCard() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Startup Configuration',
            style: TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15.5,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Packages in requirements.txt install automatically every time the container starts.',
            style: TextStyle(color: AppColors.muted, fontSize: 13, height: 1.45),
          ),
          const SizedBox(height: 14),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.bg,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Text(
              'python3 -u ${_bot.startupFile}',
              style: const TextStyle(
                fontFamily: 'monospace',
                fontSize: 13,
                color: AppColors.text,
              ),
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: ElevatedButton.icon(
                  onPressed: _isSuspended
                      ? _showSuspendedOnce
                      : () async {
                          final chosen = await showStartupPicker(
                            context,
                            widget.session,
                            _bot,
                          );
                          if (chosen != null && mounted) {
                            setState(
                              () => _bot = _bot.copyWith(startupFile: chosen),
                            );
                          }
                        },
                  icon: const Icon(Icons.play_circle_outline, size: 17),
                  label: const Text('Startup file'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: _isSuspended
                      ? _showSuspendedOnce
                      : () => openRequirementsEditor(
                            context,
                            widget.session,
                            _bot,
                          ),
                  icon: const Icon(Icons.list_alt_outlined, size: 17),
                  label: const Text('Requirements'),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actionCard({
    required IconData icon,
    required String title,
    required String subtitle,
    required String buttonLabel,
    required VoidCallback onPressed,
    bool disabled = false,
  }) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 44,
            height: 44,
            decoration: BoxDecoration(
              color: (disabled ? AppColors.muted : AppColors.blue)
                  .withValues(alpha: 0.09),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              disabled ? Icons.lock_outline_rounded : icon,
              color: disabled ? AppColors.muted : AppColors.blue,
              size: 22,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            title,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              fontSize: 15.5,
              color: AppColors.text,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            subtitle,
            style: const TextStyle(
              color: AppColors.muted,
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 16),
          SizedBox(
            width: double.infinity,
            child: GradientButton(
              label: buttonLabel,
              onPressed: disabled ? _showSuspendedOnce : onPressed,
            ),
          ),
        ],
      ),
    );
  }
}
