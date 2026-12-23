import 'package:flutter/foundation.dart';

/// Частоты 10-полосного графического эквалайзера (Гц).
const List<int> kEqBandFrequenciesHz = [
  31,
  62,
  125,
  250,
  500,
  1000,
  2000,
  4000,
  8000,
  16000,
];

/// Короткие подписи частот для UI эквалайзера.
const List<String> kEqBandLabels = [
  '31',
  '62',
  '125',
  '250',
  '500',
  '1k',
  '2k',
  '4k',
  '8k',
  '16k',
];

const double kEqMinDb = -12.0;
const double kEqMaxDb = 12.0;

/// Готовые профили эквалайзера и пользовательский режим.
enum EqualizerPreset {
  off([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]),
  standard([1.5, 1.0, 0.5, 0.0, 0.0, 0.5, 1.0, 1.5, 1.5, 1.0]),
  ballads([-1.5, -0.5, 1.0, 2.0, 2.5, 3.0, 2.5, 1.5, 1.0, 0.5]),
  heavyMetal([2.5, 4.0, 2.0, -2.5, -3.5, -1.0, 2.5, 4.0, 3.5, 2.0]),
  rawBlackMetal([3.0, 3.5, 2.5, 1.0, 0.0, 1.0, -1.5, -2.5, -1.0, 0.5]),
  rock([2.5, 2.0, 1.0, -0.5, -1.0, 0.0, 1.5, 2.5, 2.5, 1.5]),
  bassBoost([5.0, 4.5, 3.0, 1.0, -0.5, 0.0, 0.5, 1.5, 2.0, 1.5]),
  vocal([-3.0, -2.0, -0.5, 1.5, 3.0, 3.5, 3.0, 1.5, -0.5, -1.5]),
  night([-2.5, -1.5, 0.5, 1.5, 1.5, 1.5, 0.5, -1.0, -2.0, -2.5]),
  custom([0, 0, 0, 0, 0, 0, 0, 0, 0, 0]);

  const EqualizerPreset(this.bandsDb);

  final List<double> bandsDb;

  static EqualizerPreset fromName(String? raw) {
    final clean = raw?.trim() ?? '';
    for (final preset in EqualizerPreset.values) {
      if (preset.name == clean) return preset;
    }
    return EqualizerPreset.off;
  }
}

/// Состояние 10-полосного эквалайзера (активный пресет и пользовательские полосы).
@immutable
class EqualizerSettings {
  const EqualizerSettings({
    required this.preset,
    required this.customBandsDb,
  });

  static const List<double> flatBands = [0, 0, 0, 0, 0, 0, 0, 0, 0, 0];

  static const EqualizerSettings flat = EqualizerSettings(
    preset: EqualizerPreset.off,
    customBandsDb: flatBands,
  );

  final EqualizerPreset preset;
  final List<double> customBandsDb;

  List<double> get activeBandsDb =>
      preset == EqualizerPreset.custom ? customBandsDb : preset.bandsDb;

  bool get isActive =>
      preset != EqualizerPreset.off &&
      activeBandsDb.any((g) => g.abs() >= 0.1);

  static List<double> normalizeBands(Iterable<num> raw) {
    final list = raw
        .take(kEqBandFrequenciesHz.length)
        .map((n) => n.toDouble().clamp(kEqMinDb, kEqMaxDb))
        .toList();
    while (list.length < kEqBandFrequenciesHz.length) {
      list.add(0.0);
    }
    return List<double>.unmodifiable(list);
  }

  /// Формирует строку аудиофильтра `libmpv` (`af=lavfi=[...]`) с авто-преампом
  /// против клиппинга при положительном усилении полос.
  String toMpvAudioFilter() {
    if (!isActive) return '';
    final bands = activeBandsDb;
    var maxBoost = 0.0;
    for (final g in bands) {
      if (g > maxBoost) maxBoost = g;
    }

    final filters = <String>[];
    if (maxBoost > 0.5) {
      final preampDb = -(maxBoost * 0.75);
      filters.add('volume=${preampDb.toStringAsFixed(1)}dB');
    }
    for (var i = 0; i < kEqBandFrequenciesHz.length && i < bands.length; i++) {
      final gain = bands[i];
      if (gain.abs() >= 0.1) {
        filters.add(
          'equalizer=f=${kEqBandFrequenciesHz[i]}:t=q:w=1.41:g=${gain.toStringAsFixed(1)}',
        );
      }
    }
    if (filters.isEmpty) return '';
    return 'lavfi=[${filters.join(',')}]';
  }

  EqualizerSettings copyWith({
    EqualizerPreset? preset,
    List<double>? customBandsDb,
  }) {
    return EqualizerSettings(
      preset: preset ?? this.preset,
      customBandsDb: customBandsDb ?? this.customBandsDb,
    );
  }

  @override
  bool operator ==(Object other) {
    if (identical(this, other)) return true;
    if (other is! EqualizerSettings || other.preset != preset) return false;
    return listEquals(other.customBandsDb, customBandsDb);
  }

  @override
  int get hashCode => Object.hash(preset, Object.hashAll(customBandsDb));
}
