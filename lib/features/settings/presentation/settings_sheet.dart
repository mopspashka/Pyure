import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../player/presentation/player_provider.dart';

/// Открывает минималистичное окно настроек языка и звука.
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
    final state = ref.watch(
      playerProvider.select(
        (st) => (
          replayGainMode: st.replayGainMode,
          audioDevices: st.audioDevices,
          selectedAudioDeviceId: st.selectedAudioDeviceId,
        ),
      ),
    );
    final playerNotifier = ref.read(playerProvider.notifier);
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
                key: ValueKey<String>(
                  '${state.audioDevices.any((d) => d.id == state.selectedAudioDeviceId) ? state.selectedAudioDeviceId : 'auto'}|'
                  '${state.audioDevices.map((d) => d.id).join(',')}',
                ),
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
          ],
        ),
      ),
    );
  }
}
