import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import 'api.dart';
import 'features.dart';
import 'models.dart';
import 'realtime.dart';
import 'screens.dart';
import 'server_row.dart';
import 'theme.dart';

/// Web hosting: PHP/Laravel websites in isolated containers.
/// Same plan/wallet/renew/expiry/admin systems as bots; the
/// backend stores websites with kind='website'.
class WebsitesScreen extends StatefulWidget {
  const WebsitesScreen(
      {super.key, required this.session, required this.goTo});
  final Session session;

  /// Switches the home shell tab (Plans = 3).
  final void Function(int tab) goTo;

  @override
  State<WebsitesScreen> createState() => _WebsitesScreenState();
}

class _WebsitesScreenState extends State<WebsitesScreen> {
  List<BotInfo> _sites = const [];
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
      if (!mounted || !e.isBotEvent) return;
      final id = '${e.data['bot_id'] ?? ''}';
      final status = '${e.data['status'] ?? ''}';
      if (status.isNotEmpty && _sites.any((s) => s.id == id)) {
        setState(() {
          _sites = [
            for (final s in _sites)
              if (s.id == id) s.copyWith(status: status) else s,
          ];
        });
      }
      _load(silent: true);
    });
    _fallbackTimer = Timer.periodic(
        const Duration(seconds: 30), (_) => _load(silent: true));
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
        _sites = const [];
        _loading = false;
      });
      return;
    }
    if (!silent) setState(() => _loading = true);
    try {
      final sites = await widget.session.api.listWebsites();
      if (!mounted) return;
      setState(() {
        _sites = sites;
        _loading = false;
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = e.message;
      });
    }
  }

  Future<void> _create() async {
    final controller = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Create website'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Name only. Your subdomain is made from the name, '
              'then upload your PHP/Laravel zip in Files.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: controller,
              autofocus: true,
              textInputAction: TextInputAction.done,
              decoration: const InputDecoration(
                labelText: 'Website name',
                hintText: 'My Shop',
                prefixIcon: Icon(Icons.language_outlined),
              ),
              onSubmitted: (v) =>
                  Navigator.of(dialogContext).pop(v.trim()),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.of(dialogContext).pop(controller.text.trim()),
            child: const Text('Create'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty || !mounted) return;
    try {
      final result = await widget.session.api.createWebsite(name);
      if (!mounted) return;
      showMessage(context, 'Website created: ${result.site.url ?? ''}',
          type: ToastType.success);
      if (result.proxyMessage.isNotEmpty &&
          !result.proxyMessage.contains('reloaded')) {
        await showPremiumDialog(
          context,
          icon: Icons.dns_outlined,
          color: AppColors.amber,
          title: 'Domain setup pending',
          message: result.proxyMessage,
        );
      }
      await _load(silent: true);
      if (!mounted) return;
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => WebsiteDetailScreen(
            session: widget.session, site: result.site),
      ));
      _load(silent: true);
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 402) {
        await showPremiumDialog(
          context,
          icon: Icons.workspace_premium_outlined,
          color: AppColors.blue,
          title: 'Plan needed',
          message: e.message,
          actionLabel: 'View plans',
        );
        if (mounted) widget.goTo(3);
      } else {
        showMessage(context, e.message, type: ToastType.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      // Lifted above the floating pill nav in HomeShell.
      floatingActionButton: Padding(
        padding: const EdgeInsets.only(bottom: 84),
        child: FloatingActionButton.extended(
          onPressed: widget.session.isDemo ? null : _create,
          icon: const Icon(Icons.add),
          label: const Text('Create website'),
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            const Text('Websites',
                style: TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
            const SizedBox(height: 4),
            const Text(
              'PHP / Laravel hosting. Isolated container, '
              'subdomain, database and file manager per site.',
              style: TextStyle(color: AppColors.muted, fontSize: 13),
            ),
            const SizedBox(height: 16),
            if (widget.session.isDemo) demoBanner(),
            if (_loading)
              const Padding(
                padding: EdgeInsets.only(top: 48),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              _infoCard(Icons.cloud_off_outlined, AppColors.red,
                  'Could not load websites', _error!)
            else if (_sites.isEmpty)
              _infoCard(
                Icons.language_outlined,
                AppColors.blue,
                'No websites yet',
                'Tap Create website, give it a name, then upload '
                    'your PHP/Laravel zip and press Start.',
              )
            else
              for (final site in _sites) ...[
                ServerRow(
                  bot: site,
                  onTap: () async {
                    await Navigator.of(context).push(
                      MaterialPageRoute(
                        builder: (_) => WebsiteDetailScreen(
                            session: widget.session, site: site),
                      ),
                    );
                    _load(silent: true);
                  },
                ),
                if ((site.url ?? '').isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(14, 6, 14, 0),
                    child: Text(site.url!,
                        style: const TextStyle(
                            color: AppColors.blue,
                            fontSize: 12.5,
                            fontWeight: FontWeight.w600)),
                  ),
                const SizedBox(height: 12),
              ],
          ],
        ),
      ),
    );
  }

  Widget _infoCard(IconData icon, Color color, String title,
      String message) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
        children: [
          Icon(icon, color: color, size: 34),
          const SizedBox(height: 10),
          Text(title,
              style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  fontSize: 15,
                  color: AppColors.text)),
          const SizedBox(height: 6),
          Text(message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                  color: AppColors.muted, fontSize: 13, height: 1.4)),
        ],
      ),
    );
  }
}

