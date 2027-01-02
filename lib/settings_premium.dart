import 'package:flutter/material.dart';

import 'api.dart';
import 'email_verify.dart';
import 'features.dart';
import 'push.dart';
import 'screens.dart';
import 'theme.dart';
import 'update.dart';

/// Premium settings: update action, email section, then the
/// account section. The backend address is baked in and never
/// shown or editable here.
class SettingsPremiumScreen extends StatefulWidget {
  const SettingsPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<SettingsPremiumScreen> createState() => _SettingsPremiumScreenState();
}

class _SettingsPremiumScreenState extends State<SettingsPremiumScreen> {
  bool _emailBusy = false;
  bool _pushBusy = false;

  @override
  void initState() {
    super.initState();
    _refreshUser();
    // Honest push state (configured / denied / enabled) without
    // prompting for permission just by opening Settings.
    PushService.instance.refreshState();
  }

  Future<void> _setPush(bool enabled) async {
    if (_pushBusy) return;
    setState(() => _pushBusy = true);
    try {
      final result =
          await PushService.instance.setEnabled(enabled, widget.session.api);
      if (!mounted) return;
      if (enabled && result == PushState.notConfigured) {
        showMessage(
          context,
          'Push is not set up on this build yet. In-app '
          'notifications still work from the bell on Home.',
          type: ToastType.warning,
        );
      } else if (enabled && result == PushState.denied) {
        showMessage(
          context,
          'Notification permission is off. Allow notifications '
          'for YutaHost in your phone Settings, then try again.',
          type: ToastType.warning,
        );
      }
    } finally {
      if (mounted) setState(() => _pushBusy = false);
    }
  }

  Widget _pushSection() {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppColors.softShadow,
      ),
      child: ValueListenableBuilder<PushState>(
        valueListenable: PushService.instance.state,
        builder: (context, pushState, _) {
          final subtitle = switch (pushState) {
            PushState.enabled =>
              'On. Payment, server and support alerts on this phone.',
            PushState.denied =>
              'Permission denied. Allow notifications for YutaHost '
                  'in your phone Settings to turn push on.',
            PushState.disabled =>
              'Off on this phone. In-app notifications still '
                  'arrive under the bell on Home.',
            PushState.notConfigured =>
              'Not set up on this build yet. In-app notifications '
                  'still arrive under the bell on Home.',
            PushState.unknown => 'Checking push status...',
          };
          return Row(
            children: [
              Container(
                width: 42,
                height: 42,
                decoration: BoxDecoration(
                  color: AppColors.blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.notifications_outlined,
                    color: AppColors.blue, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Push notifications',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: const TextStyle(
                          color: AppColors.muted,
                          fontSize: 12.5,
                          height: 1.4),
                    ),
                  ],
                ),
              ),
              Switch(
                value: pushState == PushState.enabled,
                onChanged: _pushBusy ? null : _setPush,
              ),
            ],
          );
        },
      ),
    );
  }

  /// Refresh the cached user so the email section (verified
  /// state, notifications) is current, not stale from login.
  Future<void> _refreshUser() async {
    if (widget.session.isDemo || !widget.session.api.hasBackend) return;
    try {
      final user = await widget.session.api.me();
      if (mounted) setState(() => widget.session.user = user);
    } catch (_) {}
  }

  Future<void> _setEmailNotifications(bool enabled) async {
    if (_emailBusy) return;
    final previous = widget.session.user;
    // Optimistic toggle, reverted if the backend rejects it.
    setState(() {
      _emailBusy = true;
      widget.session.user =
          previous.copyWith(emailNotifications: enabled);
    });
    try {
      final updated =
          await widget.session.api.setEmailNotifications(enabled);
      if (updated != null) widget.session.user = updated;
      if (mounted) setState(() {});
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => widget.session.user = previous);
        showMessage(context, e.message, type: ToastType.error);
      }
    } catch (_) {
      if (mounted) {
        setState(() => widget.session.user = previous);
        showMessage(context, 'Could not save. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _emailBusy = false);
    }
  }

  Widget _emailSection() {
    final user = widget.session.user;
    final demo = widget.session.isDemo || !widget.session.api.hasBackend;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: AppColors.card,
        borderRadius: BorderRadius.circular(28),
        boxShadow: AppColors.softShadow,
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
                  color: AppColors.blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: const Icon(Icons.mail_outline,
                    color: AppColors.blue, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      'Email',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.text,
                      ),
                    ),
                    Text(
                      user.email.isEmpty ? 'No email on account' : user.email,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          color: AppColors.muted, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
              if (!demo && user.emailConfigured)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: user.emailVerified
                        ? AppColors.greenSoft
                        : AppColors.amberSoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        user.emailVerified
                            ? Icons.verified_outlined
                            : Icons.mark_email_unread_outlined,
                        size: 13,
                        color: user.emailVerified
                            ? AppColors.green
                            : AppColors.amber,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        user.emailVerified ? 'Verified' : 'Unverified',
                        style: TextStyle(
                          color: user.emailVerified
                              ? AppColors.green
                              : AppColors.amber,
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          const SizedBox(height: 12),
          if (demo)
            const Text(
              'Log in with the real backend to manage email '
              'verification and notifications.',
              style: TextStyle(color: AppColors.muted, height: 1.45),
            )
          else if (!user.emailConfigured)
            const Text(
              'Email verification is not configured on the server '
              'yet, so there is nothing to verify and no '
              'restriction on buying or creating servers.',
              style: TextStyle(color: AppColors.muted, height: 1.45),
            )
          else ...[
            if (!user.emailVerified) ...[
              const Text(
                'Buying and creating servers is restricted until '
                'this email is verified. Existing servers keep '
                'working.',
                style: TextStyle(color: AppColors.muted, height: 1.45),
              ),
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _emailBusy
                      ? null
                      : () async {
                          await openVerifyEmail(context,
                              session: widget.session);
                          await _refreshUser();
                        },
                  icon: const Icon(Icons.mark_email_read_outlined, size: 17),
                  label: const Text('Verify email'),
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.blue,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    minimumSize: const Size.fromHeight(46),
                    shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16)),
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _emailBusy
                    ? null
                    : () async {
                        final changed = await showChangeEmailDialog(
                          context,
                          session: widget.session,
                        );
                        if (changed) await _refreshUser();
                        if (mounted) setState(() {});
                      },
                icon: const Icon(Icons.alternate_email_outlined, size: 17),
                label: const Text('Change email'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: AppColors.blue,
                  side: const BorderSide(color: AppColors.cardBorder),
                  minimumSize: const Size.fromHeight(46),
                  shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Email notifications',
                  style: TextStyle(fontWeight: FontWeight.w800)),
              subtitle: const Text(
                'Payment, expiry and server alerts by email.',
                style: TextStyle(color: AppColors.muted, fontSize: 12.5),
              ),
              value: user.emailNotifications,
              onChanged: _emailBusy ? null : _setEmailNotifications,
            ),
          ],
        ],
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            OutlinedButton.icon(
              onPressed: () =>
                  checkAppUpdate(context, widget.session, manual: true),
              icon: const Icon(Icons.system_update_outlined),
              label: const Text('Check for update'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.text,
                side: const BorderSide(color: AppColors.cardBorder),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(24)),
              ),
            ),
            const SizedBox(height: 18),
            _pushSection(),
            const SizedBox(height: 18),
            _emailSection(),
            AccountExtras(session: widget.session),
          ],
        ),
      ),
    );
  }
}
