import 'dart:async';
import 'dart:io';

import 'package:media_kit/media_kit.dart';

import '../../../core/models/audio_output_device.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/utils/audio_formats.dart';
import '../domain/equalizer_models.dart';
import '../domain/playback_models.dart';

/// Абстракция над аудиодвижком (упрощает тестирование без нативного libmpv).
abstract interface class AudioPlaybackBackend {
  Stream<bool> get playingStream;
  Stream<Duration> get positionStream;
  Stream<Duration> get durationStream;
  Stream<bool> get completedStream;
  Stream<String> get gaplessAdvanceStream;
  Stream<List<AudioOutputDevice>> get audioDevicesStream;
  Stream<AudioQualityInfo> get audioQualityStream;
  List<AudioOutputDevice> get currentAudioDevices;
  Duration get currentDuration;

  Future<void> open(
    String source, {
    required bool play,
    Duration? initialSeek,
  });
  Future<void> setNextGaplessSource(
    String? nextSource, {
    Duration? initialSeek,
  });
  Future<void> play();
  Future<void> pause();
  Future<void> playOrPause();
  Future<void> seek(Duration position);
  Future<void> setVolume(double volumeZeroToOne);
  Future<void> setReplayGainMode(ReplayGainMode mode);
  Future<void> setEqualizer(EqualizerSettings settings);
  Future<void> setAudioDevice(String deviceId);
  Future<void> dispose();
}

/// Реализация [AudioPlaybackBackend] поверх `media_kit`.
class MediaKitPlaybackBackend implements AudioPlaybackBackend {
  MediaKitPlaybackBackend()
    : _player = Player(
        configuration: const PlayerConfiguration(
          title: 'Pyure',
          bufferSize: 4 * 1024 * 1024,
        ),
      ) {
    _playerPlayingSub = _player.stream.playing.listen(_emitPlaying);
    _playlistSub = _player.stream.playlist.listen(_onPlaylistChanged);
    _audioDevicesSub = _player.stream.audioDevices.listen(_onAudioDevicesChanged);
    _audioParamsSub = _player.stream.audioParams.listen(_onAudioParamsChanged);
    _audioBitrateSub = _player.stream.audioBitrate.listen(
      _onAudioBitrateChanged,
    );
    _tracksSub = _player.stream.tracks.listen(_onTracksChanged);
    _pipelineInit = _configureAudioPipeline();
  }

  final Player _player;
  final StreamController<bool> _playingController =
      StreamController<bool>.broadcast();
  final StreamController<String> _gaplessController =
      StreamController<String>.broadcast();
  final StreamController<List<AudioOutputDevice>> _audioDevicesController =
      StreamController<List<AudioOutputDevice>>.broadcast();
  final StreamController<AudioQualityInfo> _audioQualityController =
      StreamController<AudioQualityInfo>.broadcast();

  StreamSubscription<bool>? _playerPlayingSub;
  StreamSubscription<Playlist>? _playlistSub;
  StreamSubscription<List<AudioDevice>>? _audioDevicesSub;
  StreamSubscription<AudioParams>? _audioParamsSub;
  StreamSubscription<double?>? _audioBitrateSub;
  StreamSubscription<Tracks>? _tracksSub;
  AudioQualityInfo _latestQuality = const AudioQualityInfo();
  Future<void>? _pipelineInit;
  Future<void> _playlistOpQueue = Future<void>.value();

  bool _hasOpenedInitialMedia = false;
  bool _isPlaying = false;
  int _openGeneration = 0;
  String? _queuedNextSource;
  bool _expectingGaplessAdvance = false;
  ReplayGainMode _replayGainMode = ReplayGainMode.album;
  EqualizerSettings _equalizer = EqualizerSettings.flat;
  double _userVolumeZeroToOne = 1.0;
  List<AudioOutputDevice> _currentAudioDevices = const [AudioOutputDevice.auto];

  void _emitPlaying(bool playing) {
    if (_playingController.isClosed) return;
    if (_isPlaying == playing) return;
    _isPlaying = playing;
    _playingController.add(playing);
  }

