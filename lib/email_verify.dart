import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'api.dart';
import 'screens.dart';
import 'theme.dart';

/// Email verification: 6-digit code screen, the dashboard/plans
/// banner, and the change-email dialog. Only shown when the
/// backend says email is configured and the account is unverified
/// (user.emailRequired); when email is not configured on the
/// server there is no banner and no restriction anywhere.

/// Open the verify screen. Returns true when the email ended up
/// verified. [codeAlreadySent] starts the resend countdown at
/// once (register just sent a code).
Future<bool> openVerifyEmail(
  BuildContext context, {
  required Session session,
  bool allowSkip = false,
  bool codeAlreadySent = false,
}) async {
  final result = await Navigator.of(context).push<bool>(
    MaterialPageRoute(
      builder: (_) => VerifyEmailScreen(
        session: session,
        allowSkip: allowSkip,
        codeAlreadySent: codeAlreadySent,
      ),
    ),
  );
  return result ?? false;
}

/// Amber banner card shown while verification is required.
/// Buying/creating is restricted until verified; existing
/// servers keep working.
class EmailVerifyBanner extends StatelessWidget {
  const EmailVerifyBanner({
    super.key,
    required this.session,
    this.onVerified,
  });

  final Session session;

  /// Called after returning from the verify screen (verified or
  /// not) so the caller can refresh.
  final VoidCallback? onVerified;

  @override
  Widget build(BuildContext context) {
    if (!session.user.emailRequired) return const SizedBox.shrink();
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.amberSoft,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: const Color(0xFFFFE0B8)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.mark_email_unread_outlined,
              color: AppColors.amber, size: 20),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Verify your email',
                  style: TextStyle(
                    color: Color(0xFF8A4E0E),
                    fontSize: 13.5,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  'We sent a 6-digit code to ${session.user.email}. '
                  'Buying and creating servers is restricted until '
                  'you verify. Your existing servers keep working.',
                  style: const TextStyle(
                    color: Color(0xFF9A5A12),
                    fontSize: 12,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          FilledButton(
            onPressed: () async {
              await openVerifyEmail(context, session: session);
              onVerified?.call();
            },
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.amber,
              foregroundColor: Colors.white,
              elevation: 0,
              padding:
                  const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              minimumSize: Size.zero,
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
              textStyle:
                  const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w800),
            ),
            child: const Text('Verify now'),
          ),
        ],
      ),
    );
  }
}

/// Change-email dialog shared by Settings and the verify screen.
/// On success the session user is updated (new address starts
/// unverified) and a fresh code is requested. Returns true when
/// the email was changed.
Future<bool> showChangeEmailDialog(
  BuildContext context, {
  required Session session,
}) async {
  final controller = TextEditingController();
  final newEmail = await showDialog<String>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Change email'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Current: ${session.user.email}\n'
            'The new email will need verification before you can '
            'buy or create servers.',
            style: const TextStyle(color: AppColors.muted, height: 1.45),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: controller,
            keyboardType: TextInputType.emailAddress,
            autocorrect: false,
            autofocus: true,
            decoration: const InputDecoration(
              labelText: 'New email',
              hintText: 'you@example.com',
              prefixIcon: Icon(Icons.mail_outline),
            ),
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
          child: const Text('Change email'),
        ),
      ],
    ),
  );
  controller.dispose();
  if (newEmail == null || newEmail.isEmpty || !context.mounted) {
    return false;
  }
  if (!newEmail.contains('@')) {
    showMessage(context, 'Enter a valid email address.',
        type: ToastType.error);
    return false;
  }
  try {
    final updated = await session.api.changeEmail(newEmail);
    session.user = updated ??
        session.user.copyWith(
          email: newEmail,
          emailVerified: false,
          emailRequired: session.user.emailConfigured,
        );
    // Backend sends the verification code on email change.
    if (context.mounted) {
      showMessage(
        context,
        'Email changed. A verification code was sent to $newEmail.',
        type: ToastType.success,
      );
    }
    return true;
  } on ServerNotConnected {
    if (context.mounted) await showServerNotConnected(context);
    return false;
  } on ApiException catch (e) {
    if (context.mounted) {
      showMessage(context, e.message, type: ToastType.error);
    }
    return false;
  } catch (_) {
    if (context.mounted) {
      showMessage(context, 'Could not change email. Try again.',
          type: ToastType.error);
    }
    return false;
  }
}

/// 6-digit code entry. Verify, resend with a 60-second countdown,
/// change email, and (after register) skip for now.
class VerifyEmailScreen extends StatefulWidget {
  const VerifyEmailScreen({
    super.key,
    required this.session,
    this.allowSkip = false,
    this.codeAlreadySent = false,
  });

  final Session session;

