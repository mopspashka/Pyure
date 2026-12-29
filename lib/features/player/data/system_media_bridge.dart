import 'dart:async';
import 'dart:io';

import 'package:audio_service/audio_service.dart';
import 'package:audio_session/audio_session.dart';
import 'package:flutter/services.dart';

import '../../../core/models/track.dart';
import '../../../core/utils/audio_formats.dart';
import 'linux_mpris_bridge.dart';

/// Колбэки системных медиа-событий (шторка Android, гарнитура, кнопки Windows SMTC,
/// фокус аудио и отключение наушников).
class MediaControlCallbacks {
  const MediaControlCallbacks({
    required this.onPlay,
    required this.onPause,
    required this.onNext,
    required this.onPrevious,
    required this.onSeek,
    required this.onStop,
    required this.onBecomingNoisy,
    required this.onDuckChanged,
    required this.onPauseForInterruption,
    required this.onResumeFromInterruption,
    this.onPermanentInterruption,
  });

  final Future<void> Function() onPlay;
  final Future<void> Function() onPause;
  final Future<void> Function() onNext;
  final Future<void> Function() onPrevious;
  final Future<void> Function(Duration position) onSeek;
  final Future<void> Function() onStop;
  final Future<void> Function() onBecomingNoisy;
  final Future<void> Function(bool duck) onDuckChanged;
  final Future<void> Function() onPauseForInterruption;
  final Future<void> Function() onResumeFromInterruption;
  final Future<void> Function()? onPermanentInterruption;
}

/// Абстракция интеграции с системным медиаплеером ОС (Android / Windows SMTC).
abstract interface class SystemMediaBridge {
  void bindCallbacks(MediaControlCallbacks callbacks);

  Future<void> activateAudioSession();

  Future<void> updateTrackMetadata(Track? track, Duration duration);

  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  });

  /// Полностью останавливает сервис воспроизведения и убирает уведомление.
  Future<void> stopAndDismiss();

  Future<void> dispose();
}

/// Реализация [SystemMediaBridge] поверх `audio_service`, `audio_service_win`
/// и `audio_session`.
class AudioServiceMediaBridge implements SystemMediaBridge {
  AudioServiceMediaBridge._(this._handler, this._session);

  final _PyureAudioHandler _handler;
  final AudioSession? _session;
  final List<StreamSubscription<dynamic>> _subscriptions = [];

  MediaControlCallbacks? _callbacks;
  String? _lastMediaItemKey;
  Duration? _lastMediaItemDuration;
  bool _suppressedUntilPlayback = false;
  bool _androidHeadsetFixInstalled = false;

  static const MethodChannel _mediaSessionFixChannel = MethodChannel(
    'com.pyure.player/media_session_fix',
  );

  static Future<SystemMediaBridge> initialize() async {
    if (Platform.isLinux) {
      return LinuxMprisMediaBridge.initialize();
    }
    try {
      final handler = await AudioService.init(
        builder: _PyureAudioHandler.new,
        config: const AudioServiceConfig(
          androidNotificationChannelId: 'com.pyure.player.channel.audio',
          androidNotificationChannelName: 'Воспроизведение музыки',
          androidNotificationChannelDescription:
              'Управление воспроизведением Pyure в шторке и на экране блокировки',
          androidNotificationIcon: 'drawable/ic_stat_pyure',
          notificationColor: Color(0xFF18181B),
          artDownscaleWidth: 512,
          artDownscaleHeight: 512,
          androidNotificationOngoing: false,
          // Держим Foreground Service и WakeLock активными при паузе и смене трека,
          // чтобы Android 12–16 / GrapheneOS не замораживали процесс и не бросали
          // ForegroundServiceStartNotAllowedException при переходе на следующий трек.
          androidStopForegroundOnPause: false,
        ),
      ).timeout(const Duration(seconds: 6));

      AudioSession? session;
      try {
        session = await AudioSession.instance.timeout(
          const Duration(seconds: 3),
        );
        await session
            .configure(const AudioSessionConfiguration.music())
            .timeout(const Duration(seconds: 3));
      } catch (_) {
        session = null;
      }

      final bridge = AudioServiceMediaBridge._(handler, session);
      handler.onStopRequested = bridge._handleServiceStop;
      bridge._listenAudioSession();
      unawaited(bridge._ensureAndroidHeadsetFixInstalled());
      return bridge;
    } catch (_) {
      return NoopSystemMediaBridge();
    }
  }

