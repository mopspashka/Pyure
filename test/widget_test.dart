import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pyure/app/app.dart';
import 'package:pyure/app/theme/pyure_theme.dart';
import 'package:pyure/core/database/app_database.dart';
import 'package:pyure/core/models/album.dart';
import 'package:pyure/core/models/album_sort_order.dart';
import 'package:pyure/core/models/audio_output_device.dart';
import 'package:pyure/core/models/playlist.dart';
import 'package:pyure/core/models/search_by_mode.dart';
import 'package:pyure/core/models/track.dart';
import 'package:pyure/core/models/track_sort_order.dart';
import 'package:pyure/core/platform/background_scan_guard.dart';
import 'package:pyure/core/platform/music_source.dart';
import 'package:pyure/core/preferences/app_preferences.dart';
import 'package:pyure/core/update/app_updater_service.dart';
import 'package:pyure/core/utils/audio_formats.dart';
import 'package:pyure/core/utils/formatters.dart';
import 'package:pyure/features/library/data/library_scanner_service.dart';
import 'package:pyure/features/library/data/metadata_fallback_resolver.dart';
import 'package:pyure/features/library/presentation/library_provider.dart';
import 'package:pyure/features/library/presentation/widgets/artwork_box.dart';
import 'package:pyure/features/navigation/presentation/navigation_provider.dart';
import 'package:pyure/features/online/data/online_music_service.dart';
import 'package:pyure/features/online/presentation/online_provider.dart';
import 'package:pyure/features/online/presentation/online_tab.dart';
import 'package:pyure/features/player/data/audio_playback_backend.dart';
import 'package:pyure/features/player/data/system_media_bridge.dart';
import 'package:pyure/features/player/presentation/now_playing_sheet.dart';
import 'package:pyure/features/player/presentation/player_provider.dart';
import 'package:pyure/features/search/presentation/search_tab.dart';
import 'package:pyure/features/update/presentation/update_provider.dart';

class _FakeAppDatabase implements AppDatabase {
  _FakeAppDatabase(this.tracks);

  final List<Track> tracks;
  final List<Track> onlineTracks = [];
  final List<UserPlaylist> _playlists = [];
  final Map<int, List<Track>> _playlistTracks = {};
  int _nextOnlineId = 1;
  int _nextPlaylistId = 1;

  @override
  String? get overridePath => null;

  @override
  Future<void> close() async {}

  @override
  Future<void> syncFoldersTracks({
    required Set<String> folderUris,
    required List<Track> updatedOrNewTracks,
    required Set<String> activeSourceUris,
  }) async {}

  @override
  Future<void> deleteTracksForFolder(String folderUri) async {
    tracks.removeWhere((t) => t.folderUri == folderUri);
  }

  @override
  Future<void> deleteAllTracks() async {
    tracks.clear();
  }

  @override
  Future<Track?> findTrackByIdOrUri({int? id, String? sourceUri}) async {
    for (final t in tracks) {
      if ((id != null && t.id == id) ||
          (sourceUri != null && t.sourceUri == sourceUri)) {
        return t;
      }
    }
    return null;
  }

  @override
  Future<List<Track>> getAllTracks({
    TrackSortOrder sortOrder = TrackSortOrder.title,
  }) async {
    final copy = List<Track>.from(tracks);
    switch (sortOrder) {
      case TrackSortOrder.title:
        copy.sort((a, b) => a.title.compareTo(b.title));
      case TrackSortOrder.album:
        copy.sort((a, b) => a.album.compareTo(b.album));
      case TrackSortOrder.addedAt:
        copy.sort((a, b) => b.addedAtEpochMs.compareTo(a.addedAtEpochMs));
    }
    return copy;
  }

  @override
  Future<Map<String, ExistingTrackRecord>> getExistingTrackIndex() async =>
      const {};

  @override
  Future<List<Track>> getTracksByAlbum(String albumKey) async =>
      tracks.where((t) => t.albumKey == albumKey).toList(growable: false);

  @override
  Future<List<Track>> searchTracks(
    String query, {
    SearchByMode by = SearchByMode.all,
  }) async {
    final q = normalizeSearchText(query);
    if (q.isEmpty) return const [];
    return tracks
        .where((t) {
          return switch (by) {
            SearchByMode.artist => matchesNormalizedSearch(t.artist, q),
            SearchByMode.title =>
              matchesNormalizedSearch(t.title, q) ||
                  matchesNormalizedSearch(t.album, q),
            SearchByMode.all =>
              matchesNormalizedSearch(t.title, q) ||
                  matchesNormalizedSearch(t.artist, q) ||
                  matchesNormalizedSearch(t.album, q),
          };
        })
        .toList(growable: false);
  }

  @override
  Future<void> syncFolderTracks({
    required String folderUri,
    required List<Track> updatedOrNewTracks,
    required Set<String> activeSourceUris,
  }) async {}

  @override
  Future<List<Track>> getOnlineTracks() async =>
      List<Track>.unmodifiable(onlineTracks);

  @override
  Future<Track> upsertOnlineTrack(Track track) async {
    final idx = onlineTracks.indexWhere((t) => t.sourceUri == track.sourceUri);
    if (idx >= 0) {
      final updated = track.copyWith(id: onlineTracks[idx].id);
      onlineTracks[idx] = updated;
      return updated;
    }
    final created = track.copyWith(id: _nextOnlineId++);
    onlineTracks.insert(0, created);
    return created;
  }

  @override
  Future<void> deleteOnlineTrack(String sourceUri) async {
    onlineTracks.removeWhere((t) => t.sourceUri == sourceUri);
  }

  @override
  Future<List<Track>> searchOnlineTracks(String query) async {
    final q = normalizeSearchText(query);
    if (q.isEmpty) return getOnlineTracks();
    return onlineTracks
        .where(
          (t) =>
              matchesNormalizedSearch(t.title, q) ||
              matchesNormalizedSearch(t.artist, q) ||
              matchesNormalizedSearch(t.album, q),
        )
        .toList(growable: false);
  }

  @override
  Future<List<UserPlaylist>> getPlaylists() async {
    return _playlists.map((p) {
      final list = _playlistTracks[p.id] ?? const [];
      String? art;
      for (final t in list) {
        if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
          art = t.artworkPath;
          break;
        }
      }
      return p.copyWith(trackCount: list.length, artworkPath: art);
    }).toList(growable: false);
  }

  @override
  Future<UserPlaylist> createPlaylist(
    String name, {
    List<Track> initialTracks = const [],
  }) async {
    final now = DateTime.now().millisecondsSinceEpoch;
    final id = _nextPlaylistId++;
    final pl = UserPlaylist(
      id: id,
      name: name.trim(),
      trackCount: initialTracks.length,
      createdAtEpochMs: now,
      updatedAtEpochMs: now,
    );
    _playlists.insert(0, pl);
    _playlistTracks[id] = List<Track>.from(initialTracks);
    return pl;
  }

  @override
  Future<void> renamePlaylist(int playlistId, String newName) async {
    final idx = _playlists.indexWhere((p) => p.id == playlistId);
    if (idx >= 0) {
      _playlists[idx] = _playlists[idx].copyWith(name: newName.trim());
    }
  }

  @override
  Future<void> deletePlaylist(int playlistId) async {
    _playlists.removeWhere((p) => p.id == playlistId);
    _playlistTracks.remove(playlistId);
  }

  @override
  Future<List<Track>> getPlaylistTracks(int playlistId) async =>
      List<Track>.unmodifiable(_playlistTracks[playlistId] ?? const []);

  @override
  Future<void> addTracksToPlaylist(int playlistId, List<Track> newTracks) async {
    final list = _playlistTracks.putIfAbsent(playlistId, () => <Track>[]);
    list.addAll(newTracks);
  }

  @override
  Future<void> removeTrackFromPlaylist(int playlistId, int position) async {
    final list = _playlistTracks[playlistId];
    if (list != null && position >= 0 && position < list.length) {
      list.removeAt(position);
    }
  }

  @override
  Future<void> reorderPlaylistTrack(
    int playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final list = _playlistTracks[playlistId];
    if (list != null &&
        oldIndex >= 0 &&
        oldIndex < list.length &&
        newIndex >= 0 &&
        newIndex < list.length) {
      final item = list.removeAt(oldIndex);
      list.insert(newIndex, item);
    }
  }
}

class _FakeMusicStorageSource implements MusicStorageSource {
  @override
  Future<bool> hasPersistedAccess(MusicFolderRef folder) async => true;

  @override
  Future<List<ScannedAudioEntry>> listMp3Entries(
    MusicFolderRef folder,
  ) async => const [];

  @override
  Future<MusicFolderRef?> pickMusicFolder() async => null;

  @override
  Future<Uint8List?> readBytes(String sourceUri) async => null;

  @override
  Future<String> resolvePlayableSource(String sourceUri) async => sourceUri;

