import 'package:flutter/material.dart';

import 'api.dart';
import 'bot_detail_premium.dart';
import 'email_verify.dart';
import 'screens.dart';
import 'server_category.dart';
import 'theme.dart';

/// Pterodactyl-style "Create Server": name plus hosting type
/// (Bot Hosting / Flask API Hosting) and runtime egg. The server
/// is created empty and stopped on the account's active plan,
/// then the bot detail opens on the Files tab so the user
/// uploads their files right away.
///
/// [onGoPlans] switches the home shell to the Plans tab (used when
/// there is no active plan, including a backend 402). [onCreated]
/// lets the calling list refresh behind the pushed detail page.
Future<void> showCreateServerSheet(
  BuildContext context, {
  required Session session,
  required VoidCallback onGoPlans,
  VoidCallback? onCreated,
}) async {
  if (session.isDemo || !session.api.hasBackend) {
    await showServerNotConnected(context);
    return;
  }
  // Refresh the cached user so the plan shown (and the
  // active-plan check) is current, not stale from login.
  try {
    session.user = await session.api.me();
  } catch (_) {}
  if (!context.mounted) return;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppColors.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
    ),
    builder: (_) => _CreateServerSheet(
      session: session,
      onGoPlans: onGoPlans,
      onCreated: onCreated,
    ),
  );
}

class _CreateServerSheet extends StatefulWidget {
  const _CreateServerSheet({
    required this.session,
    required this.onGoPlans,
    this.onCreated,
  });
  final Session session;
  final VoidCallback onGoPlans;
  final VoidCallback? onCreated;

  @override
  State<_CreateServerSheet> createState() => _CreateServerSheetState();
}

class _CreateServerSheetState extends State<_CreateServerSheet> {
  final _name = TextEditingController();
  String _category = 'bot';
  String _egg = 'python_bot';
  bool _busy = false;

  String get _startupHint => _egg == 'flask'
      ? 'app.py · Port allocated automatically'
      : _egg == 'fastapi'
          ? 'main.py · Port allocated automatically'
          : 'main.py';

  Future<void> _verifyFirst() async {
    await openVerifyEmail(context, session: widget.session);
    try {
      widget.session.user = await widget.session.api.me();
    } catch (_) {}
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (widget.session.user.emailRequired) {
      await _verifyFirst();
      return;
    }
    final name = _name.text.trim();
    if (name.isEmpty) {
      showMessage(context, 'Give your server a name first.',
          type: ToastType.error);
      return;
    }
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final bot = await widget.session.api.createEmptyBot(
        name,
        category: _category,
        egg: _egg,
      );
      if (!mounted) return;
      widget.onCreated?.call();
      // Capture the navigator before popping: this sheet's context
      // is deactivated once popped.
      final navigator = Navigator.of(context);
      navigator.pop();
      showMessage(
        navigator.context,
        'Server "${bot.name}" created. Upload your files to get started.',
        type: ToastType.success,
      );
      await navigator.push(
        MaterialPageRoute(
          builder: (_) => BotDetailPremiumScreen(
            session: widget.session,
            bot: bot,
            initialTab: BotDetailTab.files,
          ),
        ),
      );
    } on ApiException catch (e) {
      if (!mounted) return;
      setState(() => _busy = false);
      if (e.statusCode == 403) {
        // Unverified while email is configured.
        showMessage(context, e.message, type: ToastType.error);
        try {
          widget.session.user = await widget.session.api.me();
        } catch (_) {}
        if (mounted && widget.session.user.emailRequired) {
          await _verifyFirst();
        }
      } else if (e.statusCode == 402) {
        // No active plan on the backend side: explain and send
        // the user to Plans instead of leaving a dead sheet.
        final navigator = Navigator.of(context);
        navigator.pop();
        showMessage(navigator.context, e.message, type: ToastType.error);
        widget.onGoPlans();
      } else {
        showMessage(context, e.message, type: ToastType.error);
      }
    } on ServerNotConnected {
      if (!mounted) return;
      setState(() => _busy = false);
      await showServerNotConnected(context);
    } catch (_) {
      if (!mounted) return;
      setState(() => _busy = false);
      showMessage(context, 'Could not create server. Try again.',
          type: ToastType.error);
    }
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    final hasPlan = user.hasActivePlan;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(
            20, 18, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: AppColors.blue.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: const Icon(Icons.dns_outlined,
                      color: AppColors.blue, size: 21),
                ),
                const SizedBox(width: 12),
                const Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Create Server',
                        style: TextStyle(
                          fontWeight: FontWeight.w800,
                          fontSize: 17,
                          color: AppColors.text,
                        ),
                      ),
                      Text(
                        'Empty server — upload files after creating',
                        style:
                            TextStyle(color: AppColors.muted, fontSize: 12.5),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 18),
            if (user.emailRequired) ...[
              EmailVerifyBanner(
                session: widget.session,
                onVerified: () {
                  if (mounted) setState(() {});
                },
              ),
              const SizedBox(height: 14),
            ],
            CategoryEggSelector(
              category: _category,
              egg: _egg,
              enabled: hasPlan && !_busy,
              onChanged: (category, egg) => setState(() {
                _category = category;
                _egg = egg;
              }),
            ),
            const SizedBox(height: 6),
            TextField(
              controller: _name,
              enabled: hasPlan && !_busy,
              autofocus: hasPlan,
              textInputAction: TextInputAction.done,
              onSubmitted: (_) => _create(),
              decoration: const InputDecoration(
                labelText: 'Server name',
                hintText: 'e.g. my-telegram-bot',
                prefixIcon: Icon(Icons.smart_toy_outlined, size: 19),
              ),
            ),
            const SizedBox(height: 14),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: hasPlan
                    ? AppColors.blue.withValues(alpha: 0.06)
                    : const Color(0xFFFFF3E0),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: hasPlan
                      ? AppColors.blue.withValues(alpha: 0.18)
                      : const Color(0xFFFFE0B8),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    hasPlan
                        ? Icons.workspace_premium_outlined
                        : Icons.info_outline_rounded,
                    size: 19,
                    color: hasPlan ? AppColors.blue : AppColors.amber,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      hasPlan
                          ? 'Your ${user.planName} plan will be used '
                              'for this server. It starts stopped with '
                              'startup $_startupHint — upload your files '
                              'in the Files tab, then press Start.'
                          : 'You need an active plan to create a '
                              'server. Buy a plan first, then come back '
                              'here to create your server.',
                      style: const TextStyle(
                        color: AppColors.text,
                        fontSize: 13,
                        height: 1.45,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 18),
            if (hasPlan)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _busy ? null : _create,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white),
                        )
                      : const Icon(Icons.add_rounded, size: 19),
                  label: Text(_busy
                      ? 'Creating...'
                      : user.emailRequired
                          ? 'Verify email to create'
                          : 'Create Server'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              )
            else
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: () {
                    Navigator.of(context).pop();
                    widget.onGoPlans();
                  },
                  icon: const Icon(Icons.layers_outlined, size: 18),
                  label: const Text('View Plans'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                    textStyle: const TextStyle(
                        fontSize: 15, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            const SizedBox(height: 6),
            Center(
              child: TextButton(
                onPressed:
                    _busy ? null : () => Navigator.of(context).pop(),
                child: const Text('Cancel'),
              ),
            ),
            ],
          ),
        ),
      ),
    );
  }
}
