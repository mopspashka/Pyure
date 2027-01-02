import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../domain/equalizer_models.dart';
import 'player_provider.dart';

/// Открывает компактную шторку 10-полосного эквалайзера с режимами
/// «Выкл / Вкл (пресеты) / Свой (ручная настройка)».
Future<void> showEqualizerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    builder: (_) => const _EqualizerSheet(),
  );
}

class _EqualizerSheet extends ConsumerStatefulWidget {
  const _EqualizerSheet();

  @override
  ConsumerState<_EqualizerSheet> createState() => _EqualizerSheetState();
}

class _EqualizerSheetState extends ConsumerState<_EqualizerSheet> {
  late EqualizerPreset _lastNamedPreset;

  @override
  void initState() {
    super.initState();
    final initial = ref.read(playerProvider).equalizer.preset;
    _lastNamedPreset =
        initial != EqualizerPreset.off && initial != EqualizerPreset.custom
        ? initial
        : EqualizerPreset.standard;
  }

  String _formatDb(double db) {
    if (db.abs() < 0.05) return '0';
    final rounded = (db * 10).round() / 10.0;
    final text = rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toStringAsFixed(1);
    return rounded > 0 ? '+$text' : text;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final eq = ref.watch(playerProvider.select((st) => st.equalizer));
    final notifier = ref.read(playerProvider.notifier);
    final bands = eq.activeBandsDb;

    final isOff = eq.preset == EqualizerPreset.off;
    final isCustom = eq.preset == EqualizerPreset.custom;
    final isOnPresets = !isOff && !isCustom;
    if (isOnPresets) {
      _lastNamedPreset = eq.preset;
    }

    return Center(
      heightFactor: 1,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(
                    Icons.equalizer_rounded,
                    color: eq.isActive
                        ? theme.colorScheme.primary
                        : pyure.accentSilver,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          s.equalizer,
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          s.equalizerPresetDescription(eq.preset),
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: pyure.subtleText,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ),
                  ),
                  if (isCustom && eq.isActive)
                    TextButton(
                      onPressed: notifier.resetEqualizer,
                      child: Text(s.equalizerReset),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Expanded(
                    child: _EqModeButton(
                      label: s.eqOff,
                      selected: isOff,
                      onTap: () =>
                          notifier.setEqualizerPreset(EqualizerPreset.off),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _EqModeButton(
                      label: s.eqOn,
                      selected: isOnPresets,
                      onTap: () =>
                          notifier.setEqualizerPreset(_lastNamedPreset),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: _EqModeButton(
                      label: s.eqCustom,
                      selected: isCustom,
                      onTap: () =>
                          notifier.setEqualizerPreset(EqualizerPreset.custom),
                    ),
                  ),
                ],
              ),
              if (isOnPresets) ...[
                const SizedBox(height: 16),
                Column(
                  children: [
                    for (
                      var i = 0;
                      i < EqualizerPreset.namedPresets.length;
                      i += 2
                    ) ...[
                      if (i > 0) const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: _EqPresetButton(
                              label: s.equalizerPresetLabel(
                                EqualizerPreset.namedPresets[i],
                              ),
                              selected:
                                  eq.preset == EqualizerPreset.namedPresets[i],
                              onTap: () {
                                final preset = EqualizerPreset.namedPresets[i];
                                _lastNamedPreset = preset;
                                notifier.setEqualizerPreset(preset);
                              },
                            ),
                          ),
                          const SizedBox(width: 6),
                          if (i + 1 < EqualizerPreset.namedPresets.length)
                            Expanded(
                              child: _EqPresetButton(
                                label: s.equalizerPresetLabel(
                                  EqualizerPreset.namedPresets[i + 1],
                                ),
                                selected:
                                    eq.preset ==
                                    EqualizerPreset.namedPresets[i + 1],
                                onTap: () {
                                  final preset =
                                      EqualizerPreset.namedPresets[i + 1];
                                  _lastNamedPreset = preset;
                                  notifier.setEqualizerPreset(preset);
                                },
                              ),
                            )
                          else
                            const Expanded(child: SizedBox.shrink()),
                        ],
                      ),
                    ],
                  ],
                ),
              ],
              if (isCustom) ...[
                const SizedBox(height: 16),
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainerHigh,
                    border: Border.all(color: pyure.cardBorder),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 12, 8, 10),
                    child: SizedBox(
                      height: 184,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (var i = 0; i < kEqBandFrequenciesHz.length; i++)
                            Expanded(
                              child: Column(
                                children: [
                                  Text(
                                    _formatDb(bands[i]),
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: bands[i].abs() >= 0.1
                                          ? theme.colorScheme.onSurface
                                          : pyure.subtleText,
                                      fontSize: 10,
                                      fontFeatures: const [
                                        FontFeature.tabularFigures(),
                                      ],
                                    ),
                                    maxLines: 1,
                                  ),
                                  const SizedBox(height: 4),
                                  Expanded(
                                    child: RotatedBox(
                                      quarterTurns: 3,
                                      child: SliderTheme(
                                        data: SliderTheme.of(context).copyWith(
                                          trackHeight: 2.5,
                                          thumbShape:
                                              const RoundSliderThumbShape(
                                                enabledThumbRadius: 5.5,
                                              ),
                                          overlayShape:
                                              const RoundSliderOverlayShape(
                                                overlayRadius: 12,
                                              ),
                                        ),
                                        child: Slider(
                                          min: kEqMinDb,
                                          max: kEqMaxDb,
                                          divisions: 48,
                                          value: bands[i].clamp(
                                            kEqMinDb,
                                            kEqMaxDb,
                                          ),
                                          onChanged: (v) {
                                            final snapped =
                                                (v * 2.0).round() / 2.0;
                                            notifier.setEqualizerBand(
                                              i,
                                              snapped,
                                            );
                                          },
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    kEqBandLabels[i],
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: pyure.subtleText,
                                      fontSize: 10,
                                    ),
                                    maxLines: 1,
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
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

class _EqPresetButton extends StatelessWidget {
  const _EqPresetButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : pyure.cardBorder,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 38,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _EqModeButton extends StatelessWidget {
  const _EqModeButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainerHigh,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : pyure.cardBorder,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 38,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelLarge?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