class WebsiteDetailScreen extends StatefulWidget {
  const WebsiteDetailScreen(
      {super.key, required this.session, required this.site});
  final Session session;
  final BotInfo site;

  @override
  State<WebsiteDetailScreen> createState() =>
      _WebsiteDetailScreenState();
}

class _WebsiteDetailScreenState extends State<WebsiteDetailScreen> {
  late BotInfo _site;
  int _tab = 0;
  bool _busy = false;

  static const _tabs = [
    ('Overview', Icons.dashboard_outlined),
    ('Files', Icons.folder_outlined),
    ('Database', Icons.storage_outlined),
    ('.env', Icons.settings_outlined),
    ('Logs', Icons.terminal_outlined),
  ];

  @override
  void initState() {
    super.initState();
    _site = widget.site;
    _refresh();
  }

  Future<void> _refresh() async {
    try {
      final sites = await widget.session.api.listWebsites();
      for (final s in sites) {
        if (s.id == _site.id && mounted) {
          setState(() => _site = s);
        }
      }
    } catch (_) {}
  }

  Future<void> _power(String action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await widget.session.api.websiteAction(_site.id, action);
      await _refresh();
      if (mounted) {
        showMessage(context, 'Website ${action}ed.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      await _refresh();
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _uploadZip() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (file == null || file.path == null || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.uploadFiles(
        '/api/websites/${_site.id}/upload-zip',
        files: [(path: file.path!, name: file.name)],
        field: 'file',
      );
      await _refresh();
      if (mounted) {
        showMessage(
          context,
          'Zip uploaded. Docroot: ${r['docroot'] ?? 'root'}. '
          'Press Start, then run Composer install if Laravel.',
          type: ToastType.success,
        );
      }
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _composer() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final r = await widget.session.api
          .postJson('/api/websites/${_site.id}/composer-install');
      if (!mounted) return;
      await showPremiumDialog(
        context,
        icon: Icons.terminal_outlined,
        color: AppColors.green,
        title: 'Composer install done',
        message: '${r['output'] ?? ''}'.trim().isEmpty
            ? 'Dependencies installed.'
            : '${r['output']}',
      );
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _renew() async {
    if (_site.isAdminSuspended) {
      await showPremiumDialog(
        context,
        icon: Icons.lock_outline_rounded,
        color: AppColors.red,
        title: 'Suspended by admin',
        message:
            'This website is suspended. Renew is blocked. '
            'Contact support.',
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Renew from wallet'),
        content: Text(
          'Renew ${_site.planName} for ${_site.name} from your '
          'wallet balance? Balance: '
          '${widget.session.user.balanceBdt} BDT.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Renew'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.postJson('/api/plan/renew', {
        'coupon_code': '',
        'bot_id': _site.id,
      });
      try {
        widget.session.user = await widget.session.api.me();
      } catch (_) {}
      await _refresh();
      if (mounted) {
        showMessage(
            context, 'Renewed until ${r['plan_expires_at']} UTC.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete website'),
        content: Text(
            'Delete ${_site.name}, its files, subdomain and '
            'database? This cannot be undone.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: AppColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    try {
      await widget.session.api.deleteJson('/api/websites/${_site.id}');
      if (mounted) Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_site.name, overflow: TextOverflow.ellipsis),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            tooltip: 'Refresh status',
            onPressed: _refresh,
          ),
          IconButton(
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Delete website',
            onPressed: _busy ? null : _delete,
          ),
        ],
      ),
      body: PageBackground(
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
              child: ServerRow(bot: _site, onTap: _refresh),
            ),
            const SizedBox(height: 12),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Row(
                children: [
                  for (var i = 0; i < _tabs.length; i++) ...[
                    ChoiceChip(
                      avatar: Icon(_tabs[i].$2, size: 16),
                      label: Text(_tabs[i].$1),
                      selected: _tab == i,
                      onSelected: (_) => setState(() => _tab = i),
                    ),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            Expanded(child: _tabBody()),
          ],
        ),
      ),
    );
  }

  Widget _tabBody() {
    switch (_tab) {
      case 1:
        return FileManagerView(session: widget.session, bot: _site);
      case 2:
        return _DatabaseTab(session: widget.session, site: _site);
      case 3:
        return _DotEnvTab(session: widget.session, site: _site);
      case 4:
        return _LogsTab(session: widget.session, site: _site);
      default:
        return _overview();
    }
  }

  Widget _overview() {
    final suspended = _site.isSuspended;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        if (_site.isAdminSuspended)
          _banner(Icons.lock_outline_rounded, AppColors.red,
              'Suspended by admin. Power, files and renew are '
              'locked. Contact support.')
        else if (_site.isExpiredSuspended)
          _banner(Icons.timer_off_outlined, AppColors.amber,
              'Expired. Renew within the grace period '
              '(${_site.deletionCountdown}) or the website and '
              'its database will be deleted.'),
        if ((_site.url ?? '').isNotEmpty)
          _card([
            _row(Icons.language_outlined, 'Live URL', _site.url!),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(
                          ClipboardData(text: _site.url!));
                      if (mounted) {
                        showMessage(context, 'URL copied.',
                            type: ToastType.success);
                      }
                    },
                    icon: const Icon(Icons.copy_outlined, size: 17),
                    label: const Text('Copy URL'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: () async {
                      final uri = Uri.tryParse(_site.url!);
                      if (uri == null) return;
                      final ok = await launchUrl(uri,
                          mode: LaunchMode.externalApplication);
                      if (!ok && mounted) {
                        showMessage(context,
                            'Could not open the website. Domain '
                            'setup may still be pending.',
                            type: ToastType.error);
                      }
                    },
                    icon: const Icon(Icons.open_in_new, size: 17),
                    label: const Text('Open site'),
                  ),
                ),
              ],
            ),
          ]),
        const SizedBox(height: 12),
        _card([
          const Text('Power',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: AppColors.text)),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: (_busy || suspended || _site.isRunning)
                      ? null
                      : () => _power('start'),
                  icon: const Icon(Icons.play_arrow, size: 18),
                  label: const Text('Start'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_busy || suspended || !_site.isRunning)
                      ? null
                      : () => _power('restart'),
                  icon: const Icon(Icons.restart_alt, size: 18),
                  label: const Text('Restart'),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: OutlinedButton.icon(
                  onPressed: (_busy || suspended || !_site.isRunning)
                      ? null
                      : () => _power('stop'),
                  icon: const Icon(Icons.stop, size: 18),
                  label: const Text('Stop'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          _row(Icons.memory_outlined, 'RAM',
              '${_site.ramUsedMb} / ${_site.ramMb} MB'),
          _row(Icons.speed_outlined, 'CPU',
              '${_site.cpuPercent.toStringAsFixed(1)}%'),
          _row(Icons.workspace_premium_outlined, 'Plan',
              _site.planName),
          _row(Icons.schedule_outlined, 'Expiry',
              '${_site.expiryCountdown} (${_site.expiryDateLabel})'),
          _row(Icons.folder_outlined, 'Docroot',
              (_site.docroot ?? '').isEmpty
                  ? 'Site root (index.php)'
                  : '${_site.docroot}/ (Laravel)'),
        ]),
        const SizedBox(height: 12),
        _card([
          const Text('Deploy',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: AppColors.text)),
          const SizedBox(height: 6),
          const Text(
            'Upload a PHP/Laravel zip (folder zip is OK, nested '
            'folder is stripped). Existing .env is kept when the '
            'zip has none.',
            style: TextStyle(color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: (_busy || suspended) ? null : _uploadZip,
            icon: const Icon(Icons.upload_file_outlined, size: 18),
            label: const Text('Upload website zip'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: (_busy || suspended) ? null : _composer,
            icon: const Icon(Icons.terminal_outlined, size: 18),
            label: const Text('Composer install'),
          ),
        ]),
        const SizedBox(height: 12),
        _card([
          const Text('Renew',
              style: TextStyle(
                  fontWeight: FontWeight.w700, color: AppColors.text)),
          const SizedBox(height: 6),
          Text(
            _site.isAdminSuspended
                ? 'Renew is blocked while suspended by admin.'
                : 'Wallet renew extends this website and your '
                    'plan by the plan period.',
            style: const TextStyle(
                color: AppColors.muted, fontSize: 13),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            onPressed: _busy ? null : _renew,
            icon: const Icon(Icons.autorenew, size: 18),
            label: const Text('Renew from wallet'),
          ),
        ]),
      ],
    );
  }