  void _emitQuality(AudioQualityInfo next) {
    if (_audioQualityController.isClosed || next == _latestQuality) return;
    _latestQuality = next;
    _audioQualityController.add(next);
  }

  void _snapshotCurrentQuality() {
    String? codec;
    for (final t in _player.state.tracks.audio) {
      if (t.codec != null && t.codec!.trim().isNotEmpty) {
        codec = t.codec!.trim();
        break;
      }
    }
    final sr = _player.state.audioParams.sampleRate;
    final bitDepth = _parseBitDepth(_player.state.audioParams.format);
    final rawBitrate = _player.state.audioBitrate;
    final bps = (rawBitrate != null && rawBitrate > 0)
        ? rawBitrate.round()
        : null;
    final next = AudioQualityInfo(
      codec: codec,
      sampleRateHz: (sr != null && sr > 0) ? sr : null,
      bitDepth: bitDepth,
      bitrateBps: bps,
    );
    if (!next.isEmpty) {
      _emitQuality(next);
    }
  }

  void _onAudioParamsChanged(AudioParams params) {
    final sr = params.sampleRate;
    final bitDepth = _parseBitDepth(params.format);
    _emitQuality(
      AudioQualityInfo(
        codec: _latestQuality.codec,
        sampleRateHz: (sr != null && sr > 0) ? sr : _latestQuality.sampleRateHz,
        bitDepth: bitDepth ?? _latestQuality.bitDepth,
        bitrateBps: _latestQuality.bitrateBps,
      ),
    );
  }

  void _onAudioBitrateChanged(double? bitrate) {
    final bps = (bitrate != null && bitrate > 0) ? bitrate.round() : null;
    if (bps == null) return;
    _emitQuality(
      AudioQualityInfo(
        codec: _latestQuality.codec,
        sampleRateHz: _latestQuality.sampleRateHz,
        bitDepth: _latestQuality.bitDepth,
        bitrateBps: bps,
      ),
    );
  }

  void _onTracksChanged(Tracks tracks) {
    String? codec;
    for (final t in tracks.audio) {
      if (t.codec != null && t.codec!.trim().isNotEmpty) {
        codec = t.codec!.trim();
        break;
      }
    }
    if (codec == null) return;
    _emitQuality(
      AudioQualityInfo(
        codec: codec,
        sampleRateHz: _latestQuality.sampleRateHz,
        bitDepth: _latestQuality.bitDepth,
        bitrateBps: _latestQuality.bitrateBps,
      ),
    );
  }

  static int? _parseBitDepth(String? format) {
    final f = format?.toLowerCase().trim() ?? '';
    if (f.isEmpty) return null;
    if (f.contains('s16') || f.contains('u16')) return 16;
    if (f.contains('s24')) return 24;
    if (f.contains('s32') || f.contains('float')) return 32;
    if (f.contains('u8') || f.contains('s8')) return 8;
    return null;
  }

  void _onAudioDevicesChanged(List<AudioDevice> raw) {
    final mapped = <AudioOutputDevice>[AudioOutputDevice.auto];
    final seen = <String>{'auto'};
    for (final dev in raw) {
      if (dev.name.isEmpty || !seen.add(dev.name)) continue;
      final label = dev.description.trim().isNotEmpty
          ? dev.description.trim()
          : dev.name;
      mapped.add(AudioOutputDevice(id: dev.name, label: label));
    }
    _currentAudioDevices = List<AudioOutputDevice>.unmodifiable(mapped);
    if (!_audioDevicesController.isClosed) {
      _audioDevicesController.add(_currentAudioDevices);
    }
  }