  @override
  Future<T> withReadableFile<T>(
    String sourceUri,
    Future<T> Function(File file) action,
  ) {
    throw UnimplementedError();
  }

  @override
  Future<T> withMetadataFile<T>(
    ScannedAudioEntry entry,
    Future<T> Function(File file, int fullFileSizeBytes) action,
  ) {
    throw UnimplementedError();
  }
}

class _FakePlaybackBackend implements AudioPlaybackBackend {
  final _playing = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _gaplessAdvance = StreamController<String>.broadcast();
  final _audioDevices = StreamController<List<AudioOutputDevice>>.broadcast();

  bool currentPlaying = false;
  int playCalls = 0;
  int pauseCalls = 0;
  ReplayGainMode? lastReplayGainMode;
  String? lastAudioDeviceId;
  String? queuedNextSource;
  Duration? queuedNextInitialSeek;
  final List<(String source, bool play, Duration? initialSeek)> openCalls = [];
  final List<Duration> seekCalls = [];
  List<AudioOutputDevice> devices = const [
    AudioOutputDevice.auto,
    AudioOutputDevice(id: 'wasapi/dac', label: 'FiiO K7 USB DAC'),
  ];

  @override
  Stream<bool> get playingStream => _playing.stream;
  @override
  Stream<Duration> get positionStream => _position.stream;
  @override
  Stream<Duration> get durationStream => _duration.stream;
  @override
  Stream<bool> get completedStream => _completed.stream;
  @override
  Stream<String> get gaplessAdvanceStream => _gaplessAdvance.stream;
  @override
  Stream<List<AudioOutputDevice>> get audioDevicesStream =>
      _audioDevices.stream;
  @override
  List<AudioOutputDevice> get currentAudioDevices => devices;

  void emitCompleted() {
    _completed.add(true);
  }

  void emitPosition(Duration pos) {
    _position.add(pos);
  }

  void emitGaplessAdvance(String source) {
    _gaplessAdvance.add(source);
  }

  void _setPlaying(bool value) {
    currentPlaying = value;
    _playing.add(value);
  }

  @override
  Future<void> open(
    String source, {
    required bool play,
    Duration? initialSeek,
  }) async {
    openCalls.add((source, play, initialSeek));
    _setPlaying(play);
  }

  @override
  Future<void> setNextGaplessSource(
    String? nextSource, {
    Duration? initialSeek,
  }) async {
    queuedNextSource = nextSource;
    queuedNextInitialSeek = initialSeek;
  }

  @override
  Future<void> pause() async {
    pauseCalls += 1;
    _setPlaying(false);
  }

  @override
  Future<void> play() async {
    playCalls += 1;
    _setPlaying(true);
  }

  @override
  Future<void> playOrPause() async {
    if (currentPlaying) {
      await pause();
    } else {
      await play();
    }
  }

  @override
  Future<void> seek(Duration position) async {
    seekCalls.add(position);
    _position.add(position);
  }

  @override
  Future<void> setVolume(double volumeZeroToOne) async {}

  @override
  Future<void> setReplayGainMode(ReplayGainMode mode) async {
    lastReplayGainMode = mode;
  }

  @override
  Future<void> setAudioDevice(String deviceId) async {
    lastAudioDeviceId = deviceId;
  }

  @override
  Future<void> dispose() async {
    await _playing.close();
    await _position.close();
    await _duration.close();
    await _completed.close();
    await _gaplessAdvance.close();
    await _audioDevices.close();
  }
}