  Widget _banner(IconData icon, Color color, String message) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: color.withValues(alpha: 0.35)),
      ),
      child: Row(
        children: [
          Icon(icon, color: color, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Text(message,
                style: TextStyle(color: color, fontSize: 13)),
          ),
        ],
      ),
    );
  }

  Widget _card(List<Widget> children) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(24),
        boxShadow: AppColors.softShadow,
      ),
      child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: children),
    );
  }

  Widget _row(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          Icon(icon, size: 17, color: AppColors.muted),
          const SizedBox(width: 10),
          Text(label,
              style: const TextStyle(
                  color: AppColors.muted, fontSize: 13)),
          const SizedBox(width: 12),
          Expanded(
            child: Text(value,
                textAlign: TextAlign.right,
                style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
        ],
      ),
    );
  }
}

class _DatabaseTab extends StatefulWidget {
  const _DatabaseTab({required this.session, required this.site});
  final Session session;
  final BotInfo site;

  @override
  State<_DatabaseTab> createState() => _DatabaseTabState();
}

class _DatabaseTabState extends State<_DatabaseTab> {
  Map<String, dynamic>? _details;
  bool _loading = true;
  bool _busy = false;
  bool _showPassword = false;
  bool _phpMyAdminBusy = false;
  String? _phpMyAdminMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final r = await widget.session.api
          .getJson('/api/websites/${widget.site.id}/database');
      if (mounted) {
        setState(() {
          _details = r;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showMessage(context, e.message, type: ToastType.error);
      }
    }
  }

