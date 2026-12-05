import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/platform/portable_storage.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/update/app_updater_service.dart';
import '../../library/presentation/library_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../player/presentation/sleep_timer_sheet.dart';
import '../../update/presentation/update_dialog.dart';
import '../../update/presentation/update_provider.dart';

/// Открывает минималистичное окно настроек библиотеки, языка и звука.
Future<void> showPyureSettingsSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => const _PyureSettingsSheet(),
  );
}

class _PyureSettingsSheet extends ConsumerWidget {
  const _PyureSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final currentLang = ref.watch(appLanguageProvider);
    final lib = ref.watch(
      libraryProvider.select(
        (st) => (
          folders: st.selectedFolders,
          isScanning: st.isScanning,
        ),
      ),
    );
    final state = ref.watch(
      playerProvider.select(
        (st) => (
          replayGainMode: st.replayGainMode,
          audioDevices: st.audioDevices,
          selectedAudioDeviceId: st.selectedAudioDeviceId,
          sleepEndsAt: st.sleepTimerEndsAt,
          sleepAfterTrack: st.sleepAfterCurrentTrack,
          hasSleepTimer: st.hasSleepTimer,
        ),
      ),
    );
    final playerNotifier = ref.read(playerProvider.notifier);
    final libraryNotifier = ref.read(libraryProvider.notifier);
    final isPortable = PortableStorage.isPortableWindows();
    final selfUpdateEnabled = ref.watch(
      updateProvider.select((st) => st.selfUpdateEnabled),
    );
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 640),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.tune_rounded, color: pyure.accentSilver),
                const SizedBox(width: 10),
                Text(
                  s.settings,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: s.close,
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              s.musicFoldersSection,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              s.musicFoldersHint,
              style: theme.textTheme.bodySmall?.copyWith(
                color: pyure.subtleText,
              ),
            ),
            const SizedBox(height: 10),
            if (lib.folders.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  s.noFolderSelected,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                ),
              )
            else ...[
              for (final folder in lib.folders)
                Container(
                  margin: const EdgeInsets.only(bottom: 8),
                  padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: pyure.cardBorder),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.folder_rounded,
                        size: 20,
                        color: pyure.accentSilver,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              folder.displayName,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (!folder.isSafTree)
                              Text(
                                folder.uri,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: pyure.subtleText,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: s.removeFolderTooltip,
                        visualDensity: VisualDensity.compact,
                        icon: const Icon(Icons.close_rounded, size: 18),
                        onPressed: lib.isScanning
                            ? null
                            : () => libraryNotifier.removeFolder(folder.uri),
                      ),
                    ],
                  ),
                ),
            ],
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                FilledButton.tonalIcon(
                  onPressed: lib.isScanning
                      ? null
                      : () => libraryNotifier.addFolderAndScan(),
                  icon: const Icon(Icons.create_new_folder_outlined, size: 18),
                  label: Text(s.addFolderShort),
                ),
                if (lib.folders.isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: lib.isScanning
                        ? null
                        : () => libraryNotifier.rescanLibrary(),
                    icon: lib.isScanning
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.refresh_rounded, size: 18),
                    label: Text(lib.isScanning ? s.scanning : s.refreshShort),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Text(
              s.languageSection,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final lang in AppLanguage.values)
                  ChoiceChip(
                    label: Text(lang.nativeName),
                    selected: currentLang == lang,
                    onSelected: (_) => ref
                        .read(appLanguageProvider.notifier)
                        .setLanguage(lang),
                  ),
              ],
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Text(
              s.replayGainTitle,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              s.replayGainSubtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: pyure.subtleText,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final mode in ReplayGainMode.values)
                  ChoiceChip(
                    label: Text(s.replayGainLabel(mode)),
                    selected: state.replayGainMode == mode,
                    onSelected: (_) => playerNotifier.setReplayGainMode(mode),
                  ),
              ],
            ),
            if (isDesktop || state.audioDevices.length > 1) ...[
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Text(
                s.audioOutputTitle,
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                s.audioOutputSubtitle,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: pyure.subtleText,
                ),
              ),
              const SizedBox(height: 10),
              DropdownButtonFormField<String>(
                initialValue: state.audioDevices.any(
                  (d) => d.id == state.selectedAudioDeviceId,
                )
                    ? state.selectedAudioDeviceId
                    : 'auto',
                isExpanded: true,
                decoration: const InputDecoration(
                  contentPadding: EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
                  ),
                ),
                items: [
                  for (final dev in state.audioDevices)
                    DropdownMenuItem<String>(
                      value: dev.id,
                      child: Text(
                        s.audioDeviceLabel(dev),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    playerNotifier.setAudioDevice(value);
                  }
                },
              ),
            ],
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 12),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(
                state.hasSleepTimer
                    ? Icons.bedtime_rounded
                    : Icons.bedtime_outlined,
                color: state.hasSleepTimer
                    ? theme.colorScheme.primary
                    : pyure.subtleText,
              ),
              title: Text(s.sleepTimer),
              subtitle: state.hasSleepTimer
                  ? SleepTimerCountdownText(
                      endsAt: state.sleepEndsAt,
                      afterTrack: state.sleepAfterTrack,
                      style: TextStyle(color: theme.colorScheme.primary),
                    )
                  : Text(s.off, style: TextStyle(color: pyure.subtleText)),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () {
                Navigator.of(context).pop();
                showSleepTimerSheet(context);
              },
            ),
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.info_outline_rounded, color: pyure.subtleText),
              title: Text(
                isPortable
                    ? 'Pyure $kCurrentAppVersion (Portable)'
                    : 'Pyure $kCurrentAppVersion',
              ),
              subtitle: Text(
                isPortable
                    ? s.aboutPortableSubtitle
                    : selfUpdateEnabled
                    ? s.aboutStandardSubtitle
                    : s.aboutMinimalSubtitle,
                style: TextStyle(color: pyure.subtleText),
              ),
              trailing: selfUpdateEnabled ? Text(s.updates) : null,
              onTap: selfUpdateEnabled
                  ? () {
                      Navigator.of(context).pop();
                      showUpdateDialog(context);
                    }
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}
