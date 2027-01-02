import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'api.dart';
import 'screens.dart';
import 'theme.dart';

/// Full admin panel (A-to-Z): stats, users (balance / plan / ban),
/// bots (suspend / unsuspend / delete), orders (mark paid / cancel),
/// coupons, announcement, tickets, trial + app-update settings.
///
/// Access needs the backend ADMIN_TOKEN (server .env). The admin types
/// it once; it is kept in SharedPreferences under 'admin_token' on this
/// phone only and sent as X-Admin-Token. It is never hardcoded.
class AdminPremiumScreen extends StatefulWidget {
  const AdminPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<AdminPremiumScreen> createState() => _AdminPremiumScreenState();
}

class _AdminPremiumScreenState extends State<AdminPremiumScreen> {
  static const _tokenKey = 'admin_token';

  final _tokenField = TextEditingController();
  final _userSearch = TextEditingController();
  String? _token;
  bool _checking = true;
  bool _busy = false;
  String? _error;

  Map<String, dynamic> _stats = const {};
  List<dynamic> _users = const [];
  List<dynamic> _bots = const [];
  List<dynamic> _orders = const [];
  List<dynamic> _coupons = const [];
  List<dynamic> _tickets = const [];

  // Coupon form
  final _couponCode = TextEditingController();
  final _couponValue = TextEditingController();
  final _couponMaxUses = TextEditingController(text: '0');
  String _couponKind = 'percent';

  // Announcement form
  final _annTitle = TextEditingController();
  final _annBody = TextEditingController();

  // Settings form
  bool _trial = true;
  final _updName = TextEditingController();
  final _updCode = TextEditingController();
  final _updUrl = TextEditingController();
  final _updLog = TextEditingController();
  bool _updForce = false;

  @override
  void initState() {
    super.initState();
    _restoreToken();
  }

  @override
  void dispose() {
    _tokenField.dispose();
    _userSearch.dispose();
    _couponCode.dispose();
    _couponValue.dispose();
    _couponMaxUses.dispose();
    _annTitle.dispose();
    _annBody.dispose();
    _updName.dispose();
    _updCode.dispose();
    _updUrl.dispose();
    _updLog.dispose();
    super.dispose();
  }

