import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/platform/app_lifecycle_control.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/widgets/backdrop_photo_background.dart';
import '../../player/presentation/player_provider.dart';

/// Открывает минималистичное окно настроек языка, фона и звука.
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
    final currentBackdrop = ref.watch(backdropStyleProvider);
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
      constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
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
            DropdownButtonFormField<AppLanguage>(
              key: ValueKey<AppLanguage>(currentLang),
              initialValue: currentLang,
              isExpanded: true,
              menuMaxHeight: 380,
              decoration: const InputDecoration(
                contentPadding: EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 12,
                ),
              ),
              items: [
                for (final lang in AppLanguage.values)
                  DropdownMenuItem<AppLanguage>(
                    value: lang,
                    child: Text(
                      lang.nativeName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
              ],
              onChanged: (value) {
                if (value != null) {
                  ref.read(appLanguageProvider.notifier).setLanguage(value);
                }
              },
            ),
            const SizedBox(height: 18),
            const Divider(height: 1),
            const SizedBox(height: 14),
            Text(
              s.backdropSection,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (var i = 0; i < BackdropStyle.values.length; i++) ...[
                  if (i > 0) const SizedBox(width: 8),
                  Expanded(
                    child: _BackdropPreviewTile(
                      style: BackdropStyle.values[i],
                      label: s.backdropLabel(BackdropStyle.values[i]),
                      selected: currentBackdrop == BackdropStyle.values[i],
                      onTap: () => ref
                          .read(backdropStyleProvider.notifier)
                          .setStyle(BackdropStyle.values[i]),
                    ),
                  ),
                ],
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
            if (AppLifecycleControl.isMobile) ...[
              const SizedBox(height: 18),
              const Divider(height: 1),
              const SizedBox(height: 14),
              OutlinedButton.icon(
                onPressed: () async {
                  Navigator.of(context).pop();
                  await playerNotifier.stopForExit();
                  await AppLifecycleControl.closeApp();
                },
                icon: const Icon(Icons.power_settings_new_rounded, size: 18),
                label: Text(s.closeApp),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BackdropPreviewTile extends StatelessWidget {
  const _BackdropPreviewTile({
    required this.style,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final BackdropStyle style;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    final Widget preview = switch (style) {
      BackdropStyle.sevastopolPier => Image.asset(
        'assets/images/bg_sevastopol_pier.jpg',
        fit: BoxFit.cover,
        alignment: const Alignment(0.35, 0.25),
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      BackdropStyle.sevastopolBay => Image.asset(
        'assets/images/bg_sevastopol_bay.jpg',
        fit: BoxFit.cover,
        alignment: const Alignment(-0.08, 0.15),
        filterQuality: FilterQuality.high,
        errorBuilder: (_, _, _) => const SizedBox.shrink(),
      ),
      BackdropStyle.none => ColoredBox(
        color: theme.scaffoldBackgroundColor,
        child: Center(
          child: Icon(
            Icons.contrast_rounded,
            size: 26,
            color: selected ? theme.colorScheme.primary : pyure.subtleText,
          ),
        ),
      ),
    };

    return InkWell(
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AspectRatio(
            aspectRatio: 1.0,
            child: DecoratedBox(
              position: DecorationPosition.foreground,
              decoration: BoxDecoration(
                border: Border.all(
                  color: selected
                      ? theme.colorScheme.primary
                      : pyure.cardBorder,
                  width: selected ? 2 : 1,
                ),
              ),
              child: ClipRect(child: preview),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: selected
                  ? theme.colorScheme.onSurface
                  : pyure.subtleText,
              fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
            ),
            textAlign: TextAlign.center,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ),
    );
  }
}