void main() {
  group('MetadataFallbackResolver', () {
    test('разбирает "Исполнитель - Трек" и корень папки как "Без альбома"', () {
      const entry = ScannedAudioEntry(
        sourceUri: r'C:\Music\Кино - Группа крови.mp3',
        fileName: 'Кино - Группа крови.mp3',
        parentFolderName: '',
        isRootLevel: true,
        sizeBytes: 1024,
        modifiedMs: 1000,
      );

      final resolved = MetadataFallbackResolver.resolve(entry: entry);
      expect(resolved.artist, 'Кино');
      expect(resolved.title, 'Группа крови');
      expect(resolved.album, 'Без альбома');
      expect(resolved.albumKey, MetadataFallbackResolver.noAlbumKey);
    });

    test('использует имя родительской папки, если тег Album отсутствует', () {
      const entry = ScannedAudioEntry(
        sourceUri: r'C:\Music\Звезда по имени Солнце\01. Пачка сигарет.mp3',
        fileName: '01. Пачка сигарет.mp3',
        parentFolderName: 'Звезда по имени Солнце',
        isRootLevel: false,
        sizeBytes: 2048,
        modifiedMs: 2000,
      );

      final resolved = MetadataFallbackResolver.resolve(
        entry: entry,
        tagTitle: 'Пачка сигарет',
        tagArtist: 'Кино',
      );
      expect(resolved.title, 'Пачка сигарет');
      expect(resolved.artist, 'Кино');
      expect(resolved.album, 'Звезда по имени Солнце');
    });
  });

  group('Formatters и PlaybackRepeatMode', () {
    test('корректно склоняет счётчик треков', () {
      expect(formatTrackCount(1), '1 трек');
      expect(formatTrackCount(2), '2 трека');
      expect(formatTrackCount(5), '5 треков');
      expect(formatTrackCount(11), '11 треков');
      expect(formatTrackCount(21), '21 трек');
    });

    test('форматирует длительность', () {
      expect(formatDurationMs(65000), '1:05');
      expect(formatDurationMs(3661000), '1:01:01');
    });

    test('переключает режимы повтора по кругу', () {
      expect(PlaybackRepeatMode.off.next(), PlaybackRepeatMode.all);
      expect(PlaybackRepeatMode.all.next(), PlaybackRepeatMode.one);
      expect(PlaybackRepeatMode.one.next(), PlaybackRepeatMode.off);
    });

    test('сортирует латиницу A–Z раньше кириллицы А–Я (включая Ё)', () {
      final items = ['50 Cent', 'Агата', 'Zebra', 'Ёжик', 'AC/DC', 'Ель', 'Жук']
        ..sort(compareLatinThenCyrillic);
      expect(items, [
        'AC/DC',
        'Zebra',
        'Агата',
        'Ель',
        'Ёжик',
        'Жук',
        '50 Cent',
      ]);
    });

    test('сортирует альбомы по исполнителю и по названию (EN -> RU)', () {
      const albums = [
        Album(
          key: '1',
          title: 'Яблоко',
          artist: 'Linkin Park',
          trackCount: 3,
          folderUri: 'f',
        ),
        Album(
          key: '2',
          title: 'Alpha',
          artist: 'Кино',
          trackCount: 5,
          folderUri: 'f',
        ),
        Album(
          key: '3',
          title: 'Белый день',
          artist: 'Агата Кристи',
          trackCount: 2,
          folderUri: 'f',
        ),
      ];

      final byArtist = MetadataFallbackResolver.sortAlbums(
        albums,
        AlbumSortOrder.artist,
      );
      expect(byArtist.map((a) => a.artist), [
        'Linkin Park',
        'Агата Кристи',
        'Кино',
      ]);

      final byTitle = MetadataFallbackResolver.sortAlbums(
        albums,
        AlbumSortOrder.title,
      );
      expect(byTitle.map((a) => a.title), [
        'Alpha',
        'Белый день',
        'Яблоко',
      ]);
    });
  });

  testWidgets('Переключение сортировки альбомов и запуск трека из списка', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final prefs = await SharedPreferences.getInstance();

    const sampleTracks = [
      Track(
        id: 1,
        title: 'Спокойная ночь',
        artist: 'Кино',
        album: 'Alpha',
        albumKey: 'album:alpha',
        sourceUri: 'sample://1.mp3',
        folderUri: 'sample://root',
        parentFolderName: 'Alpha',
        durationMs: 360000,
        addedAtEpochMs: 1000,
        fileSizeBytes: 5000,
        lastModifiedMs: 1000,
      ),
      Track(
        id: 2,
        title: 'Numb',
        artist: 'Linkin Park',
        album: 'Яблоко',
        albumKey: 'album:яблоко',
        sourceUri: 'sample://2.mp3',
        folderUri: 'sample://root',
        parentFolderName: 'Яблоко',
        durationMs: 185000,
        addedAtEpochMs: 2000,
        fileSizeBytes: 4000,
        lastModifiedMs: 1000,
      ),
    ];

    tester.view.physicalSize = const Size(412, 915);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(sampleTracks)),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(_FakePlaybackBackend()),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
        child: const PyureApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('По исполнителю'), findsOneWidget);
    expect(find.text('По названию'), findsOneWidget);

    // По умолчанию сортировка по исполнителю: Linkin Park («Яблоко») слева от Кино («Alpha»).
    expect(
      tester.getTopLeft(find.text('Яблоко')).dx,
      lessThan(tester.getTopLeft(find.text('Alpha')).dx),
    );

    await tester.tap(find.text('По названию'));
    await tester.pumpAndSettle();

    // После переключения по названию: «Alpha» слева от «Яблоко».
    expect(
      tester.getTopLeft(find.text('Alpha')).dx,
      lessThan(tester.getTopLeft(find.text('Яблоко')).dx),
    );

    // Открытие альбома и выход назад по клавише Escape.
    await tester.tap(find.text('Яблоко'));
    await tester.pumpAndSettle();
    expect(find.text('Numb'), findsOneWidget);
    expect(find.text('Перемешать'), findsNothing);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('По исполнителю'), findsOneWidget);

    await tester.tap(
      find.descendant(
        of: find.byType(NavigationBar),
        matching: find.text('Треки'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Перемешать'), findsNothing);
    expect(find.text('Спокойная ночь'), findsOneWidget);
    await tester.tap(find.text('Спокойная ночь'));
    await tester.pumpAndSettle();

    expect(find.text('Спокойная ночь'), findsWidgets);

    // Открываем полноэкранный плеер по тапу на мини-плеер и переходим на альбом.
    await tester.tap(find.text('Спокойная ночь').last);
    await tester.pumpAndSettle();
    expect(find.text('СЕЙЧАС ИГРАЕТ'), findsOneWidget);
    expect(find.byTooltip('На альбом'), findsOneWidget);

    await tester.tap(find.byTooltip('На альбом'));
    await tester.pumpAndSettle();
    expect(find.text('СЕЙЧАС ИГРАЕТ'), findsNothing);
    expect(find.text('Слушать'), findsOneWidget);
    expect(find.text('Alpha'), findsWidgets);

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.text('Слушать'), findsNothing);

    // На мобильном устройстве системный возврат с вкладки «Треки» возвращает на «Альбомы».
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('Альбомы'), findsWidgets);
    expect(find.text('По исполнителю'), findsOneWidget);
  });

  testWidgets('Десктопная раскладка показывает Pyure и боковую панель', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final prefs = await SharedPreferences.getInstance();

    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(const [])),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(_FakePlaybackBackend()),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
        child: const PyureApp(),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.text('Pyure'), findsOneWidget);
  });

  testWidgets('На мобильном экране альбомы идут по 3 в ряд без счётчика треков', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final prefs = await SharedPreferences.getInstance();

    final fourAlbumTracks = [
      for (var i = 1; i <= 4; i++)
        Track(
          id: i,
          title: 'Track $i',
          artist: 'Artist A',
          album: 'Album $i',
          albumKey: 'album:$i',
          sourceUri: 'sample://album_$i.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album $i',
          durationMs: 180000,
          addedAtEpochMs: 1000 + i,
          fileSizeBytes: 3000,
          lastModifiedMs: 1000,
        ),
    ];

    tester.view.physicalSize = const Size(360, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(
            _FakeAppDatabase(fourAlbumTracks),
          ),
          musicStorageSourceProvider.overrideWithValue(
            _FakeMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(
            _FakePlaybackBackend(),
          ),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
        child: const PyureApp(),
      ),
    );
    await tester.pumpAndSettle();

    final y1 = tester.getTopLeft(find.text('Album 1')).dy;
    final y3 = tester.getTopLeft(find.text('Album 3')).dy;
    final y4 = tester.getTopLeft(find.text('Album 4')).dy;

    expect(y3, equals(y1));
    expect(y4, greaterThan(y1));
    expect(find.text('1 трек'), findsNothing);
  });

  testWidgets(
    'Кнопка паузы в NowPlayingSheet показывает паузу сразу после старта трека и срабатывает с первого нажатия',
    (tester) async {
      final sampleTracks = [
        const Track(
          id: 1,
          title: 'Numb',
          artist: 'Linkin Park',
          album: 'Meteora',
          albumKey: 'lp:meteora',
          sourceUri: 'sample://lp_numb.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Meteora',
          durationMs: 185000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 5000,
          lastModifiedMs: 1000,
        ),
        const Track(
          id: 2,
          title: 'Faint',
          artist: 'Linkin Park',
          album: 'Meteora',
          albumKey: 'lp:meteora',
          sourceUri: 'sample://lp_faint.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Meteora',
          durationMs: 162000,
          addedAtEpochMs: 1001,
          fileSizeBytes: 4800,
          lastModifiedMs: 1001,
        ),
      ];

      // Восстанавливаем прошлый трек (при старте open(..., play: false)).
      SharedPreferences.setMockInitialValues({
        'app_language': 'ru',
        'last_track_id': 2,
        'last_track_uri': 'sample://lp_faint.mp3',
      });
      final prefs = await SharedPreferences.getInstance();
      final fakeBackend = _FakePlaybackBackend();
      addTearDown(fakeBackend.dispose);

      tester.view.physicalSize = const Size(412, 915);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
            appDatabaseProvider.overrideWithValue(
              _FakeAppDatabase(sampleTracks),
            ),
            musicStorageSourceProvider.overrideWithValue(
              _FakeMusicStorageSource(),
            ),
            audioPlaybackBackendProvider.overrideWithValue(fakeBackend),
            systemMediaBridgeProvider.overrideWithValue(
              NoopSystemMediaBridge(),
            ),
          ],
          child: const PyureApp(),
        ),
      );
      await tester.pumpAndSettle();

      // Заходим в альбом и включаем первый трек.
      await tester.tap(find.text('Meteora'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Numb'));
      await tester.pumpAndSettle();

      // Открываем экран трека (NowPlayingSheet) по тапу на мини-плеер.
      await tester.tap(find.text('Numb').last);
      await tester.pumpAndSettle();
      expect(find.text('СЕЙЧАС ИГРАЕТ'), findsOneWidget);

      // Кнопка сразу должна показывать "Пауза", а не "Воспроизвести".
      final pauseBtnInSheet = find.descendant(
        of: find.byType(NowPlayingSheet),
        matching: find.byTooltip('Пауза'),
      );
      expect(pauseBtnInSheet, findsOneWidget);

      final pauseBefore = fakeBackend.pauseCalls;
      await tester.tap(pauseBtnInSheet);
      await tester.pumpAndSettle();

      // Пауза должна сработать с первого же нажатия (pause() ровно +1 раз).
      expect(fakeBackend.pauseCalls, pauseBefore + 1);
      expect(fakeBackend.currentPlaying, isFalse);
      expect(
        find.descendant(
          of: find.byType(NowPlayingSheet),
          matching: find.byTooltip('Воспроизвести'),
        ),
        findsOneWidget,
      );
    },
  );

  test('Пересчёт длительности CBR MP3 по префиксу сохраняет точное время', () {
    // 60 КБ ID3v2 + 20 КБ аудио в 80 КБ префиксе = 500 мс при 320 kbps,
    // а полный файл имеет 10 060 000 байт (ровно 250 секунд = 250 000 мс).
    final estimated = LibraryScannerService.estimatePartialCbrDurationMs(
      prefixDurationMs: 500,
      prefixLengthBytes: 80000,
      fullFileSizeBytes: 10060000,
      bitrateBps: 320000,
    );
    expect(estimated, 250000);
  });

  testWidgets('ArtworkBox показывает заглушку при отсутствующем файле обложки', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: PyureTheme.dark(),
        home: const Scaffold(
          body: Center(
            child: ArtworkBox(
              artworkPath: r'C:\nonexistent_pyure_art\missing.jpg',
              size: 120,
            ),
          ),
        ),
      ),
    );
    for (
      var i = 0;
      i < 20 && find.byIcon(Icons.music_note_rounded).evaluate().isEmpty;
      i++
    ) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 25)),
      );
      await tester.pump();
    }
    expect(find.byIcon(Icons.music_note_rounded), findsOneWidget);
  });

  testWidgets('ArtworkBox декодирует существующий локальный PNG в RawImage', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('pyure_art_test_');
    try {
      final pngFile = File('${tempDir.path}${Platform.pathSeparator}cover.png');
      // Минимальный валидный 1x1 RGBA PNG (рассчитано с корректными zlib/CRC).
      pngFile.writeAsBytesSync(const <int>[
        0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
        0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
        0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
        0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
        0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
        0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
        0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99,
        0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
        0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
      ]);

      await tester.pumpWidget(
        MaterialApp(
          theme: PyureTheme.dark(),
          home: Scaffold(
            body: Center(
              child: ArtworkBox(
                artworkPath: pngFile.path,
                size: 120,
              ),
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 20 && find.byType(RawImage).evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(find.byType(RawImage), findsOneWidget);
      expect(find.byIcon(Icons.music_note_rounded), findsNothing);
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('AndroidBackgroundScanGuard отправляет команды start/update/stop по каналу', () async {
    const channel = MethodChannel('com.pyure.player/background_scan_test');
    final recordedCalls = <MethodCall>[];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, (call) async {
      recordedCalls.add(call);
      return null;
    });

    try {
      final guard = AndroidBackgroundScanGuard(channel: channel);
      await guard.startScan(folderName: 'Music');
      await guard.updateProgress(
        processed: 120,
        total: 3773,
        fileName: 'track.mp3',
      );
      await guard.stopScan();
      await guard.updateProgress(
        processed: 121,
        total: 3773,
        fileName: 'ignored_after_stop.mp3',
      );

      expect(recordedCalls.map((c) => c.method).toList(), [
        'startScan',
        'updateScanProgress',
        'stopScan',
      ]);
      expect(recordedCalls[0].arguments, {'folderName': 'Music'});
      expect(recordedCalls[1].arguments, {
        'processed': 120,
        'total': 3773,
        'fileName': 'track.mp3',
      });
    } finally {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
    }
  });

  test('LibraryNotifier запускает и останавливает BackgroundScanGuard даже при ошибке', () async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final sp = await SharedPreferences.getInstance();
    final prefs = AppPreferences(sp);
    const folder = MusicFolderRef(
      uri: r'C:\Music',
      displayName: 'Music',
      isSafTree: false,
    );
    await prefs.setSelectedFolder(folder);

    final guard = _SpyBackgroundScanGuard();
    var shouldThrow = false;
    final scanner = _FakeLibraryScannerService(
      storageSource: _FakeMusicStorageSource(),
      database: _FakeAppDatabase(const []),
      onScan: (onProgress) async {
        onProgress(
          const ScanProgress(
            totalFound: 2,
            processed: 1,
            currentFileName: '01.mp3',
          ),
        );
        if (shouldThrow) {
          throw StateError('Simulated SAF error');
        }
        onProgress(
          const ScanProgress(
            totalFound: 2,
            processed: 2,
            currentFileName: '02.mp3',
          ),
        );
      },
    );

    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(prefs),
        appDatabaseProvider.overrideWithValue(_FakeAppDatabase(const [])),
        musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
        libraryScannerProvider.overrideWithValue(scanner),
        backgroundScanGuardProvider.overrideWithValue(guard),
      ],
    );
    addTearDown(container.dispose);

    await container.read(libraryProvider.notifier).rescanLibrary();
    expect(guard.events.first, 'start:Music');
    expect(guard.events.last, 'stop');
    expect(guard.updateCount, greaterThanOrEqualTo(1));

    guard.events.clear();
    shouldThrow = true;
    await container.read(libraryProvider.notifier).rescanLibrary();
    expect(guard.events, containsAllInOrder(['start:Music', 'stop']));
    expect(container.read(libraryProvider).isScanning, isFalse);
  });

  test('ArtworkBox.resolveCacheWidth разделяет ключи сетки и детального экрана', () {
    expect(ArtworkBox.resolveCacheWidth(null), 256);
    expect(ArtworkBox.resolveCacheWidth(46), 128);
    expect(ArtworkBox.resolveCacheWidth(180), 360);
    expect(ArtworkBox.resolveCacheWidth(200), 400);
    expect(ArtworkBox.resolveCacheWidth(320), 512);
  });

  testWidgets('ArtworkBox корректно декодирует 10+ разных обложек через очередь', (
    tester,
  ) async {
    final tempDir = Directory.systemTemp.createTempSync('pyure_queue_art_');
    const pngBytes = <int>[
      0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
      0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
      0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
      0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
      0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41,
      0x54, 0x78, 0x9C, 0x63, 0xF8, 0xCF, 0xC0, 0xF0,
      0x1F, 0x00, 0x05, 0x00, 0x01, 0xFF, 0x89, 0x99,
      0x3D, 0x1D, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45,
      0x4E, 0x44, 0xAE, 0x42, 0x60, 0x82,
    ];
    try {
      final paths = <String>[];
      for (var i = 0; i < 12; i++) {
        final f = File('${tempDir.path}${Platform.pathSeparator}c_$i.png');
        f.writeAsBytesSync(pngBytes);
        paths.add(f.path);
      }

      await tester.pumpWidget(
        MaterialApp(
          theme: PyureTheme.dark(),
          home: Scaffold(
            body: Wrap(
              children: [
                for (final path in paths)
                  ArtworkBox(artworkPath: path, size: 80),
              ],
            ),
          ),
        ),
      );
      for (
        var i = 0;
        i < 30 && find.byType(RawImage).evaluate().length < 12;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 25)),
        );
        await tester.pump();
      }
      expect(find.byType(RawImage), findsNWidgets(12));
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('SemVer корректно сравнивает версии релизов Pyure', () {
    expect(SemVer.tryParse(kCurrentAppVersion)?.normalized, '2.5.0');
    expect(SemVer.isNewer('v0.2.1', '0.2.0'), isTrue);
    expect(SemVer.isNewer('0.2.1', '0.2.0+13'), isTrue);
    expect(SemVer.isNewer('0.10.0', '0.2.0'), isTrue);
    expect(SemVer.isNewer('0.2.0+13', '0.2.0'), isFalse);
    expect(SemVer.isNewer('0.2.0-rc.1', '0.2.0'), isFalse);
    expect(SemVer.isNewer('0.1.9', '0.2.0'), isFalse);
  });

  test('selectReleaseAsset выбирает правильный бинарник для каждой ОС', () {
    final draft = AppReleaseInfo.fromGitHubJson({
      'tag_name': 'v0.1.6',
      'draft': true,
      'assets': <dynamic>[],
    });
    expect(draft, isNull);

    final release = AppReleaseInfo.fromGitHubJson({
      'tag_name': 'v0.1.6',
      'html_url': 'https://github.com/mopspashka/Pyure/releases/tag/v0.1.6',
      'body': 'Список изменений',
      'assets': [
        {
          'name': 'Pyure-0.1.6-android.apk',
          'browser_download_url': 'https://example.com/android.apk',
          'size': 30000000,
        },
        {
          'name': 'Pyure-0.1.6-windows-x64-setup.exe',
          'browser_download_url': 'https://example.com/setup.exe',
          'size': 18000000,
        },
        {
          'name': 'Pyure-0.1.6-linux-x64.deb',
          'browser_download_url': 'https://example.com/app.deb',
          'size': 19000000,
        },
        {
          'name': 'Pyure-0.1.6-linux-x64.rpm',
          'browser_download_url': 'https://example.com/app.rpm',
          'size': 19500000,
        },
        {
          'name': 'Pyure-0.1.6-linux-x64.pkg.tar.zst',
          'browser_download_url': 'https://example.com/app.pkg.tar.zst',
          'size': 18500000,
        },
        {
          'name': 'Pyure-0.1.6-linux-x64.tar.gz',
          'browser_download_url': 'https://example.com/app.tar.gz',
          'size': 18200000,
        },
      ],
    });
    expect(release, isNotNull);
    expect(
      selectReleaseAsset(release!, AppUpdateTargetPlatform.android)?.name,
      'Pyure-0.1.6-android.apk',
    );
    final withFdroid = AppReleaseInfo.fromGitHubJson({
      'tag_name': 'v0.2.1',
      'html_url': 'https://github.com/mopspashka/Pyure/releases/tag/v0.2.1',
      'assets': [
        {
          'name': 'Pyure-0.2.1-android-fdroid-arm64-v8a.apk',
          'browser_download_url': 'https://example.com/fdroid-arm64.apk',
          'size': 15000000,
        },
        {
          'name': 'Pyure-0.2.1-android-fdroid.apk',
          'browser_download_url': 'https://example.com/fdroid.apk',
          'size': 38000000,
        },
        {
          'name': 'Pyure-0.2.1-android.apk',
          'browser_download_url': 'https://example.com/standard.apk',
          'size': 39000000,
        },
      ],
    });
    expect(
      selectReleaseAsset(withFdroid!, AppUpdateTargetPlatform.android)?.name,
      'Pyure-0.2.1-android.apk',
    );
    expect(
      selectReleaseAsset(release, AppUpdateTargetPlatform.windows)?.name,
      'Pyure-0.1.6-windows-x64-setup.exe',
    );
    expect(
      selectReleaseAsset(
        release,
        AppUpdateTargetPlatform.linux,
        linuxOsId: 'ubuntu debian',
      )?.name,
      'Pyure-0.1.6-linux-x64.deb',
    );
    expect(
      selectReleaseAsset(
        release,
        AppUpdateTargetPlatform.linux,
        linuxOsId: 'fedora',
      )?.name,
      'Pyure-0.1.6-linux-x64.rpm',
    );
    expect(
      selectReleaseAsset(
        release,
        AppUpdateTargetPlatform.linux,
        linuxOsId: 'arch',
      )?.name,
      'Pyure-0.1.6-linux-x64.pkg.tar.zst',
    );
  });

  test('AppUpdaterService.downloadAsset качает файл с прогрессом и чистит старые файлы', () async {
    await HttpOverrides.runWithHttpOverrides(() async {
      final payload = List<int>.generate(1150 * 1024, (i) => i & 0xFF);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((req) {
        req.response.contentLength = payload.length;
        req.response.add(payload);
        req.response.close();
      });
      final tempDir = Directory.systemTemp.createTempSync('pyure_upd_dl_');
      try {
        final oldFile = File(
          '${tempDir.path}${Platform.pathSeparator}Pyure-0.1.4-windows-x64-setup.exe',
        );
        oldFile.writeAsBytesSync(const [1, 2, 3]);

        final service = AppUpdaterService();
        final asset = AppReleaseAsset(
          name: 'Pyure-0.1.6-windows-x64-setup.exe',
          downloadUrl:
              'http://127.0.0.1:${server.port}/Pyure-0.1.6-windows-x64-setup.exe',
          sizeBytes: payload.length,
        );
        final progresses = <int>[];
        final file = await service.downloadAsset(
          asset: asset,
          targetDir: tempDir,
          handle: UpdateDownloadHandle(),
          onProgress: (received, total) => progresses.add(received),
        );
        expect(file.existsSync(), isTrue);
        expect(file.lengthSync(), payload.length);
        expect(oldFile.existsSync(), isFalse);
        expect(progresses.last, payload.length);
      } finally {
        await server.close(force: true);
        tempDir.deleteSync(recursive: true);
      }
    }, _RealHttpOverrides());
  });

  test('UpdateNotifier корректно обрабатывает проверку, запрос разрешения и установку', () async {
    final fakeDir = Directory.systemTemp.createTempSync('pyure_upd_state_');
    try {
      final fakeService = _FakeAppUpdaterService(
        targetDir: fakeDir,
        targetPlatform: AppUpdateTargetPlatform.android,
      );
      final container = ProviderContainer(
        overrides: [appUpdaterServiceProvider.overrideWithValue(fakeService)],
      );
      addTearDown(container.dispose);

      // Тихая ошибка при запуске не показывает ошибку.
      fakeService.throwOnFetch = true;
      await container.read(updateProvider.notifier).checkForUpdates(silent: true);
      expect(container.read(updateProvider).phase, AppUpdatePhase.idle);
      expect(container.read(updateProvider).errorMessage, isNull);

      // Явная проверка показывает ошибку.
      await container.read(updateProvider.notifier).checkForUpdates(silent: false);
      expect(container.read(updateProvider).phase, AppUpdatePhase.error);
      expect(container.read(updateProvider).errorMessage, isNotNull);

      // Актуальная версия -> upToDate.
      fakeService.throwOnFetch = false;
      fakeService.remoteTag = 'v0.1.5';
      await container.read(updateProvider.notifier).checkForUpdates(silent: false);
      expect(container.read(updateProvider).phase, AppUpdatePhase.upToDate);

      // Новая версия 0.1.6 -> available -> download -> needsPermission -> started.
      fakeService.remoteTag = 'v0.1.6';
      await container.read(updateProvider.notifier).checkForUpdates(silent: true);
      expect(container.read(updateProvider).phase, AppUpdatePhase.available);
      expect(container.read(updateProvider).targetAsset?.name, 'Pyure-0.1.6-android.apk');

      fakeService.nextAndroidInstallResult = AndroidInstallResult.needsPermission;
      await container.read(updateProvider.notifier).startDownloadAndInstall();
      expect(
        container.read(updateProvider).phase,
        AppUpdatePhase.awaitingInstallPermission,
      );

      fakeService.nextAndroidInstallResult = AndroidInstallResult.started;
      await container.read(updateProvider.notifier).installDownloaded();
      expect(container.read(updateProvider).phase, AppUpdatePhase.downloaded);
      expect(fakeService.installedApkPaths.length, 2);
    } finally {
      fakeDir.deleteSync(recursive: true);
    }
  });

  test('audio_formats распознаёт популярные и Hi-Fi DAP кодеки на всех платформах', () {
    for (final name in const [
      'track.mp3',
      'lossless.FLAC',
      'apple.m4a',
      'book.m4b',
      'stream.aac',
      'studio.alac',
      'vorbis.ogg',
      'modern.opus',
      'pcm.wav',
      'mac.aiff',
      'legacy.wma',
      'monkey.ape',
      'pack.wv',
      'muse.mpc',
      'trueaudio.tta',
      'sacd.dsf',
      'sacd2.dff',
      'matroska.mka',
    ]) {
      expect(isSupportedAudioFileName(name), isTrue, reason: name);
    }
    expect(isSupportedAudioFileName('._hidden.flac'), isFalse);
    expect(isSupportedAudioFileName('cover.jpg'), isFalse);
    expect(isRemoteHttpSource('https://api.audius.co/v1/tracks/1/stream'), isTrue);
    expect(isRemoteHttpSource(r'C:\Music\track.flac'), isFalse);
    expect(
      resolveAudioExtension(
        'content://com.android.externalstorage/document/primary%3AMusic%2F01.dsf',
      ),
      '.dsf',
    );
  });

  test('readDsfMetadataSync читает длительность и ID3v2-теги из DSD (.dsf)', () {
    final tempDir = Directory.systemTemp.createTempSync('pyure_dsf_test_');
    try {
      final dsfFile = File('${tempDir.path}${Platform.pathSeparator}test.dsf');
      // Build ID3v2.3 frames: TIT2, TPE1, TALB, TRCK.
      Uint8List textFrame(String id, String text) {
        final strBytes = utf8.encode(text);
        final payloadLen = 1 + strBytes.length;
        final b = BytesBuilder();
        b.add(ascii.encode(id));
        b.add([
          (payloadLen >> 24) & 0xFF,
          (payloadLen >> 16) & 0xFF,
          (payloadLen >> 8) & 0xFF,
          payloadLen & 0xFF,
        ]);
        b.add(const [0, 0, 3]); // flags + UTF-8
        b.add(strBytes);
        return b.toBytes();
      }

      final frames = BytesBuilder()
        ..add(textFrame('TIT2', 'DSD Track'))
        ..add(textFrame('TPE1', 'HiRes Artist'))
        ..add(textFrame('TALB', 'SACD Master'))
        ..add(textFrame('TRCK', '3/10'));
      final frameBytes = frames.toBytes();
      final tagSize = frameBytes.length;
      final id3 = BytesBuilder()
        ..add(ascii.encode('ID3'))
        ..add(const [3, 0, 0]) // v2.3
        ..add([
          (tagSize >> 21) & 0x7F,
          (tagSize >> 14) & 0x7F,
          (tagSize >> 7) & 0x7F,
          tagSize & 0x7F,
        ])
        ..add(frameBytes);

      const audioStart = 92;
      const sampleRate = 2822400; // DSD64
      const sampleCount = sampleRate * 5; // 5 seconds = 5000 ms
      final header = Uint8List(audioStart);
      final bd = ByteData.sublistView(header);
      // 'DSD ' + chunk size 28 + total size + metadata offset
      header.setAll(0, ascii.encode('DSD '));
      bd.setUint64(4, 28, Endian.little);
      const metadataOffset = audioStart + 16;
      bd.setUint64(20, metadataOffset, Endian.little);
      // 'fmt ' chunk at 28
      header.setAll(28, ascii.encode('fmt '));
      bd.setUint64(32, 52, Endian.little);
      bd.setUint32(52, sampleRate, Endian.little);
      bd.setUint64(60, sampleCount, Endian.little);

      final out = BytesBuilder()
        ..add(header)
        ..add(Uint8List(16)) // audio payload placeholder
        ..add(id3.toBytes());
      dsfFile.writeAsBytesSync(out.toBytes());

      final parsed = readDsfMetadataSync(dsfFile);
      expect(parsed, isNotNull);
      expect(parsed!.durationMs, 5000);
      expect(parsed.title, 'DSD Track');
      expect(parsed.artist, 'HiRes Artist');
      expect(parsed.album, 'SACD Master');
      expect(parsed.trackNumber, 3);
    } finally {
      tempDir.deleteSync(recursive: true);
    }
  });

  test('OnlineMusicService парсит Audius, Openverse CC и Internet Archive', () {
    expect(parseFlexibleDurationMs('235.57'), 235570);
    expect(parseFlexibleDurationMs('03:45'), 225000);

    final audius = OnlineMusicService.parseAudiusResponse({
      'data': [
        {
          'id': 'trk1',
          'title': 'Night Drive',
          'is_streamable': true,
          'duration': 185,
          'genre': 'Synthwave',
          'user': {'name': 'Indie Creator'},
          'artwork': {'480x480': 'https://cdn.example/art.jpg'},
        },
        {
          'id': 'trk2',
          'title': 'Blocked',
          'is_streamable': false,
          'duration': 100,
          'user': {'name': 'Nope'},
        },
      ],
    });
    expect(audius.length, 1);
    expect(audius.first.streamUrl, 'https://api.audius.co/v1/tracks/trk1/stream?app_name=Pyure');
    expect(audius.first.durationMs, 185000);
    expect(audius.first.artworkUrl, 'https://cdn.example/art.jpg');

    final openverse = OnlineMusicService.parseOpenverseResponse({
      'results': [
        {
          'id': 'ov1',
          'title': 'Jazz Breeze',
          'creator': 'CC Trio',
          'url': 'https://prod-1.storage.jamendo.com/?trackid=1&format=mp32',
          'duration': 210000,
          'license': 'by-sa',
          'thumbnail': 'https://api.openverse.org/v1/audio/ov1/thumb/',
          'audio_set': {'title': 'CC Sessions'},
        },
      ],
    });
    expect(openverse.length, 1);
    expect(openverse.first.album, 'CC Sessions');
    expect(openverse.first.licenseLabel, 'CC BY-SA');

    final archive = OnlineMusicService.parseArchiveItemMetadata(
      identifier: 'netlabel01',
      fallbackAlbum: 'Free Netlabel EP',
      fallbackArtist: 'Archive Artist',
      metadataJson: {
        'server': 'ia8001.us.archive.org',
        'dir': '/1/items/netlabel01',
        'files': [
          {'name': '01 Intro Track.flac', 'length': '02:30', 'title': 'Intro Track'},
          {'name': 'cover.jpg'},
        ],
      },
    );
    expect(archive.length, 1);
    expect(archive.first.durationMs, 150000);
    expect(archive.first.streamUrl, 'https://ia8001.us.archive.org/1/items/netlabel01/01%20Intro%20Track.flac');

    final wm = OnlineMusicService.parseWikimediaResponse({
      'query': {
        'pages': {
          '1': {
            'title': 'File:De-Bach.oga',
            'imageinfo': [
              {'url': 'https://upload.wikimedia.org/small.oga', 'size': 12000},
            ],
          },
          '2': {
            'title': 'File:J.S. Bach - Cello Suite No. 1.ogg',
            'imageinfo': [
              {'url': 'https://upload.wikimedia.org/bach.ogg', 'size': 2500000},
            ],
          },
        },
      },
    });
    expect(wm.length, 1);
    expect(wm.first.artist, 'J.S. Bach');
    expect(wm.first.title, 'Cello Suite No. 1');

    final radio = OnlineMusicService.parseRadioBrowserResponse([
      {
        'stationuuid': 's1',
        'name': 'HTTP Cleartext Radio',
        'url_resolved': 'http://insecure.example/stream',
      },
      {
        'stationuuid': 's2',
        'name': 'Heavy Metal Vault FM',
        'url_resolved': 'https://metal.example/stream',
        'tags': 'metal, thrash',
        'codec': 'MP3',
        'bitrate': 192,
        'favicon': 'https://metal.example/icon.png',
        'countrycode': 'DE',
      },
    ]);
    expect(radio.length, 1);
    expect(radio.first.isLiveStream, isTrue);
    expect(radio.first.toLibraryTrack().folderUri, 'online:radio');

    expect(
      OnlineMusicService.extractYouTubeVideoId(
        'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
      ),
      'dQw4w9WgXcQ',
    );
    expect(
      OnlineMusicService.extractYouTubeVideoId('https://youtu.be/dQw4w9WgXcQ'),
      'dQw4w9WgXcQ',
    );
    expect(
      OnlineMusicService.extractYouTubeVideoId('https://archive.org/1.mp3'),
      isNull,
    );
    final ytTopic = OnlineMusicService.parseYouTubeTitleArtist(
      rawTitle: 'Floods',
      rawAuthor: 'Pantera - Topic',
    );
    expect(ytTopic.artist, 'Pantera');
    expect(ytTopic.title, 'Floods');
    final ytDash = OnlineMusicService.parseYouTubeTitleArtist(
      rawTitle: 'Sarcófago - Nightmare',
      rawAuthor: 'Metal Archive',
    );
    expect(ytDash.artist, 'Sarcófago');
    expect(ytDash.title, 'Nightmare');
  });

  test('OnlineLibraryNotifier добавляет и удаляет онлайн-треки в БД без дублей', () async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final sp = await SharedPreferences.getInstance();
    final db = _FakeAppDatabase(const []);
    final container = ProviderContainer(
      overrides: [
        appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
        appDatabaseProvider.overrideWithValue(db),
      ],
    );
    addTearDown(container.dispose);

    const item = OnlineTrackResult(
      id: 'audius:42',
      platform: OnlineMusicPlatform.audius,
      title: 'Free Horizon',
      artist: 'Open Artist',
      album: 'Electronic',
      streamUrl: 'https://api.audius.co/v1/tracks/42/stream?app_name=Pyure',
      artworkUrl: 'https://cdn.example/42.jpg',
      durationMs: 190000,
    );

    final notifier = container.read(onlineLibraryProvider.notifier);
    await notifier.toggleOnlineResult(item);
    expect(container.read(onlineLibraryProvider).tracks.length, 1);
    expect(
      container.read(onlineLibraryProvider).containsUrl(item.streamUrl),
      isTrue,
    );

    // Повторный addTrack обновляет существующую запись вместо дубля.
    await notifier.addTrack(item.toLibraryTrack());
    expect(container.read(onlineLibraryProvider).tracks.length, 1);

    await notifier.removeTrack(item.streamUrl);
    expect(container.read(onlineLibraryProvider).tracks, isEmpty);
  });

  testWidgets('Поиск переключается на Онлайн и добавляет/удаляет треки во вкладку Онлайн', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({'app_language': 'ru'});
    final sp = await SharedPreferences.getInstance();
    final db = _FakeAppDatabase(const []);
    final fakeOnline = _FakeOnlineMusicService();
    final fakePlayback = _FakePlaybackBackend();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(db),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(fakePlayback),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
          onlineMusicServiceProvider.overrideWithValue(fakeOnline),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru'), Locale('en'), Locale('nb')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: PyureTheme.dark(),
          home: Scaffold(
            body: Consumer(
              builder: (context, ref, _) {
                final section = ref.watch(moreSectionProvider);
                return section == MoreSection.online
                    ? const OnlineTab()
                    : const SearchTab();
              },
            ),
          ),
        ),
      ),
    );

    final container = ProviderScope.containerOf(
      tester.element(find.byType(SearchTab)),
    );
    container.read(moreSectionProvider.notifier).open(MoreSection.search);
    await tester.pumpAndSettle();

    // Переключаемся на Онлайн-поиск и запускаем поиск.
    await tester.tap(find.text('Онлайн'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, 'synthwave');
    await tester.tap(find.byIcon(Icons.search_rounded).first);
    await tester.pumpAndSettle();

    expect(find.text('Midnight CC'), findsOneWidget);
    await tester.tap(find.text('Midnight CC'));
    await tester.pumpAndSettle();
    expect(
      fakePlayback.openCalls.any(
        (call) =>
            call.$1 == 'https://api.audius.co/v1/tracks/99/stream?app_name=Pyure' &&
            call.$2,
      ),
      isTrue,
    );

    await tester.tap(find.byIcon(Icons.add_circle_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);

    // Переключаемся во вкладку Онлайн и проверяем сохранённый трек и удаление.
    container.read(moreSectionProvider.notifier).open(MoreSection.online);
    await tester.pumpAndSettle();
    expect(find.text('Midnight CC'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.delete_outline_rounded).first);
    await tester.pumpAndSettle();
    expect(find.text('Онлайн-библиотека пока пуста'), findsOneWidget);
  });

  test('normalizeSearchText и matchesNormalizedSearch не зависят от регистра и ё/е', () {
    expect(normalizeSearchText('  SARCOFAGO  '), 'sarcofago');
    expect(normalizeSearchText('Sarcófago'), 'sarcofago');
    expect(normalizeSearchText('СВИДЕТЕЛЬСТВО О СМЕРТИ'), 'свидетельство о смерти');
    expect(normalizeSearchText('Ёжик'), 'ежик');

    expect(
      matchesNormalizedSearch(
        'Свидетельство О Смерти',
        normalizeSearchText('свидетельство смерти'),
      ),
      isTrue,
    );
    expect(
      matchesNormalizedSearch('Sarcófago', normalizeSearchText('SARCOFAGO')),
      isTrue,
    );
    expect(
      matchesNormalizedSearch('Ёжик в тумане', normalizeSearchText('ежик')),
      isTrue,
    );
  });

  test('Парсеры ccMixter, Funkwhale, HearThis и SomaFM обрабатывают ответы', () {
    final ccm = OnlineMusicService.parseCcMixterResponse([
      {
        'upload_id': 123,
        'upload_name': 'Neon Rain',
        'user_name': 'Remixer',
        'license_name': 'CC BY 3.0',
        'files': [
          {
            'download_url': 'https://ccmixter.org/content/remixer/track.mp3',
            'file_format_info': {'ps': '3:15'},
          },
        ],
      },
      {
        'upload_id': 124,
        'upload_name': 'Cleartext Rejected',
        'user_name': 'User',
        'files': [
          {'download_url': 'http://ccmixter.org/insecure.mp3'},
        ],
      },
    ]);
    expect(ccm.length, 1);
    expect(ccm.first.id, 'ccmixter:123');
    expect(ccm.first.durationMs, 195000);
    expect(ccm.first.licenseLabel, 'CC BY 3.0');

    final fw = OnlineMusicService.parseFunkwhaleResponse({
      'results': [
        {
          'id': 55,
          'title': 'Fediverse Drift',
          'listen_url': '/api/v1/listen/55/',
          'artist': {'name': 'Tanuki Artist'},
          'album': {
            'title': 'OpenPod',
            'cover': {
              'urls': {
                'medium_square_crop': 'https://tanukitunes.com/media/cover.jpg',
              },
            },
          },
          'uploads': [
            {'duration': 210},
          ],
        },
      ],
    });
    expect(fw.length, 1);
    expect(fw.first.streamUrl, 'https://tanukitunes.com/api/v1/listen/55/');
    expect(fw.first.artworkUrl, 'https://tanukitunes.com/media/cover.jpg');
    expect(fw.first.durationMs, 210000);

    expect(
      OnlineMusicService.parseHearThisResponse({
        'success': false,
        'message': 'limit reached',
      }),
      isEmpty,
    );
    final ht = OnlineMusicService.parseHearThisResponse([
      {
        'id': 88,
        'title': 'Underground Mix',
        'stream_url': 'https://hearthis.at/artist/mix/stream/',
        'user': {'username': 'DJ Test'},
        'genre': 'Techno',
        'duration': '120',
        'artwork_url': 'https://hearthis.at/art.jpg',
        'license': 'cc-by',
      },
    ]);
    expect(ht.length, 1);
    expect(ht.first.artist, 'DJ Test');
    expect(ht.first.album, 'Techno');
    expect(ht.first.durationMs, 120000);
    expect(ht.first.licenseLabel, 'CC-BY');

    final soma = OnlineMusicService.parseSomaFmChannels(
      const [
        {
          'id': 'groovesalad',
          'title': 'Groove Salad',
          'genre': 'ambient downtempo',
          'description': 'A nicely chilled plate',
          'dj': 'Rusty Hodge',
          'largeimage': 'https://api.somafm.com/img3/groovesalad-400.png',
        },
        {
          'id': 'metal',
          'title': 'Metal Detector',
          'genre': 'metal doom',
          'description': 'Heavy riffs',
          'dj': 'SomaFM',
          'image': 'https://api.somafm.com/img/metal120.png',
        },
      ],
      query: 'GROOVE',
    );
    expect(soma.length, 1);
    expect(soma.first.isLiveStream, isTrue);
    expect(soma.first.streamUrl, 'https://ice2.somafm.com/groovesalad-128-mp3');
  });

  testWidgets(
    'SearchTab фильтрует кнопками По исполнителю и По названию без учёта регистра',
    (tester) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      const tracks = [
        Track(
          id: 1,
          title: 'Nightmare',
          artist: 'Sarcófago',
          album: 'I.N.R.I.',
          albumKey: 'album:inri',
          sourceUri: 'sample://1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Sarcofago',
          durationMs: 360000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 5000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Sarcofago Anthem',
          artist: 'Nocturnal',
          album: 'Sarcofago Tribute',
          albumKey: 'album:tribute',
          sourceUri: 'sample://2.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Nocturnal',
          durationMs: 240000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 4000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 3,
          title: 'Ёжик в тумане',
          artist: 'Свидетельство О Смерти',
          album: 'Петля',
          albumKey: 'album:petlya',
          sourceUri: 'sample://3.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Петля',
          durationMs: 180000,
          addedAtEpochMs: 3000,
          fileSizeBytes: 3000,
          lastModifiedMs: 1000,
        ),
      ];

      final db = _FakeAppDatabase(tracks);
      final fakeOnline = _FakeOnlineMusicService();

      tester.view.physicalSize = const Size(800, 900);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
            appDatabaseProvider.overrideWithValue(db),
            musicStorageSourceProvider.overrideWithValue(
              _FakeMusicStorageSource(),
            ),
            audioPlaybackBackendProvider.overrideWithValue(
              _FakePlaybackBackend(),
            ),
            systemMediaBridgeProvider.overrideWithValue(
              NoopSystemMediaBridge(),
            ),
            onlineMusicServiceProvider.overrideWithValue(fakeOnline),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru'), Locale('en'), Locale('nb')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: PyureTheme.dark(),
            home: const Scaffold(body: SearchTab()),
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Поиск в верхнем регистре по всем полям: находит оба альбома/трека.
      await tester.enterText(find.byType(TextField).first, 'SARCOFAGO');
      await tester.pumpAndSettle();
      expect(find.text('Nightmare'), findsOneWidget);
      expect(find.text('Sarcofago Anthem'), findsOneWidget);
      expect(find.text('I.N.R.I.'), findsOneWidget);
      expect(find.text('Sarcofago Tribute'), findsOneWidget);

      // Кнопка «По исполнителю»: остаётся только трек/альбом артиста Sarcófago.
      await tester.tap(find.text('По исполнителю'));
      await tester.pumpAndSettle();
      expect(find.text('Nightmare'), findsOneWidget);
      expect(find.text('I.N.R.I.'), findsOneWidget);
      expect(find.text('Sarcofago Anthem'), findsNothing);
      expect(find.text('Sarcofago Tribute'), findsNothing);

      // Кнопка «По названию»: остаются только альбом и трек с Sarcofago в названии.
      await tester.tap(find.text('По названию'));
      await tester.pumpAndSettle();
      expect(find.text('Sarcofago Anthem'), findsOneWidget);
      expect(find.text('Sarcofago Tribute'), findsOneWidget);
      expect(find.text('Nightmare'), findsNothing);
      expect(find.text('I.N.R.I.'), findsNothing);

      // Повторное нажатие сбрасывает фильтр на общий поиск + проверка ё/е и кириллицы.
      await tester.tap(find.text('По названию'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'ежик');
      await tester.pumpAndSettle();
      expect(find.text('Ёжик в тумане'), findsOneWidget);

      // В Онлайн-поиске кнопка передаёт SearchByMode в сервис.
      await tester.tap(find.text('Онлайн'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).first, 'synthwave');
      await tester.tap(find.byIcon(Icons.search_rounded).first);
      await tester.pumpAndSettle();
      expect(fakeOnline.lastSearchBy, SearchByMode.all);

      await tester.tap(find.text('По исполнителю'));
      await tester.pumpAndSettle();
      expect(fakeOnline.lastSearchBy, SearchByMode.artist);
    },
  );

  test(
    'next() через колбэк гарнитуры с последнего трека включает первый при любом режиме повтора',
    () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      final backend = _FakePlaybackBackend();
      final mediaBridge = _RecordingSystemMediaBridge();

      const albumTracks = [
        Track(
          id: 1,
          title: 'First Song',
          artist: 'Band',
          album: 'Album One',
          albumKey: 'album:one',
          trackNumber: 1,
          sourceUri: 'sample://a1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album One',
          durationMs: 180000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 3000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Last Song',
          artist: 'Band',
          album: 'Album One',
          albumKey: 'album:one',
          trackNumber: 2,
          sourceUri: 'sample://a2.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album One',
          durationMs: 200000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 3200,
          lastModifiedMs: 1000,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(albumTracks)),
          musicStorageSourceProvider.overrideWithValue(
            _FakeMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(mediaBridge),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      await notifier.playQueue(
        albumTracks,
        initialIndex: 1,
        queueAlbumKey: 'album:one',
      );
      expect(container.read(playerProvider).currentTrack?.id, 2);

      // Повтор выключен: двойное нажатие наушников (onNext) с последнего трека включает 1-й трек.
      expect(container.read(playerProvider).repeatMode, PlaybackRepeatMode.off);
      await mediaBridge.boundCallbacks!.onNext();
      expect(container.read(playerProvider).currentIndex, 0);
      expect(container.read(playerProvider).currentTrack?.id, 1);

      // Повтор одного трека: ручной onNext идёт на 2-й, а с 2-го (последнего) снова на 1-й.
      await notifier.cycleRepeatMode(); // all
      await notifier.cycleRepeatMode(); // one
      expect(container.read(playerProvider).repeatMode, PlaybackRepeatMode.one);
      await mediaBridge.boundCallbacks!.onNext();
      expect(container.read(playerProvider).currentIndex, 1);
      await mediaBridge.boundCallbacks!.onNext();
      expect(container.read(playerProvider).currentIndex, 0);

      // Автозавершение при repeatMode == one повторяет текущий трек, а не перескакивает дальше.
      final seeksBefore = backend.seekCalls.length;
      backend.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).currentIndex, 0);
      expect(backend.seekCalls.length, greaterThan(seeksBefore));

      // Автозавершение на последнем треке при repeatMode == all переходит на первый, а при off — стоп.
      await notifier.playQueue(
        albumTracks,
        initialIndex: 1,
        queueAlbumKey: 'album:one',
      );
      await notifier.cycleRepeatMode(); // off
      expect(container.read(playerProvider).repeatMode, PlaybackRepeatMode.off);
      backend.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).isPlaying, isFalse);
      expect(container.read(playerProvider).currentIndex, 1);

      await notifier.cycleRepeatMode(); // all
      expect(container.read(playerProvider).repeatMode, PlaybackRepeatMode.all);
      backend.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).currentIndex, 0);
      expect(container.read(playerProvider).isPlaying, isTrue);
    },
  );

  test(
    'Снятие наушника на паузе (onPause / onBecomingNoisy + случайный onPlay) не запускает трек',
    () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      final backend = _FakePlaybackBackend();
      final mediaBridge = _RecordingSystemMediaBridge();

      const albumTracks = [
        Track(
          id: 1,
          title: 'Track One',
          artist: 'Artist',
          album: 'Album',
          albumKey: 'album:one',
          trackNumber: 1,
          sourceUri: 'sample://1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album',
          durationMs: 180000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 5000,
          lastModifiedMs: 1000,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(albumTracks)),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(mediaBridge),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      await notifier.playQueue(albumTracks, initialIndex: 0);
      expect(container.read(playerProvider).isPlaying, isTrue);

      // Ставим на паузу в UI.
      await notifier.togglePlayPause();
      expect(container.read(playerProvider).isPlaying, isFalse);

      // Наушник шлёт PAUSE при снятии — трек остаётся на паузе.
      await mediaBridge.boundCallbacks!.onPause();
      expect(container.read(playerProvider).isPlaying, isFalse);

      // При снятии/отключении (onBecomingNoisy) и мгновенном ложном onPlay — трек не включается.
      await mediaBridge.boundCallbacks!.onBecomingNoisy();
      await mediaBridge.boundCallbacks!.onPlay();
      expect(container.read(playerProvider).isPlaying, isFalse);
    },
  );

  test(
    'PlayerNotifier при перезапуске восстанавливает очередь альбома, а не случайные треки библиотеки',
    () async {
      const tracks = [
        Track(
          id: 10,
          title: 'A Track One',
          artist: 'Pantera',
          album: 'Cowboys',
          albumKey: 'album:cowboys',
          trackNumber: 1,
          sourceUri: 'sample://p1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Cowboys',
          durationMs: 210000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 4000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 11,
          title: 'B Unrelated Track',
          artist: 'Other Band',
          album: 'Random Album',
          albumKey: 'album:random',
          trackNumber: 1,
          sourceUri: 'sample://other.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Random Album',
          durationMs: 190000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 3800,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 12,
          title: 'Z Track Two',
          artist: 'Pantera',
          album: 'Cowboys',
          albumKey: 'album:cowboys',
          trackNumber: 2,
          sourceUri: 'sample://p2.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Cowboys',
          durationMs: 220000,
          addedAtEpochMs: 3000,
          fileSizeBytes: 4200,
          lastModifiedMs: 1000,
        ),
      ];

      // Эмулируем перезапуск приложения (включая старый формат без last_queue_mode) с повтором альбома.
      SharedPreferences.setMockInitialValues({
        'last_track_id': 10,
        'last_track_uri': 'sample://p1.mp3',
        'repeat_mode': 'all',
      });
      final sp = await SharedPreferences.getInstance();
      final backend = _FakePlaybackBackend();

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(tracks)),
          musicStorageSourceProvider.overrideWithValue(
            _FakeMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      // Ждём завершения асинхронного _initializeAndRestore.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final restored = container.read(playerProvider);
      expect(restored.queue.map((t) => t.id).toList(), [10, 12]);
      expect(restored.currentTrack?.id, 10);

      // Двойное нажатие на наушниках идёт на 2-й трек того же альбома, пропуская чужой 'album:random'.
      await notifier.next();
      expect(container.read(playerProvider).currentTrack?.id, 12);

      // С последнего трека возвращается на первый трек того же альбома.
      await notifier.next();
      expect(container.read(playerProvider).currentTrack?.id, 10);
    },
  );
}

