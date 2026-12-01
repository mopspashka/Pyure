import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/platform/portable_storage.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/update/app_updater_service.dart';
import '../../player/presentation/player_provider.dart';
import '../../player/presentation/sleep_timer_sheet.dart';
import '../../update/presentation/update_dialog.dart';
import '../../update/presentation/update_provider.dart';

/// Открывает минималистичное окно настроек звука и приложения.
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
    final state = ref.watch(
      playerProvider.select(
        (s) => (
          replayGainMode: s.replayGainMode,
          audioDevices: s.audioDevices,
          selectedAudioDeviceId: s.selectedAudioDeviceId,
          sleepEndsAt: s.sleepTimerEndsAt,
          sleepAfterTrack: s.sleepAfterCurrentTrack,
          hasSleepTimer: s.hasSleepTimer,
        ),
      ),
    );
    final notifier = ref.read(playerProvider.notifier);
    final isPortable = PortableStorage.isPortableWindows();
    final selfUpdateEnabled = ref.watch(
      updateProvider.select((s) => s.selfUpdateEnabled),
    );
    final isDesktop =
        !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 560),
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
                  'Настройки',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const Spacer(),
                IconButton(
                  tooltip: 'Закрыть',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              'ReplayGain (нормализация громкости)',
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'Выравнивает громкость между разными альбомами и треками по встроенным тегам без сжатия динамики.',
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
                    label: Text(mode.labelRu),
                    selected: state.replayGainMode == mode,
                    onSelected: (_) => notifier.setReplayGainMode(mode),
                  ),
              ],
            ),
            if (isDesktop || state.audioDevices.length > 1) ...[
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 14),
              Text(
                'Устройство аудиовывода',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Прямой выбор звуковой карты, наушников или внешнего ЦАП через libmpv.',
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
                        dev.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                ],
                onChanged: (value) {
                  if (value != null) {
                    notifier.setAudioDevice(value);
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
              title: const Text('Таймер сна'),
              subtitle: state.hasSleepTimer
                  ? SleepTimerCountdownText(
                      endsAt: state.sleepEndsAt,
                      afterTrack: state.sleepAfterTrack,
                      style: TextStyle(color: theme.colorScheme.primary),
                    )
                  : Text('Выкл', style: TextStyle(color: pyure.subtleText)),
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
                    ? 'Данные и настройки хранятся в pyure_data рядом с exe • Проверка SHA-256'
                    : selfUpdateEnabled
                    ? 'True Gapless • CUE • ReplayGain • M3U8 • SHA-256 обновления'
                    : 'True Gapless • CUE • ReplayGain • M3U8 • F-Droid',
                style: TextStyle(color: pyure.subtleText),
              ),
              trailing: selfUpdateEnabled ? const Text('Обновления') : null,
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