  Future<void> _handleServiceStop() async {
    _suppressedUntilPlayback = true;
    _androidHeadsetFixInstalled = false;
    await _callbacks?.onStop();
  }

  void _listenAudioSession() {
    final session = _session;
    if (session == null) return;

    _subscriptions.add(
      session.becomingNoisyEventStream.listen((_) {
        unawaited(_callbacks?.onBecomingNoisy());
      }),
    );

    _subscriptions.add(
      session.devicesChangedEventStream.listen((event) {
        final removedHeadphones = event.devicesRemoved.any((d) {
          if (!d.isOutput) return false;
          final typeName = d.type.name.toLowerCase();
          return typeName.contains('head') ||
              typeName.contains('bluetooth') ||
              typeName.contains('usb');
        });
        if (removedHeadphones) {
          unawaited(_callbacks?.onBecomingNoisy());
        }
      }),
    );

    _subscriptions.add(
      session.interruptionEventStream.listen((event) {
        final cb = _callbacks;
        if (cb == null) return;

        if (event.begin) {
          switch (event.type) {
            case AudioInterruptionType.duck:
              unawaited(cb.onDuckChanged(true));
            case AudioInterruptionType.pause:
              unawaited(cb.onPauseForInterruption());
            case AudioInterruptionType.unknown:
              if (cb.onPermanentInterruption != null) {
                unawaited(cb.onPermanentInterruption!());
              } else {
                unawaited(cb.onPauseForInterruption());
              }
          }
        } else {
          switch (event.type) {
            case AudioInterruptionType.duck:
              unawaited(cb.onDuckChanged(false));
            case AudioInterruptionType.pause:
              unawaited(cb.onResumeFromInterruption());
            case AudioInterruptionType.unknown:
              break;
          }
        }
      }),
    );
  }

  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {
    _callbacks = callbacks;
    _handler.callbacks = callbacks;
  }

  Future<void> _ensureAndroidHeadsetFixInstalled() async {
    if (!Platform.isAndroid || _androidHeadsetFixInstalled) return;
    try {
      final installed = await _mediaSessionFixChannel.invokeMethod<bool>(
        'install',
      );
      if (installed == true) {
        _androidHeadsetFixInstalled = true;
      }
    } catch (_) {}
  }

  @override
  Future<void> activateAudioSession() async {
    _suppressedUntilPlayback = false;
    _androidHeadsetFixInstalled = false;
    unawaited(_ensureAndroidHeadsetFixInstalled());
    try {
      await _session?.setActive(true);
    } catch (_) {}
  }