  Future<void> _restoreToken() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString(_tokenKey);
    if (!mounted) return;
    if (saved != null && saved.isNotEmpty) {
      _token = saved;
      await _loadAll();
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<Map<String, dynamic>> _req(String method, String path,
      [Map<String, dynamic>? data]) {
    return widget.session.api.adminRequest(method, path, _token ?? '', data);
  }

  Future<void> _unlock() async {
    final token = _tokenField.text.trim();
    if (token.isEmpty) {
      showMessage(context, 'Enter the admin token.', type: ToastType.error);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _token = token;
    });
    try {
      await _req('GET', '/api/admin/stats');
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_tokenKey, token);
      await _loadAll();
    } on ApiException catch (e) {
      _token = null;
      if (mounted) {
        setState(() => _error = e.statusCode == 401
            ? 'Wrong admin token.'
            : e.message);
      }
    } catch (_) {
      _token = null;
      if (mounted) setState(() => _error = 'Cannot reach server.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _lock() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_tokenKey);
    if (!mounted) return;
    setState(() {
      _token = null;
      _tokenField.clear();
      _stats = const {};
      _users = const [];
      _bots = const [];
      _orders = const [];
      _coupons = const [];
      _tickets = const [];
    });
  }

  Future<void> _loadAll() async {
    if (_token == null) return;
    try {
      final results = await Future.wait([
        _req('GET', '/api/admin/stats'),
        _req('GET', '/api/admin/users'),
        _req('GET', '/api/admin/bots'),
        _req('GET', '/api/admin/orders'),
        _req('GET', '/api/admin/coupons'),
        _req('GET', '/api/admin/tickets'),
      ]);
      if (!mounted) return;
      setState(() {
        _stats = results[0];
        _users = (results[1]['users'] as List?) ?? const [];
        _bots = (results[2]['bots'] as List?) ?? const [];
        _orders = (results[3]['orders'] as List?) ?? const [];
        _coupons = (results[4]['coupons'] as List?) ?? const [];
        _tickets = (results[5]['tickets'] as List?) ?? const [];
        _error = null;
      });
    } on ApiException catch (e) {
      if (!mounted) return;
      if (e.statusCode == 401) {
        await _lock();
        if (mounted) {
          setState(() => _error = 'Admin token rejected. Enter it again.');
        }
      } else {
        showMessage(context, e.message, type: ToastType.error);
      }
    }
  }

  Future<void> _act(Future<void> Function() fn, String done) async {
    setState(() => _busy = true);
    try {
      await fn();
      await _loadAll();
      if (mounted) showMessage(context, done, type: ToastType.success);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Action failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _confirm(String title, String body) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: const Text('Confirm')),
        ],
      ),
    );
    return ok ?? false;
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return const Scaffold(
          body: Center(child: CircularProgressIndicator()));
    }
    if (_token == null) return _tokenGate();
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('Admin Panel'),
          actions: [
            IconButton(
              icon: const Icon(Icons.refresh),
              tooltip: 'Refresh',
              onPressed: _busy ? null : _loadAll,
            ),
            IconButton(
              icon: const Icon(Icons.lock_outline),
              tooltip: 'Lock admin panel',
              onPressed: _lock,
            ),
          ],
          bottom: const TabBar(
            isScrollable: true,
            tabs: [
              Tab(text: 'Stats'),
              Tab(text: 'Users'),
              Tab(text: 'Bots'),
              Tab(text: 'Orders'),
              Tab(text: 'Coupons'),
              Tab(text: 'Notice'),
              Tab(text: 'Tickets'),
              Tab(text: 'Settings'),
            ],
          ),
        ),
        body: PageBackground(
          child: TabBarView(
            children: [
              _statsTab(),
              _usersTab(),
              _botsTab(),
              _ordersTab(),
              _couponsTab(),
              _noticeTab(),
              _ticketsTab(),
              _settingsTab(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tokenGate() {
    return Scaffold(
      appBar: AppBar(title: const Text('Admin Panel')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 24, 18, 32),
          children: [
            const Icon(Icons.admin_panel_settings_outlined,
                size: 52, color: AppColors.blue),
            const SizedBox(height: 14),
            const Text('Admin access',
                textAlign: TextAlign.center,
                style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
            const SizedBox(height: 6),
            const Text(
              'Enter the ADMIN_TOKEN from your server .env file. '
              'It stays on this phone only.',
              textAlign: TextAlign.center,
              style: TextStyle(color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 20),
            TextField(
              controller: _tokenField,
              obscureText: true,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Admin token',
                prefixIcon: Icon(Icons.key_outlined),
              ),
              onSubmitted: (_) => _unlock(),
            ),
            if (_error != null) ...[
              const SizedBox(height: 10),
              Text(_error!,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.red)),
            ],
            const SizedBox(height: 18),
            GradientButton(
              label: 'Unlock admin panel',
              icon: Icons.lock_open_outlined,
              loading: _busy,
              onPressed: _unlock,
            ),
          ],
        ),
      ),
    );
  }

  // ---- shared pieces -----------------------------------------------------
  Widget _card({required Widget child, VoidCallback? onTap}) {
    return GlassCard(onTap: onTap, child: child);
  }

  Widget _pill(String label, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 11, fontWeight: FontWeight.w800)),
    );
  }

  Color _statusColor(String status) {
    switch (status) {
      case 'running':
      case 'paid':
      case 'answered':
        return AppColors.green;
      case 'crashed':
      case 'suspended':
      case 'failed':
      case 'cancelled':
        return AppColors.red;
      case 'pending':
      case 'open':
        return AppColors.amber;
      default:
        return AppColors.muted;
    }
  }

  Widget _empty(String text) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 36),
      child: Center(
          child: Text(text,
              style: const TextStyle(color: AppColors.muted))),
    );
  }

  ListView _list(List<Widget> children) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 32),
      children: children,
    );
  }

  // ---- Stats -------------------------------------------------------------
  Widget _statsTab() {
    final items = <(IconData, String, String)>[
      (Icons.people_outline, 'Users', '${_stats['users'] ?? 0}'),
      (Icons.smart_toy_outlined, 'Bots',
          '${_stats['bots_running'] ?? 0} / ${_stats['bots_total'] ?? 0} running'),
      (Icons.payments_outlined, 'Revenue total',
          'BDT ${_stats['revenue_bdt'] ?? 0}'),
      (Icons.today_outlined, 'Revenue today',
          'BDT ${_stats['revenue_today_bdt'] ?? 0}'),
      (Icons.receipt_long_outlined, 'Paid orders',
          '${_stats['orders_paid'] ?? 0}'),
      (Icons.hourglass_empty_outlined, 'Pending orders',
          '${_stats['pending_orders'] ?? 0}'),
      (Icons.support_agent_outlined, 'Open tickets',
          '${_stats['open_tickets'] ?? 0}'),
      (Icons.account_balance_wallet_outlined, 'User balances',
          'BDT ${_stats['total_balance_bdt'] ?? 0}'),
    ];
    return _list([
      GridView.count(
        crossAxisCount: 2,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 10,
        crossAxisSpacing: 10,
        childAspectRatio: 1.55,
        children: [
          for (final (icon, label, value) in items)
            _card(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, color: AppColors.blue, size: 22),
                  const SizedBox(height: 8),
                  Text(value,
                      style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                          color: AppColors.text)),
                  Text(label,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12)),
                ],
              ),
            ),
        ],
      ),
    ]);
  }

  // ---- Users -------------------------------------------------------------
  Widget _usersTab() {
    final q = _userSearch.text.trim().toLowerCase();
    final users = _users.where((u) {
      if (q.isEmpty) return true;
      final m = u as Map;
      return '${m['name']}'.toLowerCase().contains(q) ||
          '${m['email']}'.toLowerCase().contains(q);
    }).toList();
    return _list([
      TextField(
        controller: _userSearch,
        decoration: const InputDecoration(
          labelText: 'Search users',
          prefixIcon: Icon(Icons.search),
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      if (users.isEmpty) _empty('No users found.'),
      for (final raw in users) ...[
        Builder(builder: (context) {
          final u = Map<String, dynamic>.from(raw as Map);
          final banned = (u['banned'] as num? ?? 0) != 0;
          // Only badge when the backend sends the field, so an
          // older backend never mislabels everyone unverified.
          final hasEmailState = u.containsKey('email_verified');
          final emailVerified = u['email_verified'] == true;
          return _card(
            onTap: () => _openUser(u),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${u['name'] ?? 'User'}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.text)),
                          Text('${u['email'] ?? ''}',
                              style: const TextStyle(
                                  color: AppColors.muted, fontSize: 12.5)),
                          const SizedBox(height: 4),
                          Text(
                            'Balance BDT ${u['balance_bdt'] ?? 0} - '
                            '${u['plan_name'] ?? 'No plan'}',
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    if (hasEmailState)
                      _pill(
                        emailVerified ? 'VERIFIED' : 'UNVERIFIED',
                        emailVerified ? AppColors.green : AppColors.amber,
                      ),
                    if (banned) ...[
                      const SizedBox(width: 6),
                      _pill('BANNED', AppColors.red),
                    ],
                    const Icon(Icons.chevron_right, color: AppColors.muted),
                  ],
                ),
                if (hasEmailState && !emailVerified) ...[
                  const SizedBox(height: 10),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.mark_email_read_outlined,
                        size: 17),
                    label: const Text('Verify email'),
                    onPressed: _busy
                        ? null
                        : () => _act(
                              () async => _req('POST',
                                  '/api/admin/users/${u['id']}/verify-email'),
                              'Email verified for ${u['email'] ?? 'user'}.',
                            ),
                  ),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
      ],
    ]);
  }

  Future<void> _openUser(Map<String, dynamic> user) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AdminUserSheet(
        session: widget.session,
        token: _token ?? '',
        user: user,
      ),
    );
    await _loadAll();
  }

  // ---- Bots --------------------------------------------------------------
  Widget _botsTab() {
    if (_bots.isEmpty) return _list([_empty('No bots yet.')]);
    return _list([
      for (final raw in _bots) ...[
        Builder(builder: (context) {
          final b = Map<String, dynamic>.from(raw as Map);
          final status = '${b['status'] ?? 'stopped'}';
          return _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('${b['name'] ?? 'Bot'}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.text)),
                          Text(
                            '${b['kind'] == 'website' ? 'Website' : 'Bot'} - '
                            '${b['owner_email'] ?? ''} - '
                            '${b['plan_name'] ?? ''} - '
                            'expires ${b['expires_at'] ?? '-'}'
                            '${b['url'] != null ? '\n${b['url']}' : ''}',
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 12.5),
                          ),
                        ],
                      ),
                    ),
                    _pill(status.toUpperCase(), _statusColor(status)),
                  ],
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 8,
                  children: [
                    if (status != 'suspended')
                      OutlinedButton.icon(
                        icon: const Icon(Icons.pause_circle_outline, size: 17),
                        label: const Text('Suspend'),
                        onPressed: _busy
                            ? null
                            : () => _act(
                                  () async => _req('POST',
                                      '/api/admin/bots/${b['id']}/suspend'),
                                  'Bot suspended.',
                                ),
                      )
                    else
                      OutlinedButton.icon(
                        icon: const Icon(Icons.play_circle_outline, size: 17),
                        label: const Text('Unsuspend'),
                        onPressed: _busy
                            ? null
                            : () => _act(
                                  () async => _req('POST',
                                      '/api/admin/bots/${b['id']}/unsuspend'),
                                  'Bot unsuspended.',
                                ),
                      ),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.delete_outline,
                          size: 17, color: AppColors.red),
                      label: const Text('Delete',
                          style: TextStyle(color: AppColors.red)),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (!await _confirm('Delete bot?',
                                  '"${b['name']}" and its files will be deleted forever.')) {
                                return;
                              }
                              await _act(
                                () async =>
                                    _req('DELETE', '/api/admin/bots/${b['id']}'),
                                'Bot deleted.',
                              );
                            },
                    ),
                  ],
                ),
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
      ],
    ]);
  }

  // ---- Orders ------------------------------------------------------------
  Widget _ordersTab() {
    if (_orders.isEmpty) return _list([_empty('No orders yet.')]);
    return _list([
      for (final raw in _orders) ...[
        Builder(builder: (context) {
          final o = Map<String, dynamic>.from(raw as Map);
          final status = '${o['status'] ?? 'pending'}';
          return _card(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('BDT ${o['amount_bdt'] ?? 0} - ${o['purpose'] ?? ''}',
                              style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                  color: AppColors.text)),
                          Text(
                            '${o['id']} - user #${o['user_id']} - '
                            '${o['created_at'] ?? ''}',
                            style: const TextStyle(
                                color: AppColors.muted, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    _pill(status.toUpperCase(), _statusColor(status)),
                  ],
                ),
                if (status == 'pending') ...[
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    children: [
                      FilledButton.icon(
                        icon: const Icon(Icons.check_circle_outline, size: 17),
                        label: const Text('Mark paid'),
                        onPressed: _busy
                            ? null
                            : () async {
                                if (!await _confirm('Mark order paid?',
                                    'Balance / plan will be applied now, like a successful payment.')) {
                                  return;
                                }
                                await _act(
                                  () async => _req('POST',
                                      '/api/admin/orders/${o['id']}/mark-paid'),
                                  'Order marked paid.',
                                );
                              },
                      ),
                      OutlinedButton.icon(
                        icon: const Icon(Icons.cancel_outlined,
                            size: 17, color: AppColors.red),
                        label: const Text('Cancel order',
                            style: TextStyle(color: AppColors.red)),
                        onPressed: _busy
                            ? null
                            : () async {
                                if (!await _confirm('Cancel order?',
                                    'This pending order will be cancelled. No balance changes.')) {
                                  return;
                                }
                                await _act(
                                  () async => _req('POST',
                                      '/api/admin/orders/${o['id']}/cancel'),
                                  'Order cancelled.',
                                );
                              },
                      ),
                    ],
                  ),
                ],
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
      ],
    ]);
  }

  // ---- Coupons -----------------------------------------------------------
  Widget _couponsTab() {
    return _list([
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Create coupon',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.text)),
            const SizedBox(height: 12),
            TextField(
              controller: _couponCode,
              textCapitalization: TextCapitalization.characters,
              decoration: const InputDecoration(
                  labelText: 'Code (e.g. WELCOME50)'),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    value: _couponKind,
                    decoration: const InputDecoration(labelText: 'Kind'),
                    items: const [
                      DropdownMenuItem(
                          value: 'percent', child: Text('Percent %')),
                      DropdownMenuItem(
                          value: 'flat', child: Text('Flat BDT')),
                    ],
                    onChanged: (v) =>
                        setState(() => _couponKind = v ?? 'percent'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _couponValue,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Value'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _couponMaxUses,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Max uses (0 = no limit)'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            GradientButton(
              label: 'Create coupon',
              icon: Icons.local_offer_outlined,
              loading: _busy,
              onPressed: () {
                final value = int.tryParse(_couponValue.text.trim());
                if (_couponCode.text.trim().isEmpty || value == null) {
                  showMessage(context, 'Enter code and value.',
                      type: ToastType.error);
                  return;
                }
                _act(
                  () async => _req('POST', '/api/admin/coupons', {
                    'code': _couponCode.text.trim().toUpperCase(),
                    'kind': _couponKind,
                    'value': value,
                    'max_uses':
                        int.tryParse(_couponMaxUses.text.trim()) ?? 0,
                  }),
                  'Coupon saved.',
                );
              },
            ),
          ],
        ),
      ),
      const SizedBox(height: 14),
      if (_coupons.isEmpty) _empty('No coupons yet.'),
      for (final raw in _coupons) ...[
        Builder(builder: (context) {
          final c = Map<String, dynamic>.from(raw as Map);
          final active = (c['active'] as num? ?? 0) != 0;
          return _card(
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('${c['code']}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.text)),
                      Text(
                        '${c['kind']} ${c['value']} - used ${c['used_count'] ?? 0}'
                        '${(c['max_uses'] as num? ?? 0) > 0 ? ' / ${c['max_uses']}' : ''}',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
                _pill(active ? 'ACTIVE' : 'OFF',
                    active ? AppColors.green : AppColors.muted),
                if (active)
                  IconButton(
                    icon: const Icon(Icons.block_outlined,
                        color: AppColors.red),
                    tooltip: 'Deactivate',
                    onPressed: _busy
                        ? null
                        : () async {
                            if (!await _confirm('Deactivate coupon?',
                                '${c['code']} will stop working.')) {
                              return;
                            }
                            await _act(
                              () async => _req('POST',
                                  '/api/admin/coupons/${c['code']}/deactivate'),
                              'Coupon deactivated.',
                            );
                          },
                  ),
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
      ],
    ]);
  }

  // ---- Announcement ------------------------------------------------------
  Widget _noticeTab() {
    return _list([
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Announcement banner',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.text)),
            const SizedBox(height: 6),
            const Text('Shown to all users in the app.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
            const SizedBox(height: 12),
            TextField(
              controller: _annTitle,
              decoration: const InputDecoration(labelText: 'Title'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _annBody,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Message'),
            ),
            const SizedBox(height: 14),
            GradientButton(
              label: 'Publish announcement',
              icon: Icons.campaign_outlined,
              loading: _busy,
              onPressed: () {
                if (_annTitle.text.trim().isEmpty) {
                  showMessage(context, 'Enter a title.',
                      type: ToastType.error);
                  return;
                }
                _act(
                  () async => _req('POST', '/api/admin/announcement', {
                    'title': _annTitle.text.trim(),
                    'body': _annBody.text.trim(),
                  }),
                  'Announcement published.',
                );
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_off_outlined),
              label: const Text('Clear announcement'),
              onPressed: _busy
                  ? null
                  : () => _act(
                        () async => _req('DELETE', '/api/admin/announcement'),
                        'Announcement cleared.',
                      ),
            ),
          ],
        ),
      ),
    ]);
  }

  // ---- Tickets -----------------------------------------------------------
  Widget _ticketsTab() {
    if (_tickets.isEmpty) return _list([_empty('No support tickets.')]);
    return _list([
      for (final raw in _tickets) ...[
        Builder(builder: (context) {
          final t = Map<String, dynamic>.from(raw as Map);
          final status = '${t['status'] ?? 'open'}';
          return _card(
            onTap: () => _openTicket(t),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('#${t['id']} ${t['subject'] ?? ''}',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.text)),
                      Text('${t['email'] ?? ''} - ${t['updated_at'] ?? ''}',
                          style: const TextStyle(
                              color: AppColors.muted, fontSize: 12.5)),
                    ],
                  ),
                ),
                _pill(status.toUpperCase(), _statusColor(status)),
                const Icon(Icons.chevron_right, color: AppColors.muted),
              ],
            ),
          );
        }),
        const SizedBox(height: 10),
      ],
    ]);
  }

  Future<void> _openTicket(Map<String, dynamic> ticket) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => _AdminTicketSheet(
        session: widget.session,
        token: _token ?? '',
        ticket: ticket,
      ),
    );
    await _loadAll();
  }

  // ---- Settings ----------------------------------------------------------
  Widget _settingsTab() {
    return _list([
      _card(
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Free trial',
              style: TextStyle(
                  fontWeight: FontWeight.w800, color: AppColors.text)),
          subtitle: const Text('Allow new users one free trial bot.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
          value: _trial,
          onChanged: _busy
              ? null
              : (v) {
                  setState(() => _trial = v);
                  _act(
                    () async => _req('POST', '/api/admin/settings',
                        {'trial_enabled': v}),
                    v ? 'Trial enabled.' : 'Trial disabled.',
                  );
                },
        ),
      ),
      const SizedBox(height: 14),
      _card(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text('Publish app update',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.text)),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _updName,
                    decoration: const InputDecoration(
                        labelText: 'Version name (1.1.0)'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _updCode,
                    keyboardType: TextInputType.number,
                    decoration:
                        const InputDecoration(labelText: 'Version code'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _updUrl,
              keyboardType: TextInputType.url,
              decoration: const InputDecoration(
                  labelText: 'APK URL (https)'),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _updLog,
              maxLines: 3,
              decoration: const InputDecoration(labelText: 'Changelog'),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Force update',
                  style: TextStyle(color: AppColors.text)),
              subtitle: const Text(
                  'Older versions must update before using the app.',
                  style: TextStyle(color: AppColors.muted, fontSize: 12.5)),
              value: _updForce,
              onChanged: (v) => setState(() => _updForce = v),
            ),
            GradientButton(
              label: 'Publish update',
              icon: Icons.system_update_outlined,
              loading: _busy,
              onPressed: () {
                final code = int.tryParse(_updCode.text.trim());
                if (_updName.text.trim().isEmpty ||
                    code == null ||
                    !_updUrl.text.trim().startsWith('https://')) {
                  showMessage(
                      context, 'Enter version name, code and https APK URL.',
                      type: ToastType.error);
                  return;
                }
                _act(
                  () async => _req('POST', '/api/admin/app/update', {
                    'version_name': _updName.text.trim(),
                    'version_code': code,
                    'apk_url': _updUrl.text.trim(),
                    'changelog': _updLog.text.trim(),
                    'force_update': _updForce,
                    'min_supported_code': _updForce ? code : 0,
                  }),
                  'Update published.',
                );
              },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.visibility_off_outlined),
              label: const Text('Unpublish update'),
              onPressed: _busy
                  ? null
                  : () => _act(
                        () async => _req('DELETE', '/api/admin/app/update'),
                        'Update unpublished.',
                      ),
            ),
          ],
        ),
      ),
    ]);
  }
}