  Future<void> _create() async {
    setState(() => _busy = true);
    try {
      final r = await widget.session.api
          .postJson('/api/websites/${widget.site.id}/database');
      if (mounted) {
        setState(() => _details = r);
        showMessage(context, 'Database created.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reset() async {
    setState(() => _busy = true);
    try {
      final r = await widget.session.api.postJson(
          '/api/websites/${widget.site.id}/database/reset-password');
      if (mounted) {
        setState(() {
          _details = r;
          _showPassword = true;
        });
        showMessage(context,
            'Database password reset. Update your .env.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Ask the backend for a phpMyAdmin link for this site.
  /// The app never handles database credentials here: the
  /// backend returns either a URL to open in-app, or
  /// configured:false while phpMyAdmin is not set up yet.
  Future<void> _openPhpMyAdmin() async {
    if (_phpMyAdminBusy) return;
    setState(() {
      _phpMyAdminBusy = true;
      _phpMyAdminMessage = null;
    });
    try {
      final r = await widget.session.api
          .postJson('/api/websites/${widget.site.id}/phpmyadmin');
      if (!mounted) return;
      final rawUrl =
          '${r['url'] ?? r['phpmyadmin_url'] ?? ''}'.trim();
      final uri = Uri.tryParse(rawUrl);
      final hasUrl = uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty;
      if (r['configured'] == false || !hasUrl) {
        final message = '${r['message'] ?? ''}'.trim().isNotEmpty
            ? '${r['message']}'.trim()
            : 'phpMyAdmin setup pending — it is not set up on '
                'the server yet, so there is no link to open.';
        setState(() => _phpMyAdminMessage = message);
        showMessage(context, message, type: ToastType.warning);
        return;
      }
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => _PhpMyAdminWebViewPage(url: rawUrl),
        ),
      );
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _phpMyAdminMessage = e.message);
        showMessage(context, e.message, type: ToastType.error);
      }
    } catch (_) {
      if (mounted) {
        const message =
            'Could not open phpMyAdmin. Try again.';
        setState(() => _phpMyAdminMessage = message);
        showMessage(context, message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _phpMyAdminBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    final d = _details ?? const {};
    final configured = d['configured'] == true;
    final exists = d['exists'] == true;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.card,
            borderRadius: BorderRadius.circular(24),
            boxShadow: AppColors.softShadow,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Row(
                children: [
                  Icon(Icons.storage_outlined,
                      color: AppColors.blue, size: 20),
                  SizedBox(width: 10),
                  Text('MySQL database',
                      style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.text)),
                ],
              ),
              const SizedBox(height: 12),
              if (!configured)
                Text(
                  '${d['message'] ?? 'Database server is not '
                      'configured yet.'}',
                  style: const TextStyle(
                      color: AppColors.amber, fontSize: 13.5),
                )
              else if (!exists) ...[
                const Text(
                  'No database yet. Create one for this website; '
                  'credentials are shown only to you.',
                  style:
                      TextStyle(color: AppColors.muted, fontSize: 13),
                ),
                const SizedBox(height: 14),
                FilledButton.icon(
                  onPressed: _busy ? null : _create,
                  icon: const Icon(Icons.add, size: 18),
                  label: const Text('Create database'),
                ),
              ] else ...[
                _copyRow('Host', '${d['db_host'] ?? ''}'),
                _copyRow('Port', '${d['db_port'] ?? ''}'),
                _copyRow('Database', '${d['db_name'] ?? ''}'),
                _copyRow('Username', '${d['db_user'] ?? ''}'),
                _copyRow(
                  'Password',
                  _showPassword
                      ? '${d['db_password'] ?? ''}'
                      : 'Hidden',
                  rawValue: '${d['db_password'] ?? ''}',
                  trailing: IconButton(
                    icon: Icon(_showPassword
                        ? Icons.visibility_off_outlined
                        : Icons.visibility_outlined),
                    tooltip: _showPassword ? 'Hide' : 'Show',
                    onPressed: () =>
                        setState(() => _showPassword = !_showPassword),
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Put these in your site .env as DB_HOST, '
                  'DB_PORT, DB_DATABASE, DB_USERNAME, DB_PASSWORD.',
                  style:
                      TextStyle(color: AppColors.muted, fontSize: 12.5),
                ),
                const SizedBox(height: 14),
                OutlinedButton.icon(
                  onPressed: _busy ? null : _reset,
                  icon: const Icon(Icons.lock_reset_outlined, size: 18),
                  label: const Text('Reset database password'),
                ),
              ],
              const SizedBox(height: 16),
              const Divider(height: 1),
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _phpMyAdminBusy ? null : _openPhpMyAdmin,
                icon: _phpMyAdminBusy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.2,
                          color: Colors.white,
                        ),
                      )
                    : const Icon(Icons.table_chart_outlined,
                        size: 18),
                label: Text(_phpMyAdminBusy
                    ? 'Opening phpMyAdmin...'
                    : 'Open phpMyAdmin'),
              ),
              const SizedBox(height: 8),
              const Text(
                'Manage this site database in phpMyAdmin, '
                'inside the app.',
                style:
                    TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
              if (_phpMyAdminMessage != null) ...[
                const SizedBox(height: 10),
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
                          _phpMyAdminMessage!,
                          style: const TextStyle(
                              color: AppColors.amber,
                              fontSize: 12.5,
                              height: 1.45),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }

  Widget _copyRow(String label, String value,
      {String? rawValue, Widget? trailing}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 86,
            child: Text(label,
                style: const TextStyle(
                    color: AppColors.muted, fontSize: 13)),
          ),
          Expanded(
            child: SelectableText(value,
                style: const TextStyle(
                    color: AppColors.text,
                    fontSize: 13,
                    fontWeight: FontWeight.w600)),
          ),
          if (trailing != null) trailing,
          IconButton(
            icon: const Icon(Icons.copy_outlined, size: 17),
            tooltip: 'Copy $label',
            onPressed: () async {
              await Clipboard.setData(
                  ClipboardData(text: rawValue ?? value));
              if (mounted) {
                showMessage(context, '$label copied.',
                    type: ToastType.success);
              }
            },
          ),
        ],
      ),
    );
  }
}

