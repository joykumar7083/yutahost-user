import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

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
    this.initialTab = BotDetailTab.console,
  });
  final Session session;
  final BotInfo bot;

  /// Tab opened first. Create Server opens on Files so the user
  /// uploads their bot files right away.
  final BotDetailTab initialTab;

  @override
  State<BotDetailPremiumScreen> createState() =>
      _BotDetailPremiumScreenState();
}

enum BotDetailTab { console, files, startup, env, tools, support }

class _BotDetailPremiumScreenState extends State<BotDetailPremiumScreen> {
  static const _terminalBg = Color(0xFF17182B);
  static const _terminalBorder = Color(0xFF1F2937);
  static const _terminalText = Color(0xFFE2E8F0);

  late BotInfo _bot = widget.bot;
  late BotDetailTab _tab = widget.initialTab;
  final List<String> _logLines = [];
  bool _logsLoading = false;
  String? _busyAction;
  Timer? _logTimer;
  Timer? _statsTimer;
  Timer? _minuteTimer;
  bool _suspendedShown = false;
  bool _renewBusy = false;
  bool _autoBusy = false;
  bool _webBusy = false;
  String? _webError;
  late final TextEditingController _webPortController;
  LiveLogStream? _live;
  StreamSubscription<String>? _lineSub;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  final ScrollController _logScroll = ScrollController();

  bool get _isSuspended => _bot.isSuspended;

  /// Admin/billing suspension: renew blocked, contact support.
  bool get _isAdminSuspended => _bot.isAdminSuspended;

  /// Expired-plan auto-suspension: renew allowed in the 2-day
  /// grace window, then the server is deleted.
  bool get _isExpiredSuspended => _bot.isExpiredSuspended;

  bool get _isCrashed => _bot.isCrashed;

