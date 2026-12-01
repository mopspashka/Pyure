import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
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
          const Expanded(child: Text('Обновление Pyure')),
        ],
      ),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Текущая версия: ${state.currentVersion}',
              style: theme.textTheme.bodySmall?.copyWith(
                color: pyure.subtleText,
              ),
            ),
            const SizedBox(height: 14),
            if (state.phase == AppUpdatePhase.checking) ...[
              const Row(
                children: [
                  SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  SizedBox(width: 12),
                  Expanded(child: Text('Проверяем наличие новой версии...')),
                ],
              ),
            ] else if (state.phase == AppUpdatePhase.upToDate) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pyure.cardBorder),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.check_circle_outline_rounded,
                      color: pyure.accentSilver,
                    ),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text('У вас установлена последняя версия.'),
                    ),
                  ],
                ),
              ),
            ] else if (release != null) ...[
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: pyure.cardBorder),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Доступна версия ${release.version}',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (asset != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        asset.sizeBytes > 0
                            ? '${asset.name} • ${_formatMb(asset.sizeBytes)}'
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
                              'SHA-256 проверен',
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
                  _formatDownloadProgress(state),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              ] else if (state.phase ==
                  AppUpdatePhase.awaitingInstallPermission) ...[
                const SizedBox(height: 14),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Text(
                    'Разрешите для Pyure установку приложений из этого источника в настройках Android, затем нажмите «Установить обновление».',
                  ),
                ),
              ] else if (state.phase == AppUpdatePhase.downloaded &&
                  (isLinux || isPortableWin) &&
                  state.downloadedFilePath != null) ...[
                const SizedBox(height: 12),
                Text(
                  'Файл сохранён: ${state.downloadedFilePath}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.accentSilver,
                  ),
                ),
              ] else if (isWindows &&
                  state.phase == AppUpdatePhase.available) ...[
                const SizedBox(height: 10),
                Text(
                  isPortableWin
                      ? 'Скачается Portable ZIP-архив с проверкой SHA-256. Распакуйте его поверх текущей папки (папка pyure_data сохранит ваши настройки и базу).'
                      : 'Установщик сам закроет Pyure, обновит файлы и запустит новую версию.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              ] else if (isAndroid &&
                  state.phase == AppUpdatePhase.available) ...[
                const SizedBox(height: 10),
                Text(
                  'APK скачается прямо в приложение и откроется системный экран обновления.',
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
          child: const Text('Отменить'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Свернуть'),
        ),
      ];
    }

    if (state.phase == AppUpdatePhase.awaitingInstallPermission) {
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Позже'),
        ),
        OutlinedButton(
          onPressed: notifier.openUnknownSourcesSettings,
          child: const Text('Настройки'),
        ),
        FilledButton(
          onPressed: notifier.installDownloaded,
          child: const Text('Установить обновление'),
        ),
      ];
    }

    if (state.phase == AppUpdatePhase.downloaded) {
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Закрыть'),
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
            (isLinux || isPortableWin)
                ? 'Открыть папку'
                : 'Установить обновление',
          ),
        ),
      ];
    }

    if (state.availableRelease != null) {
      final hasAsset = state.targetAsset != null;
      return [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Позже'),
        ),
        if (!isAndroid && !hasAsset)
          FilledButton(
            onPressed: notifier.openReleasePage,
            child: const Text('Открыть GitHub'),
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
                  ? 'Скачать пакет'
                  : (isPortableWin
                        ? 'Скачать Portable ZIP'
                        : (isAndroid
                              ? 'Скачать и обновить'
                              : 'Скачать и установить')),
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
        child: const Text('Проверить снова'),
      ),
      FilledButton(
        onPressed: () => Navigator.of(context).pop(),
        child: const Text('Закрыть'),
      ),
    ];
  }
}

String _formatMb(int bytes) {
  final mb = bytes / (1024 * 1024);
  return '${mb.toStringAsFixed(1)} МБ';
}

String _formatDownloadProgress(AppUpdateState state) {
  final received = _formatMb(state.receivedBytes);
  if (state.totalBytes <= 0) {
    return 'Скачано $received...';
  }
  final total = _formatMb(state.totalBytes);
  final pct = ((state.progress ?? 0) * 100).round();
  return 'Скачано $received из $total ($pct%)';
}
