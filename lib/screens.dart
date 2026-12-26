import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'api.dart';
import 'config.dart';
import 'features.dart';
import 'update.dart';
import 'models.dart';
import 'payment.dart';
import 'realtime.dart';
import 'theme.dart';

/// Shared app session passed to screens.
class Session {
  Session({required this.config, required this.user})
      : api = ApiClient(config);

  AppConfig config;
  ApiClient api;
  UserInfo user;

  /// Live events (order paid, balance, bot status). Reads the
  /// current [api] each reconnect, so URL changes just restart it.
  late final RealtimeClient realtime = RealtimeClient(() => api);

  bool get isDemo => config.isDemo || user.isDemo;

  Future<void> updateBaseUrl(String url) async {
    config = await config.saveBaseUrl(url);
    api = ApiClient(config);
    await api.loadToken();
    realtime.restart();
  }

  /// Apply a balance/plan event to the cached user. Returns true
  /// if anything changed (caller setState/refreshes).
  bool applyBalanceEvent(RealtimeEvent e) {
    if (!e.isBalanceEvent) return false;
    final balance = e.data['balance'];
    final plan = e.data['plan_name'];
    if (balance is! num && plan is! String) return false;
    user = user.copyWith(
      balanceBdt: balance is num ? balance : null,
      planName: plan is String ? plan : null,
    );
    return true;
  }
}

String _statusColorName(String s) => s;

Color statusColor(String status) {
  switch (status) {
    case 'running':
      return AppColors.green;
    case 'crashed':
      // Orange, distinct from suspended red: a crashed server can
      // be started again, a suspended one cannot.
      return const Color(0xFFEA580C);
    case 'suspended':
      return AppColors.red;
    case 'pending':
      return AppColors.amber;
    default:
      return AppColors.muted;
  }
}

Widget demoBanner() {
  return Container(
    width: double.infinity,
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
    decoration: BoxDecoration(
      color: AppColors.amber.withValues(alpha: 0.13),
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.amber.withValues(alpha: 0.45)),
    ),
    child: const Row(
      children: [
        Icon(Icons.science_outlined, color: AppColors.amber, size: 18),
        SizedBox(width: 9),
        Expanded(
          child: Text(
            'DEMO MODE - server not connected. Sample data only; '
            'upload, payment and bot actions are disabled until the '
            'backend URL is set in Settings.',
            style: TextStyle(
                color: AppColors.amber, fontSize: 12, height: 1.35),
          ),
        ),
      ],
    ),
  );
}

