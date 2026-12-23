import 'package:material_ui/material_ui.dart';

import '../../../core/models/audio_output_device.dart';
import '../../../core/models/track.dart';
import '../../../core/preferences/app_preferences.dart';
import 'equalizer_models.dart';

/// Технические параметры аудиопотока текущего трека (формат, частота, битность, битрейт).
@immutable
class AudioQualityInfo {
  const AudioQualityInfo({
    this.codec,
    this.sampleRateHz,
    this.bitDepth,
    this.bitrateBps,
  });

  final String? codec;
  final int? sampleRateHz;
  final int? bitDepth;
  final int? bitrateBps;

  bool get isEmpty =>
      (codec == null || codec!.isEmpty) &&
      sampleRateHz == null &&
      bitDepth == null &&
      bitrateBps == null;

  static const Set<String> _losslessFormats = {
    'FLAC',
    'ALAC',
    'WAV',
    'AIFF',
    'APE',
    'WV',
    'WAVPACK',
    'TTA',
    'PCM',
    'DSF',
    'DFF',
    'DSD',
  };

  /// Форматирует компактную строку вроде `FLAC · 16-bit · 44.1 kHz · 960 kbps`
  /// или `MP3 · 44.1 kHz · 320 kbps`.
  String formatSummary(Track track, Duration duration) {
    final fmt = _resolveFormatLabel(codec, track.mediaSourceUri);
    final parts = <String>[];
    if (fmt != null) parts.add(fmt);

    if (bitDepth != null &&
        bitDepth! > 0 &&
        fmt != null &&
        _losslessFormats.contains(fmt)) {
      parts.add('$bitDepth-bit');
    }

    if (sampleRateHz != null && sampleRateHz! > 0) {
      parts.add(_formatSampleRate(sampleRateHz!));
    }

    final effectiveBitrate = _resolveBitrateKbps(
      bitrateBps: bitrateBps,
      track: track,
      duration: duration,
    );
    if (effectiveBitrate != null && effectiveBitrate > 0) {
      parts.add('$effectiveBitrate kbps');
    }

    return parts.join(' · ');
  }

  static String? _resolveFormatLabel(String? rawCodec, String sourceUri) {
    final ext = _extractExtension(sourceUri);
    if (ext != null) {
      switch (ext) {
        case 'flac':
          return 'FLAC';
        case 'mp3':
          return 'MP3';
        case 'alac':
          return 'ALAC';
        case 'wav':
        case 'wave':
          return 'WAV';
        case 'aiff':
        case 'aif':
        case 'aifc':
          return 'AIFF';
        case 'ape':
          return 'APE';
        case 'wv':
          return 'WV';
        case 'tta':
          return 'TTA';
        case 'dsf':
          return 'DSF';
        case 'dff':
          return 'DFF';
        case 'opus':
          return 'OPUS';
        case 'ogg':
        case 'oga':
          return 'OGG';
        case 'aac':
          return 'AAC';
        case 'wma':
          return 'WMA';
        case 'mpc':
          return 'MPC';
        case 'm4a':
        case 'm4b':
          // M4A может содержать ALAC или AAC — уточняем по кодеку libmpv.
          final c = rawCodec?.toLowerCase() ?? '';
          if (c.contains('alac')) return 'ALAC';
          if (c.contains('aac')) return 'AAC';
          return 'M4A';
      }
    }

    final c = rawCodec?.trim().toLowerCase() ?? '';
    if (c.isEmpty) return null;
    if (c.contains('flac')) return 'FLAC';
    if (c.contains('mp3')) return 'MP3';
    if (c.contains('alac')) return 'ALAC';
    if (c.contains('aac')) return 'AAC';
    if (c.contains('opus')) return 'OPUS';
    if (c.contains('vorbis')) return 'OGG';
    if (c.contains('wavpack')) return 'WV';
    if (c.contains('ape')) return 'APE';
    if (c.contains('dsd')) return 'DSD';
    if (c.contains('pcm')) return 'PCM';
    if (c.contains('wma')) return 'WMA';
    return c.toUpperCase();
  }

  static String? _extractExtension(String uri) {
    final clean = uri.split('?').first.split('#').first;
    final dot = clean.lastIndexOf('.');
    if (dot < 0 || dot == clean.length - 1) return null;
    final ext = clean.substring(dot + 1).toLowerCase();
    return ext.length <= 5 ? ext : null;
  }

  static String _formatSampleRate(int hz) {
    if (hz >= 1000000) {
      final mhz = hz / 1000000.0;
      return '${mhz.toStringAsFixed(1)} MHz';
    }
    final khz = hz / 1000.0;
    if (hz % 1000 == 0) {
      return '${khz.round()} kHz';
    }
    return '${khz.toStringAsFixed(1)} kHz';
  }