  @override
  Future<void> updateTrackMetadata(Track? track, Duration duration) async {
    try {
      if (track == null) {
        _lastMediaItemKey = null;
        _lastMediaItemDuration = null;
        _handler.setCurrentMediaItem(null);
        return;
      }

      final validDuration = duration > Duration.zero
          ? duration
          : (track.durationMs > 0
                ? Duration(milliseconds: track.durationMs)
                : null);

      if (_lastMediaItemKey == track.sourceUri &&
          _lastMediaItemDuration == validDuration) {
        return;
      }
      _lastMediaItemKey = track.sourceUri;
      _lastMediaItemDuration = validDuration;

      final artPath = track.artworkPath;
      final artUri = (artPath != null &&
              artPath.isNotEmpty &&
              !isAssetArtworkPath(artPath))
          ? (isRemoteHttpSource(artPath)
                ? Uri.tryParse(artPath)
                : Uri.file(artPath))
          : null;

      _handler.setCurrentMediaItem(
        MediaItem(
          id: track.sourceUri,
          title: track.title,
          artist: track.artist,
          album: track.album,
          duration: validDuration,
          artUri: artUri,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  }) async {
    try {
      unawaited(_ensureAndroidHeadsetFixInstalled());
      if (isPlaying || isLoading) {
        _suppressedUntilPlayback = false;
      } else if (_suppressedUntilPlayback) {
        return;
      }

      final processingState = !hasTrack
          ? AudioProcessingState.idle
          : (isLoading && !isPlaying
                ? AudioProcessingState.loading
                : AudioProcessingState.ready);

      _handler.setCurrentPlaybackState(
        PlaybackState(
          controls: [
            MediaControl.skipToPrevious,
            if (isPlaying) MediaControl.pause else MediaControl.play,
            MediaControl.skipToNext,
          ],
          systemActions: {
            MediaAction.play,
            MediaAction.pause,
            if (isPlaying) MediaAction.playPause,
            MediaAction.skipToNext,
            MediaAction.skipToPrevious,
            MediaAction.stop,
            MediaAction.seek,
            MediaAction.seekForward,
            MediaAction.seekBackward,
          },
          androidCompactActionIndices: const [0, 1, 2],
          processingState: processingState,
          playing: isPlaying,
          updatePosition: position,
          speed: isPlaying ? 1.0 : 0.0,
        ),
      );
    } catch (_) {}
  }

  @override
  Future<void> stopAndDismiss() async {
    _suppressedUntilPlayback = true;
    _androidHeadsetFixInstalled = false;
    try {
      await _handler.stop();
    } catch (_) {}
    try {
      await _session?.setActive(false);
    } catch (_) {}
  }

  @override
  Future<void> dispose() async {
    for (final sub in _subscriptions) {
      await sub.cancel();
    }
    _subscriptions.clear();
  }
}

class _PyureAudioHandler extends BaseAudioHandler with SeekHandler {
  MediaControlCallbacks? callbacks;
  Future<void> Function()? onStopRequested;

  void setCurrentMediaItem(MediaItem? item) {
    mediaItem.add(item);
  }

  void setCurrentPlaybackState(PlaybackState state) {
    playbackState.add(state);
  }

  @override
  Future<void> play() => callbacks?.onPlay() ?? Future.value();

  @override
  Future<void> pause() => callbacks?.onPause() ?? Future.value();

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    final isPlaying = playbackState.valueOrNull?.playing ?? false;
    switch (button) {
      case MediaButton.media:
        // Строгая пауза: кнопка или датчик наушника может только поставить на паузу,
        // но никогда не включает трек, пока пользователь сам не нажмёт Play
        // в приложении или уведомлении.
        if (isPlaying) {
          await pause();
        }
      case MediaButton.next:
        if (isPlaying) {
          await skipToNext();
        }
      case MediaButton.previous:
        if (isPlaying) {
          await skipToPrevious();
        }
    }
  }

  @override
  Future<void> stop() async {
    if (onStopRequested != null) {
      await onStopRequested!();
    } else {
      await callbacks?.onStop();
    }
    await super.stop();
  }

  @override
  Future<void> seek(Duration position) =>
      callbacks?.onSeek(position) ?? Future.value();

  @override
  Future<void> skipToNext() => callbacks?.onNext() ?? Future.value();

  @override
  Future<void> skipToPrevious() => callbacks?.onPrevious() ?? Future.value();

  @override
  Future<void> onNotificationDeleted() => stop();

  @override
  Future<void> onTaskRemoved() async {
    final isPlaying = playbackState.valueOrNull?.playing ?? false;
    if (!isPlaying) {
      await stop();
    }
  }
}

/// Ленивая обёртка над [SystemMediaBridge], запускающая системный сервис
/// асинхронно после старта UI, чтобы холодный запуск Android никогда не зависал
/// на сплэш-экране с иконкой приложения.
class DeferredSystemMediaBridge implements SystemMediaBridge {
  DeferredSystemMediaBridge({
    Future<SystemMediaBridge> Function()? initializer,
  }) : _initializer = initializer ?? AudioServiceMediaBridge.initialize;

