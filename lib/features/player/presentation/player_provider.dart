import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/track.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/utils/audio_formats.dart';
import '../../library/data/metadata_fallback_resolver.dart';
import '../../library/presentation/library_provider.dart';
import '../data/audio_playback_backend.dart';
import '../data/system_media_bridge.dart';
import '../domain/equalizer_models.dart';
import '../domain/playback_models.dart';

final audioPlaybackBackendProvider = Provider<AudioPlaybackBackend>((ref) {
  final backend = MediaKitPlaybackBackend();
  ref.onDispose(() {
    unawaited(backend.dispose());
  });
  return backend;
});

final systemMediaBridgeProvider = Provider<SystemMediaBridge>((ref) {
  final bridge = NoopSystemMediaBridge();
  ref.onDispose(() {
    unawaited(bridge.dispose());
  });
  return bridge;
});

class PlayerNotifier extends Notifier<PlayerState> {
  static const int _maxAmbientCacheSize = 32;

  final List<StreamSubscription<dynamic>> _subscriptions = [];
  final LinkedHashMap<String, Color?> _ambientColorCache =
      LinkedHashMap<String, Color?>();

  Timer? _sleepTimer;
  int _lastPersistedPositionTimeMs = 0;
  int _lastUiPositionTimeMs = 0;
  int _transitionGeneration = 0;
  bool _isTransitioning = false;
  bool _isOpeningBackend = false;
  bool _pauseRequestedDuringLoad = false;
  bool _pausedByInterruption = false;
  bool _isCueBoundaryHandling = false;
  int _cueBoundaryIgnoreUntilMs = 0;
  int _lastHeadsetRemovedAtMs = 0;
  Set<String> _knownAudioDeviceIds = const {};
  String? _openedPhysicalPlayable;
  Duration _lastRawDuration = Duration.zero;
  String _queueMode = 'library';
  String? _queueAlbumKey;

  AudioPlaybackBackend get _backend => ref.read(audioPlaybackBackendProvider);
  SystemMediaBridge get _mediaBridge => ref.read(systemMediaBridgeProvider);

  @override
  PlayerState build() {
    final prefs = ref.watch(appPreferencesProvider);
    final initialVolume = prefs.getVolume();
    final initialRepeat = prefs.getRepeatMode();
    final initialReplayGain = prefs.getReplayGainMode();
    final initialEqualizer = prefs.getEqualizerSettings();
    final initialDeviceId = prefs.getAudioDeviceId();

    _disposeSubscriptions();
    _cancelSleepTimerOnly();
    _bindSystemMediaCallbacks();
    _attachStreamListeners();
    ref.onDispose(() {
      _cancelSleepTimerOnly();
      _disposeSubscriptions();
    });

    Future.microtask(
      () => _initializeAndRestore(
        initialVolume: initialVolume,
        replayGainMode: initialReplayGain,
        equalizer: initialEqualizer,
        audioDeviceId: initialDeviceId,
      ),
    );

    return PlayerState(
      volume: initialVolume,
      repeatMode: initialRepeat,
      replayGainMode: initialReplayGain,
      equalizer: initialEqualizer,
      audioDevices: _backend.currentAudioDevices,
      selectedAudioDeviceId: initialDeviceId,
    );
  }

  void _disposeSubscriptions() {
    for (final sub in _subscriptions) {
      unawaited(sub.cancel());
    }
    _subscriptions.clear();
  }

  void _cancelSleepTimerOnly() {
    _sleepTimer?.cancel();
    _sleepTimer = null;
  }

