import 'dart:convert';
import 'dart:io';

import 'package:shared_preferences/shared_preferences.dart';

import '../../features/player/domain/equalizer_models.dart';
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

/// Выбранный фон экранов альбома и плеера.
enum BackdropStyle {
  sevastopolPier,
  sevastopolBay,
  none;

  static BackdropStyle fromName(String? raw) {
    final clean = raw?.trim() ?? '';
    return switch (clean) {
      'sevastopolPier' || 'alaskaBear' => BackdropStyle.sevastopolPier,
      'sevastopolBay' || 'alaskaMoose' => BackdropStyle.sevastopolBay,
      'none' => BackdropStyle.none,
      _ => BackdropStyle.sevastopolPier,
    };
  }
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
  static const _kSelectedFoldersJson = 'selected_folders_json';
  static const _kAppLanguage = 'app_language';
  static const _kLastTab = 'last_selected_tab';
  static const _kPinnedMoreSections = 'pinned_more_sections';
  static const _kScrollPrefix = 'scroll_offset_';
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
  static const _kDurationRepairVersion = 'duration_repair_version';
  static const _kEqualizerPreset = 'equalizer_preset';
  static const _kEqualizerCustomBands = 'equalizer_custom_bands';
  static const _kBackdropStyle = 'backdrop_style';

  List<MusicFolderRef> getSelectedFolders() {
    final raw = _store.getString(_kSelectedFoldersJson);
    if (raw != null && raw.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(raw);
        if (decoded is List) {
          final result = <MusicFolderRef>[];
          final seen = <String>{};
          for (final item in decoded) {
            if (item is! Map) continue;
            final uri = (item['uri'] as String?)?.trim() ?? '';
            if (uri.isEmpty || !seen.add(uri)) continue;
            final name = (item['displayName'] as String?)?.trim() ?? '';
            final isSaf = item['isSafTree'] == true;
            result.add(
              MusicFolderRef(
                uri: uri,
                displayName: name.isEmpty ? 'Music' : name,
                isSafTree: isSaf,
              ),
            );
          }
          return List<MusicFolderRef>.unmodifiable(result);
        }
      } catch (_) {}
    }

    // Legacy single-folder migration (v0.2.1 and earlier).
    final legacyUri = _store.getString(_kFolderUri);
    if (legacyUri == null || legacyUri.isEmpty) return const [];
    final legacyName = _store.getString(_kFolderName) ?? 'Music';
    final legacySaf = _store.getBool(_kFolderIsSaf) ?? false;
    return List<MusicFolderRef>.unmodifiable([
      MusicFolderRef(
        uri: legacyUri,
        displayName: legacyName,
        isSafTree: legacySaf,
      ),
    ]);
  }

  Future<void> setSelectedFolders(List<MusicFolderRef> folders) async {
    final deduped = <MusicFolderRef>[];
    final seen = <String>{};
    for (final folder in folders) {
      if (folder.uri.trim().isEmpty || !seen.add(folder.uri)) continue;
      deduped.add(folder);
    }

    final encoded = jsonEncode([
      for (final f in deduped)
        {
          'uri': f.uri,
          'displayName': f.displayName,
          'isSafTree': f.isSafTree,
        },
    ]);
    await _store.setString(_kSelectedFoldersJson, encoded);

    if (deduped.isNotEmpty) {
      final first = deduped.first;
      await _store.setString(_kFolderUri, first.uri);
      await _store.setString(_kFolderName, first.displayName);
      await _store.setBool(_kFolderIsSaf, first.isSafTree);
    } else {
      await _store.remove(_kFolderUri);
      await _store.remove(_kFolderName);
      await _store.remove(_kFolderIsSaf);
    }
  }

  Future<List<MusicFolderRef>> addSelectedFolder(MusicFolderRef folder) async {
    final current = getSelectedFolders();
    if (current.any((f) => f.uri == folder.uri)) {
      return current;
    }
    final next = <MusicFolderRef>[...current, folder];
    await setSelectedFolders(next);
    return List<MusicFolderRef>.unmodifiable(next);
  }

  Future<List<MusicFolderRef>> removeSelectedFolder(String uri) async {
    final current = getSelectedFolders();
    final next = current.where((f) => f.uri != uri).toList(growable: false);
    await setSelectedFolders(next);
    return List<MusicFolderRef>.unmodifiable(next);
  }

  MusicFolderRef? getSelectedFolder() {
    final folders = getSelectedFolders();
    return folders.isEmpty ? null : folders.first;
  }

  Future<void> setSelectedFolder(MusicFolderRef folder) async {
    await setSelectedFolders([folder]);
  }

  /// Сохранённый код языка интерфейса (`ru`, `en`, `nb`) или `null` (авто по системе).
  String? getAppLanguageCode() {
    final raw = _store.getString(_kAppLanguage)?.trim().toLowerCase();
    if (raw == null || raw.isEmpty) return null;
    return raw;
  }

  Future<void> setAppLanguageCode(String? code) async {
    final normalized = code?.trim().toLowerCase();
    if (normalized == null || normalized.isEmpty) {
      await _store.remove(_kAppLanguage);
    } else {
      await _store.setString(_kAppLanguage, normalized);
    }
  }

  String? getLastTabName() => _store.getString(_kLastTab);

  Future<void> setLastTabName(String tabName) async {
    await _store.setString(_kLastTab, tabName);
  }

  List<String> getPinnedMoreSections() {
    final raw = _store.getString(_kPinnedMoreSections);
    if (raw == null || raw.trim().isEmpty) return const [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is List) {
        return List<String>.unmodifiable(
          decoded.whereType<String>().where((s) => s.isNotEmpty),
        );
      }
    } catch (_) {}
    return const [];
  }

  Future<void> setPinnedMoreSections(List<String> names) async {
    await _store.setString(_kPinnedMoreSections, jsonEncode(names));
  }

  double getScrollOffset(String key) {
    final v = _store.getDouble('$_kScrollPrefix$key');
    return (v == null || v < 0) ? 0.0 : v;
  }

  Future<void> setScrollOffset(String key, double offset) async {
    await _store.setDouble(
      '$_kScrollPrefix$key',
      offset < 0 ? 0.0 : offset,
    );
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

  int getDurationRepairVersion() => _store.getInt(_kDurationRepairVersion) ?? 0;

  Future<void> setDurationRepairVersion(int version) async {
    await _store.setInt(_kDurationRepairVersion, version);
  }

  EqualizerSettings getEqualizerSettings() {
    final preset = EqualizerPreset.fromName(_store.getString(_kEqualizerPreset));
    final rawBands = _store.getString(_kEqualizerCustomBands);
    var customBands = EqualizerSettings.flatBands;
    if (rawBands != null && rawBands.trim().isNotEmpty) {
      try {
        final decoded = jsonDecode(rawBands);
        if (decoded is List) {
          customBands = EqualizerSettings.normalizeBands(
            decoded.whereType<num>(),
          );
        }
      } catch (_) {}
    }
    return EqualizerSettings(preset: preset, customBandsDb: customBands);
  }

  Future<void> setEqualizerSettings(EqualizerSettings settings) async {
    await _store.setString(_kEqualizerPreset, settings.preset.name);
    await _store.setString(
      _kEqualizerCustomBands,
      jsonEncode(settings.customBandsDb),
    );
  }

  BackdropStyle getBackdropStyle() {
    return BackdropStyle.fromName(_store.getString(_kBackdropStyle));
  }

  Future<void> setBackdropStyle(BackdropStyle style) async {
    await _store.setString(_kBackdropStyle, style.name);
  }
}