// ---------------------------------------------------------------- Dashboard
class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key, required this.session, required this.goTo});
  final Session session;
  final void Function(int tab) goTo;

  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen> {
  List<BotInfo> _bots = const [];
  bool _loading = true;
  String? _error;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  Timer? _fallbackTimer;

  @override
  void initState() {
    super.initState();
    _load();
    // Realtime: balance/bot changes push instantly; 30s polling is
    // only the fallback while the WebSocket is disconnected.
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted) return;
      if (widget.session.applyBalanceEvent(e)) setState(() {});
      if (e.isBotEvent || e.type == 'order_paid') _load(silent: true);
    });
    _fallbackTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!widget.session.realtime.connected.value &&
          !widget.session.isDemo) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    _fallbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (widget.session.isDemo) {
      setState(() {
        _bots = BotInfo.demoBots;
        _loading = false;
      });
      return;
    }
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

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    final running = _bots.where((b) => b.isRunning).length;
    return RefreshIndicator(
      onRefresh: _load,
      color: AppColors.cyan,
      child: ListView(
        padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
        children: [
          FadeSlideIn(
            child: Row(
              children: [
                Container(
                  width: 46,
                  height: 46,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.gradient,
                  ),
                  child: const Icon(Icons.smart_toy_outlined,
                      color: Colors.white, size: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Hello, ${user.name}',
                          style: const TextStyle(
                              fontSize: 18, fontWeight: FontWeight.w900)),
                      Text(user.email,
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12.5)),
                    ],
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh',
                  onPressed: _load,
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          if (widget.session.isDemo) ...[
            FadeSlideIn(delayMs: 40, child: demoBanner()),
            const SizedBox(height: 14),
          ],
          AnnouncementBanner(session: widget.session),
          FadeSlideIn(
            delayMs: 70,
            child: Container(
              padding: const EdgeInsets.all(20),
              decoration: BoxDecoration(
                gradient: const LinearGradient(
                  colors: [Color(0xFF0E3A5D), Color(0xFF123B8F), Color(0xFF3B1D8F)],
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                ),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Row(
                    children: [
                      Icon(Icons.account_balance_wallet_outlined,
                          color: AppColors.cyan, size: 19),
                      SizedBox(width: 8),
                      Text('Wallet balance',
                          style: TextStyle(color: AppColors.muted)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.session.isDemo
                        ? 'Demo'
                        : 'BDT ${user.balanceBdt.toStringAsFixed(0)}',
                    style: const TextStyle(
                        fontSize: 32, fontWeight: FontWeight.w900),
                  ),
                  const SizedBox(height: 4),
                  Text('Current plan: ${user.planName}',
                      style: const TextStyle(color: AppColors.muted)),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                        child: GradientButton(
                          label: 'Add Balance',
                          icon: Icons.add_card_outlined,
                          onPressed: () => widget.goTo(3),
                        ),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: OutlinedButton.icon(
                          onPressed: () => widget.goTo(2),
                          icon: const Icon(Icons.workspace_premium_outlined),
                          label: const Text('View Plans'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: AppColors.text,
                            side: const BorderSide(color: AppColors.cardBorder),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16)),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          FadeSlideIn(
            delayMs: 120,
            child: Row(
              children: [
                Expanded(
                    child: _statCard(Icons.smart_toy_outlined, 'My Bots',
                        '${_bots.length}')),
                const SizedBox(width: 10),
                Expanded(
                    child: _statCard(Icons.play_circle_outline, 'Running',
                        '$running')),
                const SizedBox(width: 10),
                Expanded(
                    child: _statCard(Icons.memory_outlined, 'Plan',
                        user.planName)),
              ],
            ),
          ),
          const SizedBox(height: 20),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('My bots',
                  style:
                      TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
              TextButton(
                onPressed: () => widget.goTo(1),
                child: const Text('See all'),
              ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(
                  child: CircularProgressIndicator(color: AppColors.cyan)),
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
          else if (_bots.isEmpty)
            GlassCard(
              child: Column(
                children: [
                  const Icon(Icons.smart_toy_outlined,
                      size: 40, color: AppColors.muted),
                  const SizedBox(height: 10),
                  const Text('No bots yet',
                      style: TextStyle(fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  const Text(
                    'Upload your Python bot file to get started.',
                    style: TextStyle(color: AppColors.muted),
                  ),
                  const SizedBox(height: 14),
                  GradientButton(
                    label: 'Upload Bot',
                    icon: Icons.upload_file_outlined,
                    onPressed: () => Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) =>
                            UploadBotScreen(session: widget.session),
                      ),
                    ),
                  ),
                ],
              ),
            )
          else
            for (var i = 0; i < _bots.length && i < 3; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: FadeSlideIn(
                  delayMs: 60 * i,
                  child: BotTile(session: widget.session, bot: _bots[i]),
                ),
              ),
        ],
      ),
    );
  }

  Widget _statCard(IconData icon, String label, String value) {
    return GlassCard(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: AppColors.cyan, size: 20),
          const SizedBox(height: 8),
          Text(value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  const TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
          Text(label,
              style: const TextStyle(color: AppColors.muted, fontSize: 11.5)),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------- Bots
class BotTile extends StatelessWidget {
  const BotTile({super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  Widget build(BuildContext context) {
    final color = statusColor(bot.status);
    return GlassCard(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => BotDetailScreen(session: session, bot: bot),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(15),
              gradient: AppColors.gradient,
            ),
            child: const Icon(Icons.terminal_outlined,
                color: Colors.white, size: 24),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(bot.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              fontWeight: FontWeight.w900, fontSize: 15)),
                    ),
                    if (bot.isDemo) ...[
                      const SizedBox(width: 7),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 7, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppColors.amber.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: const Text('DEMO',
                            style: TextStyle(
                                color: AppColors.amber,
                                fontSize: 9.5,
                                fontWeight: FontWeight.w900)),
                      ),
                    ],
                  ],
                ),
                const SizedBox(height: 3),
                Text(
                  '${bot.planName} - ${bot.ramMb} MB RAM - expires ${bot.expiresAt}',
                  style:
                      const TextStyle(color: AppColors.muted, fontSize: 12),
                ),
              ],
            ),
          ),
          if (bot.isRunning)
            PulseDot(color: color)
          else
            Container(
              width: 9,
              height: 9,
              decoration: BoxDecoration(shape: BoxShape.circle, color: color),
            ),
          const SizedBox(width: 7),
          Text(_statusColorName(bot.status),
              style: TextStyle(
                  color: color, fontWeight: FontWeight.w800, fontSize: 12)),
          const Icon(Icons.chevron_right, color: AppColors.muted),
        ],
      ),
    );
  }
}

class BotsScreen extends StatefulWidget {
  const BotsScreen({super.key, required this.session});
  final Session session;

  @override
  State<BotsScreen> createState() => _BotsScreenState();
}

class _BotsScreenState extends State<BotsScreen> {
  List<BotInfo> _bots = const [];
  bool _loading = true;
  bool _selectMode = false;
  final Set<String> _selected = {};