class _SpyBackgroundScanGuard implements BackgroundScanGuard {
  final List<String> events = [];
  int updateCount = 0;

  @override
  Future<void> startScan({required String folderName}) async {
    events.add('start:$folderName');
  }

  @override
  Future<void> updateProgress({
    required int processed,
    required int total,
    required String fileName,
  }) async {
    updateCount++;
    events.add('update:$processed/$total');
  }

  @override
  Future<void> stopScan() async {
    events.add('stop');
  }
}

class _FakeLibraryScannerService extends LibraryScannerService {
  _FakeLibraryScannerService({
    required super.storageSource,
    required super.database,
    required this.onScan,
  });

  final Future<void> Function(void Function(ScanProgress progress) onProgress)
  onScan;

  @override
  Future<void> scanFolder(
    MusicFolderRef folder, {
    required void Function(ScanProgress progress) onProgress,
  }) => onScan(onProgress);
}

class _FakeAppUpdaterService extends AppUpdaterService {
  _FakeAppUpdaterService({
    required this.targetDir,
    required this.targetPlatform,
  });

  final Directory targetDir;
  final AppUpdateTargetPlatform targetPlatform;
  bool throwOnFetch = false;
  String remoteTag = 'v0.1.6';
  AndroidInstallResult nextAndroidInstallResult = AndroidInstallResult.started;
  final List<String> installedApkPaths = [];

