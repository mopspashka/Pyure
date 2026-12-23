import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../domain/equalizer_models.dart';
import 'player_provider.dart';

/// Открывает компактную шторку 10-полосного эквалайзера с пресетами и ручной настройкой.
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

class _EqualizerSheet extends ConsumerWidget {
  const _EqualizerSheet();

  String _formatDb(double db) {
    if (db.abs() < 0.05) return '0';
    final rounded = (db * 10).round() / 10.0;
    final text = rounded == rounded.roundToDouble()
        ? rounded.round().toString()
        : rounded.toStringAsFixed(1);
    return rounded > 0 ? '+$text' : text;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final eq = ref.watch(playerProvider.select((st) => st.equalizer));
    final notifier = ref.read(playerProvider.notifier);
    final bands = eq.activeBandsDb;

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
                  if (eq.isActive || eq.preset != EqualizerPreset.off)
                    TextButton(
                      onPressed: notifier.resetEqualizer,
                      child: Text(s.equalizerReset),
                    ),
                ],
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final preset in EqualizerPreset.values)
                    ChoiceChip(
                      label: Text(s.equalizerPresetLabel(preset)),
                      selected: eq.preset == preset,
                      onSelected: (_) => notifier.setEqualizerPreset(preset),
                    ),
                ],
              ),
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
                                        thumbShape: const RoundSliderThumbShape(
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
                                          notifier.setEqualizerBand(i, snapped);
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
          ),
        ),
      ),
    );
  }
}