  void _onPlaylistChanged(Playlist playlist) {
    if (!_expectingGaplessAdvance || _queuedNextSource == null) return;
    if (playlist.index != 1) return;

    final advancedSource = _queuedNextSource!;
    _queuedNextSource = null;
    _expectingGaplessAdvance = false;
    _latestQuality = const AudioQualityInfo();
    _snapshotCurrentQuality();

    if (!_gaplessController.isClosed) {
      _gaplessController.add(advancedSource);
    }

    // Сдвигаем завершённый предыдущий трек (индекс 0) из плейлиста mpv,
    // чтобы следующий трек снова вставал на индекс 1.
    final gen = _openGeneration;
    _enqueuePlaylistOp(() async {
      if (gen != _openGeneration) return;
      try {
        if (_player.state.playlist.medias.length > 1 &&
            _player.state.playlist.index == 1) {
          await _player.remove(0);
        }
      } catch (_) {}
    });
  }

  Future<void> _enqueuePlaylistOp(Future<void> Function() action) {
    final next = _playlistOpQueue.then((_) => action());
    _playlistOpQueue = next.catchError((Object _) {});
    return next;
  }

  Future<void> _configureAudioPipeline() async {
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('gapless-audio', 'yes');
        await platform.setProperty('replaygain', _replayGainMode.mpvValue);
        await platform.setProperty('replaygain-clip', 'no');
        if (_equalizer.isActive) {
          await platform.setProperty('af', _equalizer.toMpvAudioFilter());
          await _applyEffectiveVolume();
        }

        if (Platform.isAndroid) {
          // Держим один и тот же AudioTrack открытым с фиксированными параметрами
          // 48 kHz / stereo и тишиной в простое, чтобы Android 15–17 / GrapheneOS
          // не пересоздавали и не глушили аудиопоток при смене трека в фоне.
          await platform.setProperty('ao', 'audiotrack,opensles');
          await platform.setProperty('audio-stream-silence', 'yes');
          await platform.setProperty('audio-samplerate', '48000');
          await platform.setProperty('audio-channels', 'stereo');
          await platform.setProperty('audio-buffer', '0.4');
          await platform.setProperty('cache', 'no');
        }
      }
    } catch (_) {}
  }

  Future<void> _ensurePipelineConfigured() async {
    final init = _pipelineInit;
    if (init != null) {
      await init;
    }
  }

  @override
  Stream<bool> get playingStream => _playingController.stream;

  @override
  Stream<Duration> get positionStream => _player.stream.position;

  @override
  Stream<Duration> get durationStream => _player.stream.duration;

  @override
  Stream<bool> get completedStream => _player.stream.completed;

  @override
  Stream<String> get gaplessAdvanceStream => _gaplessController.stream;

  @override
  Stream<List<AudioOutputDevice>> get audioDevicesStream =>
      _audioDevicesController.stream;

  @override
  Stream<AudioQualityInfo> get audioQualityStream =>
      _audioQualityController.stream;

  @override
  List<AudioOutputDevice> get currentAudioDevices => _currentAudioDevices;

  @override
  Duration get currentDuration => _player.state.duration;

  Future<void> _configureStreamCache(String source) async {
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        final isRemote = isRemoteHttpSource(source);
        if (isRemote) {
          await platform.setProperty('cache', 'yes');
          await platform.setProperty('demuxer-max-bytes', '16MiB');
        } else if (Platform.isAndroid) {
          await platform.setProperty('cache', 'no');
        }
      }
    } catch (_) {}
  }

  @override
  Future<void> open(
    String source, {
    required bool play,
    Duration? initialSeek,
  }) async {
    await _ensurePipelineConfigured();
    await _configureStreamCache(source);
    final validStart = (initialSeek != null && initialSeek > Duration.zero)
        ? initialSeek
        : null;

    await _enqueuePlaylistOp(() async {
      _openGeneration++;
      _queuedNextSource = null;
      _expectingGaplessAdvance = false;
      _latestQuality = const AudioQualityInfo();

      if (Platform.isAndroid && _hasOpenedInitialMedia) {
        final platform = _player.platform;
        if (platform is NativePlayer) {
          try {
            final len = platform.state.playlist.medias.length;
            for (var i = len - 1; i >= 1; i--) {
              await _player.remove(i);
            }
          } catch (_) {}

          final media = Media(source, start: validStart);
          platform.current = [media];
          platform.state = platform.state.copyWith(
            playlist: Playlist([media], index: 0),
            duration: Duration.zero,
            position: Duration.zero,
          );
          platform.isPlayingStateChangeAllowed = play;
          await platform.setProperty(
            'start',
            validStart != null
                ? (validStart.inMilliseconds / 1000.0).toStringAsFixed(3)
                : 'none',
          );
          await platform.command(['loadfile', media.uri, 'replace']);
          await platform.setProperty('pause', play ? 'no' : 'yes');
          platform.state = platform.state.copyWith(
            playing: play,
            completed: false,
          );
          _emitPlaying(play);
          _snapshotCurrentQuality();
          return;
        }
      }

      _hasOpenedInitialMedia = true;
      await _player.open(Media(source, start: validStart), play: play);
      _emitPlaying(play);
      _snapshotCurrentQuality();
    });
  }

  @override
  Future<void> setNextGaplessSource(
    String? nextSource, {
    Duration? initialSeek,
  }) async {
    final gen = _openGeneration;
    await _enqueuePlaylistOp(() async {
      if (gen != _openGeneration) return;

      try {
        final medias = _player.state.playlist.medias;
        for (var i = medias.length - 1; i >= 1; i--) {
          if (i != _player.state.playlist.index) {
            await _player.remove(i);
          }
        }
      } catch (_) {}

      if (nextSource == null || nextSource.isEmpty || !_isPlaying) {
        _queuedNextSource = null;
        _expectingGaplessAdvance = false;
        return;
      }

      final validStart = (initialSeek != null && initialSeek > Duration.zero)
          ? initialSeek
          : null;
      if (Platform.isAndroid) {
        final platform = _player.platform;
        if (platform is NativePlayer) {
          try {
            await platform.setProperty('start', 'none');
          } catch (_) {}
        }
      }
      final media = Media(nextSource, start: validStart);
      _queuedNextSource = nextSource;
      _expectingGaplessAdvance = true;
      await _player.add(media);
    });
  }

  @override
  Future<void> play() async {
    await _ensurePipelineConfigured();
    await _player.play();
    _emitPlaying(true);
  }

  @override
  Future<void> pause() async {
    await _player.pause();
    _emitPlaying(false);
  }

  @override
  Future<void> playOrPause() async {
    if (_isPlaying || _player.state.playing) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) => _player.seek(position);

  Future<void> _applyEffectiveVolume() {
    final effective = (_userVolumeZeroToOne * _equalizer.preampGainFactor)
        .clamp(0.0, 1.0);
    return _player.setVolume(effective * 100.0);
  }

  @override
  Future<void> setVolume(double volumeZeroToOne) {
    _userVolumeZeroToOne = volumeZeroToOne.clamp(0.0, 1.0);
    return _applyEffectiveVolume();
  }

  @override
  Future<void> setReplayGainMode(ReplayGainMode mode) async {
    _replayGainMode = mode;
    await _ensurePipelineConfigured();
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('replaygain', mode.mpvValue);
        await platform.setProperty('replaygain-clip', 'no');
      }
    } catch (_) {}
  }

  @override
  Future<void> setEqualizer(EqualizerSettings settings) async {
    _equalizer = settings;
    await _ensurePipelineConfigured();
    try {
      final platform = _player.platform;
      if (platform is NativePlayer) {
        await platform.setProperty('af', settings.toMpvAudioFilter());
      }
      await _applyEffectiveVolume();
    } catch (_) {}
  }

  @override
  Future<void> setAudioDevice(String deviceId) async {
    await _ensurePipelineConfigured();
    try {
      final cleanId = deviceId.trim().isEmpty ? 'auto' : deviceId.trim();
      await _player.setAudioDevice(AudioDevice(cleanId, ''));
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    await _playerPlayingSub?.cancel();
    await _playlistSub?.cancel();
    await _audioDevicesSub?.cancel();
    await _audioParamsSub?.cancel();
    await _audioBitrateSub?.cancel();
    await _tracksSub?.cancel();
    await _playingController.close();
    await _gaplessController.close();
    await _audioDevicesController.close();
    await _audioQualityController.close();
    await _player.dispose();
  }
}
