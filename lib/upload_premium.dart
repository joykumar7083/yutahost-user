import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'features.dart';
import 'models.dart';
import 'screens.dart';
import 'theme.dart';

/// Premium upload flow in four clear steps: name, file, plan, env vars.
/// Same API call and validation as the original upload screen.
class UploadBotPremiumScreen extends StatefulWidget {
  const UploadBotPremiumScreen({super.key, required this.session});
  final Session session;

  @override
  State<UploadBotPremiumScreen> createState() => _UploadBotPremiumScreenState();
}

class _UploadBotPremiumScreenState extends State<UploadBotPremiumScreen> {
  final _name = TextEditingController();
  final _env = TextEditingController();
  final _startup = TextEditingController();
  String _planId = HostingPlan.all.first.id;
  String? _filePath;
  String? _fileName;
  int? _fileSize;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _env.dispose();
    _startup.dispose();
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
      showMessage(context, 'Give your bot a name first.',
          type: ToastType.error);
      return;
    }
    if (_filePath == null) {
      showMessage(context, 'Choose a .py or .zip file first.',
          type: ToastType.error);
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
        startupFile: _startup.text.trim(),
      );
      if (!mounted) return;
      showMessage(context, 'Bot "${bot.name}" uploaded.',
          type: ToastType.success);
      Navigator.of(context).pop(true);
    } on ServerNotConnected {
      if (mounted) await showServerNotConnected(context);
    } on ApiException catch (e) {
      if (mounted) showMessage(context, e.message, type: ToastType.error);
    } catch (_) {
      if (mounted) {
        showMessage(context, 'Upload failed. Try again.',
            type: ToastType.error);
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Upload bot')),
      body: PageBackground(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(18, 8, 18, 32),
          children: [
            const Text(
              'Upload one .py file, or a .zip with your bot and '
              'requirements.txt. It runs in its own isolated container '
              'with your plan limits.',
              style: TextStyle(color: AppColors.muted, height: 1.5),
            ),
            const SizedBox(height: 22),
            _step(1, 'Bot name'),
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                hintText: 'my-telegram-bot',
                prefixIcon: Icon(Icons.smart_toy_outlined),
              ),
            ),
            const SizedBox(height: 22),
            _step(2, 'Code file (.py or .zip)'),
            _filePicker(),
            const SizedBox(height: 8),
            const Text(
              'A .zip is extracted automatically on the server. '
              'Put requirements.txt in the zip and packages install '
              'by themselves when the bot starts.',
              style: TextStyle(color: AppColors.muted, fontSize: 12.5, height: 1.45),
            ),
            const SizedBox(height: 22),
            _step(3, 'Startup file (optional)'),
            TextField(
              controller: _startup,
              decoration: const InputDecoration(
                hintText: 'Auto-detect (main.py / bot.py / app.py)',
                helperText: 'Leave empty to auto-detect. Or type the '
                    'file that starts your bot, e.g. bot.py',
                prefixIcon: Icon(Icons.play_circle_outline),
              ),
            ),
            const SizedBox(height: 22),
            _step(4, 'Choose a plan'),
            for (final plan in HostingPlan.all)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _planTile(plan),
              ),
            const SizedBox(height: 12),
            _step(5, 'Environment variables (optional)'),
            TextField(
              controller: _env,
              maxLines: 5,
              decoration: const InputDecoration(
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
                    'One KEY=VALUE per line. Values go only to your hosting '
                    'server over HTTPS and are never shown to other users.',
                    style: TextStyle(
                        color: AppColors.muted, fontSize: 12, height: 1.4),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 26),
            GradientButton(
              label: 'Upload bot',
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
    );
  }

  Widget _step(int n, String title) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          Container(
            width: 24,
            height: 24,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppColors.blue.withValues(alpha: 0.12),
              shape: BoxShape.circle,
            ),
            child: Text('$n',
                style: const TextStyle(
                    color: AppColors.blue,
                    fontSize: 12,
                    fontWeight: FontWeight.w800)),
          ),
          const SizedBox(width: 9),
          Text(title,
              style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  color: AppColors.text)),
        ],
      ),
    );
  }

  Widget _filePicker() {
    final chosen = _filePath != null;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(20),
        onTap: _pickFile,
        child: Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: chosen
                ? AppColors.blue.withValues(alpha: 0.05)
                : AppColors.card,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(
              color: chosen ? AppColors.blue : AppColors.cardBorder,
              width: chosen ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: AppColors.blue.withValues(alpha: 0.1),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  chosen
                      ? Icons.check_circle_outline
                      : Icons.upload_file_outlined,
                  color: AppColors.blue,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _fileName ?? 'Choose a .py or .zip file',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.text),
                    ),
                    const SizedBox(height: 2),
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
      ),
    );
  }

  Widget _planTile(HostingPlan plan) {
    final selected = _planId == plan.id;
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => setState(() => _planId = plan.id),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: selected
                ? AppColors.blue.withValues(alpha: 0.05)
                : AppColors.card,
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: selected ? AppColors.blue : AppColors.cardBorder,
              width: selected ? 1.5 : 1,
            ),
          ),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked
                    : Icons.radio_button_unchecked,
                color: selected ? AppColors.blue : AppColors.muted,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(plan.name,
                        style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            color: AppColors.text)),
                    const SizedBox(height: 2),
                    Text('${plan.ramMb} MB RAM - ${plan.diskGb} GB disk',
                        style: const TextStyle(
                            color: AppColors.muted, fontSize: 12)),
                  ],
                ),
              ),
              Text('BDT ${plan.priceBdt}/mo',
                  style: const TextStyle(
                      fontWeight: FontWeight.w800, color: AppColors.text)),
            ],
          ),
        ),
      ),
    );
  }
}
