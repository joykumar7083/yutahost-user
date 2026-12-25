import 'package:flutter/material.dart';

import 'admin_premium.dart';
import 'features.dart';
import 'screens.dart';
import 'theme.dart';
import 'update.dart';

/// Premium server settings: a status card, a clean URL field, save and
/// update actions, then the account section.
class SettingsPremiumScreen extends StatefulWidget {
  const SettingsPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<SettingsPremiumScreen> createState() => _SettingsPremiumScreenState();
}

class _SettingsPremiumScreenState extends State<SettingsPremiumScreen> {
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
    if (url.isEmpty) {
      showMessage(context, 'Enter your backend URL first.',
          type: ToastType.error);
      return;
    }
    if (!url.startsWith('https://') && !url.startsWith('http://')) {
      showMessage(context, 'URL must start with https://',
          type: ToastType.error);
      return;
    }
    setState(() => _busy = true);
    try {
      await widget.session.updateBaseUrl(url);
      if (!mounted) return;
      showMessage(
        context,
        'Server URL saved. Log in again to use the real backend.',
        type: ToastType.success,
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasBackend = widget.session.config.hasBackend;
    final statusColor = hasBackend ? AppColors.green : AppColors.amber;
    return Scaffold(
      appBar: AppBar(title: const Text('Server settings')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.card,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppColors.cardBorder),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 42,
                    height: 42,
                    decoration: BoxDecoration(
                      color: statusColor.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Icon(
                      hasBackend
                          ? Icons.cloud_done_outlined
                          : Icons.cloud_off_outlined,
                      color: statusColor,
                      size: 22,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          hasBackend ? 'Backend configured' : 'Backend not set',
                          style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              color: AppColors.text),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          hasBackend
                              ? widget.session.config.baseUrl
                              : 'Add your backend URL below to go live.',
                          style: const TextStyle(
                              color: AppColors.muted, height: 1.4),
                        ),
                      ],
                    ),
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
                labelText: 'Backend API URL',
                hintText: 'https://api.yourdomain.com',
                prefixIcon: Icon(Icons.dns_outlined),
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'This is your backend server URL only. Never put a payment '
              'secret, panel admin key or bot token here.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.4),
            ),
            const SizedBox(height: 20),
            GradientButton(
              label: 'Save server URL',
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
                foregroundColor: AppColors.text,
                side: const BorderSide(color: AppColors.cardBorder),
                minimumSize: const Size.fromHeight(50),
                shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16)),
              ),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) =>
                      AdminPremiumScreen(session: widget.session),
                ),
              ),
              icon: const Icon(Icons.admin_panel_settings_outlined),
              label: const Text('Admin Panel'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.blue,
                side: const BorderSide(color: AppColors.cardBorder),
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