  final Future<SystemMediaBridge> Function() _initializer;

  SystemMediaBridge? _delegate;
  Future<void>? _initFuture;
  bool _disposed = false;
  bool _initFailed = false;
  bool _retriedAfterFailure = false;

  MediaControlCallbacks? _pendingCallbacks;
  bool _hasPendingMetadata = false;
  Track? _pendingTrack;
  Duration _pendingDuration = Duration.zero;
  ({bool hasTrack, bool isPlaying, bool isLoading, Duration position})?
  _pendingPlaybackState;
  bool _pendingActivate = false;

  /// Запускает фоновую инициализацию без блокировки `runApp()`.
  void start() {
    if (_disposed || _delegate != null || _initFuture != null) return;
    Future<void>.microtask(_ensureInitialized);
  }

  Future<void> _ensureInitialized() {
    if (_disposed || _delegate != null) return Future<void>.value();
    final existing = _initFuture;
    if (existing != null) return existing;

    final future = () async {
      try {
        final bridge = await _initializer();
        if (_disposed) {
          await bridge.dispose();
          return;
        }
        if (bridge is NoopSystemMediaBridge) {
          _initFailed = true;
          return;
        }
        _delegate = bridge;
        _initFailed = false;

        final cb = _pendingCallbacks;
        if (cb != null) {
          bridge.bindCallbacks(cb);
        }
        if (_hasPendingMetadata) {
          await bridge.updateTrackMetadata(_pendingTrack, _pendingDuration);
        }
        final pb = _pendingPlaybackState;
        if (pb != null) {
          await bridge.updatePlaybackState(
            hasTrack: pb.hasTrack,
            isPlaying: pb.isPlaying,
            isLoading: pb.isLoading,
            position: pb.position,
          );
        }
        if (_pendingActivate) {
          await bridge.activateAudioSession();
        }
      } catch (_) {
        _initFailed = true;
      } finally {
        _initFuture = null;
      }
    }();
    _initFuture = future;
    return future;
  }

  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {
    _pendingCallbacks = callbacks;
    _delegate?.bindCallbacks(callbacks);
  }

  @override
  Future<void> activateAudioSession() async {
    _pendingActivate = true;
    final delegate = _delegate;
    if (delegate != null) {
      await delegate.activateAudioSession();
      return;
    }
    if (_initFailed && !_retriedAfterFailure && !_disposed) {
      _retriedAfterFailure = true;
      _initFuture = null;
      unawaited(_ensureInitialized());
    }
  }

  @override
  Future<void> updateTrackMetadata(Track? track, Duration duration) async {
    _hasPendingMetadata = true;
    _pendingTrack = track;
    _pendingDuration = duration;
    final delegate = _delegate;
    if (delegate != null) {
      await delegate.updateTrackMetadata(track, duration);
    }
  }

  @override
  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  }) async {
    _pendingPlaybackState = (
      hasTrack: hasTrack,
      isPlaying: isPlaying,
      isLoading: isLoading,
      position: position,
    );
    final delegate = _delegate;
    if (delegate != null) {
      await delegate.updatePlaybackState(
        hasTrack: hasTrack,
        isPlaying: isPlaying,
        isLoading: isLoading,
        position: position,
      );
    }
  }

  @override
  Future<void> stopAndDismiss() async {
    final delegate = _delegate;
    if (delegate != null) {
      await delegate.stopAndDismiss();
    }
  }

  @override
  Future<void> dispose() async {
    _disposed = true;
    final delegate = _delegate;
    _delegate = null;
    await delegate?.dispose();
  }
}

/// Заглушка [SystemMediaBridge] для тестов или неподдерживаемых сред.
class NoopSystemMediaBridge implements SystemMediaBridge {
  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {}

  @override
  Future<void> activateAudioSession() async {}

  @override
  Future<void> updateTrackMetadata(Track? track, Duration duration) async {}

  @override
  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  }) async {}

  @override
  Future<void> stopAndDismiss() async {}

  @override
  Future<void> dispose() async {}
}