  /// Show "Skip for now" (register flow). Skipping lands on home
  /// with the verify banner; buying/creating stays restricted.
  final bool allowSkip;

  /// A code was just sent (register), so Resend starts locked
  /// for 60 seconds.
  final bool codeAlreadySent;

  @override
  State<VerifyEmailScreen> createState() => _VerifyEmailScreenState();
}

class _VerifyEmailScreenState extends State<VerifyEmailScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  bool _resending = false;
  String? _error;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    if (widget.codeAlreadySent) _startCountdown();
  }

  @override
  void dispose() {
    _timer?.cancel();
    _code.dispose();
    super.dispose();
  }

  void _startCountdown() {
    _timer?.cancel();
    setState(() => _resendIn = 60);
    _timer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (!mounted) {
        timer.cancel();
        return;
      }
      setState(() => _resendIn -= 1);
      if (_resendIn <= 0) timer.cancel();
    });
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != 6) {
      setState(() => _error = 'Enter the 6-digit code from your email.');
      return;
    }
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final user = await widget.session.api.verifyEmail(code);
      widget.session.user = user;
      if (!mounted) return;
      showMessage(context, 'Email verified. You can buy and create '
          'servers now.', type: ToastType.success);
      Navigator.of(context).pop(true);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Verification failed. Try again.');
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    if (_resending || _resendIn > 0) return;
    setState(() {
      _resending = true;
      _error = null;
    });
    try {
      await widget.session.api.sendEmailCode();
      if (!mounted) return;
      showMessage(
        context,
        'A new code was sent to ${widget.session.user.email}.',
        type: ToastType.success,
      );
      _startCountdown();
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not send a new code. Try again.');
      }
    } finally {
      if (mounted) setState(() => _resending = false);
    }
  }

  Future<void> _changeEmail() async {
    final changed =
        await showChangeEmailDialog(context, session: widget.session);
    if (!mounted || !changed) return;
    setState(() {
      _code.clear();
      _error = null;
    });
    _startCountdown();
  }

  @override
  Widget build(BuildContext context) {
    final user = widget.session.user;
    return Scaffold(
      appBar: AppBar(title: const Text('Verify email')),
      body: PageBackground(
        child: SafeArea(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
            children: [
              Center(
                child: Container(
                  width: 76,
                  height: 76,
                  decoration: BoxDecoration(
                    gradient: AppColors.gradient,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [
                      BoxShadow(
                        color: AppColors.blue.withValues(alpha: 0.30),
                        blurRadius: 24,
                        offset: const Offset(0, 10),
                      ),
                    ],
                  ),
                  child: const Icon(Icons.mark_email_read_outlined,
                      color: Colors.white, size: 38),
                ),
              ),
              const SizedBox(height: 20),
              const Center(
                child: Text(
                  'Check your email',
                  style: TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    color: AppColors.text,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Enter the 6-digit code sent to ${user.email}. '
                'Buying and creating servers is restricted until '
                'you verify; your existing servers keep working.',
                textAlign: TextAlign.center,
                style:
                    const TextStyle(color: AppColors.muted, height: 1.5),
              ),
              const SizedBox(height: 24),
              GlassCard(
                padding: const EdgeInsets.all(20),
                child: Column(
                  children: [
                    TextField(
                      controller: _code,
                      keyboardType: TextInputType.number,
                      textAlign: TextAlign.center,
                      maxLength: 6,
                      autofocus: true,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: const TextStyle(
                        fontSize: 26,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 10,
                        color: AppColors.text,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Verification code',
                        hintText: '000000',
                        counterText: '',
                      ),
                      onSubmitted: (_) => _verify(),
                    ),
                    if (_error != null) ...[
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
                                _error!,
                                style: const TextStyle(
                                  color: AppColors.red,
                                  fontSize: 12.5,
                                  height: 1.4,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),
                    GradientButton(
                      label: 'Verify email',
                      icon: Icons.verified_outlined,
                      loading: _busy,
                      onPressed: _verify,
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed:
                          (_resending || _resendIn > 0) ? null : _resend,
                      icon: const Icon(Icons.send_outlined, size: 17),
                      label: Text(
                        _resending
                            ? 'Sending...'
                            : _resendIn > 0
                                ? 'Resend code in ${_resendIn}s'
                                : 'Resend code',
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _busy ? null : _changeEmail,
                      icon: const Icon(Icons.alternate_email_outlined,
                          size: 17),
                      label: const Text('Use a different email'),
                    ),
                  ],
                ),
              ),
              if (widget.allowSkip) ...[
                const SizedBox(height: 14),
                Center(
                  child: TextButton(
                    onPressed:
                        _busy ? null : () => Navigator.of(context).pop(false),
                    child: const Text('Skip for now'),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