/// In-app phpMyAdmin, same WebView pattern as the payment
/// page: JavaScript on, loading bar, close button. The URL
/// comes from the backend; no credentials pass through here.
class _PhpMyAdminWebViewPage extends StatefulWidget {
  const _PhpMyAdminWebViewPage({required this.url});
  final String url;

  @override
  State<_PhpMyAdminWebViewPage> createState() =>
      _PhpMyAdminWebViewPageState();
}

class _PhpMyAdminWebViewPageState
    extends State<_PhpMyAdminWebViewPage> {
  late final WebViewController _controller;
  bool _loading = true;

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
          onWebResourceError: (_) {
            if (mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(widget.url));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('phpMyAdmin'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Close phpMyAdmin',
          onPressed: () => Navigator.of(context).pop(),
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
    );
  }
}

class _DotEnvTab extends StatefulWidget {
  const _DotEnvTab({required this.session, required this.site});
  final Session session;
  final BotInfo site;

  @override
  State<_DotEnvTab> createState() => _DotEnvTabState();
}

class _DotEnvTabState extends State<_DotEnvTab> {
  final _controller = TextEditingController();
  bool _loading = true;
  bool _exists = false;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final r = await widget.session.api
          .getJson('/api/websites/${widget.site.id}/dotenv');
      if (mounted) {
        setState(() {
          _controller.text = '${r['content'] ?? ''}';
          _exists = r['exists'] == true;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _loading = false);
        showMessage(context, e.message, type: ToastType.error);
      }
    }
  }

  Future<void> _save() async {
    setState(() => _busy = true);
    try {
      await widget.session.api.putJson(
          '/api/websites/${widget.site.id}/dotenv',
          {'content': _controller.text});
      if (mounted) {
        setState(() => _exists = true);
        showMessage(context,
            '.env saved. Restart the website to apply.',
            type: ToastType.success);
      }
    } on ApiException catch (e) {
      if (mounted) {
        showMessage(context, e.message, type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
      children: [
        Text(
          _exists
              ? 'Editing .env in your site root.'
              : 'No .env yet. Started from .env.example when '
                  'available; save to create it.',
          style: const TextStyle(color: AppColors.muted, fontSize: 13),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _controller,
          maxLines: 18,
          style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
          decoration: const InputDecoration(
            labelText: '.env',
            alignLabelWithHint: true,
          ),
        ),
        const SizedBox(height: 14),
        FilledButton.icon(
          onPressed: _busy ? null : _save,
          icon: const Icon(Icons.save_outlined, size: 18),
          label: const Text('Save .env'),
        ),
      ],
    );
  }
}

class _LogsTab extends StatefulWidget {
  const _LogsTab({required this.session, required this.site});
  final Session session;
  final BotInfo site;

  @override
  State<_LogsTab> createState() => _LogsTabState();
}

class _LogsTabState extends State<_LogsTab> {
  String _logs = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final logs =
          await widget.session.api.botLogs(widget.site.id);
      if (mounted) {
        setState(() {
          _logs = logs;
          _loading = false;
        });
      }
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _logs = e.message;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Row(
            children: [
              const Icon(Icons.terminal_outlined,
                  size: 18, color: AppColors.muted),
              const SizedBox(width: 8),
              const Expanded(
                child: Text('Website logs',
                    style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: AppColors.text)),
              ),
              IconButton(
                icon: const Icon(Icons.refresh),
                tooltip: 'Refresh logs',
                onPressed: _load,
              ),
            ],
          ),
        ),
        Expanded(
          child: Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 24),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0xFF17182B),
              borderRadius: BorderRadius.circular(24),
            ),
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : SingleChildScrollView(
                    child: SelectableText(
                      _logs.isEmpty ? '(no logs yet)' : _logs,
                      style: const TextStyle(
                        color: Color(0xFFDFE2F2),
                        fontFamily: 'monospace',
                        fontSize: 12,
                        height: 1.45,
                      ),
                    ),
                  ),
          ),
        ),
      ],
    );
  }
}
