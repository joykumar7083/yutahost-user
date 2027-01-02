import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'bot_detail_premium.dart';
import 'features.dart';
import 'models.dart';
import 'realtime.dart';
import 'screens.dart';
import 'theme.dart';

/// Shared unread-badge state for the Home bell. HomeShell feeds it
/// from the realtime WebSocket (event type "notification"), from a
/// fetch on login, and from a fetch whenever the app resumes.
/// The notifications screen also updates it after read/delete.
class NotificationCenter {
  NotificationCenter._();

  static final ValueNotifier<int> unread = ValueNotifier<int>(0);

  static void setUnread(int? value) {
    if (value == null) return;
    final next = value < 0 ? 0 : value;
    if (unread.value != next) unread.value = next;
  }

  /// Best-effort badge refresh; never throws (old backend -> 0).
  static Future<void> refresh(ApiClient api) async {
    try {
      setUnread(await api.notificationUnreadCount());
    } catch (_) {
      // Keep the last known count on a transient failure.
    }
  }

  /// Apply a realtime event. Returns true when it was a
  /// notification event (so callers can react if they want to).
  /// Contract: type "notification", data = the notification plus
  /// unread_count.
  static bool applyRealtimeEvent(RealtimeEvent event) {
    if (event.type != 'notification') return false;
    final count = event.data['unread_count'];
    if (count is num) {
      setUnread(count.toInt());
    } else {
      // No count in the payload: bump locally; the next resume /
      // screen-open fetch reconciles with the server truth.
      setUnread(unread.value + 1);
    }
    return true;
  }
}

/// Navigate to a notification target.
/// Tab order is fixed: 0 Home, 1 Bots, 2 Websites, 3 Plans,
/// 4 Wallet, 5 Developer.
/// Returns true when a route was pushed (bot / ticket detail,
/// notifications); false when it only switched tabs (home /
/// wallet / plans, or a bot that could not be found, which
/// lands on the Bots tab).
/// Pushed routes are not awaited: the returned future completes
/// once navigation has started, so a deep link queued while a
/// detail screen is open is handled right away instead of
/// waiting for that screen to be popped.
Future<bool> openNotificationTarget(
  BuildContext context, {
  required Session session,
  required void Function(int tab) goTo,
  required String screen,
  String? botId,
  String? ticketId,
}) async {
  switch (screen) {
    case 'bot':
      if (botId != null && botId.isNotEmpty) {
        try {
          final bots = await session.api.listBots();
          BotInfo? match;
          for (final bot in bots) {
            if (bot.id == botId) {
              match = bot;
              break;
            }
          }
          if (match != null && context.mounted) {
            unawaited(Navigator.of(context).push(
              MaterialPageRoute(
                builder: (_) => BotDetailPremiumScreen(
                    session: session, bot: match!),
              ),
            ));
            return true;
          }
        } catch (_) {
          // Fall through to the Bots tab below.
        }
      }
      goTo(1);
      return false;
    case 'ticket':
      final id = int.tryParse(ticketId ?? '');
      if (!context.mounted) return false;
      unawaited(Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => id != null
              ? TicketDetailScreen(session: session, ticketId: id)
              : TicketsScreen(session: session),
        ),
      ));
      return true;
    case 'notifications':
      if (!context.mounted) return false;
      unawaited(Navigator.of(context)
          .push(
            MaterialPageRoute(
              builder: (_) =>
                  NotificationsScreen(session: session, goTo: goTo),
            ),
          )
          .then((_) {
        // Reconcile the badge after reads/deletes inside, same
        // as opening it from the Home bell.
        unawaited(NotificationCenter.refresh(session.api));
      }));
      return true;
    case 'wallet':
      goTo(4);
      return false;
    case 'plans':
      goTo(3);
      return false;
    case 'home':
    default:
      goTo(0);
      return false;
  }
}

/// Bell with unread badge, shown on the Home header.
class NotificationBell extends StatelessWidget {
  const NotificationBell({
    super.key,
    required this.session,
    required this.goTo,
  });

