import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/album_sort_order.dart';
import '../models/track_sort_order.dart';
import '../platform/music_source.dart';
import '../platform/portable_storage.dart';

/// Режим повтора воспроизведения.
enum PlaybackRepeatMode {
  off('Повтор выкл'),
  one('Повтор трека'),
  all('Повтор альбома / списка');

  const PlaybackRepeatMode(this.labelRu);

  final String labelRu;

  PlaybackRepeatMode next() {
    return switch (this) {
      PlaybackRepeatMode.off => PlaybackRepeatMode.all,
      PlaybackRepeatMode.all => PlaybackRepeatMode.one,
      PlaybackRepeatMode.one => PlaybackRepeatMode.off,
    };
  }
}

/// Режим нормализации громкости ReplayGain в движке `libmpv`.
enum ReplayGainMode {
  off('Выкл', 'no'),
  track('По треку', 'track'),
  album('По альбому', 'album');

  const ReplayGainMode(this.labelRu, this.mpvValue);

  final String labelRu;
  final String mpvValue;
}

/// Хранилище пользовательских настроек и последнего состояния воспроизведения.
class AppPreferences {
  AppPreferences(SharedPreferences prefs)
    : _store = SharedPrefsKeyValueStore(prefs);

  const AppPreferences.fromStore(KeyValueStore store) : _store = store;

  final KeyValueStore _store;

  static const _kFolderUri = 'selected_folder_uri';
  static const _kFolderName = 'selected_folder_name';
  static const _kFolderIsSaf = 'selected_folder_is_saf';
  static const _kLastTrackId = 'last_track_id';
  static const _kLastTrackUri = 'last_track_uri';
  static const _kLastPositionMs = 'last_position_ms';
  static const _kLastQueueMode = 'last_queue_mode';
  static const _kLastQueueAlbumKey = 'last_queue_album_key';
  static const _kRepeatMode = 'repeat_mode';
  static const _kVolume = 'volume';
  static const _kSortOrder = 'track_sort_order';
  static const _kAlbumSortOrder = 'album_sort_order';
  static const _kReplayGainMode = 'replay_gain_mode';
  static const _kAudioDeviceId = 'audio_device_id';

  MusicFolderRef? getSelectedFolder() {
    final uri = _store.getString(_kFolderUri);
    if (uri == null || uri.isEmpty) return null;
    final name = _store.getString(_kFolderName) ?? 'Музыка';
    final isSaf = _store.getBool(_kFolderIsSaf) ?? false;
    return MusicFolderRef(uri: uri, displayName: name, isSafTree: isSaf);
  }

  Future<void> setSelectedFolder(MusicFolderRef folder) async {
    await _store.setString(_kFolderUri, folder.uri);
    await _store.setString(_kFolderName, folder.displayName);
    await _store.setBool(_kFolderIsSaf, folder.isSafTree);
  }

  int? getLastTrackId() => _store.getInt(_kLastTrackId);

  String? getLastTrackUri() => _store.getString(_kLastTrackUri);

  int getLastPositionMs() => _store.getInt(_kLastPositionMs) ?? 0;

  String? getLastQueueMode() => _store.getString(_kLastQueueMode);

  String? getLastQueueAlbumKey() => _store.getString(_kLastQueueAlbumKey);

  Future<void> saveLastPlayback({
    required int trackId,
    required String sourceUri,
    required int positionMs,
    String? queueMode,
    String? queueAlbumKey,
  }) async {
    await _store.setInt(_kLastTrackId, trackId);
    await _store.setString(_kLastTrackUri, sourceUri);
    await _store.setInt(_kLastPositionMs, positionMs);
    if (queueMode != null) {
      await _store.setString(_kLastQueueMode, queueMode);
      if (queueAlbumKey != null && queueAlbumKey.isNotEmpty) {
        await _store.setString(_kLastQueueAlbumKey, queueAlbumKey);
      } else {
        await _store.remove(_kLastQueueAlbumKey);
      }
    }
  }

  Future<void> saveLastPositionMs(int positionMs) async {
    await _store.setInt(_kLastPositionMs, positionMs);
  }

  PlaybackRepeatMode getRepeatMode() {
    final raw = _store.getString(_kRepeatMode);
    for (final mode in PlaybackRepeatMode.values) {
      if (mode.name == raw) return mode;
    }
    return PlaybackRepeatMode.off;
  }

  Future<void> setRepeatMode(PlaybackRepeatMode mode) async {
    await _store.setString(_kRepeatMode, mode.name);
  }

  double getVolume() {
    final value = _store.getDouble(_kVolume);
    if (value == null) {
      return Platform.isAndroid || Platform.isIOS ? 1.0 : 0.85;
    }
    return value.clamp(0.0, 1.0);
  }

  Future<void> setVolume(double volume) async {
    await _store.setDouble(_kVolume, volume.clamp(0.0, 1.0));
  }

  TrackSortOrder getTrackSortOrder() {
    final raw = _store.getString(_kSortOrder);
    for (final order in TrackSortOrder.values) {
      if (order.name == raw) return order;
    }
    return TrackSortOrder.title;
  }

  Future<void> setTrackSortOrder(TrackSortOrder order) async {
    await _store.setString(_kSortOrder, order.name);
  }

  AlbumSortOrder getAlbumSortOrder() {
    final raw = _store.getString(_kAlbumSortOrder);
    for (final order in AlbumSortOrder.values) {
      if (order.name == raw) return order;
    }
    return AlbumSortOrder.artist;
  }

  Future<void> setAlbumSortOrder(AlbumSortOrder order) async {
    await _store.setString(_kAlbumSortOrder, order.name);
  }

  ReplayGainMode getReplayGainMode() {
    final raw = _store.getString(_kReplayGainMode);
    for (final mode in ReplayGainMode.values) {
      if (mode.name == raw) return mode;
    }
    return ReplayGainMode.album;
  }

  Future<void> setReplayGainMode(ReplayGainMode mode) async {
    await _store.setString(_kReplayGainMode, mode.name);
  }

  String getAudioDeviceId() {
    final raw = _store.getString(_kAudioDeviceId);
    return (raw == null || raw.isEmpty) ? 'auto' : raw;
  }

  Future<void> setAudioDeviceId(String deviceId) async {
    await _store.setString(
      _kAudioDeviceId,
      deviceId.trim().isEmpty ? 'auto' : deviceId.trim(),
    );
  }
}
