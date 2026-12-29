import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/platform/portable_storage.dart';
import 'update_provider.dart';

/// Открывает диалог проверки, загрузки и установки обновления Pyure.
Future<void> showUpdateDialog(BuildContext context) {
  return showDialog<void>(
    context: context,
    builder: (context) => const _UpdateDialog(),
  );
}

class _UpdateDialog extends ConsumerStatefulWidget {
  const _UpdateDialog();

  @override
  ConsumerState<_UpdateDialog> createState() => _UpdateDialogState();
}

class _UpdateDialogState extends ConsumerState<_UpdateDialog> {
  @override
  void initState() {
    super.initState();
    Future.microtask(() {
      if (!mounted) return;
      final state = ref.read(updateProvider);
      if (state.selfUpdateEnabled &&
          (state.phase == AppUpdatePhase.idle ||
              (state.phase == AppUpdatePhase.error &&
                  state.availableRelease == null))) {
        ref.read(updateProvider.notifier).checkForUpdates(silent: false);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(updateProvider);
    final notifier = ref.read(updateProvider.notifier);
    final theme = Theme.of(context);
    final pyure = theme.extension<PyureThemeExtension>()!;
    final s = AppStrings.of(context);
    final isAndroid = !kIsWeb && Platform.isAndroid;
    final isWindows = !kIsWeb && Platform.isWindows;
    final isPortableWin = isWindows && PortableStorage.isPortableWindows();
    final isLinux = !kIsWeb && Platform.isLinux;

    final release = state.availableRelease;
    final asset = state.targetAsset;

    return AlertDialog(
      backgroundColor: theme.colorScheme.surfaceContainer,
      title: Row(
        children: [
          Icon(Icons.system_update_rounded, color: pyure.accentSilver),
          const SizedBox(width: 10),
          Expanded(child: Text(s.updateDialogTitle)),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              s.currentVersionLabel(state.currentVersion),
              style: theme.textTheme.bodySmall?.copyWith(
                color: pyure.subtleText,
              ),
            ),
            const SizedBox(height: 14),
            if (state.phase == AppUpdatePhase.checking) ...[
              Row(
                children: [
                  const SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(s.checkingForUpdates)),
                ],
              ),
            ] else if (state.phase == AppUpdatePhase.upToDate) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  border: Border.all(color: pyure.cardBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      color: pyure.accentSilver,
                    ),
                    const SizedBox(width: 10),
                    Expanded(child: Text(s.upToDateMessage)),
                  ],
                ),
              ),
            ] else if (release != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  border: Border.all(color: pyure.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      s.versionAvailable(release.version),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (asset != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        asset.sizeBytes > 0
                            ? '${asset.name} • ${s.formatMb(asset.sizeBytes)}'
                            : asset.name,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pyure.subtleText,
                        ),
                      ),
                      if (state.sha256Verified) ...[
                        const SizedBox(height: 6),
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.verified_user_outlined,
                              size: 14,
                              color: pyure.accentSilver,
                            ),
                            const SizedBox(width: 6),
                            Text(
                              s.sha256Verified,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: pyure.accentSilver,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ],
                ),
              ),
              if (release.notes.isNotEmpty) ...[
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 160),
                  child: SingleChildScrollView(
                    child: Text(
                      release.notes,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: pyure.subtleText,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ],
              if (state.phase == AppUpdatePhase.downloading) ...[
                const SizedBox(height: 14),
                LinearProgressIndicator(value: state.progress),
                const SizedBox(height: 8),
                Text(
                  s.downloadProgress(
                    state.receivedBytes,
                    state.totalBytes,
                    state.progress,
                  ),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              ] else if (state.phase == AppUpdatePhase.installing) ...[
                const SizedBox(height: 14),
                Row(
                  children: [
                    const SizedBox(
                      width: 18,
                      height: 18,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Text(
                        s.installUpdate,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pyure.subtleText,
                        ),
                      ),
                    ),
                  ],
                ),
              ] else if (state.phase ==
                  AppUpdatePhase.awaitingInstallPermission) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  color: theme.colorScheme.primaryContainer,
                  child: Text(s.androidInstallPermissionGuide),
                ),
              ] else if (state.phase == AppUpdatePhase.downloaded &&
                  (isLinux || isPortableWin) &&
                  state.downloadedFilePath != null) ...[
                const SizedBox(height: 12),
                Text(
                  s.fileSavedAt(state.downloadedFilePath!),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.accentSilver,
                  ),
                ),
              ] else if (isWindows &&
                  state.phase == AppUpdatePhase.available) ...[
                const SizedBox(height: 10),
                Text(
                  isPortableWin
                      ? s.portableUpdateHint
                      : s.windowsInstallerHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              ] else if (isAndroid &&
                  state.phase == AppUpdatePhase.available) ...[
                const SizedBox(height: 10),
                Text(
                  s.androidApkHint,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              ],
            ],
            if (state.errorMessage != null) ...[
              const SizedBox(height: 12),
              Text(
                state.errorMessage!,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              ),
            ],
          ],
        ),
      ),
      actions: _buildActions(
        context: context,
        s: s,
        state: state,
        notifier: notifier,
        isAndroid: isAndroid,
        isLinux: isLinux,
        isPortableWin: isPortableWin,
      ),
    );
  }

  List<Widget> _buildActions({
    required BuildContext context,
    required AppStrings s,
    required AppUpdateState state,
    required UpdateNotifier notifier,
    required bool isAndroid,
    required bool isLinux,
    required bool isPortableWin,
  }) {
    if (state.phase == AppUpdatePhase.downloading) {
      return [
        TextButton(
          onPressed: notifier.cancelDownload,
          child: Text(s.cancel),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.collapse),
        ),
      ];
    }

    if (state.phase == AppUpdatePhase.awaitingInstallPermission) {
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.later),
        ),
        OutlinedButton(
          onPressed: notifier.openUnknownSourcesSettings,
          child: Text(s.settings),
        ),
        FilledButton(
          onPressed: notifier.installDownloaded,
          child: Text(s.installUpdate),
        ),
      ];
    }

    if (state.phase == AppUpdatePhase.downloaded) {
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.close),
        ),
        FilledButton.icon(
          onPressed: notifier.installDownloaded,
          icon: Icon(
            (isLinux || isPortableWin)
                ? Icons.folder_open_rounded
                : Icons.install_mobile_rounded,
            size: 18,
          ),
          label: Text(
            (isLinux || isPortableWin) ? s.openFolder : s.installUpdate,
          ),
        ),
      ];
    }

    if (state.availableRelease != null) {
      final hasAsset = state.targetAsset != null;
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.later),
        ),
        if (!isAndroid && !hasAsset)
          FilledButton(
            onPressed: notifier.openReleasePage,
            child: Text(s.openGitHub),
          )
        else ...[
          if (isLinux)
            TextButton(
              onPressed: notifier.openReleasePage,
              child: const Text('GitHub'),
            ),
          FilledButton.icon(
            onPressed: state.phase == AppUpdatePhase.installing
                ? null
                : notifier.startDownloadAndInstall,
            icon: const Icon(Icons.download_rounded, size: 18),
            label: Text(
              isLinux
                  ? s.downloadPackage
                  : (isPortableWin
                        ? s.downloadPortableZip
                        : (isAndroid
                              ? s.downloadAndUpdate
                              : s.downloadAndInstall)),
            ),
          ),
        ],
      ];
    }

    return [
      TextButton(
        onPressed: state.phase == AppUpdatePhase.checking
            ? null
            : () => notifier.checkForUpdates(silent: false),
        child: Text(s.checkAgain),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: Text(s.close),
      ),
    ];
  }
}