  static int? _resolveBitrateKbps({
    required int? bitrateBps,
    required Track track,
    required Duration duration,
  }) {
    if (bitrateBps != null && bitrateBps >= 8000) {
      return (bitrateBps / 1000.0).round();
    }
    if (!track.isCueTrack &&
        track.fileSizeBytes > 0 &&
        duration.inSeconds >= 3) {
      final kbps = ((track.fileSizeBytes * 8) / duration.inSeconds / 1000.0)
          .round();
      if (kbps >= 16 && kbps <= 25000) {
        return kbps;
      }
    }
    return null;
  }

  @override
  bool operator ==(Object other) {
    return other is AudioQualityInfo &&
        other.codec == codec &&
        other.sampleRateHz == sampleRateHz &&
        other.bitDepth == bitDepth &&
        other.bitrateBps == bitrateBps;
  }

  @override
  int get hashCode => Object.hash(codec, sampleRateHz, bitDepth, bitrateBps);
}

@immutable
class PlayerState {
  const PlayerState({
    this.queue = const [],
    this.currentIndex = -1,
    this.isPlaying = false,
    this.isLoadingTrack = false,
    this.position = Duration.zero,
    this.duration = Duration.zero,
    this.volume = 0.85,
    this.repeatMode = PlaybackRepeatMode.off,
    this.replayGainMode = ReplayGainMode.album,
    this.equalizer = EqualizerSettings.flat,
    this.audioDevices = const [AudioOutputDevice.auto],
    this.selectedAudioDeviceId = 'auto',
    this.sleepTimerEndsAt,
    this.sleepAfterCurrentTrack = false,
    this.ambientColor,
    this.audioQuality,
    this.errorMessage,
  });

  final List<Track> queue;
  final int currentIndex;
  final bool isPlaying;
  final bool isLoadingTrack;
  final Duration position;
  final Duration duration;
  final double volume;
  final PlaybackRepeatMode repeatMode;
  final ReplayGainMode replayGainMode;
  final EqualizerSettings equalizer;
  final List<AudioOutputDevice> audioDevices;
  final String selectedAudioDeviceId;
  final DateTime? sleepTimerEndsAt;
  final bool sleepAfterCurrentTrack;
  final Color? ambientColor;
  final AudioQualityInfo? audioQuality;
  final String? errorMessage;

  Track? get currentTrack =>
      (currentIndex >= 0 && currentIndex < queue.length)
      ? queue[currentIndex]
      : null;

  bool get hasTrack => currentTrack != null;

  bool get hasSleepTimer => sleepAfterCurrentTrack || sleepTimerEndsAt != null;

  Duration? sleepTimerRemainingAt(DateTime now) {
    final ends = sleepTimerEndsAt;
    if (ends == null) return null;
    final diff = ends.difference(now);
    return diff.isNegative ? Duration.zero : diff;
  }

  double get progressFraction {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    return (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
  }

  PlayerState copyWith({
    List<Track>? queue,
    int? currentIndex,
    bool? isPlaying,
    bool? isLoadingTrack,
    Duration? position,
    Duration? duration,
    double? volume,
    PlaybackRepeatMode? repeatMode,
    ReplayGainMode? replayGainMode,
    EqualizerSettings? equalizer,
    List<AudioOutputDevice>? audioDevices,
    String? selectedAudioDeviceId,
    DateTime? sleepTimerEndsAt,
    bool clearSleepTimerEndsAt = false,
    bool? sleepAfterCurrentTrack,
    Color? ambientColor,
    bool clearAmbientColor = false,
    AudioQualityInfo? audioQuality,
    bool clearAudioQuality = false,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlayerState(
      queue: queue ?? this.queue,
      currentIndex: currentIndex ?? this.currentIndex,
      isPlaying: isPlaying ?? this.isPlaying,
      isLoadingTrack: isLoadingTrack ?? this.isLoadingTrack,
      position: position ?? this.position,
      duration: duration ?? this.duration,
      volume: volume ?? this.volume,
      repeatMode: repeatMode ?? this.repeatMode,
      replayGainMode: replayGainMode ?? this.replayGainMode,
      equalizer: equalizer ?? this.equalizer,
      audioDevices: audioDevices ?? this.audioDevices,
      selectedAudioDeviceId:
          selectedAudioDeviceId ?? this.selectedAudioDeviceId,
      sleepTimerEndsAt: clearSleepTimerEndsAt
          ? null
          : (sleepTimerEndsAt ?? this.sleepTimerEndsAt),
      sleepAfterCurrentTrack:
          sleepAfterCurrentTrack ?? this.sleepAfterCurrentTrack,
      ambientColor: clearAmbientColor
          ? null
          : (ambientColor ?? this.ambientColor),
      audioQuality: clearAudioQuality
          ? null
          : (audioQuality ?? this.audioQuality),
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}
