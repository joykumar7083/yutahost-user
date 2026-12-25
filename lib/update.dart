import 'dart:io';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:open_filex/open_filex.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path_provider/path_provider.dart';

import 'screens.dart';
import 'theme.dart';

/// App update system.
///
/// Backend: GET /api/app/update (admin publishes version_name,
/// version_code, apk_url, changelog, force_update,
/// min_supported_code). Nothing published -> published=false and
/// the app stays quiet (no fake update). Comparison is by
/// version_code (build number), not the display name.
///
/// Force update (admin flag, or installed code below
/// min_supported_code) shows a blocking dialog with no "Later".
/// Normal update can be dismissed. Download shows progress, saves
/// the APK to app storage, then opens the Android installer
/// (REQUEST_INSTALL_PACKAGES in the manifest; Android still asks
/// the user to allow installs from this app the first time).
Future<void> checkAppUpdate(
  BuildContext context,
  Session session, {
  bool manual = false,
}) async {
  if (!session.api.hasBackend) {
    if (manual && context.mounted) await showServerNotConnected(context);
    return;
  }
  Map<String, dynamic> info;
  PackageInfo pkg;
  try {
    info = await session.api.getJson('/api/app/update');
    pkg = await PackageInfo.fromPlatform();
  } catch (_) {
    if (manual && context.mounted) {
      showMessage(context, 'Could not check for updates. Try again.');
    }
    return;
  }
  if (!context.mounted) return;
  final installedCode = int.tryParse(pkg.buildNumber) ?? 0;
  final latestCode = (info['version_code'] as num?)?.toInt();
  final published = info['published'] == true && latestCode != null;
  if (!published || latestCode <= installedCode) {
    if (manual) {
      showMessage(
          context, 'You are up to date (version ${pkg.version}).');
    }
    return;
  }
  final minSupported = (info['min_supported_code'] as num?)?.toInt() ?? 0;
  final force =
      info['force_update'] == true || installedCode < minSupported;
  final versionName = '${info['version_name'] ?? ''}';
  final changelog = '${info['changelog'] ?? ''}'.trim();
  final apkUrl = '${info['apk_url'] ?? ''}';

  await showDialog<void>(
    context: context,
    barrierDismissible: !force,
    builder: (dialogContext) => PopScope(
      canPop: !force,
      child: AlertDialog(
        title: Text(force ? 'Update required' : 'Update available'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Version $versionName is available. '
                'You have ${pkg.version}.',
                style: const TextStyle(height: 1.45),
              ),
              if (force) ...[
                const SizedBox(height: 8),
                const Text(
                  'This update is required to keep using the app.',
                  style: TextStyle(color: AppColors.amber, height: 1.45),
                ),
              ],
              if (changelog.isNotEmpty) ...[
                const SizedBox(height: 12),
                const Text('What is new',
                    style: TextStyle(fontWeight: FontWeight.w900)),
                const SizedBox(height: 6),
                Text(changelog,
                    style: const TextStyle(
                        color: AppColors.muted, height: 1.45)),
              ],
            ],
          ),
        ),
        actions: [
          if (!force)
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(),
              child: const Text('Later'),
            ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.of(dialogContext).pop();
              if (context.mounted) {
                await _downloadAndInstall(context, apkUrl, versionName,
                    force: force, session: session);
              }
            },
            icon: const Icon(Icons.download_outlined, size: 18),
            label: const Text('Update now'),
          ),
        ],
      ),
    ),
  );
}

Future<void> _downloadAndInstall(
  BuildContext context,
  String apkUrl,
  String versionName, {
  required bool force,
  required Session session,
}) async {
  if (!apkUrl.startsWith('https://')) {
    showMessage(context, 'Update link is not secure. Contact support.');
    if (force && context.mounted) {
      await checkAppUpdate(context, session, manual: true);
    }
    return;
  }
  final progress = ValueNotifier<double?>(null);
  var cancelled = false;
  // Progress dialog (not dismissible while downloading).
  showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (_) => PopScope(
      canPop: false,
      child: AlertDialog(
        title: const Text('Downloading update'),
        content: ValueListenableBuilder<double?>(
          valueListenable: progress,
          builder: (_, value, __) => Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              LinearProgressIndicator(
                value: value,
                color: AppColors.cyan,
                backgroundColor: AppColors.cardBorder,
              ),
              const SizedBox(height: 10),
              Text(
                value == null
                    ? 'Connecting...'
                    : '${(value * 100).toStringAsFixed(0)}% downloaded',
                style: const TextStyle(color: AppColors.muted),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => cancelled = true,
            child: const Text('Cancel'),
          ),
        ],
      ),
    ),
  );

  String? savedPath;
  String? error;
  try {
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}/bot-hosting-$versionName.apk');
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(apkUrl)));
      if (res.statusCode != 200) {
        throw Exception('Download failed (${res.statusCode})');
      }
      final total = res.contentLength ?? 0;
      var received = 0;
      final sink = file.openWrite();
      await for (final chunk in res.stream) {
        if (cancelled) {
          await sink.close();
          await file.delete().catchError((_) => file);
          throw Exception('cancelled');
        }
        sink.add(chunk);
        received += chunk.length;
        if (total > 0) progress.value = received / total;
      }
      await sink.close();
      savedPath = file.path;
    } finally {
      client.close();
    }
  } catch (e) {
    error = '$e'.contains('cancelled')
        ? 'Update download cancelled.'
        : 'Update download failed. Check connection and try again.';
  }

  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop(); // progress dialog
  if (error != null || savedPath == null) {
    showMessage(context, error ?? 'Update download failed.');
    if (force && context.mounted) {
      // Blocking update: back to the update dialog, app stays unusable
      // until the new version is installed.
      await checkAppUpdate(context, session, manual: true);
    }
    return;
  }
  final result = await OpenFilex.open(
    savedPath,
    type: 'application/vnd.android.package-archive',
  );
  if (context.mounted && result.type != ResultType.done) {
    showMessage(
      context,
      'APK downloaded but installer could not open. Allow '
      '"Install unknown apps" for this app in Android settings, '
      'then check for update again.',
    );
    if (force) await checkAppUpdate(context, session, manual: true);
  }
}