  @override
  void initState() {
    super.initState();
    _webPortController =
        TextEditingController(text: '${widget.bot.containerPort}');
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
      if (status == 'suspended') {
        // The event may not carry suspend_reason; re-sync first so
        // an expired suspension shows the renew banner, not the
        // admin-suspended dialog.
        _refreshStats().then((_) {
          if (mounted && _isAdminSuspended) _showSuspendedOnce();
        });
      }
    });
    _statsTimer =
        Timer.periodic(const Duration(seconds: 3), (_) => _refreshStats());
    // Tick the deletion countdown every minute even if a stats
    // refresh fails.
    _minuteTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted && _isExpiredSuspended) setState(() {});
    });
    _refreshStats();
    if (_isAdminSuspended) {
      WidgetsBinding.instance
          .addPostFrameCallback((_) => _showSuspendedOnce());
    }
  }

  @override
  void dispose() {
    _logTimer?.cancel();
    _statsTimer?.cancel();
    _minuteTimer?.cancel();
    _lineSub?.cancel();
    _eventsSub?.cancel();
    _live?.dispose();
    _logScroll.dispose();
    _webPortController.dispose();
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
    if (_isExpiredSuspended) {
      _showExpiredDialog();
      return;
    }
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

  void _showExpiredDialog() {
    if (!mounted) return;
    showPremiumDialog(
      context,
      icon: Icons.timer_off_outlined,
      color: const Color(0xFFC77400),
      title: 'Server expired',
      message:
          '"${_bot.name}" expired and is suspended. Renew within '
          '${_bot.deletionTimeLeft} or the server will be deleted. '
          'Use the Renew button on the Console tab.',
    );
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
      if (!mounted) return;
      // A failed start can flip the server to crashed (e.g.
      // missing startup file) or suspended; re-sync so the header
      // pill and buttons match the backend before explaining.
      await _refreshStats();
      if (!mounted) return;
      if (isSuspendedError(e.message)) {
        if (_isExpiredSuspended) {
          _showExpiredDialog();
        } else {
          if (!_isSuspended) {
            setState(() => _bot = _bot.copyWith(status: 'suspended'));
          }
          _showSuspendedOnce();
        }
      } else {
        await _showActionError(action, e.message);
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

  /// Backend power-action failures (e.g. the 400 "Startup file
  /// main.py not found...") get a dialog, not a short toast, so
  /// the reason is actually readable. Missing-startup errors offer
  /// a direct jump to the Files tab.
  Future<void> _showActionError(String action, String message) async {
    final missingStartup =
        message.toLowerCase().contains('startup file');
    if (!missingStartup) {
      await showPremiumDialog(
        context,
        icon: Icons.error_outline_rounded,
        color: AppColors.red,
        title: 'Could not $action server',
        message: message,
      );
      return;
    }
    final openFiles = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: AppColors.card,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(26),
          side: const BorderSide(color: AppColors.cardBorder),
        ),
        icon: Container(
          width: 48,
          height: 48,
          decoration: BoxDecoration(
            color: const Color(0xFFFFF3E0),
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: const Color(0xFFFFE0B8)),
          ),
          child: const Icon(Icons.folder_off_outlined,
              color: Color(0xFFC77400), size: 24),
        ),
        title: const Text('Startup file missing',
            textAlign: TextAlign.center),
        content: Text(
          message,
          textAlign: TextAlign.center,
          style: const TextStyle(
              color: AppColors.muted, fontSize: 13.5, height: 1.5),
        ),
        actionsAlignment: MainAxisAlignment.center,
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Close'),
          ),
          FilledButton.icon(
            onPressed: () => Navigator.of(ctx).pop(true),
            icon: const Icon(Icons.folder_outlined, size: 17),
            label: const Text('Open Files'),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.blue,
              foregroundColor: Colors.white,
              elevation: 0,
            ),
          ),
        ],
      ),
    );
    if (openFiles == true && mounted) {
      setState(() => _tab = BotDetailTab.files);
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
    final color = _isAdminSuspended
        ? AppColors.red
        : _isExpiredSuspended
            ? const Color(0xFFC77400)
            : statusColor(_bot.status);
    final statusLabel = _isExpiredSuspended
        ? 'Expired'
        : _bot.status.isEmpty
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
            tooltip: 'Server tools',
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
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) => FadeTransition(
                  opacity: animation,
                  child: SlideTransition(
                    position: Tween<Offset>(
                      begin: const Offset(0, 0.02),
                      end: Offset.zero,
                    ).animate(animation),
                    child: child,
                  ),
                ),
                child: KeyedSubtree(
                  key: ValueKey<BotDetailTab>(_tab),
                  child: _tabBody(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Tab content. The Files tab embeds the file manager directly
  /// (its list scrolls inside the tab); every other tab is a
  /// pull-to-refresh list. The renew/expiry card and the expired
  /// banner live ONLY on the Console tab; the admin-suspended
  /// banner stays above every tab because everything is locked.
  Widget _tabBody() {
    if (_tab == BotDetailTab.files && !_isSuspended) {
      return FileManagerView(session: widget.session, bot: _bot);
    }
    return RefreshIndicator(
      color: AppColors.blue,
      onRefresh: _refreshStats,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 36),
        children: [
          if (_isAdminSuspended) ...[
            _suspendedBanner(),
            const SizedBox(height: 14),
          ],
          if (_tab == BotDetailTab.console && _isExpiredSuspended) ...[
            FadeSlideIn(child: _expiredBanner()),
            const SizedBox(height: 14),
          ],
          if (_tab == BotDetailTab.console && !_isAdminSuspended) ...[
            FadeSlideIn(delayMs: 40, child: _renewCard()),
            const SizedBox(height: 14),
          ],
          _buildActiveTab(),
        ],
      ),
    );
  }

  Widget _panelHeader(Color statusCol, String statusLabel) {
    final shortId = _bot.id.length > 8 ? _bot.id.substring(0, 8) : _bot.id;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _isAdminSuspended
                    ? Icons.lock_outline_rounded
                    : _isExpiredSuspended
                        ? Icons.timer_off_outlined
                        : _isCrashed
                            ? Icons.error_outline_rounded
                            : _bot.isRunning
                                ? Icons.check_circle_outline_rounded
                                : Icons.pause_circle_outline_rounded,
                color: statusCol,
                size: 17,
              ),
              const SizedBox(width: 7),
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: statusCol.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                          shape: BoxShape.circle, color: statusCol),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      statusLabel,
                      style: TextStyle(
                        color: statusCol,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  _isExpiredSuspended
                      ? '${_bot.planName} · ${_bot.deletionCountdown}'
                      : '${_bot.planName} · ${_bot.expiryCountdown}',
                  style: TextStyle(
                    color: _isExpiredSuspended
                        ? const Color(0xFFC77400)
                        : AppColors.muted,
                    fontSize: 12,
                    fontWeight: _isExpiredSuspended
                        ? FontWeight.w700
                        : FontWeight.w400,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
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
              Flexible(
                child: Text(
                  'Entrypoint: ${_bot.startupFile}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 11.5,
                    color: AppColors.muted,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Row(
            children: [
              Icon(
                _bot.isWebsite
                    ? Icons.language_outlined
                    : _bot.isFlaskApi
                        ? Icons.api_outlined
                        : Icons.smart_toy_outlined,
                size: 14,
                color: AppColors.blue,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  _categoryHeaderLine,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                    color: AppColors.muted,
                  ),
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
        ? const Color(0xFFF0F1F8)
        : primary
            ? AppColors.greenSoft
            : danger
                ? AppColors.redSoft
                : AppColors.bg2;
    final fg = !enabled
        ? const Color(0xFF9A9EC0)
        : primary
            ? AppColors.green
            : danger
                ? AppColors.red
                : AppColors.blue;
    final border = Colors.transparent;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: (busy || (_busyAction != null))
            ? null
            : enabled
                ? () => _action(action)
                : _isSuspended
                    ? _showSuspendedOnce
                    : null,
        child: Container(
          height: 48,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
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
                  fontSize: 13.5,
                  fontWeight: FontWeight.w800,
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
      (BotDetailTab.console, 'Console', Icons.terminal_rounded),
      (BotDetailTab.files, 'Files', Icons.folder_outlined),
      (BotDetailTab.startup, 'Startup', Icons.bolt_outlined),
      (BotDetailTab.env, 'Env', Icons.tune_rounded),
      (BotDetailTab.tools, 'More', Icons.more_horiz_rounded),
      (BotDetailTab.support, 'Support', Icons.support_agent_outlined),
    ];
    return SizedBox(
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
        children: [
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: InkWell(
                onTap: () => setState(() => _tab = item.$1),
                borderRadius: BorderRadius.circular(999),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 300),
                  curve: springCurve,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 15, vertical: 10),
                  decoration: BoxDecoration(
                    color: _tab == item.$1 ? AppColors.text : AppColors.card,
                    borderRadius: BorderRadius.circular(999),
                    boxShadow: _tab == item.$1
                        ? [
                            BoxShadow(
                              color: AppColors.text.withValues(alpha: 0.25),
                              blurRadius: 16,
                              offset: const Offset(0, 6),
                            ),
                          ]
                        : AppColors.softShadow,
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        item.$3,
                        size: 16,
                        color:
                            _tab == item.$1 ? Colors.white : AppColors.muted,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        item.$2,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w800,
                          color:
                              _tab == item.$1 ? Colors.white : AppColors.muted,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  /// Per-server renew card, shown ONLY on the Console tab (and
  /// never for an admin-suspended server, where renew is blocked;
  /// an expired-suspended server keeps it for the grace window).
  /// Expiry countdown with an animated progress bar over an
  /// assumed 30-day cycle: green >7d, orange 2-7d, red <2d/expired.
  Widget _renewCard() {
    final expired = _bot.isExpired || _isExpiredSuspended;
    final expiry = _bot.expiresDate;
    final daysLeft = expiry == null
        ? null
        : expiry.difference(DateTime.now().toUtc()).inMinutes / (60 * 24);
    final fraction =
        daysLeft == null ? 0.0 : (daysLeft / 30).clamp(0.0, 1.0).toDouble();
    final barColor = (expired || (daysLeft != null && daysLeft < 2))
        ? AppColors.red
        : (daysLeft != null && daysLeft <= 7)
            ? const Color(0xFFC77400)
            : AppColors.green;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
            color: expired ? const Color(0xFFFFD3DB) : AppColors.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: (expired ? AppColors.red : AppColors.blue)
                      .withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(Icons.schedule_outlined,
                    color: expired ? AppColors.red : AppColors.blue,
                    size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _isExpiredSuspended
                          ? 'Expired — renew to restore'
                          : _bot.expiryCountdown,
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15,
                        color: expired ? AppColors.red : AppColors.text,
                      ),
                    ),
                    if (_bot.expiryDateLabel.isNotEmpty)
                      Text(
                        '${_bot.planName} plan · ${_bot.expiryDateLabel}',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12),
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
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ],
          ),
          if (expiry != null && daysLeft != null) ...[
            const SizedBox(height: 14),
            SoftBar(
              fraction: fraction,
              colors: expired || daysLeft < 2
                  ? const [AppColors.red, Color(0xFFFF8FA3)]
                  : daysLeft <= 7
                      ? const [Color(0xFFFF9A5C), Color(0xFFFFC46B)]
                      : const [Color(0xFF2FD08C), Color(0xFF7BE3B0)],
            ),
            const SizedBox(height: 7),
            Row(
              children: [
                Text(
                  expired
                      ? 'No time left'
                      : daysLeft >= 1
                          ? '${daysLeft.floor()} days left'
                          : 'Less than a day left',
                  style: TextStyle(
                    color: barColor,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                const Text(
                  '30-day cycle',
                  style: TextStyle(color: AppColors.muted, fontSize: 11.5),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  /// Expired-suspension warning, Console tab only: renew inside
  /// the grace window or the worker deletes the server.
  Widget _expiredBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF3E0),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFFFE0B8)),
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
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFFFE0B8)),
                ),
                child: const Icon(
                  Icons.timer_off_outlined,
                  color: Color(0xFFC77400),
                  size: 20,
                ),
              ),
              const SizedBox(width: 12),
              const Expanded(
                child: Text(
                  'Server expired',
                  style: TextStyle(
                    fontWeight: FontWeight.w800,
                    fontSize: 15.5,
                    color: Color(0xFF8A4E0E),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            'Renew within ${_bot.deletionTimeLeft} or this server '
            'will be deleted. Your files are kept until then, and '
            'renewing restores the server right away.',
            style: const TextStyle(
              color: Color(0xFF9A5A12),
              fontSize: 13,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: _renewBusy ? null : _renewSheet,
                  icon: _renewBusy
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.autorenew_rounded, size: 17),
                  label: const Text('Renew now'),
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFC77400),
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        TicketsScreen(session: widget.session),
                  ),
                ),
                icon: const Icon(Icons.support_agent_outlined, size: 17),
                label: const Text('Support'),
                style: OutlinedButton.styleFrom(
                  minimumSize: const Size(0, 46),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  /// Display price for this bot's plan (backend sets the real
  /// charge; this is only shown in the confirm step).
  int? get _planPrice {
    for (final plan in HostingPlan.all) {
      if (plan.id == _bot.planId) return plan.priceBdt;
    }
    for (final plan in HostingPlan.all) {
      if (plan.name.toLowerCase() == _bot.planName.toLowerCase()) {
        return plan.priceBdt;
      }
    }
    return null;
  }

  static String _dateLabel(DateTime date) {
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'
    ];
    return '${date.day} ${months[date.month - 1]} ${date.year}';
  }

  Future<void> _renewSheet() async {
    if (_renewBusy) return;
    if (_isAdminSuspended) {
      _showSuspendedOnce();
      return;
    }
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    try {
      widget.session.user = await widget.session.api.me();
    } catch (_) {}
    if (!mounted) return;
    final balance = widget.session.user.balanceBdt;
    final price = _planPrice;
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
                  '${_isExpiredSuspended ? 'Expired · ${_bot.deletionCountdown}' : _bot.expiryCountdown}'
                  '${price != null ? ' · BDT $price / 30 days' : ''}'
                  ' · Wallet: BDT ${balance.toStringAsFixed(0)}'),
            ),
            ListTile(
              leading: const Icon(Icons.account_balance_wallet_outlined,
                  color: AppColors.green),
              title: const Text('Renew from wallet balance'),
              subtitle: const Text('Instant, no gateway page'),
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
    await _confirmWalletRenew(balance);
  }

  /// Confirm step before the wallet is charged: cost, current
  /// expiry and the new expiry (+30 days from max(now, expiry), so
  /// an expired server renews from today). The confirm button is
  /// disabled while the request is in flight, so a double tap
  /// cannot charge twice.
  Future<void> _confirmWalletRenew(num balance) async {
    final price = _planPrice;
    final now = DateTime.now().toUtc();
    final expiry = _bot.expiresDate;
    final base = (expiry != null && expiry.isAfter(now)) ? expiry : now;
    final newExpiry = base.add(const Duration(days: 30));
    final insufficient = price != null && balance < price;
    var busy = false;
    setState(() => _renewBusy = true);
    try {
      await showModalBottomSheet<void>(
        context: context,
        isDismissible: false,
        enableDrag: false,
        backgroundColor: AppColors.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        ),
        builder: (sheetContext) => StatefulBuilder(
          builder: (sheetContext, setSheetState) {
            Future<void> confirm() async {
              if (busy) return;
              setSheetState(() => busy = true);
              try {
                final r = await widget.session.api.postJson(
                    '/api/plan/renew', {
                  'coupon_code': '',
                  'bot_id': _bot.id,
                });
                try {
                  widget.session.user = await widget.session.api.me();
                } catch (_) {}
                await _refreshStats();
                if (sheetContext.mounted) {
                  Navigator.of(sheetContext).pop();
                }
                if (mounted) {
                  showMessage(
                    context,
                    'Renewed until ${r['plan_expires_at']} UTC.',
                    type: ToastType.success,
                  );
                }
              } on ApiException catch (e) {
                // Definite backend rejection: nothing was charged,
                // the sheet stays open so the user can read why.
                if (sheetContext.mounted) {
                  setSheetState(() => busy = false);
                }
                await _refreshStats();
                if (!mounted) return;
                if (_isAdminSuspended) {
                  if (sheetContext.mounted) {
                    Navigator.of(sheetContext).pop();
                  }
                  _showSuspendedOnce();
                } else {
                  showMessage(context, e.message,
                      type: ToastType.error);
                }
              } catch (_) {
                if (sheetContext.mounted) {
                  setSheetState(() => busy = false);
                }
                if (mounted) {
                  showMessage(
                    context,
                    'Renew failed. Check your wallet balance '
                    'before trying again.',
                    type: ToastType.error,
                  );
                }
              }
            }

            Widget row(String label, String value, {bool strong = false}) {
              return Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(label,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 13)),
                    ),
                    Text(
                      value,
                      style: TextStyle(
                        color: AppColors.text,
                        fontSize: 13.5,
                        fontWeight:
                            strong ? FontWeight.w800 : FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              );
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Confirm renewal',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 17,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      _bot.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 13),
                    ),
                    const SizedBox(height: 12),
                    row('Plan', '${_bot.planName} · 30 days'),
                    row(
                      'Cost',
                      price != null
                          ? 'BDT $price from wallet'
                          : '${_bot.planName} plan price from wallet',
                      strong: true,
                    ),
                    row('Wallet balance',
                        'BDT ${balance.toStringAsFixed(0)}'),
                    if (price != null)
                      row('Balance after',
                          'BDT ${(balance - price).toStringAsFixed(0)}'),
                    const Divider(height: 22),
                    row(
                      'Current expiry',
                      _bot.expiryDateLabel.isEmpty
                          ? '—'
                          : _bot.expiryDateLabel,
                    ),
                    row('New expiry', _dateLabel(newExpiry),
                        strong: true),
                    if (insufficient) ...[
                      const SizedBox(height: 10),
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFFFFF3E0),
                          borderRadius: BorderRadius.circular(16),
                          border:
                              Border.all(color: const Color(0xFFFFE0B8)),
                        ),
                        child: const Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Icon(Icons.info_outline_rounded,
                                size: 18, color: AppColors.amber),
                            SizedBox(width: 9),
                            Expanded(
                              child: Text(
                                'Wallet balance is less than the '
                                'renewal cost. Add funds first, or '
                                'renew by bKash / Nagad / Card.',
                                style: TextStyle(
                                    color: AppColors.text,
                                    fontSize: 12.5,
                                    height: 1.4),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: busy
                                ? null
                                : () =>
                                    Navigator.of(sheetContext).pop(),
                            style: OutlinedButton.styleFrom(
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(16)),
                            ),
                            child: const Text('Cancel'),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          flex: 2,
                          child: FilledButton.icon(
                            onPressed: busy ? null : confirm,
                            icon: busy
                                ? const SizedBox(
                                    width: 16,
                                    height: 16,
                                    child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                        color: Colors.white),
                                  )
                                : const Icon(Icons.autorenew_rounded,
                                    size: 18),
                            label: Text(
                                busy ? 'Renewing...' : 'Confirm & pay'),
                            style: FilledButton.styleFrom(
                              backgroundColor: AppColors.blue,
                              foregroundColor: Colors.white,
                              elevation: 0,
                              minimumSize: const Size.fromHeight(50),
                              shape: RoundedRectangleBorder(
                                  borderRadius:
                                      BorderRadius.circular(16)),
                              textStyle: const TextStyle(
                                  fontSize: 15,
                                  fontWeight: FontWeight.w700),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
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
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: SwitchListTile(
        contentPadding: EdgeInsets.zero,
        secondary: Container(
          width: 42,
          height: 42,
          decoration: BoxDecoration(
            color: AppColors.blue.withValues(alpha: 0.1),
            borderRadius: BorderRadius.circular(16),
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


  /// Header line: category + egg, plus allocated port and the
  /// public URL / domain-pending state for Flask API servers.
  String get _categoryHeaderLine {
    final base = '${_bot.categoryLabel} · ${_bot.eggLabel}';
    if (!_bot.isFlaskApi) return base;
    final url = (_bot.webUrl ?? '').trim();
    final parts = <String>[base];
    if (_bot.webPort != null) {
      parts.add('Allocated port ${_bot.webPort}');
    }
    if (url.isNotEmpty) {
      parts.add(url);
    } else if (_bot.webPort != null) {
      // Allocated but no URL yet, whatever the pending flag says.
      parts.add('Domain setup pending');
    } else {
      parts.add('Port not allocated yet — open server to enable');
    }
    return parts.join(' · ');
  }

  /// Category/egg card (More tab): what this server is, its
  /// startup hint, and for Flask API servers the allocated port
  /// plus public URL or honest domain-pending state. Shown even
  /// when the web port toggle is off, if a port was allocated.
  Widget _categoryCard() {
    final url = (_bot.webUrl ?? '').trim();
    final hint = _bot.isWebsite
        ? 'PHP / Laravel website'
        : _bot.egg == 'flask'
            ? 'Startup file app.py · Port allocated automatically'
            : _bot.egg == 'fastapi'
                ? 'Startup file main.py · Port allocated automatically'
                : 'Startup file main.py, no web port';
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              IconTile(
                icon: _bot.isWebsite
                    ? Icons.language_outlined
                    : _bot.isFlaskApi
                        ? Icons.api_outlined
                        : Icons.smart_toy_outlined,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${_bot.categoryLabel} · ${_bot.eggLabel}',
                      style: const TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      hint,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12.5, height: 1.4),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (_bot.isFlaskApi) ...[
            const SizedBox(height: 14),
            if (_bot.webPort != null)
              _webInfoRow(
                Icons.router_outlined,
                'Allocated port',
                '${_bot.webPort}',
              ),
            if (url.isNotEmpty) ...[
              _webInfoRow(Icons.link_outlined, 'Public URL', url),
              const SizedBox(height: 6),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _copy(url, 'web URL'),
                      icon: const Icon(Icons.copy_outlined, size: 17),
                      label: const Text('Copy URL'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _openWebUrl(url),
                      icon: const Icon(Icons.open_in_new_outlined, size: 17),
                      label: const Text('Open'),
                    ),
                  ),
                ],
              ),
            ] else if (_bot.webPort != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.amberSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.hourglass_top_outlined,
                        color: AppColors.amber, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Domain setup pending — no public URL yet. '
                        'Allocated port ${_bot.webPort} is reserved '
                        'for this server.',
                        style: const TextStyle(
                            color: AppColors.amber,
                            fontSize: 12.5,
                            height: 1.45),
                      ),
                    ),
                  ],
                ),
              )
            else
              const Text(
                'Port not allocated yet — open server to enable. '
                'Turn on Web port below to get an allocated port.',
                style: TextStyle(
                    color: AppColors.amber,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                    height: 1.45),
              ),
          ],
        ],
      ),
    );
  }

  /// Flask/FastAPI web port card (More tab, bots only).
  /// Allocated port + public URL first (always visible when a
  /// port is allocated, toggle on or off); the app port inside
  /// the server stays as a clearly labelled advanced edit.
  Widget _webPortCard() {
    final enabled = _bot.webPortEnabled;
    final url = (_bot.webUrl ?? '').trim();
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const IconTile(icon: Icons.language_outlined),
              const SizedBox(width: 12),
              const Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Web port / Flask API',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        fontSize: 15.5,
                        color: AppColors.text,
                      ),
                    ),
                    SizedBox(height: 2),
                    Text(
                      'Give this bot a public web address for a '
                      'Flask or FastAPI app.',
                      style: TextStyle(
                          color: AppColors.muted, fontSize: 12.5, height: 1.4),
                    ),
                  ],
                ),
              ),
              if (_webBusy)
                const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(strokeWidth: 2.2),
                )
              else
                Switch(
                  value: enabled,
                  onChanged: _isSuspended ? null : _setWebPortEnabled,
                ),
            ],
          ),
          if (_bot.webPort != null) ...[
            const SizedBox(height: 16),
            _webInfoRow(
              Icons.router_outlined,
              'Allocated port',
              '${_bot.webPort}',
            ),
            if (url.isNotEmpty) ...[
              _webInfoRow(Icons.link_outlined, 'Public URL', url),
              const SizedBox(height: 2),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _copy(url, 'web URL'),
                      icon: const Icon(Icons.copy_outlined, size: 17),
                      label: const Text('Copy URL'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      onPressed: () => _openWebUrl(url),
                      icon: const Icon(Icons.open_in_new_outlined,
                          size: 17),
                      label: const Text('Open'),
                    ),
                  ),
                ],
              ),
            ] else
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.amberSoft,
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(Icons.hourglass_top_outlined,
                        color: AppColors.amber, size: 18),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Domain setup pending — allocated port '
                        '${_bot.webPort} is reserved for this '
                        'server, but there is no public URL yet.',
                        style: const TextStyle(
                            color: AppColors.amber,
                            fontSize: 12.5,
                            height: 1.45),
                      ),
                    ),
                  ],
                ),
              ),
          ] else if (url.isNotEmpty) ...[
            const SizedBox(height: 16),
            _webInfoRow(Icons.link_outlined, 'Public URL', url),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () => _copy(url, 'web URL'),
                    icon: const Icon(Icons.copy_outlined, size: 17),
                    label: const Text('Copy URL'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () => _openWebUrl(url),
                    icon: const Icon(Icons.open_in_new_outlined,
                        size: 17),
                    label: const Text('Open'),
                  ),
                ),
              ],
            ),
          ] else if (_bot.isFlaskApi) ...[
            const SizedBox(height: 16),
            const Text(
              'Port not allocated yet — open server to enable. '
              'Turn on the switch above to get an allocated port.',
              style: TextStyle(
                  color: AppColors.amber,
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  height: 1.45),
            ),
          ],
          const SizedBox(height: 16),
          TextField(
            controller: _webPortController,
            enabled: !_webBusy && !_isSuspended,
            keyboardType: TextInputType.number,
            decoration: const InputDecoration(
              labelText: 'App port inside server',
              helperText: 'Advanced: your app must listen on '
                  '0.0.0.0:\$PORT inside the server. This is not '
                  'your allocated port.',
              helperMaxLines: 2,
              prefixIcon: Icon(Icons.settings_ethernet_outlined),
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: OutlinedButton.icon(
              onPressed: (_webBusy || _isSuspended)
                  ? null
                  : () => _saveWebPort(enabled),
              icon: const Icon(Icons.save_outlined, size: 17),
              label: Text(enabled
                  ? 'Save app port'
                  : 'Save app port (stays off)'),
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Changing the app port inside server needs a restart '
            'to take effect.',
            style: TextStyle(color: AppColors.muted, fontSize: 12),
          ),
          if (_webError != null) ...[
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
                      _webError!,
                      style: const TextStyle(
                          color: AppColors.red, fontSize: 12.5, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (enabled && _bot.webPort == null && url.isEmpty) ...[
            const SizedBox(height: 14),
            const Text(
              'Web port is on. Your allocated port and public URL '
              'will appear here once the server returns them.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
          ],
        ],
      ),
    );
  }

  Widget _webInfoRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 17, color: AppColors.blue),
          const SizedBox(width: 8),
          Text(
            '$label: ',
            style: const TextStyle(
                color: AppColors.muted,
                fontSize: 12.5,
                fontWeight: FontWeight.w700),
          ),
          Expanded(
            child: SelectableText(
              value,
              style: const TextStyle(
                color: AppColors.text,
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }

  int? _parsedContainerPort() {
    final value = int.tryParse(_webPortController.text.trim());
    if (value == null || value < 1024 || value > 65535) {
      setState(() => _webError =
          'Enter an app port inside server between 1024 and 65535.');
      return null;
    }
    return value;
  }

  Future<void> _setWebPortEnabled(bool value) => _saveWebPort(value);

  Future<void> _saveWebPort(bool enabled) async {
    final containerPort = _parsedContainerPort();
    if (containerPort == null) return;
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    setState(() {
      _webBusy = true;
      _webError = null;
    });
    try {
      final r = await widget.session.api.setBotWebPort(
        _bot.id,
        enabled: enabled,
        containerPort: containerPort,
      );
      if (!mounted) return;
      setState(() => _bot = _mergeWebPortResponse(r, enabled, containerPort));
      _webPortController.text = '${_bot.containerPort}';
      showMessage(
        context,
        enabled
            ? 'Web port is ON. Restart the bot so it listens on the port.'
            : 'Web port is OFF.',
        type: ToastType.success,
      );
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _webError = e.message);
        showMessage(context, e.message, type: ToastType.error);
      }
    } catch (_) {
      if (mounted) {
        setState(() =>
            _webError = 'Could not update the web port. Try again.');
        showMessage(context, 'Could not update the web port. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _webBusy = false);
    }
  }

  /// Accept {"bot": {...}}, a flat bot, or flat web-port fields.
  /// Missing fields keep the values we just asked for / already had,
  /// so an older backend never wipes the card state.
  BotInfo _mergeWebPortResponse(
      Map<String, dynamic> r, bool enabled, int containerPort) {
    final nested = r['bot'];
    final m = nested is Map<String, dynamic> ? nested : r;
    final hasWebFields = m.containsKey('web_port_enabled') ||
        m.containsKey('web_port') ||
        m.containsKey('allocated_port') ||
        m.containsKey('container_port') ||
        m.containsKey('web_url') ||
        m.containsKey('web_domain_pending');
    if (!hasWebFields) {
      return _bot.copyWith(
        webPortEnabled: enabled,
        containerPort: containerPort,
        webPort: enabled ? _bot.webPort : null,
        webUrl: enabled ? _bot.webUrl : null,
        webDomainPending: enabled ? _bot.webDomainPending : false,
      );
    }
    final rawUrl = (m['web_url'] as String?)?.trim();
    final hasPortField =
        m.containsKey('web_port') || m.containsKey('allocated_port');
    return _bot.copyWith(
      webPortEnabled:
          m['web_port_enabled'] is bool ? m['web_port_enabled'] as bool : enabled,
      // web_port is the source; allocated_port is an alias.
      // A response that omits the port keeps the allocated one
      // instead of hiding it.
      webPort: hasPortField
          ? ((m['web_port'] ?? m['allocated_port']) as num?)?.toInt()
          : (enabled ? _bot.webPort : null),
      containerPort:
          (m['container_port'] as num?)?.toInt() ?? containerPort,
      webUrl: m.containsKey('web_url')
          ? ((rawUrl == null || rawUrl.isEmpty) ? null : rawUrl)
          : (enabled ? _bot.webUrl : null),
      webDomainPending: m.containsKey('web_domain_pending')
          ? m['web_domain_pending'] == true
          : (enabled ? _bot.webDomainPending : false),
    );
  }

  Future<void> _openWebUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null) {
      showMessage(context, 'That URL cannot be opened.',
          type: ToastType.error);
      return;
    }
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && mounted) {
      showMessage(context, 'Cannot open link.', type: ToastType.error);
    }
  }

  Widget _suspendedBanner() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFFFEEF0),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFFFD3DB)),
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
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFFFD3DB)),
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
                        color: Color(0xFF9E2438),
                      ),
                    ),
                    Text(
                      'Console, power controls, and file edits are locked',
                      style: TextStyle(
                        fontSize: 12,
                        color: Color(0xFFC22E47),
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
            'Your files and backups are preserved safely. Contact support to lift the suspension.',
            style: TextStyle(
              color: Color(0xFF9E2438),
              fontSize: 12.5,
              height: 1.45,
            ),
          ),
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: ElevatedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => TicketsScreen(session: widget.session),
                ),
              ),
              icon: const Icon(Icons.support_agent_outlined, size: 17),
              label: const Text('Contact support'),
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.red,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildActiveTab() {
    switch (_tab) {
      case BotDetailTab.console:
        return _consoleTab();
      case BotDetailTab.files:
        // Non-suspended: _tabBody embeds FileManagerView directly.
        // Here the server is suspended, so files stay locked.
        return _actionCard(
          icon: Icons.folder_outlined,
          title: 'File Manager',
          subtitle: _isExpiredSuspended
              ? 'Files are locked while the server is expired. '
                  'Renew on the Console tab to restore access.'
              : 'Files are locked while this server is suspended. '
                  'Contact support to lift the suspension.',
          buttonLabel: 'Locked while suspended',
          onPressed: _showSuspendedOnce,
          disabled: true,
        );
      case BotDetailTab.startup:
        return _startupCard();
      case BotDetailTab.env:
        return _actionCard(
          icon: Icons.tune_rounded,
          title: 'Environment Variables',
          subtitle:
              'Configure BOT_TOKEN, API_ID, API_HASH, and custom runtime secrets injected into your container on startup.',
          buttonLabel: _isSuspended ? 'Locked while suspended' : 'Manage Variables',
          onPressed: _openEnv,
          disabled: _isSuspended,
        );
      case BotDetailTab.tools:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _categoryCard(),
            const SizedBox(height: 14),
            _autoStartCard(),
            const SizedBox(height: 14),
            if (!_bot.isWebsite) ...[
              _webPortCard(),
              const SizedBox(height: 14),
            ],
            _actionCard(
          icon: Icons.archive_outlined,
          title: 'Backups, Schedules & Billing',
          subtitle: _isAdminSuspended
                  ? 'Create and restore backups, inspect CPU/RAM usage history, schedule auto-restarts, clone or transfer.'
                  : 'Create and restore backups, inspect CPU/RAM usage history, schedule auto-restarts, clone, transfer, or renew from wallet.',
              buttonLabel: 'Open Server Tools',
              onPressed: _openTools,
            ),
          ],
        );
      case BotDetailTab.support:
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
              borderRadius: BorderRadius.circular(24),
              boxShadow: AppColors.softShadow,
            ),
            child: Column(
              children: [
                const Icon(Icons.lock_outline_rounded,
                    size: 32, color: AppColors.muted),
                const SizedBox(height: 10),
                Text(
                  _isExpiredSuspended
                      ? 'Console unavailable — server expired'
                      : 'Console unavailable while suspended',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  _isExpiredSuspended
                      ? 'Renew within ${_bot.deletionTimeLeft} to '
                          'restore console access, or the server '
                          'will be deleted.'
                      : 'Contact support to restore console access.',
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      color: AppColors.muted, fontSize: 12.5),
                ),
              ],
            ),
          )
        else ...[
          // Pterodactyl Dark Console Container
          Container(
            decoration: BoxDecoration(
              color: _terminalBg,
              borderRadius: BorderRadius.circular(24),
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
                          color: Color(0xFF8FD8FF),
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
                            size: 16, color: Color(0xFF9A9EC0)),
                        tooltip: 'Copy logs',
                        onPressed: () =>
                            _copy(_logLines.join('\n'), 'console logs'),
                      ),
                      IconButton(
                        icon: const Icon(Icons.refresh_rounded,
                            size: 17, color: Color(0xFF9A9EC0)),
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
                            color: Color(0xFF4FC3FF),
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
          const SizedBox(height: 10),
          SoftBar(fraction: progress, height: 6),
        ],
      ),
    );
  }

  Widget _infoCard(String label, String value, {String subtitle = ''}) {
    return Container(
      padding: const EdgeInsets.all(14),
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
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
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
              borderRadius: BorderRadius.circular(16),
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
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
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
              borderRadius: BorderRadius.circular(16),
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