  final Session session;
  final void Function(int tab) goTo;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<int>(
      valueListenable: NotificationCenter.unread,
      builder: (context, count, _) {
        return Stack(
          clipBehavior: Clip.none,
          children: [
            IconButton(
              icon: const Icon(Icons.notifications_outlined,
                  color: AppColors.text, size: 22),
              tooltip: 'Notifications',
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute(
                    builder: (_) =>
                        NotificationsScreen(session: session, goTo: goTo),
                  ),
                );
                // Reconcile the badge after reads/deletes inside.
                await NotificationCenter.refresh(session.api);
              },
            ),
            if (count > 0)
              Positioned(
                right: 4,
                top: 4,
                child: Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                  constraints: const BoxConstraints(minWidth: 18),
                  decoration: BoxDecoration(
                    color: AppColors.red,
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(color: Colors.white, width: 1.5),
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    count > 99 ? '99+' : '$count',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      height: 1.2,
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({
    super.key,
    required this.session,
    required this.goTo,
  });

  final Session session;
  final void Function(int tab) goTo;

  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  static const int _pageSize = 50;

  List<AppNotification> _items = const [];
  bool _loading = true;
  bool _loadingMore = false;
  bool _hasMore = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    try {
      final result = await widget.session.api
          .listNotifications(limit: _pageSize, offset: 0);
      if (!mounted) return;
      setState(() {
        _items = result.items;
        _hasMore = result.items.length >= _pageSize;
        _loading = false;
      });
      NotificationCenter.setUnread(result.unreadCount);
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.message;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Cannot load notifications.';
        _loading = false;
      });
    }
  }

  Future<void> _loadMore() async {
    if (_loadingMore || !_hasMore) return;
    setState(() => _loadingMore = true);
    try {
      final result = await widget.session.api
          .listNotifications(limit: _pageSize, offset: _items.length);
      if (!mounted) return;
      setState(() {
        _items = [..._items, ...result.items];
        _hasMore = result.items.length >= _pageSize;
        _loadingMore = false;
      });
      NotificationCenter.setUnread(result.unreadCount);
    } catch (_) {
      if (mounted) setState(() => _loadingMore = false);
    }
  }

  Future<void> _markAllRead() async {
    final previous = _items;
    setState(() {
      _items = [for (final n in _items) n.copyWith(read: true)];
    });
    NotificationCenter.setUnread(0);
    try {
      await widget.session.api.markAllNotificationsRead();
    } catch (_) {
      if (!mounted) return;
      setState(() => _items = previous);
      await NotificationCenter.refresh(widget.session.api);
      if (mounted) {
        showMessage(context, 'Could not mark all as read. Try again.',
            type: ToastType.error);
      }
    }
  }

  Future<void> _delete(AppNotification item) async {
    final index = _items.indexWhere((n) => n.id == item.id);
    if (index < 0) return;
    setState(() {
      _items = [..._items]..removeAt(index);
    });
    if (!item.read && NotificationCenter.unread.value > 0) {
      NotificationCenter.setUnread(NotificationCenter.unread.value - 1);
    }
    try {
      await widget.session.api.deleteNotification(item.id);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        final restored = [..._items];
        restored.insert(
            index <= restored.length ? index : restored.length, item);
        _items = restored;
      });
      await NotificationCenter.refresh(widget.session.api);
      if (mounted) {
        showMessage(context, 'Could not delete. Try again.',
            type: ToastType.error);
      }
    }
  }

  Future<void> _clearAll() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Clear all notifications?'),
        content: const Text(
            'Every notification in this list will be deleted.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.red,
              foregroundColor: Colors.white,
            ),
            child: const Text('Clear all'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final previous = _items;
    setState(() => _items = const []);
    NotificationCenter.setUnread(0);
    try {
      await widget.session.api.clearNotifications();
    } catch (_) {
      if (!mounted) return;
      setState(() => _items = previous);
      await NotificationCenter.refresh(widget.session.api);
      if (mounted) {
        showMessage(context, 'Could not clear notifications. Try again.',
            type: ToastType.error);
      }
    }
  }

  Future<void> _open(AppNotification item) async {
    if (!item.read) {
      setState(() {
        _items = [
          for (final n in _items)
            n.id == item.id ? n.copyWith(read: true) : n,
        ];
      });
      if (NotificationCenter.unread.value > 0) {
        NotificationCenter.setUnread(NotificationCenter.unread.value - 1);
      }
      // Fire and forget: navigation must not wait on the network.
      widget.session.api.markNotificationRead(item.id).catchError((_) {
        return false;
      });
    }
    if (!mounted) return;
    final tabTarget = item.screen == 'wallet' ||
        item.screen == 'plans' ||
        item.screen == 'home';
    if (tabTarget) {
      // Close this screen first so the switched tab is visible.
      Navigator.of(context).pop();
      widget.goTo(item.screen == 'wallet'
          ? 4
          : item.screen == 'plans'
              ? 3
              : 0);
      return;
    }
    await openNotificationTarget(
      context,
      session: widget.session,
      goTo: widget.goTo,
      screen: item.screen,
      botId: item.botId,
      ticketId: item.ticketId,
    );
  }

  @override
  Widget build(BuildContext context) {
    final hasUnread = _items.any((n) => !n.read);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Notifications'),
        actions: [
          IconButton(
            icon: const Icon(Icons.done_all_outlined),
            tooltip: 'Mark all read',
            onPressed: hasUnread ? _markAllRead : null,
          ),
          IconButton(
            icon: const Icon(Icons.delete_sweep_outlined),
            tooltip: 'Clear all',
            onPressed: _items.isEmpty ? null : _clearAll,
          ),
        ],
      ),
      body: PageBackground(
        child: RefreshIndicator(
          onRefresh: _load,
          color: AppColors.blue,
          child: _body(),
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(
        child: CircularProgressIndicator(
            color: AppColors.blue, strokeWidth: 2.4),
      );
    }
    if (_error != null) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 40, 18, 110),
        children: [
          GlassCard(
            child: Row(
              children: [
                const Icon(Icons.cloud_off_outlined,
                    color: AppColors.red, size: 20),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(_error!,
                      style: const TextStyle(
                          color: AppColors.text, fontSize: 13.5)),
                ),
                TextButton(onPressed: _load, child: const Text('Retry')),
              ],
            ),
          ),
        ],
      );
    }
    if (_items.isEmpty) {
      return ListView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(18, 60, 18, 110),
        children: [
          Center(
            child: Column(
              children: [
                Container(
                  width: 64,
                  height: 64,
                  decoration: BoxDecoration(
                    color: AppColors.blue.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: const Icon(Icons.notifications_none_outlined,
                      size: 30, color: AppColors.blue),
                ),
                const SizedBox(height: 14),
                const Text(
                  'No notifications yet',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                    color: AppColors.text,
                  ),
                ),
                const SizedBox(height: 5),
                const Text(
                  'Payment, server and support alerts\nwill appear here.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.muted, fontSize: 13),
                ),
              ],
            ),
          ),
        ],
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 110),
      children: [
        for (final item in _items)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Dismissible(
              key: ValueKey('notification-${item.id}'),
              direction: DismissDirection.endToStart,
              background: Container(
                decoration: BoxDecoration(
                  color: AppColors.redSoft,
                  borderRadius: BorderRadius.circular(24),
                ),
                alignment: Alignment.centerRight,
                padding: const EdgeInsets.only(right: 20),
                child: const Icon(Icons.delete_outline,
                    color: AppColors.red, size: 22),
              ),
              onDismissed: (_) => _delete(item),
              child: _row(item),
            ),
          ),
        if (_hasMore)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 8),
            child: OutlinedButton(
              onPressed: _loadingMore ? null : _loadMore,
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.blue,
                side: const BorderSide(color: AppColors.cardBorder),
                minimumSize: const Size.fromHeight(46),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
              child: Text(_loadingMore ? 'Loading...' : 'Load more'),
            ),
          ),
      ],
    );
  }

  Widget _row(AppNotification item) {
    final visual = _typeVisual(item.type);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(24),
        onTap: () => _open(item),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: item.read
                ? AppColors.card
                : AppColors.blue.withValues(alpha: 0.05),
            borderRadius: BorderRadius.circular(24),
            border: item.read
                ? null
                : Border.all(
                    color: AppColors.blue.withValues(alpha: 0.16)),
            boxShadow: AppColors.softShadow,
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: visual.color.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Icon(visual.icon, color: visual.color, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.title.isEmpty
                                ? 'Notification'
                                : item.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: item.read
                                  ? FontWeight.w600
                                  : FontWeight.w800,
                              color: AppColors.text,
                            ),
                          ),
                        ),
                        if (!item.read) ...[
                          const SizedBox(width: 8),
                          Container(
                            width: 9,
                            height: 9,
                            decoration: const BoxDecoration(
                              color: AppColors.blue,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (item.body.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        item.body,
                        maxLines: 3,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                            color: AppColors.muted,
                            fontSize: 12.5,
                            height: 1.4),
                      ),
                    ],
                    if (item.timeAgo.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        item.timeAgo,
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 11.5),
                      ),
                    ],
                  ],
                ),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline,
                    color: AppColors.muted, size: 19),
                tooltip: 'Delete',
                visualDensity: VisualDensity.compact,
                onPressed: () => _delete(item),
              ),
            ],
          ),
        ),
      ),
    );
  }

  ({IconData icon, Color color}) _typeVisual(String type) {
    final t = type.toLowerCase();
    if (t.contains('crash') || t.contains('fail') || t.contains('error')) {
      return (icon: Icons.error_outline, color: AppColors.red);
    }
    if (t.contains('expir') || t.contains('renew') || t.contains('suspend')) {
      return (icon: Icons.timer_off_outlined, color: AppColors.amber);
    }
    if (t.contains('paid') ||
        t.contains('payment') ||
        t.contains('wallet') ||
        t.contains('balance') ||
        t.contains('order') ||
        t.contains('invoice')) {
      return (
        icon: Icons.account_balance_wallet_outlined,
        color: AppColors.green
      );
    }
    if (t.contains('ticket') || t.contains('support')) {
      return (icon: Icons.support_agent_outlined, color: AppColors.blue);
    }
    if (t.contains('announce') || t.contains('broadcast')) {
      return (icon: Icons.campaign_outlined, color: AppColors.violet);
    }
    if (t.contains('bot') ||
        t.contains('server') ||
        t.contains('website') ||
        t.contains('plan')) {
      return (icon: Icons.smart_toy_outlined, color: AppColors.blue);
    }
    return (icon: Icons.notifications_outlined, color: AppColors.blue);
  }
}