/// User detail sheet: balance add/deduct, set plan, ban/unban.
class _AdminUserSheet extends StatefulWidget {
  const _AdminUserSheet({
    required this.session,
    required this.token,
    required this.user,
  });
  final Session session;
  final String token;
  final Map<String, dynamic> user;

  @override
  State<_AdminUserSheet> createState() => _AdminUserSheetState();
}

class _AdminUserSheetState extends State<_AdminUserSheet> {
  final _amount = TextEditingController();
  final _days = TextEditingController(text: '30');
  late String _planId;
  late bool _banned;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    final plan = '${widget.user['plan_id'] ?? 'none'}';
    _planId = const ['starter', 'pro', 'plus', 'trial'].contains(plan)
        ? plan
        : 'none';
    _banned = (widget.user['banned'] as num? ?? 0) != 0;
  }

  @override
  void dispose() {
    _amount.dispose();
    _days.dispose();
    super.dispose();
  }

  Future<void> _run(
      Future<Map<String, dynamic>> Function() fn, String done) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (mounted) showMessage(context, done, type: ToastType.success);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Action failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<Map<String, dynamic>> _req(String method, String path,
      [Map<String, dynamic>? data]) {
    return widget.session.api.adminRequest(method, path, widget.token, data);
  }

  void _balance(int sign) {
    final amount = int.tryParse(_amount.text.trim());
    if (amount == null || amount <= 0) {
      showMessage(context, 'Enter an amount.', type: ToastType.error);
      return;
    }
    _run(
      () => _req('POST', '/api/admin/balance', {
        'email': '${widget.user['email']}',
        'amount_bdt': sign * amount,
        'note': 'admin panel',
      }),
      sign > 0 ? 'Balance added.' : 'Balance deducted.',
    );
  }

  @override
  Widget build(BuildContext context) {
    final u = widget.user;
    return Padding(
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('${u['name'] ?? 'User'}',
                style: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
            Text(
              '${u['email'] ?? ''}\n'
              'Balance BDT ${u['balance_bdt'] ?? 0} - '
              '${u['plan_name'] ?? 'No plan'}'
              '${u['plan_expires_at'] != null ? ' until ${u['plan_expires_at']}' : ''}',
              style: const TextStyle(color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 16),
            const Text('Wallet balance',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.text)),
            const SizedBox(height: 8),
            TextField(
              controller: _amount,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Amount (BDT)',
                prefixIcon: Icon(Icons.payments_outlined),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text('Add balance'),
                    onPressed: _busy ? null : () => _balance(1),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: OutlinedButton.icon(
                    icon: const Icon(Icons.remove, size: 18),
                    label: const Text('Deduct'),
                    onPressed: _busy ? null : () => _balance(-1),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            const Text('Plan',
                style: TextStyle(
                    fontWeight: FontWeight.w800, color: AppColors.text)),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DropdownButtonFormField<String>(
                    value: _planId,
                    decoration: const InputDecoration(labelText: 'Plan'),
                    items: const [
                      DropdownMenuItem(value: 'none', child: Text('No plan')),
                      DropdownMenuItem(
                          value: 'trial', child: Text('Trial 128MB')),
                      DropdownMenuItem(
                          value: 'starter', child: Text('Starter 256MB')),
                      DropdownMenuItem(
                          value: 'pro', child: Text('Pro 512MB')),
                      DropdownMenuItem(
                          value: 'plus', child: Text('Plus 1GB')),
                    ],
                    onChanged: (v) => setState(() => _planId = v ?? 'none'),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextField(
                    controller: _days,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(labelText: 'Days'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            FilledButton.icon(
              icon: const Icon(Icons.workspace_premium_outlined, size: 18),
              label: const Text('Set plan'),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () => _req(
                            'POST', '/api/admin/users/${u['id']}/plan', {
                          'plan_id': _planId,
                          if (_planId != 'none')
                            'days': int.tryParse(_days.text.trim()) ?? 30,
                        }),
                        'Plan updated.',
                      ),
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              icon: Icon(_banned ? Icons.lock_open_outlined : Icons.block,
                  size: 18,
                  color: _banned ? AppColors.green : AppColors.red),
              label: Text(_banned ? 'Unban user' : 'Ban user',
                  style: TextStyle(
                      color: _banned ? AppColors.green : AppColors.red)),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () async {
                          final r = await _req(
                              'POST', '/api/admin/users/${u['id']}/ban',
                              {'banned': !_banned});
                          if (mounted) {
                            setState(() => _banned = !_banned);
                          }
                          return r;
                        },
                        _banned ? 'User unbanned.' : 'User banned.',
                      ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Ticket sheet: subject/status from admin list, reply + close.
/// The admin API does not return message history, so only the ticket
/// summary is shown; replies still reach the user.
class _AdminTicketSheet extends StatefulWidget {
  const _AdminTicketSheet({
    required this.session,
    required this.token,
    required this.ticket,
  });
  final Session session;
  final String token;
  final Map<String, dynamic> ticket;

  @override
  State<_AdminTicketSheet> createState() => _AdminTicketSheetState();
}

class _AdminTicketSheetState extends State<_AdminTicketSheet> {
  final _reply = TextEditingController();
  bool _busy = false;

  @override
  void dispose() {
    _reply.dispose();
    super.dispose();
  }

  Future<void> _run(
      Future<Map<String, dynamic>> Function() fn, String done) async {
    setState(() => _busy = true);
    try {
      await fn();
      if (!mounted) return;
      showMessage(context, done, type: ToastType.success);
      Navigator.of(context).pop();
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Action failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = widget.ticket;
    return Padding(
      padding: EdgeInsets.only(
        left: 18,
        right: 18,
        top: 18,
        bottom: MediaQuery.of(context).viewInsets.bottom + 24,
      ),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('#${t['id']} ${t['subject'] ?? ''}',
                style: const TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text)),
            const SizedBox(height: 4),
            Text(
              '${t['email'] ?? ''} - status ${t['status'] ?? 'open'}\n'
              'Created ${t['created_at'] ?? ''}, '
              'updated ${t['updated_at'] ?? ''}',
              style: const TextStyle(color: AppColors.muted, height: 1.45),
            ),
            const SizedBox(height: 8),
            const Text(
              'Message history is not available from the admin API yet. '
              'Your reply below is sent to the user.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5),
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _reply,
              maxLines: 4,
              decoration: const InputDecoration(
                labelText: 'Reply to user',
                prefixIcon: Icon(Icons.reply_outlined),
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.icon(
              icon: const Icon(Icons.send_outlined, size: 18),
              label: const Text('Send reply'),
              onPressed: _busy
                  ? null
                  : () {
                      if (_reply.text.trim().isEmpty) {
                        showMessage(context, 'Write a reply first.',
                            type: ToastType.error);
                        return;
                      }
                      _run(
                        () => widget.session.api.adminRequest(
                            'POST',
                            '/api/admin/tickets/${t['id']}/reply',
                            widget.token,
                            {'body': _reply.text.trim()}),
                        'Reply sent.',
                      );
                    },
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              icon: const Icon(Icons.check_circle_outline, size: 18),
              label: const Text('Close ticket'),
              onPressed: _busy
                  ? null
                  : () => _run(
                        () => widget.session.api.adminRequest(
                            'POST',
                            '/api/admin/tickets/${t['id']}/close',
                            widget.token),
                        'Ticket closed.',
                      ),
            ),
          ],
        ),
      ),
    );
  }
}