  @override
  AppUpdateTargetPlatform get platform => targetPlatform;

  @override
  Future<({String version, String? androidCacheDir})> readInstalledAppInfo() async =>
      (version: '0.1.5', androidCacheDir: targetDir.path);

  @override
  Future<AppReleaseInfo?> fetchLatestRelease({
    String apiUrl = kGitHubLatestReleaseApi,
  }) async {
    if (throwOnFetch) {
      throw const SocketException('Offline');
    }
    return AppReleaseInfo(
      tagName: remoteTag,
      version: remoteTag.replaceFirst('v', ''),
      releaseUrl: kGitHubReleasesPageUrl,
      notes: 'Changelog',
      assets: const [
        AppReleaseAsset(
          name: 'Pyure-0.1.6-android.apk',
          downloadUrl: 'https://example.com/Pyure-0.1.6-android.apk',
          sizeBytes: 1500000,
        ),
        AppReleaseAsset(
          name: 'Pyure-0.1.6-windows-x64-setup.exe',
          downloadUrl: 'https://example.com/Pyure-0.1.6-windows-x64-setup.exe',
          sizeBytes: 1500000,
        ),
      ],
    );
  }

  @override
  Future<Directory> resolveUpdatesDirectory({String? androidCacheDir}) async =>
      targetDir;

