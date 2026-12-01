import 'package:flutter/foundation.dart';

/// Устройство аудиовывода движка `libmpv` (системное по умолчанию или внешний ЦАП / наушники).
@immutable
class AudioOutputDevice {
  const AudioOutputDevice({
    required this.id,
    required this.label,
  });

  static const AudioOutputDevice auto = AudioOutputDevice(
    id: 'auto',
    label: 'Авто (системное)',
  );

  final String id;
  final String label;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AudioOutputDevice &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          label == other.label;

  @override
  int get hashCode => Object.hash(id, label);

  @override
  String toString() => 'AudioOutputDevice($id, $label)';
}