  void _bindSystemMediaCallbacks() {
    _mediaBridge.bindCallbacks(
      MediaControlCallbacks(
        onPlay: () async {
          if (!state.hasTrack || state.isPlaying) return;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - _lastHeadsetRemovedAtMs < 1500) {
            return;
          }
          await _mediaBridge.activateAudioSession();
          await _backend.play();
        },
        onPause: () async {
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          if (!state.hasTrack || !state.isPlaying) return;
          state = state.copyWith(isPlaying: false);
          unawaited(_syncMediaBridgeState());
          await _backend.pause();
        },
        onNext: next,
        onPrevious: previous,
        onSeek: seek,
        onStop: () async {
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          if (!state.hasTrack) return;
          state = state.copyWith(isPlaying: false);
          unawaited(_syncMediaBridgeState());
          await _backend.pause();
          unawaited(_persistCurrentState());
        },
        onBecomingNoisy: () async {
          _pausedByInterruption = false;
          _lastHeadsetRemovedAtMs = DateTime.now().millisecondsSinceEpoch;
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          if (state.isPlaying) {
            state = state.copyWith(isPlaying: false);
            unawaited(_syncMediaBridgeState());
            await _backend.pause();
          }
        },
        onDuckChanged: (duck) async {
          final target = duck ? (state.volume * 0.25) : state.volume;
          await _backend.setVolume(target);
        },
        onPauseForInterruption: () async {
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          if (state.isPlaying) {
            _pausedByInterruption = true;
            await _backend.pause();
          } else {
            _pausedByInterruption = false;
          }
        },
        onPermanentInterruption: () async {
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          _pausedByInterruption = false;
          if (state.isPlaying) {
            state = state.copyWith(isPlaying: false);
            unawaited(_syncMediaBridgeState());
            await _backend.pause();
          }
        },
        onResumeFromInterruption: () async {
          if (_pausedByInterruption) {
            _pausedByInterruption = false;
            await _mediaBridge.activateAudioSession();
            await _backend.play();
          }
        },
      ),
    );
  }

  void _attachStreamListeners() {
    _subscriptions.add(
      _backend.playingStream.listen((playing) {
        if (!ref.mounted) return;
        if (!playing && _isOpeningBackend) {
          return;
        }
        if (playing) {
          _pausedByInterruption = false;
          unawaited(_mediaBridge.activateAudioSession());
        }
        state = state.copyWith(isPlaying: playing);
        unawaited(_syncMediaBridgeState());
        if (playing && state.currentTrack != null && !_isTransitioning) {
          unawaited(_scheduleNextGapless(state.currentIndex));
        }
        if (!playing) {
          unawaited(_persistCurrentState());
        }
      }),
    );

    _subscriptions.add(
      _backend.positionStream.listen((rawPos) {
        if (!ref.mounted || _isTransitioning || _isOpeningBackend) return;
        final track = state.currentTrack;
        if (track == null) return;

        final Duration effectivePos;
        if (track.isCueTrack) {
          final startMs = track.cueStartMs!;
          final endMs = track.cueEndMs;
          if (endMs != null &&
              rawPos.inMilliseconds >= endMs &&
              state.isPlaying &&
              !_isCueBoundaryHandling &&
              DateTime.now().millisecondsSinceEpoch >=
                  _cueBoundaryIgnoreUntilMs) {
            unawaited(_onCueSegmentEnded());
          }
          final relMs = math.max(0, rawPos.inMilliseconds - startMs);
          final virtualPos = Duration(milliseconds: relMs);
          effectivePos =
              (state.duration > Duration.zero && virtualPos > state.duration)
              ? state.duration
              : virtualPos;
        } else {
          effectivePos = rawPos;
        }

        final nowMs = DateTime.now().millisecondsSinceEpoch;
        if (effectivePos == Duration.zero || nowMs - _lastUiPositionTimeMs >= 250) {
          _lastUiPositionTimeMs = nowMs;
          state = state.copyWith(position: effectivePos);
        }
        if (state.isPlaying && nowMs - _lastPersistedPositionTimeMs >= 3000) {
          _lastPersistedPositionTimeMs = nowMs;
          unawaited(
            ref
                .read(appPreferencesProvider)
                .saveLastPositionMs(effectivePos.inMilliseconds),
          );
        }
      }),
    );

    _subscriptions.add(
      _backend.durationStream.listen((rawDur) {
        if (!ref.mounted) return;
        final track = state.currentTrack;
        if (track == null) {
          _lastRawDuration = rawDur;
          return;
        }
        _applyObservedDuration(track, rawDur);
      }),
    );

    _subscriptions.add(
      _backend.completedStream.listen((completed) {
        if (!completed || !ref.mounted) return;
        unawaited(_onTrackCompleted());
      }),
    );

    _subscriptions.add(
      _backend.gaplessAdvanceStream.listen((advancedSource) {
        if (!ref.mounted || _isTransitioning) return;
        unawaited(_onGaplessAdvanced(advancedSource));
      }),
    );

    _subscriptions.add(
      _backend.audioDevicesStream.listen((devices) {
        if (!ref.mounted) return;
        final nextIds = <String>{
          for (final d in devices)
            if (d.id != 'auto') d.id,
        };
        final removedAny =
            _knownAudioDeviceIds.isNotEmpty &&
            _knownAudioDeviceIds.any((id) => !nextIds.contains(id));
        _knownAudioDeviceIds = nextIds;
        state = state.copyWith(audioDevices: devices);

        if (removedAny) {
          _lastHeadsetRemovedAtMs = DateTime.now().millisecondsSinceEpoch;
          _pausedByInterruption = false;
          if (_isTransitioning) {
            _pauseRequestedDuringLoad = true;
          }
          if (state.isPlaying) {
            state = state.copyWith(isPlaying: false);
            unawaited(_syncMediaBridgeState());
            unawaited(_backend.pause());
          }
        }
      }),
    );

    _subscriptions.add(
      _backend.audioQualityStream.listen((quality) {
        if (!ref.mounted) return;
        state = state.copyWith(audioQuality: quality);
      }),
    );
  }

  void _applyObservedDuration(Track track, Duration rawDur) {
    _lastRawDuration = rawDur;
    final resolvedDur = _resolveVirtualDuration(track, rawDur);
    if (resolvedDur > Duration.zero && resolvedDur != state.duration) {
      state = state.copyWith(duration: resolvedDur);
      unawaited(_mediaBridge.updateTrackMetadata(track, resolvedDur));
      unawaited(_syncMediaBridgeState());
    }

    final resolvedMs = resolvedDur.inMilliseconds;
    if (!isRemoteHttpSource(track.sourceUri) && resolvedMs >= 1000) {
      final shouldPersist =
          track.durationMs < 1000 ||
          (!track.isCueTrack &&
              (track.durationMs - resolvedMs).abs() >= 2000);
      if (shouldPersist) {
        final idx = state.currentIndex;
        if (idx >= 0 &&
            idx < state.queue.length &&
            state.queue[idx].sourceUri == track.sourceUri &&
            state.queue[idx].durationMs != resolvedMs) {
          final updatedQueue = List<Track>.from(state.queue);
          updatedQueue[idx] = state.queue[idx].copyWith(durationMs: resolvedMs);
          state = state.copyWith(queue: List<Track>.unmodifiable(updatedQueue));
        }
        unawaited(
          ref
              .read(appDatabaseProvider)
              .updateTrackDuration(track.sourceUri, resolvedMs),
        );
        ref
            .read(libraryProvider.notifier)
            .updateTrackDurationLocally(track.sourceUri, resolvedMs);
      }
    }
  }

  Duration _resolveVirtualDuration(Track track, Duration rawDuration) {
    if (!track.isCueTrack) {
      if (rawDuration > Duration.zero) return rawDuration;
      if (track.durationMs > 0) return Duration(milliseconds: track.durationMs);
      return Duration.zero;
    }
    if (track.cueEndMs != null) {
      return Duration(
        milliseconds: math.max(0, track.cueEndMs! - track.cueStartMs!),
      );
    }
    if (rawDuration > track.cueStartDuration) {
      return rawDuration - track.cueStartDuration;
    }
    if (track.durationMs > 0) {
      return Duration(milliseconds: track.durationMs);
    }
    return Duration.zero;
  }

  Future<void> _syncMediaBridgeState() {
    return _mediaBridge.updatePlaybackState(
      hasTrack: state.hasTrack,
      isPlaying: state.isPlaying,
      isLoading: state.isLoadingTrack,
      position: state.position,
    );
  }

  Future<void> _initializeAndRestore({
    required double initialVolume,
    required ReplayGainMode replayGainMode,
    required EqualizerSettings equalizer,
    required String audioDeviceId,
  }) async {
    try {
      await _backend.setVolume(initialVolume);
      await _backend.setReplayGainMode(replayGainMode);
      if (equalizer.isActive) {
        await _backend.setEqualizer(equalizer);
      }
      if (audioDeviceId != 'auto') {
        await _backend.setAudioDevice(audioDeviceId);
      }
    } catch (_) {}

    final prefs = ref.read(appPreferencesProvider);
    final lastTrackId = prefs.getLastTrackId();
    final lastTrackUri = prefs.getLastTrackUri();
    if (lastTrackId == null && lastTrackUri == null) return;

    try {
      final db = ref.read(appDatabaseProvider);
      final track = await db.findTrackByIdOrUri(
        id: lastTrackId,
        sourceUri: lastTrackUri,
      );
      if (track == null || !ref.mounted) return;

      final savedMode = prefs.getLastQueueMode();
      final savedAlbumKey = prefs.getLastQueueAlbumKey();
      late final List<Track> allTracks;
      final targetAlbumKey =
          (savedAlbumKey != null && savedAlbumKey.isNotEmpty)
          ? savedAlbumKey
          : track.albumKey;
      final shouldRestoreAlbum =
          savedMode == 'album' ||
          (savedMode == null && targetAlbumKey.isNotEmpty);
      if (shouldRestoreAlbum && targetAlbumKey.isNotEmpty) {
        final List<Track> albumTracks;
        if (targetAlbumKey == MetadataFallbackResolver.singlesAlbumKey) {
          final all = await db.getAllTracks(
            sortOrder: prefs.getTrackSortOrder(),
          );
          albumTracks = MetadataFallbackResolver.resolveTracksForAlbum(
            all,
            targetAlbumKey,
          );
        } else {
          albumTracks = await db.getTracksByAlbum(targetAlbumKey);
        }
        if (albumTracks.isNotEmpty) {
          _queueMode = 'album';
          _queueAlbumKey = targetAlbumKey;
          allTracks = albumTracks;
        } else {
          _queueMode = 'library';
          _queueAlbumKey = null;
          allTracks = await db.getAllTracks(
            sortOrder: prefs.getTrackSortOrder(),
          );
        }
      } else {
        _queueMode = 'library';
        _queueAlbumKey = null;
        allTracks = await db.getAllTracks(
          sortOrder: prefs.getTrackSortOrder(),
        );
      }
      if (!ref.mounted || _transitionGeneration > 0) return;

      final queue = allTracks.isNotEmpty
          ? List<Track>.unmodifiable(allTracks)
          : List<Track>.unmodifiable([track]);
      final initialIndex = queue.indexWhere(
        (t) => t.sourceUri == track.sourceUri,
      );
      final safeIndex = initialIndex >= 0 ? initialIndex : 0;

      final restoredPos = Duration(milliseconds: prefs.getLastPositionMs());
      final initialDuration = _resolveVirtualDuration(track, Duration.zero);

      state = state.copyWith(
        queue: queue,
        currentIndex: safeIndex,
        position: restoredPos,
        duration: initialDuration,
      );

      unawaited(_updateAmbientColor(track.artworkPath));
      unawaited(_mediaBridge.updateTrackMetadata(track, initialDuration));
      unawaited(_syncMediaBridgeState());

      final playable = await ref
          .read(musicStorageSourceProvider)
          .resolvePlayableSource(track.mediaSourceUri);
      if (!ref.mounted || _transitionGeneration > 0) return;

      final physicalSeek = track.isCueTrack
          ? track.cueStartDuration + restoredPos
          : restoredPos;

      _isOpeningBackend = true;
      try {
        await _backend.open(
          playable,
          play: false,
          initialSeek: physicalSeek > Duration.zero ? physicalSeek : null,
        );
        _openedPhysicalPlayable = playable;
      } finally {
        _isOpeningBackend = false;
      }
      if (!ref.mounted || _transitionGeneration > 0) return;
      final liveDur = _backend.currentDuration;
      if (liveDur > Duration.zero) {
        _applyObservedDuration(track, liveDur);
      }
      if (!track.isCueTrack && restoredPos > Duration.zero) {
        await _backend.seek(restoredPos);
      }
    } catch (_) {
      // Если прошлый файл был удалён или доступ отозван, запускаемся чисто.
    }
  }

  Future<void> playQueue(
    List<Track> tracks, {
    int initialIndex = 0,
    String? queueAlbumKey,
  }) async {
    if (tracks.isEmpty) return;
    final safeIndex = initialIndex.clamp(0, tracks.length - 1);

    if (queueAlbumKey != null && queueAlbumKey.isNotEmpty) {
      _queueMode = 'album';
      _queueAlbumKey = queueAlbumKey;
    } else {
      _queueMode = 'library';
      _queueAlbumKey = null;
    }

    state = state.copyWith(
      queue: List<Track>.unmodifiable(tracks),
      currentIndex: safeIndex,
      clearError: true,
    );

    await _loadAndPlayIndex(safeIndex, autoplay: true);
  }

  Future<void> togglePlayPause() async {
    if (!state.hasTrack) return;
    if (state.isPlaying) {
      if (_isTransitioning) {
        _pauseRequestedDuringLoad = true;
      }
      state = state.copyWith(isPlaying: false);
      unawaited(_syncMediaBridgeState());
      await _backend.pause();
    } else {
      if (_isTransitioning) {
        _pauseRequestedDuringLoad = false;
        state = state.copyWith(isPlaying: true);
        unawaited(_syncMediaBridgeState());
        return;
      }
      await _mediaBridge.activateAudioSession();
      await _backend.play();
    }
  }

  Future<void> seek(Duration position) async {
    final track = state.currentTrack;
    if (track == null) return;
    final clamped = position < Duration.zero
        ? Duration.zero
        : (state.duration > Duration.zero && position > state.duration
              ? state.duration
              : position);
    _lastUiPositionTimeMs = DateTime.now().millisecondsSinceEpoch;
    if (track.isCueTrack) {
      _cueBoundaryIgnoreUntilMs = _lastUiPositionTimeMs + 900;
    }
    state = state.copyWith(position: clamped);
    final physicalTarget = track.isCueTrack
        ? track.cueStartDuration + clamped
        : clamped;
    await _backend.seek(physicalTarget);
    await _syncMediaBridgeState();
    await ref
        .read(appPreferencesProvider)
        .saveLastPositionMs(clamped.inMilliseconds);
  }

  /// Ручной переход к следующему треку (кнопка или двойное нажатие на наушниках):
  /// с последнего трека всегда возвращается на первый независимо от режима повтора.
  Future<void> next() => _advanceNext(fromAutoComplete: false);

  Future<void> _advanceNext({required bool fromAutoComplete}) async {
    if (state.queue.isEmpty) return;
    if (fromAutoComplete && _isTransitioning) return;
    if (state.currentIndex + 1 < state.queue.length) {
      await _loadAndPlayIndex(state.currentIndex + 1, autoplay: true);
    } else if (!fromAutoComplete ||
        state.repeatMode == PlaybackRepeatMode.all) {
      await _loadAndPlayIndex(0, autoplay: true);
    } else {
      await _backend.pause();
      await seek(Duration.zero);
    }
  }

  Future<void> previous() async {
    if (state.queue.isEmpty) return;
    if (state.position > const Duration(seconds: 3)) {
      await seek(Duration.zero);
      return;
    }
    if (state.currentIndex > 0) {
      await _loadAndPlayIndex(state.currentIndex - 1, autoplay: true);
    } else if (state.repeatMode == PlaybackRepeatMode.all) {
      await _loadAndPlayIndex(state.queue.length - 1, autoplay: true);
    } else {
      await seek(Duration.zero);
    }
  }

  Future<void> cycleRepeatMode() async {
    final nextMode = state.repeatMode.next();
    await ref.read(appPreferencesProvider).setRepeatMode(nextMode);
    if (!ref.mounted) return;
    state = state.copyWith(repeatMode: nextMode);
    if (state.isPlaying && !_isTransitioning) {
      unawaited(_scheduleNextGapless(state.currentIndex));
    }
  }

  Future<void> setVolume(double volume) async {
    final clamped = volume.clamp(0.0, 1.0);
    state = state.copyWith(volume: clamped);
    await _backend.setVolume(clamped);
    await ref.read(appPreferencesProvider).setVolume(clamped);
  }

  Future<void> setReplayGainMode(ReplayGainMode mode) async {
    if (state.replayGainMode == mode) return;
    state = state.copyWith(replayGainMode: mode);
    await _backend.setReplayGainMode(mode);
    await ref.read(appPreferencesProvider).setReplayGainMode(mode);
  }

  Future<void> setEqualizerPreset(EqualizerPreset preset) async {
    final current = state.equalizer;
    var nextCustom = current.customBandsDb;
    if (preset == EqualizerPreset.custom &&
        current.preset != EqualizerPreset.custom &&
        current.preset != EqualizerPreset.off &&
        nextCustom.every((g) => g.abs() < 0.05)) {
      nextCustom = List<double>.unmodifiable(current.preset.bandsDb);
    }
    final next = EqualizerSettings(preset: preset, customBandsDb: nextCustom);
    state = state.copyWith(equalizer: next);
    await _backend.setEqualizer(next);
    await ref.read(appPreferencesProvider).setEqualizerSettings(next);
  }

  Future<void> setEqualizerBand(int index, double gainDb) async {
    if (index < 0 || index >= kEqBandFrequenciesHz.length) return;
    final current = state.equalizer;
    final base = current.preset == EqualizerPreset.custom
        ? current.customBandsDb
        : current.activeBandsDb;
    final updated = List<double>.from(base);
    updated[index] = gainDb.clamp(kEqMinDb, kEqMaxDb);
    final next = EqualizerSettings(
      preset: EqualizerPreset.custom,
      customBandsDb: List<double>.unmodifiable(updated),
    );
    state = state.copyWith(equalizer: next);
    unawaited(_backend.setEqualizer(next));
    unawaited(ref.read(appPreferencesProvider).setEqualizerSettings(next));
  }

  Future<void> resetEqualizer() async {
    const next = EqualizerSettings.flat;
    state = state.copyWith(equalizer: next);
    await _backend.setEqualizer(next);
    await ref.read(appPreferencesProvider).setEqualizerSettings(next);
  }

  Future<void> setAudioDevice(String deviceId) async {
    final cleanId = deviceId.trim().isEmpty ? 'auto' : deviceId.trim();
    if (state.selectedAudioDeviceId == cleanId) return;
    state = state.copyWith(selectedAudioDeviceId: cleanId);
    await _backend.setAudioDevice(cleanId);
    await ref.read(appPreferencesProvider).setAudioDeviceId(cleanId);
  }

  void setSleepTimer(Duration duration) {
    if (duration <= Duration.zero) {
      cancelSleepTimer();
      return;
    }
    _cancelSleepTimerOnly();
    final endsAt = DateTime.now().add(duration);
    state = state.copyWith(
      sleepTimerEndsAt: endsAt,
      sleepAfterCurrentTrack: false,
    );
    _sleepTimer = Timer(duration, () {
      if (ref.mounted) {
        unawaited(_onSleepTimerFired());
      }
    });
    if (state.isPlaying && !_isTransitioning) {
      unawaited(_scheduleNextGapless(state.currentIndex));
    }
  }

  void setSleepAfterCurrentTrack() {
    _cancelSleepTimerOnly();
    state = state.copyWith(
      clearSleepTimerEndsAt: true,
      sleepAfterCurrentTrack: true,
    );
    if (state.isPlaying && !_isTransitioning) {
      unawaited(_scheduleNextGapless(state.currentIndex));
    }
  }

  void cancelSleepTimer() {
    _cancelSleepTimerOnly();
    if (!state.hasSleepTimer) return;
    state = state.copyWith(
      clearSleepTimerEndsAt: true,
      sleepAfterCurrentTrack: false,
    );
    if (state.isPlaying && !_isTransitioning) {
      unawaited(_scheduleNextGapless(state.currentIndex));
    }
  }

  Future<void> _onSleepTimerFired() async {
    _cancelSleepTimerOnly();
    state = state.copyWith(
      clearSleepTimerEndsAt: true,
      sleepAfterCurrentTrack: false,
    );
    await _backend.setNextGaplessSource(null);
    await _backend.pause();
    await _syncMediaBridgeState();
  }

  Future<void> _onCueSegmentEnded() async {
    final track = state.currentTrack;
    if (track == null || _isTransitioning || _isCueBoundaryHandling) return;
    _isCueBoundaryHandling = true;
    try {
      if (state.repeatMode == PlaybackRepeatMode.one) {
        _cueBoundaryIgnoreUntilMs = DateTime.now().millisecondsSinceEpoch + 900;
        await seek(Duration.zero);
        await _backend.play();
        return;
      }

      if (state.sleepAfterCurrentTrack) {
        cancelSleepTimer();
        await _backend.pause();
        await seek(Duration.zero);
        return;
      }

      final int nextIndex;
      if (state.currentIndex + 1 < state.queue.length) {
        nextIndex = state.currentIndex + 1;
      } else if (state.repeatMode == PlaybackRepeatMode.all &&
          state.queue.isNotEmpty) {
        nextIndex = 0;
      } else {
        await _backend.pause();
        await seek(Duration.zero);
        return;
      }

      final nextTrack = state.queue[nextIndex];
      final isContiguousSameFile =
          nextTrack.isCueTrack &&
          track.mediaSourceUri == nextTrack.mediaSourceUri &&
          track.cueEndMs != null &&
          nextTrack.cueStartMs != null &&
          (nextTrack.cueStartMs! - track.cueEndMs!).abs() <= 2000;

      if (isContiguousSameFile) {
        await _switchMetadataWithoutReopen(nextIndex);
      } else {
        await _loadAndPlayIndex(nextIndex, autoplay: true);
      }
    } finally {
      _isCueBoundaryHandling = false;
    }
  }

  Future<void> _switchMetadataWithoutReopen(int nextIndex) async {
    if (!ref.mounted || nextIndex < 0 || nextIndex >= state.queue.length) {
      return;
    }
    final nextTrack = state.queue[nextIndex];
    final nextDur = _resolveVirtualDuration(nextTrack, _lastRawDuration);
    _lastUiPositionTimeMs = 0;
    state = state.copyWith(
      currentIndex: nextIndex,
      position: Duration.zero,
      duration: nextDur,
      isPlaying: true,
      isLoadingTrack: false,
      clearError: true,
    );
    unawaited(_updateAmbientColor(nextTrack.artworkPath));
    unawaited(_mediaBridge.updateTrackMetadata(nextTrack, nextDur));
    unawaited(_syncMediaBridgeState());
    unawaited(_scheduleNextGapless(nextIndex));
    await ref
        .read(appPreferencesProvider)
        .saveLastPlayback(
          trackId: nextTrack.id,
          sourceUri: nextTrack.sourceUri,
          positionMs: 0,
          queueMode: _queueMode,
          queueAlbumKey: _queueAlbumKey,
        );
  }

  Future<void> _onTrackCompleted() async {
    if (_isTransitioning || state.queue.isEmpty) return;

    if (state.repeatMode == PlaybackRepeatMode.one) {
      _isTransitioning = true;
      try {
        final track = state.currentTrack;
        final target = (track != null && track.isCueTrack)
            ? track.cueStartDuration
            : Duration.zero;
        await _backend.seek(target);
        state = state.copyWith(position: Duration.zero);
        await _backend.play();
      } finally {
        _isTransitioning = false;
      }
      return;
    }

    if (state.sleepAfterCurrentTrack) {
      cancelSleepTimer();
      await _backend.pause();
      await seek(Duration.zero);
      return;
    }

    await _advanceNext(fromAutoComplete: true);
  }

  Future<void> _onGaplessAdvanced(String advancedSource) async {
    if (state.queue.isEmpty || _isTransitioning) return;
    final nextIndex = _resolveAutoNextIndex(state.currentIndex);
    if (nextIndex == null || nextIndex == state.currentIndex) return;

    _openedPhysicalPlayable = advancedSource;
    final prevRawDur = _lastRawDuration;
    final liveDur = _backend.currentDuration;
    _lastRawDuration = liveDur;
    await _switchMetadataWithoutReopen(nextIndex);
    final nextTrack = state.currentTrack;
    if (liveDur > Duration.zero && liveDur != prevRawDur && nextTrack != null) {
      _applyObservedDuration(nextTrack, liveDur);
    }
  }

  int? _resolveAutoNextIndex(int currentIndex) {
    if (state.queue.isEmpty) return null;
    if (state.repeatMode == PlaybackRepeatMode.one) return null;
    if (state.sleepAfterCurrentTrack) return null;
    if (currentIndex + 1 < state.queue.length) {
      return currentIndex + 1;
    }
    if (state.repeatMode == PlaybackRepeatMode.all && state.queue.length > 1) {
      return 0;
    }
    return null;
  }

  Future<void> _loadAndPlayIndex(int index, {required bool autoplay}) async {
    if (index < 0 || index >= state.queue.length) return;
    final myGen = ++_transitionGeneration;
    _isTransitioning = true;
    _pauseRequestedDuringLoad = !autoplay;
    final track = state.queue[index];
    final initialDur = _resolveVirtualDuration(track, Duration.zero);
    final prevQuality = state.audioQuality;

    _lastUiPositionTimeMs = 0;
    state = state.copyWith(
      currentIndex: index,
      isPlaying: autoplay,
      isLoadingTrack: true,
      position: Duration.zero,
      duration: initialDur,
      clearAudioQuality: !track.isCueTrack || _openedPhysicalPlayable == null,
      clearError: true,
    );

    unawaited(_updateAmbientColor(track.artworkPath));
    unawaited(_mediaBridge.updateTrackMetadata(track, initialDur));
    unawaited(_syncMediaBridgeState());

    try {
      if (autoplay) {
        await _mediaBridge.activateAudioSession();
      }
      final playable = await ref
          .read(musicStorageSourceProvider)
          .resolvePlayableSource(track.mediaSourceUri);
      if (!ref.mounted || myGen != _transitionGeneration) return;

      final shouldPlay = !_pauseRequestedDuringLoad;
      final canReuseCueFile =
          track.isCueTrack &&
          _openedPhysicalPlayable != null &&
          _openedPhysicalPlayable == playable;

      _isOpeningBackend = true;
      try {
        if (canReuseCueFile) {
          _cueBoundaryIgnoreUntilMs =
              DateTime.now().millisecondsSinceEpoch + 900;
          await _backend.seek(track.cueStartDuration);
          if (shouldPlay) {
            await _backend.play();
          } else {
            await _backend.pause();
          }
        } else {
          await _backend.open(
            playable,
            play: shouldPlay,
            initialSeek: track.isCueTrack && track.cueStartDuration > Duration.zero
                ? track.cueStartDuration
                : null,
          );
          _openedPhysicalPlayable = playable;
          _lastRawDuration = Duration.zero;
        }
      } finally {
        _isOpeningBackend = false;
      }
      if (!ref.mounted || myGen != _transitionGeneration) return;

      if (canReuseCueFile) {
        final liveDur = _backend.currentDuration;
        if (liveDur > Duration.zero) {
          _applyObservedDuration(track, liveDur);
        }
      }

      state = state.copyWith(
        isLoadingTrack: false,
        isPlaying: shouldPlay,
        audioQuality: (canReuseCueFile && state.audioQuality == null)
            ? prevQuality
            : state.audioQuality,
        clearAudioQuality: !canReuseCueFile && state.audioQuality == null,
      );
      await _syncMediaBridgeState();
      if (shouldPlay) {
        unawaited(_scheduleNextGapless(index));
      } else {
        unawaited(_backend.setNextGaplessSource(null));
      }
      await ref
          .read(appPreferencesProvider)
          .saveLastPlayback(
            trackId: track.id,
            sourceUri: track.sourceUri,
            positionMs: 0,
            queueMode: _queueMode,
            queueAlbumKey: _queueAlbumKey,
          );
    } catch (e) {
      if (!ref.mounted || myGen != _transitionGeneration) return;
      state = state.copyWith(
        isLoadingTrack: false,
        isPlaying: false,
        errorMessage: 'Не удалось воспроизвести «${track.title}»: $e',
      );
      await _syncMediaBridgeState();
    } finally {
      if (myGen == _transitionGeneration) {
        _isTransitioning = false;
      }
    }
  }

  Future<void> _scheduleNextGapless(int currentIndex) async {
    if (!ref.mounted || state.queue.isEmpty) return;
    final currentTrack = state.currentTrack;
    if (currentTrack == null) return;

    final nextIndex = _resolveAutoNextIndex(currentIndex);
    if (nextIndex == null) {
      await _backend.setNextGaplessSource(null);
      return;
    }

    final nextTrack = state.queue[nextIndex];
    if (isRemoteHttpSource(nextTrack.mediaSourceUri)) {
      await _backend.setNextGaplessSource(null);
      return;
    }

    try {
      final nextPlayable = await ref
          .read(musicStorageSourceProvider)
          .resolvePlayableSource(nextTrack.mediaSourceUri);
      if (!ref.mounted ||
          state.currentIndex != currentIndex ||
          !state.isPlaying) {
        return;
      }
      // Если следующий CUE-трек находится внутри уже открытого физического файла
      // и текущий сегмент завершается до EOF (cueEndMs != null), переход идёт
      // непрерывно внутри открытого файла без append второго экземпляра.
      if (currentTrack.isCueTrack &&
          currentTrack.cueEndMs != null &&
          nextTrack.mediaSourceUri == currentTrack.mediaSourceUri) {
        await _backend.setNextGaplessSource(null);
        return;
      }
      if (currentTrack.isCueTrack && currentTrack.cueEndMs != null) {
        await _backend.setNextGaplessSource(null);
        return;
      }

      await _backend.setNextGaplessSource(
        nextPlayable,
        initialSeek:
            nextTrack.isCueTrack && nextTrack.cueStartDuration > Duration.zero
            ? nextTrack.cueStartDuration
            : null,
      );
    } catch (_) {
      // Фоновая предзагрузка не критична для текущего воспроизведения.
    }
  }

  Future<void> _persistCurrentState() async {
    final track = state.currentTrack;
    if (track == null) return;
    await ref
        .read(appPreferencesProvider)
        .saveLastPlayback(
          trackId: track.id,
          sourceUri: track.sourceUri,
          positionMs: state.position.inMilliseconds,
          queueMode: _queueMode,
          queueAlbumKey: _queueAlbumKey,
        );
  }

  void _cacheAmbientColor(String key, Color? color) {
    if (_ambientColorCache.length >= _maxAmbientCacheSize &&
        !_ambientColorCache.containsKey(key)) {
      _ambientColorCache.remove(_ambientColorCache.keys.first);
    }
    _ambientColorCache[key] = color;
  }

  Future<void> _updateAmbientColor(String? artworkPath) async {
    if (artworkPath == null || artworkPath.isEmpty) {
      if (ref.mounted) {
        state = state.copyWith(clearAmbientColor: true);
      }
      return;
    }

    if (_ambientColorCache.containsKey(artworkPath)) {
      if (ref.mounted) {
        final cached = _ambientColorCache[artworkPath];
        state = cached == null
            ? state.copyWith(clearAmbientColor: true)
            : state.copyWith(ambientColor: cached);
      }
      return;
    }

    final isAsset = isAssetArtworkPath(artworkPath);
    final isRemote = isRemoteHttpSource(artworkPath);
    if (!isAsset && !isRemote) {
      final file = File(artworkPath);
      if (!await file.exists()) {
        _cacheAmbientColor(artworkPath, null);
        return;
      }
    }

    try {
      final ImageProvider baseProvider = isAsset
          ? AssetImage(assetArtworkPath(artworkPath))
          : (isRemote
                ? NetworkImage(artworkPath)
                : FileImage(File(artworkPath)));
      final scheme = await ColorScheme.fromImageProvider(
        provider: ResizeImage(baseProvider, width: 64),
        brightness: Brightness.dark,
      );
      final glowColor = scheme.primary;
      _cacheAmbientColor(artworkPath, glowColor);
      if (ref.mounted && state.currentTrack?.artworkPath == artworkPath) {
        state = state.copyWith(ambientColor: glowColor);
      }
    } catch (_) {
      _cacheAmbientColor(artworkPath, null);
    }
  }
}

final playerProvider = NotifierProvider<PlayerNotifier, PlayerState>(
  PlayerNotifier.new,
);