  Future<void> _bulk(String action) async {
    if (_selected.isEmpty) return;
    if (action == 'delete' || action == 'renew') {
      final ok = await confirmAction(
        context,
        action == 'delete' ? 'Delete selected bots?' : 'Renew selected?',
        action == 'delete'
            ? '${_selected.length} bot(s) will be deleted forever.'
            : 'Each selected bot renews from wallet balance '
                'at its plan price.',
        action == 'delete' ? 'Delete' : 'Renew',
      );
      if (!ok) return;
    }
    try {
      final r = await widget.session.api.postJson('/api/bots/bulk', {
        'action': action,
        'bot_ids': _selected.toList(),
      });
      final results = (r['results'] as List?) ?? const [];
      final okCount = results.where((x) => x['ok'] == true).length;
      if (mounted) {
        showMessage(context,
            '$action: $okCount/${results.length} succeeded.');
        setState(() {
          _selectMode = false;
          _selected.clear();
        });
      }
      await _load();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    }
  }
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
      if (e.isBotEvent) {
        // Instant status flip, then REST re-sync for stats/uptime.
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
      }
    });
    _fallbackTimer = Timer.periodic(const Duration(seconds: 30), (_) {
      if (!widget.session.realtime.connected.value &&
          !widget.session.isDemo) {
        _load(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _eventsSub?.cancel();
    _fallbackTimer?.cancel();
    super.dispose();
  }

  Future<void> _load({bool silent = false}) async {
    if (widget.session.isDemo) {
      setState(() {
        _bots = BotInfo.demoBots;
        _loading = false;
      });
      return;
    }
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

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator(
          onRefresh: _load,
          color: AppColors.cyan,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text('My Bots',
                        style: TextStyle(
                            fontSize: 24, fontWeight: FontWeight.w900)),
                  ),
                  IconButton(
                    icon: Icon(_selectMode
                        ? Icons.check_box_outlined
                        : Icons.check_box_outline_blank),
                    tooltip: 'Bulk select',
                    onPressed: () => setState(() {
                      _selectMode = !_selectMode;
                      _selected.clear();
                    }),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                  _selectMode
                      ? 'Tap bots to select, then choose an action below.'
                      : 'Your Python / Telegram bots and their status. '
                          'Long-press a bot for bulk select.',
                  style: const TextStyle(color: AppColors.muted)),
              const SizedBox(height: 16),
              if (widget.session.isDemo) ...[
                demoBanner(),
                const SizedBox(height: 14),
              ],
              if (_loading)
                const Padding(
                  padding: EdgeInsets.all(30),
                  child: Center(
                      child:
                          CircularProgressIndicator(color: AppColors.cyan)),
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
              else if (_bots.isEmpty)
                const GlassCard(
                  child: Text(
                    'No bots yet. Tap Upload Bot to add your .py or .zip file.',
                    style: TextStyle(color: AppColors.muted, height: 1.45),
                  ),
                )
              else
                for (var i = 0; i < _bots.length; i++)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: FadeSlideIn(
                      delayMs: 50 * i,
                      child: GestureDetector(
                        onLongPress: () => setState(() {
                          _selectMode = true;
                          _selected.add(_bots[i].id);
                        }),
                        onTap: _selectMode
                            ? () => setState(() {
                                  _selected.contains(_bots[i].id)
                                      ? _selected.remove(_bots[i].id)
                                      : _selected.add(_bots[i].id);
                                })
                            : null,
                        child: Row(
                          children: [
                            if (_selectMode)
                              Checkbox(
                                value: _selected.contains(_bots[i].id),
                                onChanged: (v) => setState(() {
                                  if (v == true) {
                                    _selected.add(_bots[i].id);
                                  } else {
                                    _selected.remove(_bots[i].id);
                                  }
                                }),
                              ),
                            Expanded(
                              child: IgnorePointer(
                                ignoring: _selectMode,
                                child: BotTile(
                                    session: widget.session, bot: _bots[i]),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              if (_selectMode && _selected.isNotEmpty) ...[
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final (label, action, icon) in [
                      ('Start', 'start', Icons.play_arrow),
                      ('Stop', 'stop', Icons.stop),
                      ('Restart', 'restart', Icons.restart_alt),
                      ('Renew', 'renew', Icons.autorenew),
                      ('Delete', 'delete', Icons.delete_outline),
                    ])
                      OutlinedButton.icon(
                        onPressed: () => _bulk(action),
                        icon: Icon(icon, size: 17),
                        label: Text('$label (${_selected.length})'),
                        style: action == 'delete'
                            ? OutlinedButton.styleFrom(
                                foregroundColor: AppColors.red)
                            : null,
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
        Positioned(
          right: 18,
          bottom: 96,
          child: FloatingActionButton.extended(
            backgroundColor: AppColors.blue,
            foregroundColor: Colors.white,
            icon: const Icon(Icons.upload_file_outlined),
            label: const Text('Upload Bot'),
            onPressed: () async {
              await Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => UploadBotScreen(session: widget.session),
                ),
              );
              _load();
            },
          ),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ Upload
class UploadBotScreen extends StatefulWidget {
  const UploadBotScreen({super.key, required this.session});
  final Session session;

  @override
  State<UploadBotScreen> createState() => _UploadBotScreenState();
}

class _UploadBotScreenState extends State<UploadBotScreen> {
  final _name = TextEditingController();
  final _env = TextEditingController();
  String _planId = HostingPlan.all.first.id;
  String? _filePath;
  String? _fileName;
  int? _fileSize;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _env.dispose();
    super.dispose();
  }

  Future<void> _pickFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['py', 'zip'],
    );
    if (file == null) return;
    setState(() {
      _filePath = file.path;
      _fileName = file.name;
      _fileSize = file.lengthSync();
      if (_name.text.trim().isEmpty) {
        _name.text = file.name.replaceAll(RegExp(r'\.(py|zip)$'), '');
      }
    });
  }

  Map<String, String> _parseEnv() {
    final env = <String, String>{};
    for (final line in _env.text.split('\n')) {
      final trimmed = line.trim();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final i = trimmed.indexOf('=');
      if (i <= 0) continue;
      env[trimmed.substring(0, i).trim()] = trimmed.substring(i + 1).trim();
    }
    return env;
  }

  Future<void> _submit() async {
    if (_name.text.trim().isEmpty) {
      showMessage(context, 'Give your bot a name first.');
      return;
    }
    if (_filePath == null) {
      showMessage(context, 'Choose a .py or .zip file first.');
      return;
    }
    if (!widget.session.api.hasBackend) {
      await showServerNotConnected(context);
      return;
    }
    setState(() => _busy = true);
    try {
      final bot = await widget.session.api.uploadBot(
        name: _name.text.trim(),
        filePath: _filePath!,
        fileName: _fileName ?? 'bot.py',
        planId: _planId,
        env: _parseEnv(),
      );
      if (!mounted) return;
      showMessage(context, 'Bot "${bot.name}" uploaded.');
      Navigator.of(context).pop(true);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Upload failed. Try again.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload Bot')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            if (widget.session.isDemo) ...[
              demoBanner(),
              const SizedBox(height: 14),
            ],
            const Text(
              'Upload a single .py file, or a .zip containing your bot '
              'and requirements.txt. Your code runs in its own isolated '
              'container with the plan RAM/CPU limit.',
              style: TextStyle(color: AppColors.muted, height: 1.5),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'Bot name',
                hintText: 'my-telegram-bot',
                prefixIcon: Icon(Icons.smart_toy_outlined),
              ),
            ),
            const SizedBox(height: 14),
            GlassCard(
              onTap: _pickFile,
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(15),
                      gradient: AppColors.gradient,
                    ),
                    child: const Icon(Icons.upload_file_outlined,
                        color: Colors.white),
                  ),
                  const SizedBox(width: 13),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _fileName ?? 'Choose .py or .zip file',
                          style: const TextStyle(fontWeight: FontWeight.w800),
                        ),
                        Text(
                          _fileSize == null
                              ? 'Tap to browse your phone'
                              : '${(_fileSize! / 1024).toStringAsFixed(1)} KB - tap to change',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                  const Icon(Icons.chevron_right, color: AppColors.muted),
                ],
              ),
            ),
            const SizedBox(height: 18),
            const Text('Plan',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 15)),
            const SizedBox(height: 9),
            Wrap(
              spacing: 9,
              runSpacing: 9,
              children: [
                for (final plan in HostingPlan.all)
                  ChoiceChip(
                    label: Text(
                        '${plan.name} - ${plan.ramMb} MB - BDT ${plan.priceBdt}/mo'),
                    selected: _planId == plan.id,
                    selectedColor: AppColors.blue,
                    backgroundColor: AppColors.card,
                    side: const BorderSide(color: AppColors.cardBorder),
                    labelStyle: TextStyle(
                      color: _planId == plan.id
                          ? Colors.white
                          : AppColors.muted,
                      fontWeight: FontWeight.w700,
                    ),
                    onSelected: (_) => setState(() => _planId = plan.id),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _env,
              maxLines: 5,
              decoration: const InputDecoration(
                labelText: 'Environment variables (optional)',
                hintText: 'BOT_TOKEN=your-token\nAPI_KEY=your-key',
                alignLabelWithHint: true,
                prefixIcon: Icon(Icons.key_outlined),
              ),
            ),
            const SizedBox(height: 8),
            const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.lock_outline, size: 15, color: AppColors.muted),
                SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'One KEY=VALUE per line. Tokens are sent only to your '
                    'hosting server over HTTPS and are never shown to '
                    'other users.',
                    style: TextStyle(
                        color: AppColors.muted, fontSize: 12, height: 1.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 24),
            GradientButton(
              label: 'Upload Bot',
              icon: Icons.cloud_upload_outlined,
              loading: _busy,
              onPressed: _submit,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                    builder: (_) =>
                        GithubImportScreen(session: widget.session)));
                if (mounted) Navigator.of(context).pop();
              },
              icon: const Icon(Icons.code_outlined),
              label: const Text('Import from GitHub instead'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// -------------------------------------------------------------- Bot detail
class BotDetailScreen extends StatefulWidget {
  const BotDetailScreen({super.key, required this.session, required this.bot});
  final Session session;
  final BotInfo bot;

  @override
  State<BotDetailScreen> createState() => _BotDetailScreenState();
}

class _BotDetailScreenState extends State<BotDetailScreen> {
  late BotInfo _bot = widget.bot;
  final List<String> _logLines = [];
  bool _logsLoading = false;
  String? _busyAction;
  Timer? _logTimer;
  LiveLogStream? _live;
  StreamSubscription<String>? _lineSub;
  StreamSubscription<RealtimeEvent>? _eventsSub;
  final ScrollController _logScroll = ScrollController();

  bool get _demo => widget.session.isDemo || _bot.isDemo;

  @override
  void initState() {
    super.initState();
    if (_demo) {
      _logLines.addAll(const [
        '[demo] Server not connected.',
        '[demo] Real console logs will appear here once the '
            'backend is set up in Settings.',
      ]);
    } else {
      // Live tail over WebSocket (server sends last 50 lines, then
      // each new line as the bot prints it).
      _live = LiveLogStream(() => widget.session.api, _bot.id);
      _lineSub = _live!.lines.listen(_appendLine);
      _live!.start();
      // Fallback: poll REST logs only while the socket is down.
      _logTimer = Timer.periodic(const Duration(seconds: 5), (_) {
        if (!(_live?.connected.value ?? false)) {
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
      });
    }
  }

  @override
  void dispose() {
    _logTimer?.cancel();
    _lineSub?.cancel();
    _eventsSub?.cancel();
    _live?.dispose();
    _logScroll.dispose();
    super.dispose();
  }

  void _appendLine(String line) {
    if (!mounted) return;
    setState(() {
      _logLines.add(line);
      if (_logLines.length > 500) {
        _logLines.removeRange(0, _logLines.length - 500);
      }
    });
    // Stick to bottom like a terminal.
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
    if (_demo) return;
    if (!silent) setState(() => _logsLoading = true);
    try {
      final logs = await widget.session.api.botLogs(_bot.id);
      if (!mounted) return;
      setState(() {
        _logLines
          ..clear()
          ..addAll(logs.isEmpty
              ? const ['No logs yet.']
              : logs.split('\n'));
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
    if (_live != null && !_demo) {
      _restartLive();
      // If the socket cannot connect, the 5s fallback poll fills in.
      await Future<void>.delayed(const Duration(seconds: 2));
      if (mounted && !(_live?.connected.value ?? false)) {
        await _loadLogs();
      }
    } else {
      await _loadLogs();
    }
  }

  Future<void> _action(String action) async {
    if (!widget.session.api.hasBackend || _bot.isDemo) {
      await showServerNotConnected(context);
      return;
    }
    setState(() => _busyAction = action);
    try {
      await widget.session.api.botAction(_bot.id, action);
      if (!mounted) return;
      showMessage(context, 'Bot $action request sent.');
      await Future<void>.delayed(const Duration(seconds: 2));
      final bots = await widget.session.api.listBots();
      final updated = bots.where((b) => b.id == _bot.id);
      if (!mounted) return;
      if (updated.isNotEmpty) setState(() => _bot = updated.first);
      if (action == 'stop') {
        await _loadLogs(silent: true);
      } else {
        _restartLive();
      }
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message);
    } catch (_) {
      if (mounted) showMessage(context, 'Action failed. Try again.');
    } finally {
      if (mounted) setState(() => _busyAction = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final color = statusColor(_bot.status);
    final ramFraction =
        _bot.ramMb == 0 ? 0.0 : (_bot.ramUsedMb / _bot.ramMb).clamp(0, 1);
    return Scaffold(
      appBar: AppBar(
        title: Text(_bot.name),
        actions: [
          IconButton(
            icon: const Icon(Icons.build_outlined),
            tooltip: 'Bot tools (files, env, backup, renew...)',
            onPressed: () async {
              await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => BotToolsScreen(
                      session: widget.session, bot: _bot)));
              if (!mounted || _demo) return;
              try {
                final bots = await widget.session.api.listBots();
                final updated = bots.where((b) => b.id == _bot.id);
                if (mounted && updated.isNotEmpty) {
                  setState(() => _bot = updated.first);
                }
              } catch (_) {}
            },
          ),
        ],
      ),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            if (_bot.isDemo) ...[
              demoBanner(),
              const SizedBox(height: 14),
            ],
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (_bot.isRunning)
                        PulseDot(color: color)
                      else
                        Container(
                          width: 9,
                          height: 9,
                          decoration:
                              BoxDecoration(shape: BoxShape.circle, color: color),
                        ),
                      const SizedBox(width: 8),
                      Text(_bot.status.toUpperCase(),
                          style: TextStyle(
                              color: color,
                              fontWeight: FontWeight.w900,
                              letterSpacing: 0.6)),
                      const Spacer(),
                      Text('${_bot.planName} plan',
                          style: const TextStyle(color: AppColors.muted)),
                    ],
                  ),
                  const SizedBox(height: 18),
                  _usageRow(
                    Icons.memory_outlined,
                    'RAM',
                    '${_bot.ramUsedMb} / ${_bot.ramMb} MB',
                    ramFraction.toDouble(),
                  ),
                  const SizedBox(height: 13),
                  _usageRow(
                    Icons.speed_outlined,
                    'CPU',
                    '${_bot.cpuPercent.toStringAsFixed(0)}%',
                    (_bot.cpuPercent / 100).clamp(0, 1).toDouble(),
                  ),
                  const SizedBox(height: 16),
                  Row(
                    children: [
                      Expanded(
                          child: _miniInfo(
                              Icons.timer_outlined, 'Uptime', _bot.uptime)),
                      Expanded(
                          child: _miniInfo(Icons.event_outlined, 'Expires',
                              _bot.expiresAt)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(
                  child: _actionButton(
                    Icons.play_arrow,
                    'Start',
                    AppColors.green,
                    _busyAction == 'start',
                    () => _action('start'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _actionButton(
                    Icons.stop,
                    'Stop',
                    AppColors.red,
                    _busyAction == 'stop',
                    () => _action('stop'),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: _actionButton(
                    Icons.restart_alt,
                    'Restart',
                    AppColors.cyan,
                    _busyAction == 'restart',
                    () => _action('restart'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            Row(
              children: [
                const Text('Console logs',
                    style:
                        TextStyle(fontSize: 16, fontWeight: FontWeight.w900)),
                const SizedBox(width: 10),
                if (_live != null)
                  ValueListenableBuilder<bool>(
                    valueListenable: _live!.connected,
                    builder: (_, live, __) => Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: (live ? AppColors.green : AppColors.amber)
                            .withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(99),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 7,
                            height: 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color:
                                  live ? AppColors.green : AppColors.amber,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Text(live ? 'LIVE' : 'RECONNECTING',
                              style: TextStyle(
                                  color: live
                                      ? AppColors.green
                                      : AppColors.amber,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w900)),
                        ],
                      ),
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
                  icon: const Icon(Icons.refresh),
                  tooltip: 'Refresh logs',
                  onPressed: _logsLoading ? null : _refreshLogs,
                ),
              ],
            ),
            Container(
              width: double.infinity,
              height: 320,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: const Color(0xFF020617),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: _logsLoading && _logLines.isEmpty
                  ? const Center(
                      child: CircularProgressIndicator(
                          color: AppColors.cyan),
                    )
                  : SingleChildScrollView(
                      controller: _logScroll,
                      child: SelectableText(
                        _logLines.isEmpty
                            ? 'Waiting for logs...'
                            : _logLines.join('\n'),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          height: 1.5,
                          color: Color(0xFFA5F3FC),
                        ),
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _usageRow(IconData icon, String label, String value, double frac) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Icon(icon, size: 17, color: AppColors.cyan),
            const SizedBox(width: 7),
            Text(label, style: const TextStyle(fontWeight: FontWeight.w800)),
            const Spacer(),
            Text(value, style: const TextStyle(color: AppColors.muted)),
          ],
        ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(99),
          child: LinearProgressIndicator(
            value: frac,
            minHeight: 7,
            backgroundColor: AppColors.cardBorder,
            valueColor: const AlwaysStoppedAnimation(AppColors.cyan),
          ),
        ),
      ],
    );
  }

  Widget _miniInfo(IconData icon, String label, String value) {
    return Row(
      children: [
        Icon(icon, size: 17, color: AppColors.muted),
        const SizedBox(width: 7),
        Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label,
                style:
                    const TextStyle(color: AppColors.muted, fontSize: 11)),
            Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
          ],
        ),
      ],
    );
  }

  Widget _actionButton(IconData icon, String label, Color color,
      bool loading, VoidCallback onTap) {
    return OutlinedButton.icon(
      onPressed: _busyAction == null ? onTap : null,
      icon: loading
          ? SizedBox(
              width: 16,
              height: 16,
              child: CircularProgressIndicator(strokeWidth: 2, color: color),
            )
          : Icon(icon, size: 18),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: color,
        side: BorderSide(color: color.withValues(alpha: 0.55)),
        padding: const EdgeInsets.symmetric(vertical: 13),
        shape:
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(15)),
      ),
    );
  }
}

// ------------------------------------------------------------------- Plans
class PlansScreen extends StatefulWidget {
  const PlansScreen({super.key, required this.session});
  final Session session;

  @override
  State<PlansScreen> createState() => _PlansScreenState();
}

class _PlansScreenState extends State<PlansScreen> {
  final _coupon = TextEditingController();

  Session get session => widget.session;

  @override
  void dispose() {
    _coupon.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
      children: [
        const Text('Plans',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        const SizedBox(height: 4),
        const Text(
          'One bot per plan. Isolated container, auto restart, live logs. '
          'Pay with bKash, Nagad, Rocket or card inside the app.',
          style: TextStyle(color: AppColors.muted, height: 1.45),
        ),
        const SizedBox(height: 16),
        if (session.isDemo) ...[
          demoBanner(),
          const SizedBox(height: 14),
        ],
        PlanActionsCard(session: session),
        const SizedBox(height: 14),
        TextField(
          controller: _coupon,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Coupon code for plan purchase (optional)',
            prefixIcon: Icon(Icons.local_offer_outlined),
          ),
        ),
        const SizedBox(height: 14),
        for (var i = 0; i < HostingPlan.all.length; i++)
          Padding(
            padding: const EdgeInsets.only(bottom: 14),
            child: FadeSlideIn(
              delayMs: 60 * i,
              child: _planCard(context, HostingPlan.all[i]),
            ),
          ),
        const GlassCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: AppColors.cyan, size: 19),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Prices are monthly. The server confirms the exact '
                  'price when you pay - the app cannot change it. '
                  'No 100% uptime guarantee on starter servers; '
                  'your bot auto-restarts after a crash or reboot.',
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
    return Container(
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.card.withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(
          color: plan.popular ? AppColors.cyan : AppColors.cardBorder,
          width: plan.popular ? 1.6 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(plan.name,
                  style: const TextStyle(
                      fontSize: 19, fontWeight: FontWeight.w900)),
              if (plan.popular) ...[
                const SizedBox(width: 9),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                  decoration: BoxDecoration(
                    gradient: AppColors.gradient,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: const Text('POPULAR',
                      style: TextStyle(
                          color: Colors.white,
                          fontSize: 10,
                          fontWeight: FontWeight.w900)),
                ),
              ],
              const Spacer(),
              Text('BDT ${plan.priceBdt}',
                  style: const TextStyle(
                      fontSize: 21, fontWeight: FontWeight.w900)),
              const Text('/mo', style: TextStyle(color: AppColors.muted)),
            ],
          ),
          const SizedBox(height: 6),
          Text('${plan.ramMb} MB RAM - ${plan.cpu} - ${plan.diskGb} GB disk',
              style: const TextStyle(color: AppColors.cyan)),
          const SizedBox(height: 14),
          for (final feature in plan.features)
            Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                children: [
                  const Icon(Icons.check_circle_outline,
                      size: 17, color: AppColors.green),
                  const SizedBox(width: 8),
                  Expanded(child: Text(feature)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          GradientButton(
            label: 'Buy ${plan.name}',
            icon: Icons.shopping_cart_outlined,
            onPressed: () => startPayment(
              context,
              api: session.api,
              realtime: session.realtime,
              planId: plan.id,
              couponCode: _coupon.text.trim(),
              title: '${plan.name} plan payment',
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ Wallet
class WalletScreen extends StatefulWidget {
  const WalletScreen({super.key, required this.session});
  final Session session;

  @override
  State<WalletScreen> createState() => _WalletScreenState();
}

class _WalletScreenState extends State<WalletScreen> {
  final _amount = TextEditingController(text: '150');
  final _coupon = TextEditingController();
  static const List<int> _quick = [100, 150, 250, 450, 1000];
  StreamSubscription<RealtimeEvent>? _eventsSub;

  @override
  void initState() {
    super.initState();
    widget.session.realtime.start();
    _eventsSub = widget.session.realtime.events.listen((e) {
      if (!mounted) return;
      // Balance updates the moment the webhook credits, no refresh.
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

  Future<void> _addBalance() async {
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount < 10 || amount > 50000) {
      showMessage(context, 'Enter an amount between BDT 10 and 50,000.');
      return;
    }
    await startPayment(
      context,
      api: widget.session.api,
      realtime: widget.session.realtime,
      amountBdt: amount,
      couponCode: _coupon.text.trim(),
      title: 'Add balance',
    );
    if (!mounted || widget.session.isDemo) return;
    try {
      final user = await widget.session.api.me();
      if (mounted) setState(() => widget.session.user = user);
    } catch (_) {
      // Balance refresh is best-effort; result screen already explained.
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
      children: [
        const Text('Wallet',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        const SizedBox(height: 16),
        if (widget.session.isDemo) ...[
          demoBanner(),
          const SizedBox(height: 14),
        ],
        FadeSlideIn(
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              gradient: const LinearGradient(
                colors: [Color(0xFF0E3A5D), Color(0xFF123B8F), Color(0xFF3B1D8F)],
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
              ),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: AppColors.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Row(
                  children: [
                    Icon(Icons.account_balance_wallet_outlined,
                        color: AppColors.cyan),
                    SizedBox(width: 8),
                    Text('Current balance',
                        style: TextStyle(color: AppColors.muted)),
                  ],
                ),
                const SizedBox(height: 9),
                Text(
                  widget.session.isDemo
                      ? 'Demo'
                      : 'BDT ${user.balanceBdt.toStringAsFixed(0)}',
                  style: const TextStyle(
                      fontSize: 34, fontWeight: FontWeight.w900),
                ),
                const SizedBox(height: 4),
                const Text(
                  'Balance is credited only after the server confirms '
                  'your payment webhook.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 20),
        const Text('Add balance',
            style: TextStyle(fontSize: 17, fontWeight: FontWeight.w900)),
        const SizedBox(height: 12),
        Wrap(
          spacing: 9,
          runSpacing: 9,
          children: [
            for (final value in _quick)
              ChoiceChip(
                label: Text('BDT $value'),
                selected: _amount.text == '$value',
                selectedColor: AppColors.blue,
                backgroundColor: AppColors.card,
                side: const BorderSide(color: AppColors.cardBorder),
                labelStyle: TextStyle(
                  color: _amount.text == '$value'
                      ? Colors.white
                      : AppColors.muted,
                  fontWeight: FontWeight.w800,
                ),
                onSelected: (_) =>
                    setState(() => _amount.text = '$value'),
              ),
          ],
        ),
        const SizedBox(height: 14),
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
        GradientButton(
          label: 'Pay with bKash / Nagad / Card',
          icon: Icons.lock_outline,
          onPressed: _addBalance,
        ),
        const SizedBox(height: 12),
        const Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.shield_outlined, size: 16, color: AppColors.muted),
            SizedBox(width: 7),
            Expanded(
              child: Text(
                'Payment opens inside the app on the secure gateway '
                'page. Success, failed or cancel returns you here. '
                'Your PIN/OTP is entered only on the gateway page, '
                'never in this app.',
                style: TextStyle(
                    color: AppColors.muted, fontSize: 12.5, height: 1.45),
              ),
            ),
          ],
        ),
        WalletExtras(session: widget.session),
      ],
    );
  }
}

// --------------------------------------------------------------- Developer
class DeveloperScreen extends StatelessWidget {
  const DeveloperScreen({super.key, required this.session});
  final Session session;

  Future<void> _open(BuildContext context, String url) async {
    final uri = Uri.parse(url);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok && context.mounted) {
      showMessage(context, 'Cannot open link: $url');
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 10, 18, 110),
      children: [
        const Text('Developer',
            style: TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
        const SizedBox(height: 18),
        FadeSlideIn(
          child: GlassCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: AppColors.gradient,
                  ),
                  child: const Center(
                    child: Text('Y',
                        style: TextStyle(
                            color: Colors.white,
                            fontSize: 44,
                            fontWeight: FontWeight.w900)),
                  ),
                ),
                const SizedBox(height: 16),
                const Text('YUTA',
                    style:
                        TextStyle(fontSize: 24, fontWeight: FontWeight.w900)),
                const SizedBox(height: 5),
                const Text(
                  'Developer & Creator\nMaker of Lumi Chat & Yuta Music',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, height: 1.5),
                ),
                const SizedBox(height: 20),
                GradientButton(
                  label: 'Telegram - @yuta_005',
                  icon: Icons.send_outlined,
                  onPressed: () => _open(context, 'https://t.me/yuta_005'),
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: () =>
                      _open(context, 'https://www.yutadev.cv/'),
                  icon: const Icon(Icons.language_outlined),
                  label: const Text('yutadev.cv'),
                  style: OutlinedButton.styleFrom(
                    foregroundColor: AppColors.text,
                    side: const BorderSide(color: AppColors.cardBorder),
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 14),
        GlassCard(
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SettingsScreen(session: session),
            ),
          ),
          child: const Row(
            children: [
              Icon(Icons.settings_outlined, color: AppColors.cyan),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Server settings',
                        style: TextStyle(fontWeight: FontWeight.w900)),
                    Text(
                      'Backend URL, demo mode and account',
                      style:
                          TextStyle(color: AppColors.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: AppColors.muted),
            ],
          ),
        ),
        const SizedBox(height: 14),
        const GlassCard(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.info_outline, color: AppColors.cyan, size: 19),
              SizedBox(width: 10),
              Expanded(
                child: Text(
                  'Bot Hosting v0.1.0 - first version. Real bot running '
                  'needs the hosting backend on a server you control. '
                  'Support: message on Telegram with your order ID for '
                  'payment help.',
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
}

// ---------------------------------------------------------------- Settings
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key, required this.session});
  final Session session;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url =
      TextEditingController(text: widget.session.config.baseUrl);
  bool _busy = false;

  @override
  void dispose() {
    _url.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final url = _url.text.trim();
    if (url.isNotEmpty &&
        !url.startsWith('https://') &&
        !url.startsWith('http://')) {
      showMessage(context, 'URL must start with https://');
      return;
    }
    setState(() => _busy = true);
    await widget.session.updateBaseUrl(url);
    if (!mounted) return;
    setState(() => _busy = false);
    showMessage(
      context,
      url.isEmpty
          ? 'Demo mode on. Server disconnected.'
          : 'Server URL saved. Log in again to use the real backend.',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Server Settings')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            GlassCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(
                        widget.session.config.hasBackend
                            ? Icons.cloud_done_outlined
                            : Icons.cloud_off_outlined,
                        color: widget.session.config.hasBackend
                            ? AppColors.green
                            : AppColors.amber,
                      ),
                      const SizedBox(width: 10),
                      Text(
                        widget.session.config.hasBackend
                            ? 'Backend configured'
                            : 'Demo mode - no backend',
                        style: const TextStyle(fontWeight: FontWeight.w900),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    widget.session.config.hasBackend
                        ? widget.session.config.baseUrl
                        : 'Upload, payment and bot actions show '
                            '"Server not connected" until a backend '
                            'URL is saved here.',
                    style:
                        const TextStyle(color: AppColors.muted, height: 1.45),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            TextField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Backend API base URL',
                hintText: 'https://api.yourdomain.com',
                prefixIcon: Icon(Icons.dns_outlined),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'This is YOUR backend server URL only. Never put a '
              'payment secret, panel admin key, or bot token here.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 20),
            GradientButton(
              label: 'Save Server URL',
              icon: Icons.save_outlined,
              loading: _busy,
              onPressed: _save,
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () =>
                  checkAppUpdate(context, widget.session, manual: true),
              icon: const Icon(Icons.system_update_outlined),
              label: const Text('Check for update'),
              style: OutlinedButton.styleFrom(
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () async {
                _url.clear();
                await _save();
              },
              icon: const Icon(Icons.science_outlined),
              label: const Text('Use Demo Mode'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.amber,
                side: BorderSide(
                    color: AppColors.amber.withValues(alpha: 0.55)),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
            AccountExtras(session: widget.session),
          ],
        ),
      ),
    );
  }
}