  @override
  Future<File> downloadAsset({
    required AppReleaseAsset asset,
    required Directory targetDir,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required UpdateDownloadHandle handle,
    String? expectedSha256,
  }) async {
    onProgress(500000, 1500000);
    final file = File('${targetDir.path}${Platform.pathSeparator}${asset.name}');
    await file.writeAsBytes(List<int>.filled(1024, 1));
    onProgress(1500000, 1500000);
    return file;
  }

  @override
  Future<AndroidInstallResult> installAndroidApk(String apkPath) async {
    installedApkPaths.add(apkPath);
    return nextAndroidInstallResult;
  }
}

class _RealHttpOverrides extends HttpOverrides {}

class _RecordingSystemMediaBridge extends NoopSystemMediaBridge {
  MediaControlCallbacks? boundCallbacks;

  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {
    boundCallbacks = callbacks;
  }
}

class _FakeOnlineMusicService extends OnlineMusicService {
  SearchByMode? lastSearchBy;

  @override
  Future<List<OnlineTrackResult>> search({
    required String query,
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
    SearchByMode searchBy = SearchByMode.all,
  }) async {
    lastSearchBy = searchBy;
    return const [
      OnlineTrackResult(
        id: 'audius:99',
        platform: OnlineMusicPlatform.audius,
        title: 'Midnight CC',
        artist: 'Free Waves',
        album: 'Synthwave',
        streamUrl: 'https://api.audius.co/v1/tracks/99/stream?app_name=Pyure',
        durationMs: 204000,
      ),
    ];
  }
}
