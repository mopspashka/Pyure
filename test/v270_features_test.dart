import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:pyure/app/theme/pyure_theme.dart';
import 'package:pyure/core/database/app_database.dart';
import 'package:pyure/core/l10n/app_strings.dart';
import 'package:pyure/core/l10n/app_translations.dart';
import 'package:pyure/core/models/album_sort_order.dart';
import 'package:pyure/core/models/audio_output_device.dart';
import 'package:pyure/core/models/playlist.dart';
import 'package:pyure/core/models/search_by_mode.dart';
import 'package:pyure/core/models/track.dart';
import 'package:pyure/core/models/track_sort_order.dart';
import 'package:pyure/core/platform/home_widget_bridge.dart';
import 'package:pyure/core/platform/music_source.dart';
import 'package:pyure/core/preferences/app_preferences.dart';
import 'package:pyure/core/update/app_updater_service.dart';
import 'package:pyure/core/utils/audio_formats.dart';
import 'package:pyure/core/utils/cue_parser.dart';
import 'package:pyure/features/library/data/library_scanner_service.dart';
import 'package:pyure/features/library/data/metadata_fallback_resolver.dart';
import 'package:pyure/features/library/presentation/album_detail_screen.dart';
import 'package:pyure/features/library/presentation/library_provider.dart';
import 'package:pyure/features/library/presentation/widgets/artwork_box.dart';
import 'package:pyure/features/navigation/presentation/app_shell.dart';
import 'package:pyure/features/navigation/presentation/navigation_provider.dart';
import 'package:pyure/features/player/data/audio_playback_backend.dart';
import 'package:pyure/features/player/data/system_media_bridge.dart';
import 'package:pyure/features/player/domain/equalizer_models.dart';
import 'package:pyure/features/player/domain/playback_models.dart';
import 'package:pyure/features/player/presentation/mini_player.dart';
import 'package:pyure/features/player/presentation/now_playing_sheet.dart';
import 'package:pyure/features/player/presentation/player_provider.dart';
import 'package:pyure/features/settings/presentation/settings_sheet.dart';
import 'package:pyure/features/update/presentation/update_provider.dart';

class _TestAppDatabase implements AppDatabase {
  _TestAppDatabase(this.tracks);

  final List<Track> tracks;
  final List<(String uri, int durationMs)> durationUpdates = [];

  @override
  String? get overridePath => null;

  @override
  Future<void> close() async {}

  @override
  Future<void> syncFoldersTracks({
    required Set<String> folderUris,
    required List<Track> updatedOrNewTracks,
    required Set<String> activeSourceUris,
    Set<String>? keepFolderUris,
  }) async {}

  @override
  Future<void> syncFolderTracks({
    required String folderUri,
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
  Future<void> updateTrackDuration(String sourceUri, int durationMs) async {
    durationUpdates.add((sourceUri, durationMs));
    for (var i = 0; i < tracks.length; i++) {
      if (tracks[i].sourceUri == sourceUri) {
        tracks[i] = tracks[i].copyWith(durationMs: durationMs);
      }
    }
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
  }) async => List<Track>.unmodifiable(tracks);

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
  }) async => const [];

  @override
  Future<List<UserPlaylist>> getPlaylists() async => const [];

  @override
  Future<UserPlaylist> createPlaylist(
    String name, {
    List<Track> initialTracks = const [],
  }) {
    throw UnimplementedError();
  }

  @override
  Future<void> renamePlaylist(int playlistId, String newName) async {}

  @override
  Future<void> deletePlaylist(int playlistId) async {}

  @override
  Future<List<Track>> getPlaylistTracks(int playlistId) async => const [];

  @override
  Future<void> addTracksToPlaylist(int playlistId, List<Track> newTracks) async {}

  @override
  Future<void> removeTrackFromPlaylist(int playlistId, int position) async {}

  @override
  Future<void> reorderPlaylistTrack(
    int playlistId,
    int oldIndex,
    int newIndex,
  ) async {}
}

class _TestMusicStorageSource implements MusicStorageSource {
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

class _TestPlaybackBackend implements AudioPlaybackBackend {
  final _playing = StreamController<bool>.broadcast();
  final _position = StreamController<Duration>.broadcast();
  final _duration = StreamController<Duration>.broadcast();
  final _completed = StreamController<bool>.broadcast();
  final _gaplessAdvance = StreamController<String>.broadcast();
  final _audioDevices = StreamController<List<AudioOutputDevice>>.broadcast();

  Duration _currentDuration = Duration.zero;
  EqualizerSettings? lastEqualizer;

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
  Stream<AudioQualityInfo> get audioQualityStream =>
      const Stream<AudioQualityInfo>.empty();
  @override
  List<AudioOutputDevice> get currentAudioDevices => const [
    AudioOutputDevice.auto,
  ];
  @override
  Duration get currentDuration => _currentDuration;

  void emitDuration(Duration dur) {
    _currentDuration = dur;
    _duration.add(dur);
  }

  void emitGaplessAdvance(String source, {required Duration nextDuration}) {
    _currentDuration = nextDuration;
    _gaplessAdvance.add(source);
  }

  @override
  Future<void> open(
    String source, {
    required bool play,
    Duration? initialSeek,
  }) async {
    _playing.add(play);
  }

  @override
  Future<void> setNextGaplessSource(
    String? nextSource, {
    Duration? initialSeek,
  }) async {}

  @override
  Future<void> play() async => _playing.add(true);

  @override
  Future<void> pause() async => _playing.add(false);

  @override
  Future<void> playOrPause() async {}

  @override
  Future<void> seek(Duration position) async => _position.add(position);

  @override
  Future<void> setVolume(double volumeZeroToOne) async {}

  @override
  Future<void> setReplayGainMode(ReplayGainMode mode) async {}

  @override
  Future<void> setEqualizer(EqualizerSettings settings) async {
    lastEqualizer = settings;
  }

  @override
  Future<void> setAudioDevice(String deviceId) async {}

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

void _writeUint16LE(Uint8List b, int offset, int v) {
  b[offset] = v & 0xFF;
  b[offset + 1] = (v >> 8) & 0xFF;
}

void _writeUint32LE(Uint8List b, int offset, int v) {
  b[offset] = v & 0xFF;
  b[offset + 1] = (v >> 8) & 0xFF;
  b[offset + 2] = (v >> 16) & 0xFF;
  b[offset + 3] = (v >> 24) & 0xFF;
}

void _writeUint64LE(Uint8List b, int offset, int v) {
  _writeUint32LE(b, offset, v & 0xFFFFFFFF);
  _writeUint32LE(b, offset + 4, (v >> 32) & 0xFFFFFFFF);
}

void _writeUint32BE(Uint8List b, int offset, int v) {
  b[offset] = (v >> 24) & 0xFF;
  b[offset + 1] = (v >> 16) & 0xFF;
  b[offset + 2] = (v >> 8) & 0xFF;
  b[offset + 3] = v & 0xFF;
}

void _writeAscii(Uint8List b, int offset, String s) {
  for (var i = 0; i < s.length; i++) {
    b[offset + i] = s.codeUnitAt(i);
  }
}

void main() {
  group('v2.7 Single-track albums -> Отдельное', () {
    const tracks = [
      Track(
        id: 1,
        title: 'First Cut',
        artist: 'Band A',
        album: 'Full LP',
        albumKey: 'album:full lp',
        trackNumber: 1,
        sourceUri: 'sample://lp1.flac',
        folderUri: 'sample://root',
        parentFolderName: 'Full LP',
        durationMs: 180000,
        addedAtEpochMs: 1000,
        fileSizeBytes: 5000,
        lastModifiedMs: 1000,
        artworkPath: 'C:/art/lp.jpg',
      ),
      Track(
        id: 2,
        title: 'Second Cut',
        artist: 'Band A',
        album: 'Full LP',
        albumKey: 'album:full lp',
        trackNumber: 2,
        sourceUri: 'sample://lp2.flac',
        folderUri: 'sample://root',
        parentFolderName: 'Full LP',
        durationMs: 210000,
        addedAtEpochMs: 2000,
        fileSizeBytes: 5100,
        lastModifiedMs: 1000,
        artworkPath: 'C:/art/lp.jpg',
      ),
      Track(
        id: 3,
        title: 'Lone Wolf',
        artist: 'Artist One',
        album: 'Single Release',
        albumKey: 'album:single release',
        sourceUri: 'sample://s1.mp3',
        folderUri: 'sample://root',
        parentFolderName: 'Singles',
        durationMs: 195000,
        addedAtEpochMs: 3000,
        fileSizeBytes: 4000,
        lastModifiedMs: 1000,
        artworkPath: 'C:/art/s1.jpg',
      ),
      Track(
        id: 4,
        title: 'Midnight Echo',
        artist: 'Artist Two',
        album: 'Other One-Track',
        albumKey: 'album:other one-track',
        sourceUri: 'sample://s2.mp3',
        folderUri: 'sample://root',
        parentFolderName: 'Singles',
        durationMs: 0,
        addedAtEpochMs: 4000,
        fileSizeBytes: 4200,
        lastModifiedMs: 1000,
        artworkPath: 'C:/art/s2.jpg',
      ),
    ];

    test('aggregates 1-track albums into Отдельное preserving track metadata', () {
      final albums = MetadataFallbackResolver.aggregateAlbums(
        tracks,
        sortOrder: AlbumSortOrder.title,
      );

      expect(albums.length, 2);
      final lp = albums.firstWhere((a) => a.key == 'album:full lp');
      final singles = albums.firstWhere(
        (a) => a.key == MetadataFallbackResolver.singlesAlbumKey,
      );

      expect(lp.trackCount, 2);
      expect(lp.artworkPath, 'C:/art/lp.jpg');
      expect(singles.title, 'Отдельное');
      expect(singles.artist, MetadataFallbackResolver.variousArtists);
      expect(singles.trackCount, 2);
      expect(singles.artworkPath, 'C:/art/s1.jpg');
      expect(singles.collageArtworkPaths, ['C:/art/s1.jpg', 'C:/art/s2.jpg']);

      final singleTracks = MetadataFallbackResolver.resolveTracksForAlbum(
        tracks,
        MetadataFallbackResolver.singlesAlbumKey,
      );
      expect(singleTracks.map((t) => t.title).toList(), [
        'Lone Wolf',
        'Midnight Echo',
      ]);
      expect(singleTracks[0].artist, 'Artist One');
      expect(singleTracks[0].artworkPath, 'C:/art/s1.jpg');
      expect(singleTracks[1].artist, 'Artist Two');
      expect(singleTracks[1].artworkPath, 'C:/art/s2.jpg');
    });

    test('assigns app icon cover to singles collections while keeping per-track artwork', () {
      const collectionTracks = [
        Track(
          id: 10,
          title: 'Track 1',
          artist: 'Нежеголь',
          album: 'Нежеголь - Синглы',
          albumKey: 'album:нежеголь - синглы',
          sourceUri: 'sample://n1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Нежеголь - Синглы',
          durationMs: 180000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 5000,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/n1.jpg',
        ),
        Track(
          id: 11,
          title: 'Track 2',
          artist: 'Нежеголь',
          album: 'Нежеголь - Синглы',
          albumKey: 'album:нежеголь - синглы',
          sourceUri: 'sample://n2.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Нежеголь - Синглы',
          durationMs: 200000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 5100,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/n2.jpg',
        ),
        Track(
          id: 12,
          title: 'Single A',
          artist: 'Burzum',
          album: 'Burzum - Singles',
          albumKey: 'album:burzum - singles',
          sourceUri: 'sample://b1.flac',
          folderUri: 'sample://root',
          parentFolderName: 'Burzum - Singles',
          durationMs: 210000,
          addedAtEpochMs: 3000,
          fileSizeBytes: 9000,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/b1.jpg',
        ),
        Track(
          id: 13,
          title: 'Single B',
          artist: 'Burzum',
          album: 'Burzum - Singles',
          albumKey: 'album:burzum - singles',
          sourceUri: 'sample://b2.flac',
          folderUri: 'sample://root',
          parentFolderName: 'Burzum - Singles',
          durationMs: 220000,
          addedAtEpochMs: 4000,
          fileSizeBytes: 9200,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/b2.jpg',
        ),
      ];

      final albums = MetadataFallbackResolver.aggregateAlbums(
        collectionTracks,
        sortOrder: AlbumSortOrder.title,
      );
      expect(albums.length, 2);
      expect(albums[0].collageArtworkPaths, ['C:/art/b1.jpg', 'C:/art/b2.jpg']);
      expect(albums[0].artworkPath, 'C:/art/b1.jpg');
      expect(albums[1].collageArtworkPaths, ['C:/art/n1.jpg', 'C:/art/n2.jpg']);
      expect(albums[1].artworkPath, 'C:/art/n1.jpg');
      for (final album in albums) {
        expect(MetadataFallbackResolver.isSinglesCollectionAlbum(album), isTrue);
      }
      expect(collectionTracks[0].artworkPath, 'C:/art/n1.jpg');
      expect(collectionTracks[1].artworkPath, 'C:/art/n2.jpg');
      expect(collectionTracks[2].artworkPath, 'C:/art/b1.jpg');
      expect(collectionTracks[3].artworkPath, 'C:/art/b2.jpg');

      // Если у треков в «Отдельное» / синглах нет обложек — фолбэк на иконку приложения.
      const noArtSingles = [
        Track(
          id: 20,
          title: 'Raw 1',
          artist: 'Solo A',
          album: 'Solo A - Singles',
          albumKey: 'album:solo a - singles',
          sourceUri: 'sample://r1.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Solo A - Singles',
          durationMs: 120000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 1000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 21,
          title: 'Raw 2',
          artist: 'Solo A',
          album: 'Solo A - Singles',
          albumKey: 'album:solo a - singles',
          sourceUri: 'sample://r2.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Solo A - Singles',
          durationMs: 120000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 1000,
          lastModifiedMs: 1000,
        ),
      ];
      final fallbackAlbums = MetadataFallbackResolver.aggregateAlbums(noArtSingles);
      expect(fallbackAlbums.single.artworkPath, isNull);
      expect(fallbackAlbums.single.collageArtworkPaths, isEmpty);

      // Разные исполнители с одной общей обложкой выводятся через « / » с первого трека.
      const splitTracks = [
        Track(
          id: 30,
          title: 'Second',
          artist: 'Band Two',
          album: 'Split Album',
          albumKey: 'album:split album',
          trackNumber: 2,
          sourceUri: 'sample://sp2.flac',
          folderUri: 'sample://root',
          parentFolderName: 'Split Album',
          durationMs: 120000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 1000,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/split.jpg',
        ),
        Track(
          id: 31,
          title: 'First',
          artist: 'Band One',
          album: 'Split Album',
          albumKey: 'album:split album',
          trackNumber: 1,
          sourceUri: 'sample://sp1.flac',
          folderUri: 'sample://root',
          parentFolderName: 'Split Album',
          durationMs: 120000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 1000,
          lastModifiedMs: 1000,
          artworkPath: 'C:/art/split.jpg',
        ),
      ];
      final splitAlbums = MetadataFallbackResolver.aggregateAlbums(splitTracks);
      expect(splitAlbums.single.artist, 'Band One / Band Two');

      // Симметричный квадратный коллаж.
      expect(ArtworkBox.computeCollageGridSize(1), 1);
      expect(ArtworkBox.computeCollageGridSize(2), 2);
      expect(ArtworkBox.computeCollageGridSize(4), 2);
      expect(ArtworkBox.computeCollageGridSize(5), 3);
      expect(ArtworkBox.computeCollageGridSize(8), 3);
      expect(ArtworkBox.computeCollageGridSize(9), 3);
      expect(ArtworkBox.computeCollageGridSize(10), 4);
      expect(ArtworkBox.computeCollageGridSize(44), 7);
      expect(ArtworkBox.computeCollageGridSize(100), 10);

      // Без лимита 36: 44 и 100 уникальных обложек попадают в коллаж полностью.
      final many44 = [
        for (var i = 0; i < 44; i++)
          Track(
            id: 1000 + i,
            title: 'Single $i',
            artist: 'Artist $i',
            album: 'Solo Album $i',
            albumKey: 'album:solo_$i',
            sourceUri: 'sample://s_$i.mp3',
            folderUri: 'sample://root',
            parentFolderName: 'Solo',
            durationMs: 120000,
            addedAtEpochMs: 1000 + i,
            fileSizeBytes: 1000,
            lastModifiedMs: 1000,
            artworkPath: 'C:/art/s_$i.jpg',
          ),
      ];
      final singles44 = MetadataFallbackResolver.aggregateAlbums(many44).single;
      expect(singles44.collageArtworkPaths.length, 44);
      expect(ArtworkBox.computeCollageGridSize(44), 7);

      final many100 = [
        for (var i = 0; i < 100; i++)
          Track(
            id: 2000 + i,
            title: 'Single $i',
            artist: 'Artist $i',
            album: 'Solo Album $i',
            albumKey: 'album:solo_$i',
            sourceUri: 'sample://h_$i.mp3',
            folderUri: 'sample://root',
            parentFolderName: 'Solo',
            durationMs: 120000,
            addedAtEpochMs: 1000 + i,
            fileSizeBytes: 1000,
            lastModifiedMs: 1000,
            artworkPath: 'C:/art/h_$i.jpg',
          ),
      ];
      final singles100 = MetadataFallbackResolver.aggregateAlbums(many100).single;
      expect(singles100.collageArtworkPaths.length, 100);
      expect(ArtworkBox.computeCollageGridSize(100), 10);
    });

    testWidgets(
      'AlbumDetailScreen renders Отдельное with per-track ArtworkBox, artist, and --:-- for 0ms',
      (tester) async {
        SharedPreferences.setMockInitialValues({'app_language': 'ru'});
        final prefs = await SharedPreferences.getInstance();
        final db = _TestAppDatabase(List<Track>.from(tracks));
        final backend = _TestPlaybackBackend();
        addTearDown(backend.dispose);

        final singlesAlbum = MetadataFallbackResolver.aggregateAlbums(tracks)
            .firstWhere((a) => a.key == MetadataFallbackResolver.singlesAlbumKey);

        await tester.pumpWidget(
          ProviderScope(
            overrides: [
              appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
              appDatabaseProvider.overrideWithValue(db),
              musicStorageSourceProvider.overrideWithValue(
                _TestMusicStorageSource(),
              ),
              audioPlaybackBackendProvider.overrideWithValue(backend),
              systemMediaBridgeProvider.overrideWithValue(
                NoopSystemMediaBridge(),
              ),
            ],
            child: MaterialApp(
              locale: const Locale('ru'),
              supportedLocales: const [Locale('ru'), Locale('en'), Locale('nb')],
              localizationsDelegates: GlobalMaterialLocalizations.delegates,
              theme: PyureTheme.dark(),
              home: AlbumDetailScreen(album: singlesAlbum),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(find.text('Отдельное'), findsWidgets);
        expect(find.text('Разные исполнители'), findsOneWidget);
        expect(find.text('Lone Wolf'), findsOneWidget);
        expect(find.text('Midnight Echo'), findsOneWidget);
        expect(find.text('Artist One • Single Release'), findsOneWidget);
        expect(find.text('Artist Two • Other One-Track'), findsOneWidget);
        expect(find.text('3:15'), findsOneWidget);
        expect(find.text('--:--'), findsOneWidget);
        // Header ArtworkBox + 2 per-track ArtworkBox widgets in Отдельное.
        expect(find.byType(ArtworkBox), findsNWidgets(3));
      },
    );
  });

  group('v2.7 Pure-Dart audio duration parser', () {
    test('parses WAV, FLAC, MP3 CBR/Xing, and M4A durations accurately', () {
      final dir = Directory.systemTemp.createTempSync('pyure_dur_test_');
      try {
        // 1. WAV (10 seconds at 176400 B/s)
        final wavBytes = Uint8List(44);
        _writeAscii(wavBytes, 0, 'RIFF');
        _writeUint32LE(wavBytes, 4, 36 + 1764000);
        _writeAscii(wavBytes, 8, 'WAVE');
        _writeAscii(wavBytes, 12, 'fmt ');
        _writeUint32LE(wavBytes, 16, 16);
        _writeUint16LE(wavBytes, 20, 1);
        _writeUint16LE(wavBytes, 22, 2);
        _writeUint32LE(wavBytes, 24, 44100);
        _writeUint32LE(wavBytes, 28, 176400);
        _writeUint16LE(wavBytes, 32, 4);
        _writeUint16LE(wavBytes, 34, 16);
        _writeAscii(wavBytes, 36, 'data');
        _writeUint32LE(wavBytes, 40, 1764000);
        final wavFile = File('${dir.path}${Platform.pathSeparator}sample.wav')
          ..writeAsBytesSync(wavBytes);
        expect(readAudioDurationMsSync(wavFile), 10000);

        // 2. FLAC (120 seconds at 44100 Hz)
        final flacBytes = Uint8List(42);
        _writeAscii(flacBytes, 0, 'fLaC');
        flacBytes[4] = 0x80; // last block, STREAMINFO (0)
        flacBytes[5] = 0x00;
        flacBytes[6] = 0x00;
        flacBytes[7] = 34;
        // 44100 Hz -> 0x0AC44
        flacBytes[18] = 0x0A;
        flacBytes[19] = 0xC4;
        flacBytes[20] = 0x40;
        // 5292000 samples (120s * 44100)
        _writeUint32BE(flacBytes, 22, 5292000);
        final flacFile = File('${dir.path}${Platform.pathSeparator}sample.flac')
          ..writeAsBytesSync(flacBytes);
        expect(readAudioDurationMsSync(flacFile), 120000);

        // 3. MP3 CBR with ID3v2 prefix and partial file size estimate (10s @ 128 kbps)
        final mp3Bytes = Uint8List(20 + 417 * 2);
        _writeAscii(mp3Bytes, 0, 'ID3');
        mp3Bytes[3] = 3;
        mp3Bytes[9] = 10; // 10-byte ID3 body
        for (final frameStart in [20, 20 + 417]) {
          mp3Bytes[frameStart] = 0xFF;
          mp3Bytes[frameStart + 1] = 0xFB;
          mp3Bytes[frameStart + 2] = 0x90; // 128 kbps, 44100 Hz
          mp3Bytes[frameStart + 3] = 0x00; // stereo
        }
        final mp3CbrFile = File('${dir.path}${Platform.pathSeparator}cbr.mp3')
          ..writeAsBytesSync(mp3Bytes);
        expect(
          readAudioDurationMsSync(
            mp3CbrFile,
            fullFileSizeBytes: 20 + 160000,
          ),
          10000,
        );
        expect(hasValidMp3VbrHeaderSync(mp3CbrFile, mp3Bytes.length), isFalse);

        // 4. MP3 Xing VBR (5000 frames * 1152 samples / 44100 Hz = 130612 ms)
        final xingBytes = Uint8List(417 * 2);
        for (final frameStart in [0, 417]) {
          xingBytes[frameStart] = 0xFF;
          xingBytes[frameStart + 1] = 0xFB;
          xingBytes[frameStart + 2] = 0x90;
          xingBytes[frameStart + 3] = 0x00;
        }
        _writeAscii(xingBytes, 4 + 32, 'Xing');
        _writeUint32BE(xingBytes, 4 + 32 + 4, 0x01);
        _writeUint32BE(xingBytes, 4 + 32 + 8, 5000);
        final mp3XingFile = File('${dir.path}${Platform.pathSeparator}vbr.mp3')
          ..writeAsBytesSync(xingBytes);
        expect(
          hasValidMp3VbrHeaderSync(mp3XingFile, xingBytes.length),
          isTrue,
        );
        expect(
          readAudioDurationMsSync(mp3XingFile, fullFileSizeBytes: 5000000),
          130612,
        );

        // 5. M4A (ftyp + moov + mvhd v0 -> 245000 ms)
        final m4aBytes = Uint8List(60);
        _writeUint32BE(m4aBytes, 0, 20);
        _writeAscii(m4aBytes, 4, 'ftyp');
        _writeAscii(m4aBytes, 8, 'M4A ');
        _writeUint32BE(m4aBytes, 20, 40);
        _writeAscii(m4aBytes, 24, 'moov');
        _writeUint32BE(m4aBytes, 28, 32);
        _writeAscii(m4aBytes, 32, 'mvhd');
        _writeUint32BE(m4aBytes, 48, 1000); // timescale
        _writeUint32BE(m4aBytes, 52, 245000); // duration
        final m4aFile = File('${dir.path}${Platform.pathSeparator}sample.m4a')
          ..writeAsBytesSync(m4aBytes);
        expect(readAudioDurationMsSync(m4aFile), 245000);

        // 6. Suspicious duration check (0:01 on 5 MB file vs normal 3:00 on 5 MB)
        expect(
          LibraryScannerService.isSuspiciousDuration(1200, 5 * 1024 * 1024),
          isTrue,
        );
        expect(
          LibraryScannerService.isSuspiciousDuration(180000, 5 * 1024 * 1024),
          isFalse,
        );

        // 7. Corrupt tiny Xing header (40 frames = 1.04s) on 6 MB MP3 falls back to CBR (375000 ms)
        final corruptXing = Uint8List(417 * 2);
        for (final frameStart in [0, 417]) {
          corruptXing[frameStart] = 0xFF;
          corruptXing[frameStart + 1] = 0xFB;
          corruptXing[frameStart + 2] = 0x90; // 128 kbps, 44100 Hz
          corruptXing[frameStart + 3] = 0x00; // stereo
        }
        _writeAscii(corruptXing, 4 + 32, 'Xing');
        _writeUint32BE(corruptXing, 4 + 32 + 4, 0x01);
        _writeUint32BE(corruptXing, 4 + 32 + 8, 40);
        final corruptXingFile = File(
          '${dir.path}${Platform.pathSeparator}corrupt_xing.mp3',
        )..writeAsBytesSync(corruptXing);
        expect(
          readAudioDurationMsSync(
            corruptXingFile,
            fullFileSizeBytes: 6000000,
          ),
          375000,
        );

        // 8. Valid LAME Info MP3 header (6000 frames @ 44100 Hz = 156734 ms)
        final infoBytes = Uint8List(417 * 2);
        for (final frameStart in [0, 417]) {
          infoBytes[frameStart] = 0xFF;
          infoBytes[frameStart + 1] = 0xFB;
          infoBytes[frameStart + 2] = 0x90;
          infoBytes[frameStart + 3] = 0x00;
        }
        _writeAscii(infoBytes, 4 + 32, 'Info');
        _writeUint32BE(infoBytes, 4 + 32 + 4, 0x01);
        _writeUint32BE(infoBytes, 4 + 32 + 8, 6000);
        final infoFile = File('${dir.path}${Platform.pathSeparator}info.mp3')
          ..writeAsBytesSync(infoBytes);
        expect(
          readAudioDurationMsSync(infoFile, fullFileSizeBytes: 2500000),
          156734,
        );

        // 9. ADTS AAC (44100 Hz, 200-byte frames, partial estimate for 200000 bytes -> 23220 ms)
        const adtsFrameLen = 200;
        final adtsBytes = Uint8List(adtsFrameLen * 4);
        for (var i = 0; i < 4; i++) {
          final off = i * adtsFrameLen;
          adtsBytes[off] = 0xFF;
          adtsBytes[off + 1] = 0xF1;
          adtsBytes[off + 2] = 0x50; // AAC-LC, 44100 Hz
          adtsBytes[off + 3] = 0x80 | ((adtsFrameLen >> 11) & 0x03);
          adtsBytes[off + 4] = (adtsFrameLen >> 3) & 0xFF;
          adtsBytes[off + 5] = ((adtsFrameLen & 0x07) << 5) | 0x1F;
          adtsBytes[off + 6] = 0xFC;
        }
        final aacFile = File('${dir.path}${Platform.pathSeparator}sample.aac')
          ..writeAsBytesSync(adtsBytes);
        expect(
          readAudioDurationMsSync(aacFile, fullFileSizeBytes: 200000),
          23220,
        );

        // 10. ASF WMA (playDuration 185000 ms, preroll 3000 ms -> 182000 ms)
        const asfHeaderGuid = [
          0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11,
          0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C,
        ];
        const asfFilePropsGuid = [
          0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11,
          0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65,
        ];
        final wmaBytes = Uint8List(30 + 88);
        wmaBytes.setRange(0, 16, asfHeaderGuid);
        _writeUint64LE(wmaBytes, 16, 118); // header object size
        _writeUint32LE(wmaBytes, 24, 1); // 1 child object
        wmaBytes.setRange(30, 46, asfFilePropsGuid);
        _writeUint64LE(wmaBytes, 46, 88); // file props size
        _writeUint64LE(wmaBytes, 30 + 64, 185000 * 10000); // playDuration (100ns)
        _writeUint64LE(wmaBytes, 30 + 80, 3000); // preroll (ms)
        final wmaFile = File('${dir.path}${Platform.pathSeparator}sample.wma')
          ..writeAsBytesSync(wmaBytes);
        expect(readAudioDurationMsSync(wmaFile), 182000);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });
  });

  group('v2.7 PlayerNotifier duration self-healing', () {
    test('persists observed durationMs into DB and LibraryNotifier and keeps gapless duration', () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      const initialTracks = [
        Track(
          id: 1,
          title: 'Zero Duration Track',
          artist: 'Artist A',
          album: 'Album X',
          albumKey: 'album:x',
          sourceUri: 'sample://zero.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album X',
          durationMs: 0,
          addedAtEpochMs: 1000,
          fileSizeBytes: 4000000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Next Gapless Track',
          artist: 'Artist A',
          album: 'Album X',
          albumKey: 'album:x',
          sourceUri: 'sample://next.mp3',
          folderUri: 'sample://root',
          parentFolderName: 'Album X',
          durationMs: 0,
          addedAtEpochMs: 2000,
          fileSizeBytes: 5000000,
          lastModifiedMs: 1000,
        ),
      ];

      final db = _TestAppDatabase(List<Track>.from(initialTracks));
      final backend = _TestPlaybackBackend();
      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(db),
          musicStorageSourceProvider.overrideWithValue(
            _TestMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final libSub = container.listen(libraryProvider, (_, _) {});
      final playerSub = container.listen(playerProvider, (_, _) {});
      addTearDown(libSub.close);
      addTearDown(playerSub.close);

      // Wait for initial cached library load.
      await Future<void>.delayed(const Duration(milliseconds: 50));
      expect(container.read(libraryProvider).tracks.length, 2);
      expect(container.read(libraryProvider).tracks.first.durationMs, 0);

      final playerNotifier = container.read(playerProvider.notifier);
      await playerNotifier.playQueue(
        container.read(libraryProvider).tracks,
        initialIndex: 0,
        queueAlbumKey: 'album:x',
      );

      backend.emitDuration(const Duration(seconds: 215));
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(
        container.read(playerProvider).duration,
        const Duration(seconds: 215),
      );
      expect(
        container.read(libraryProvider).tracks.first.durationMs,
        215000,
      );
      expect(db.tracks.first.durationMs, 215000);
      expect(db.durationUpdates, [('sample://zero.mp3', 215000)]);

      backend.emitGaplessAdvance(
        'sample://next.mp3',
        nextDuration: const Duration(seconds: 184),
      );
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(container.read(playerProvider).currentTrack?.id, 2);
      expect(
        container.read(playerProvider).duration,
        const Duration(seconds: 184),
      );
      expect(container.read(libraryProvider).tracks[1].durationMs, 184000);
    });
  });

  group('v2.8 ArtworkBox decode queue stability', () {
    testWidgets(
      'decodes 16 distinct local PNG covers across MediaQuery rebuilds',
      (tester) async {
        final tempDir = Directory.systemTemp.createTempSync('pyure_v28_art_');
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
          for (var i = 0; i < 16; i++) {
            final f = File(
              '${tempDir.path}${Platform.pathSeparator}track_$i.png',
            )..writeAsBytesSync(pngBytes);
            paths.add(f.path);
          }

          Widget buildGrid(double bottomPadding) {
            return MediaQuery(
              data: MediaQueryData(
                size: const Size(800, 600),
                padding: EdgeInsets.only(bottom: bottomPadding),
              ),
              child: MaterialApp(
                theme: PyureTheme.dark(),
                home: Scaffold(
                  body: Wrap(
                    children: [
                      for (final path in paths)
                        ArtworkBox(artworkPath: path, size: 46),
                    ],
                  ),
                ),
              ),
            );
          }

          await tester.pumpWidget(buildGrid(0));
          // Trigger didChangeDependencies() mid-decode across all 16 items.
          await tester.pumpWidget(buildGrid(24));
          await tester.pumpWidget(buildGrid(0));

          for (
            var i = 0;
            i < 40 && find.byType(RawImage).evaluate().length < 16;
            i++
          ) {
            await tester.runAsync(
              () => Future<void>.delayed(const Duration(milliseconds: 25)),
            );
            await tester.pump();
          }

          expect(find.byType(RawImage), findsNWidgets(16));
          expect(
            find.byKey(const ValueKey<String>('artwork_black_fallback')),
            findsNothing,
          );
        } finally {
          tempDir.deleteSync(recursive: true);
        }
      },
    );
  });

  group('v2.9 DeferredSystemMediaBridge non-blocking startup', () {
    test('replays buffered callbacks, metadata, and playback state and retries after failure', () async {
      final initCompleter = Completer<SystemMediaBridge>();
      final recording = _RecordingBridge();
      var attempts = 0;

      final bridge = DeferredSystemMediaBridge(
        initializer: () async {
          attempts++;
          if (attempts == 1) {
            return NoopSystemMediaBridge();
          }
          return initCompleter.future;
        },
      );

      final callbacks = MediaControlCallbacks(
        onPlay: () async {},
        onPause: () async {},
        onNext: () async {},
        onPrevious: () async {},
        onSeek: (_) async {},
        onStop: () async {},
        onBecomingNoisy: () async {},
        onDuckChanged: (_) async {},
        onPauseForInterruption: () async {},
        onResumeFromInterruption: () async {},
      );
      const track = Track(
        id: 1,
        title: 'Test Track',
        artist: 'Artist',
        album: 'Singles',
        albumKey: 'album:singles',
        sourceUri: 'sample://1.mp3',
        folderUri: 'sample://root',
        parentFolderName: 'Singles',
        durationMs: 180000,
        addedAtEpochMs: 1000,
        fileSizeBytes: 5000,
        lastModifiedMs: 1000,
        artworkPath: kAppIconArtworkUri,
      );

      bridge.start();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(attempts, 1);

      bridge.bindCallbacks(callbacks);
      await bridge.updateTrackMetadata(track, const Duration(seconds: 180));
      await bridge.updatePlaybackState(
        hasTrack: true,
        isPlaying: true,
        isLoading: false,
        position: const Duration(seconds: 12),
      );
      await bridge.activateAudioSession();
      expect(attempts, 2);

      initCompleter.complete(recording);
      await Future<void>.delayed(const Duration(milliseconds: 20));

      expect(recording.boundCallbacks, same(callbacks));
      expect(recording.lastTrack?.sourceUri, track.sourceUri);
      expect(recording.lastPlaying, isTrue);
      expect(recording.activatedCount, 1);

      await bridge.dispose();
      expect(recording.disposed, isTrue);
    });
  });

  group('v3.0 Equalizer, max-quality artwork & bugfixes', () {
    test('builds format=floatp lavfi filter strings for presets without missing volume filter', () {
      expect(EqualizerSettings.flat.isActive, isFalse);
      expect(EqualizerSettings.flat.toMpvAudioFilter(), '');
      expect(EqualizerSettings.flat.preampGainFactor, 1.0);

      const ballads = EqualizerSettings(
        preset: EqualizerPreset.ballads,
        customBandsDb: EqualizerSettings.flatBands,
      );
      expect(ballads.isActive, isTrue);
      final balladsFilter = ballads.toMpvAudioFilter();
      expect(balladsFilter, startsWith('format=floatp,lavfi=['));
      expect(balladsFilter, isNot(contains('volume=')));
      expect(balladsFilter, contains('equalizer=f=1000:t=q:w=1.41:g=3.5'));
      expect(ballads.preampGainFactor, lessThan(1.0));

      const metal = EqualizerSettings(
        preset: EqualizerPreset.heavyMetal,
        customBandsDb: EqualizerSettings.flatBands,
      );
      final metalFilter = metal.toMpvAudioFilter();
      expect(metalFilter, startsWith('format=floatp,lavfi=['));
      expect(metalFilter, isNot(contains('volume=')));
      expect(metalFilter, contains('equalizer=f=500:t=q:w=1.41:g=-4.0'));
      expect(metalFilter, contains('equalizer=f=4000:t=q:w=1.41:g=4.5'));

      const rawBlack = EqualizerSettings(
        preset: EqualizerPreset.rawBlackMetal,
        customBandsDb: EqualizerSettings.flatBands,
      );
      expect(rawBlack.toMpvAudioFilter(), contains('equalizer=f=4000:t=q:w=1.41:g=-3.5'));
      expect(EqualizerPreset.namedPresets.length, 20);
    });

    test('persists EqualizerSettings and forwards updates through PlayerNotifier', () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final appPrefs = AppPreferences(prefs);
      final db = _TestAppDatabase(const []);
      final backend = _TestPlaybackBackend();
      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(appPrefs),
          appDatabaseProvider.overrideWithValue(db),
          musicStorageSourceProvider.overrideWithValue(
            _TestMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final playerSub = container.listen(playerProvider, (_, _) {});
      addTearDown(playerSub.close);
      final notifier = container.read(playerProvider.notifier);

      await notifier.setEqualizerPreset(EqualizerPreset.heavyMetal);
      expect(container.read(playerProvider).equalizer.preset, EqualizerPreset.heavyMetal);
      expect(backend.lastEqualizer?.preset, EqualizerPreset.heavyMetal);
      expect(appPrefs.getEqualizerSettings().preset, EqualizerPreset.heavyMetal);

      await notifier.setEqualizerBand(0, 6.5);
      expect(container.read(playerProvider).equalizer.preset, EqualizerPreset.custom);
      expect(container.read(playerProvider).equalizer.customBandsDb.first, 6.5);
      expect(appPrefs.getEqualizerSettings().preset, EqualizerPreset.custom);
      expect(appPrefs.getEqualizerSettings().customBandsDb.first, 6.5);

      await notifier.resetEqualizer();
      expect(container.read(playerProvider).equalizer.isActive, isFalse);
      expect(backend.lastEqualizer?.isActive, isFalse);
    });

    testWidgets('NowPlayingSheet renders mini Equalizer button and opens preset sheet', (tester) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      const track = Track(
        id: 1,
        title: 'Test Song',
        artist: 'Artist',
        album: 'Album',
        albumKey: 'album:album',
        sourceUri: 'sample://1.flac',
        folderUri: 'sample://root',
        parentFolderName: 'Album',
        durationMs: 200000,
        addedAtEpochMs: 1000,
        fileSizeBytes: 5000000,
        lastModifiedMs: 1000,
      );
      final db = _TestAppDatabase([track]);
      final backend = _TestPlaybackBackend();
      addTearDown(backend.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
            appDatabaseProvider.overrideWithValue(db),
            musicStorageSourceProvider.overrideWithValue(
              _TestMusicStorageSource(),
            ),
            audioPlaybackBackendProvider.overrideWithValue(backend),
            systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru'), Locale('en'), Locale('nb')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: PyureTheme.dark(),
            home: Scaffold(
              body: Consumer(
                builder: (context, ref, _) {
                  Future.microtask(() async {
                    if (!ref.read(playerProvider).hasTrack) {
                      await ref.read(playerProvider.notifier).playQueue([track]);
                    }
                  });
                  return const NowPlayingSheet();
                },
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byTooltip('Эквалайзер'), findsOneWidget);
      await tester.tap(find.byTooltip('Эквалайзер'));
      await tester.pumpAndSettle();

      final sheetSliders = find.descendant(
        of: find.byType(BottomSheet),
        matching: find.byType(Slider),
      );

      // По умолчанию выбран «Выкл» — пресеты и ползунки скрыты.
      expect(find.text('Выкл'), findsOneWidget);
      expect(find.text('Вкл'), findsOneWidget);
      expect(find.text('Свой'), findsOneWidget);
      expect(find.text('Барды / Акустика'), findsNothing);
      expect(sheetSliders, findsNothing);

      // Нажимаем «Вкл» — открывается ровная сетка из 20 пресетов.
      await tester.tap(find.text('Вкл'));
      await tester.pumpAndSettle();
      expect(find.text('Барды / Акустика'), findsOneWidget);
      expect(find.text('Грайндкор / Брутал-дэт'), findsOneWidget);
      expect(find.text('Сырой блэк / Вар-метал'), findsOneWidget);
      expect(find.text('Инди / Шугейз'), findsOneWidget);
      expect(find.text('Ню-метал / Металкор'), findsOneWidget);
      expect(find.text('Атмосферный блэк'), findsOneWidget);
      expect(sheetSliders, findsNothing);

      await tester.tap(find.text('Барды / Акустика'));
      await tester.pumpAndSettle();
      expect(backend.lastEqualizer?.preset, EqualizerPreset.ballads);

      // Нажимаем «Свой» — открываются 10 полос эквалайзера.
      await tester.tap(find.text('Свой'));
      await tester.pumpAndSettle();
      expect(sheetSliders, findsNWidgets(10));
      expect(find.text('Барды / Акустика'), findsNothing);
      expect(
        TrackSortOrder.values,
        const [
          TrackSortOrder.artist,
          TrackSortOrder.title,
          TrackSortOrder.album,
          TrackSortOrder.addedAt,
        ],
      );
    });

    test('reads Sony DSF duration from correct fmt offsets (56 and 64)', () {
      final dir = Directory.systemTemp.createTempSync('pyure_dsf_test_');
      try {
        final dsf = Uint8List(92);
        _writeAscii(dsf, 0, 'DSD ');
        _writeUint64LE(dsf, 4, 28);
        _writeUint64LE(dsf, 12, 92);
        _writeUint64LE(dsf, 20, 0);
        _writeAscii(dsf, 28, 'fmt ');
        _writeUint64LE(dsf, 36, 52);
        _writeUint32LE(dsf, 44, 1); // format version
        _writeUint32LE(dsf, 48, 0); // format id
        _writeUint32LE(dsf, 52, 2); // channel_num (stereo)
        _writeUint32LE(dsf, 56, 2822400); // DSD64 sample rate
        _writeUint32LE(dsf, 60, 1); // bits_per_sample
        _writeUint64LE(dsf, 64, 28224000); // 10 seconds
        final file = File('${dir.path}${Platform.pathSeparator}track.dsf')
          ..writeAsBytesSync(dsf);
        expect(readDsfMetadataSync(file)?.durationMs, 10000);
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('CueSheetParser strips Windows backslashes and ArtworkBox uses high-res cacheWidth', () {
      final cue = CueSheetParser.parse('''
TITLE "Demo"
PERFORMER "Band"
FILE "Subdir\\CDImage.flac" WAVE
  TRACK 01 AUDIO
    TITLE "Intro"
    INDEX 01 00:00:00
''');
      expect(cue?.tracks.first.audioFileName, 'CDImage.flac');
      expect(ArtworkBox.resolveCacheWidth(46), 256);
      expect(ArtworkBox.resolveCacheWidth(null), 512);
      expect(ArtworkBox.resolveCacheWidth(220), 660);
      expect(ArtworkBox.resolveCacheWidth(400), 1024);
    });
  });

  group('v3.1 Alaska backdrops & 20 alphabetical languages', () {
    test('defines all 20 languages in alphabetical order with complete translation parity', () {
      expect(AppLanguage.values.length, 20);
      expect(
        AppLanguage.values.map((l) => l.code).toList(),
        [
          'cs', 'de', 'en', 'es', 'fr', 'is', 'it', 'nb', 'uz', 'pl',
          'pt', 'fi', 'sv', 'vi', 'be', 'kk', 'ru', 'uk', 'ar', 'ja',
        ],
      );

      final enKeys = kAppTranslations['en']!.keys.toSet();
      expect(enKeys, isNotEmpty);
      for (final lang in AppLanguage.values) {
        final dict = kAppTranslations[lang.code];
        expect(dict, isNotNull, reason: 'Missing dictionary for ${lang.code}');
        for (final key in enKeys) {
          final value = dict![key];
          expect(
            value != null && value.trim().isNotEmpty,
            isTrue,
            reason: 'Missing or empty "$key" in language "${lang.code}"',
          );
        }
      }

      expect(const AppStrings(AppLanguage.fr).settings, 'Paramètres');
      expect(const AppStrings(AppLanguage.fi).settings, 'Asetukset');
      expect(const AppStrings(AppLanguage.uk).settings, 'Налаштування');
      expect(const AppStrings(AppLanguage.be).settings, 'Налады');
      expect(const AppStrings(AppLanguage.ar).settings, 'الإعدادات');
      expect(const AppStrings(AppLanguage.vi).settings, 'Cài đặt');
      expect(const AppStrings(AppLanguage.uz).settings, 'Sozlamalar');
      expect(const AppStrings(AppLanguage.ja).settings, '設定');
      expect(const AppStrings(AppLanguage.de).settings, 'Einstellungen');
      expect(const AppStrings(AppLanguage.uk).trackCount(2), '2 треки');
      expect(const AppStrings(AppLanguage.uk).trackCount(5), '5 треків');
      expect(const AppStrings(AppLanguage.be).trackCount(1), '1 трэк');
      expect(const AppStrings(AppLanguage.be).trackCount(5), '5 трэкаў');
    });

    test('persists selectable BackdropStyle in AppPreferences', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final appPrefs = AppPreferences(prefs);

      expect(appPrefs.getBackdropStyle(), BackdropStyle.magdalena);
      expect(BackdropStyle.fromName('sevastopolPier'), BackdropStyle.magdalena);
      expect(BackdropStyle.fromName('sevastopolBay'), BackdropStyle.magdalena);
      expect(BackdropStyle.fromName('alaskaBear'), BackdropStyle.magdalena);
      expect(BackdropStyle.fromName('photo1'), BackdropStyle.magdalena);
      expect(BackdropStyle.fromName('photo2'), BackdropStyle.magdalena);
      await appPrefs.setBackdropStyle(BackdropStyle.none);
      expect(appPrefs.getBackdropStyle(), BackdropStyle.none);
      await appPrefs.setBackdropStyle(BackdropStyle.magdalena);
      expect(appPrefs.getBackdropStyle(), BackdropStyle.magdalena);
    });
  });

  group('v3.2 solid mini player, no playlists, search by album', () {
    test('MoreSection contains only folders and search (no playlists)', () {
      expect(
        MoreSection.values,
        const [MoreSection.folders, MoreSection.search],
      );
      expect(
        MoreSection.values.map((s) => s.name),
        isNot(contains('playlists')),
      );
    });

    test('SearchByModeNotifier.toggleAlbum toggles between album and all', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await SharedPreferences.getInstance();
      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
        ],
      );
      addTearDown(container.dispose);

      expect(container.read(searchByModeProvider), SearchByMode.all);
      container.read(searchByModeProvider.notifier).toggleAlbum();
      expect(container.read(searchByModeProvider), SearchByMode.album);
      container.read(searchByModeProvider.notifier).toggleAlbum();
      expect(container.read(searchByModeProvider), SearchByMode.all);
    });

    test('all 20 languages define non-empty searchByAlbum and offlineHintAlbum', () {
      for (final lang in AppLanguage.values) {
        final strings = AppStrings(lang);
        expect(strings.searchByAlbum, isNotEmpty, reason: lang.code);
        expect(strings.offlineHintAlbum, isNotEmpty, reason: lang.code);
      }
    });

    testWidgets('MiniPlayerBar uses solid miniPlayerSurface with no gradient', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final theme = PyureTheme.dark();
      final pyure = theme.extension<PyureThemeExtension>()!;
      final backend = _TestPlaybackBackend();
      addTearDown(backend.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
            appDatabaseProvider.overrideWithValue(_TestAppDatabase(const [])),
            musicStorageSourceProvider.overrideWithValue(
              _TestMusicStorageSource(),
            ),
            audioPlaybackBackendProvider.overrideWithValue(backend),
            systemMediaBridgeProvider.overrideWithValue(_RecordingBridge()),
          ],
          child: MaterialApp(
            theme: theme,
            home: const Scaffold(body: MiniPlayerBar(isWide: false)),
          ),
        ),
      );
      await tester.pump();

      final containerFinder = find.descendant(
        of: find.byType(MiniPlayerBar),
        matching: find.byWidgetPredicate(
          (w) =>
              w is Container &&
              w.color == pyure.miniPlayerSurface &&
              w.decoration == null,
        ),
      );
      expect(containerFinder, findsOneWidget);

      final barAnimatedFinder = find.descendant(
        of: find.byType(MiniPlayerBar),
        matching: find.byType(AnimatedContainer),
      );
      expect(barAnimatedFinder, findsNothing);

      final barGradientFinder = find.descendant(
        of: find.byType(MiniPlayerBar),
        matching: find.byWidgetPredicate((w) {
          if (w is! DecoratedBox) return false;
          final dec = w.decoration;
          if (dec is! BoxDecoration) return false;
          final grad = dec.gradient;
          return grad is LinearGradient &&
              grad.begin == Alignment.centerLeft &&
              grad.end == Alignment.centerRight;
        }),
      );
      expect(barGradientFinder, findsNothing);
    });

    test('mobile NavigationBar background matches scaffold canvas and contrasts with MiniPlayer', () {
      final theme = PyureTheme.dark();
      final pyure = theme.extension<PyureThemeExtension>()!;
      expect(
        theme.navigationBarTheme.backgroundColor,
        theme.scaffoldBackgroundColor,
      );
      expect(theme.navigationBarTheme.surfaceTintColor, Colors.transparent);
      expect(
        theme.navigationBarTheme.backgroundColor,
        isNot(pyure.miniPlayerSurface),
      );
    });
  });

  group('v3.3 strict pause, mobile close app, Sevastopol backdrops', () {
    test('strict pause ignores onResumeFromInterruption and stopForExit calls stopAndDismiss', () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final backend = _TestPlaybackBackend();
      final bridge = _RecordingBridge();
      const track = Track(
        id: 1,
        title: 'Strict Track',
        artist: 'Artist',
        album: 'Album',
        albumKey: 'album:1',
        sourceUri: '/tmp/strict.flac',
        folderUri: '/tmp',
        parentFolderName: 'tmp',
        durationMs: 180000,
        addedAtEpochMs: 1,
        fileSizeBytes: 1024,
        lastModifiedMs: 1,
      );
      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(_TestAppDatabase(const [track])),
          musicStorageSourceProvider.overrideWithValue(
            _TestMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(bridge),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      await notifier.playQueue(const [track], initialIndex: 0);
      expect(container.read(playerProvider).isPlaying, isTrue);

      await bridge.boundCallbacks!.onPauseForInterruption();
      expect(container.read(playerProvider).isPlaying, isFalse);

      await bridge.boundCallbacks!.onResumeFromInterruption();
      expect(container.read(playerProvider).isPlaying, isFalse);

      await notifier.stopForExit();
      expect(container.read(playerProvider).isPlaying, isFalse);
      expect(bridge.stoppedCount, greaterThanOrEqualTo(1));
    });

    test('all 20 languages define non-empty closeApp', () {
      for (final lang in AppLanguage.values) {
        final strings = AppStrings(lang);
        expect(strings.closeApp, isNotEmpty, reason: lang.code);
      }
    });

    testWidgets('mobile AppShell shows Close app button on Android and hides it on Windows', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final backend = _TestPlaybackBackend();
      addTearDown(backend.dispose);

      Widget buildApp() => ProviderScope(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(_TestAppDatabase(const [])),
          musicStorageSourceProvider.overrideWithValue(
            _TestMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(_RecordingBridge()),
        ],
        child: MaterialApp(
          locale: const Locale('ru'),
          supportedLocales: const [Locale('ru'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: PyureTheme.dark(),
          home: const AppShell(),
        ),
      );

      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      debugDefaultTargetPlatformOverride = TargetPlatform.android;
      try {
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        expect(
          find.byIcon(Icons.power_settings_new_rounded),
          findsOneWidget,
        );
        expect(find.byTooltip('Закрыть приложение'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }

      debugDefaultTargetPlatformOverride = TargetPlatform.windows;
      try {
        await tester.pumpWidget(buildApp());
        await tester.pumpAndSettle();
        expect(find.byIcon(Icons.power_settings_new_rounded), findsNothing);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  });

  group('v3.4 nameless backdrops, strict media button click & cleanup', () {
    testWidgets('settings backdrop picker shows 3 nameless square tiles (2 photos + black)', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final backend = _TestPlaybackBackend();
      addTearDown(backend.dispose);

      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
            appDatabaseProvider.overrideWithValue(_TestAppDatabase(const [])),
            musicStorageSourceProvider.overrideWithValue(
              _TestMusicStorageSource(),
            ),
            audioPlaybackBackendProvider.overrideWithValue(backend),
            systemMediaBridgeProvider.overrideWithValue(_RecordingBridge()),
          ],
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: PyureTheme.dark(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showPyureSettingsSheet(context),
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      final tiles = find.byType(AspectRatio);
      expect(tiles, findsNWidgets(2));
      expect(
        find.descendant(of: tiles, matching: find.byType(Text)),
        findsNothing,
      );
      expect(find.text('Севастополь — Пирс'), findsNothing);
      expect(find.text('Севастополь — Бухта'), findsNothing);
      expect(find.text('Без фото'), findsNothing);
    });
  });

  group('v3.5 2x2 Android home screen widget', () {
    test('computeProgressPermille clamps and scales accurately', () {
      expect(
        HomeWidgetBridge.computeProgressPermille(
          const Duration(seconds: 10),
          Duration.zero,
        ),
        0,
      );
      expect(
        HomeWidgetBridge.computeProgressPermille(
          Duration.zero,
          const Duration(seconds: 200),
        ),
        0,
      );
      expect(
        HomeWidgetBridge.computeProgressPermille(
          const Duration(seconds: 100),
          const Duration(seconds: 200),
        ),
        500,
      );
      expect(
        HomeWidgetBridge.computeProgressPermille(
          const Duration(seconds: 200),
          const Duration(seconds: 200),
        ),
        1000,
      );
      expect(
        HomeWidgetBridge.computeProgressPermille(
          const Duration(seconds: 250),
          const Duration(seconds: 200),
        ),
        1000,
      );
    });

    testWidgets('showPyureNowPlayingSheet prevents duplicate stacked sheets', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final prefs = await SharedPreferences.getInstance();
      final backend = _TestPlaybackBackend();
      addTearDown(backend.dispose);
      const track = Track(
        id: 1,
        title: 'Widget Track',
        artist: 'Artist',
        album: 'Album',
        albumKey: 'album:1',
        sourceUri: '/tmp/widget.flac',
        folderUri: '/tmp',
        parentFolderName: 'tmp',
        durationMs: 180000,
        addedAtEpochMs: 1,
        fileSizeBytes: 1024,
        lastModifiedMs: 1,
      );

      late BuildContext capturedContext;
      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(prefs)),
          appDatabaseProvider.overrideWithValue(_TestAppDatabase(const [track])),
          musicStorageSourceProvider.overrideWithValue(
            _TestMusicStorageSource(),
          ),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(_RecordingBridge()),
        ],
      );
      addTearDown(container.dispose);

      await container.read(playerProvider.notifier).playQueue(
        const [track],
        initialIndex: 0,
      );

      await tester.pumpWidget(
        UncontrolledProviderScope(
          container: container,
          child: MaterialApp(
            locale: const Locale('ru'),
            supportedLocales: const [Locale('ru'), Locale('en')],
            localizationsDelegates: GlobalMaterialLocalizations.delegates,
            theme: PyureTheme.dark(),
            home: Scaffold(
              body: Builder(
                builder: (context) {
                  capturedContext = context;
                  return const SizedBox.shrink();
                },
              ),
            ),
          ),
        ),
      );

      expect(isPyureNowPlayingSheetOpen, isFalse);
      unawaited(showPyureNowPlayingSheet(capturedContext));
      unawaited(showPyureNowPlayingSheet(capturedContext));
      await tester.pumpAndSettle();

      expect(isPyureNowPlayingSheetOpen, isTrue);
      expect(find.byType(NowPlayingSheet), findsOneWidget);

      Navigator.of(capturedContext).pop();
      await tester.pumpAndSettle();
      expect(isPyureNowPlayingSheetOpen, isFalse);
    });

    test('Android 2x2 widget XML uses transparent canvas and sharp 1:1 renderer', () {
      final layout = File(
        'android/app/src/main/res/layout/widget_pyure_2x2.xml',
      ).readAsStringSync();
      final info = File(
        'android/app/src/main/res/xml/pyure_widget_info.xml',
      ).readAsStringSync();
      final provider = File(
        'android/app/src/main/kotlin/com/pyure/player/PyureWidgetProvider.kt',
      ).readAsStringSync();

      expect(layout, contains('@android:color/transparent'));
      expect(layout, contains('widget_canvas'));
      expect(layout, contains('fitCenter'));
      expect(info, contains('android:targetCellWidth="2"'));
      expect(info, contains('android:targetCellHeight="2"'));
      expect(provider, contains('onAppWidgetOptionsChanged'));
      expect(provider, contains('computeSafeSquareSideDp'));
    });
  });

  group('v3.6 Android PackageInstaller self-updater fixes', () {
    test('UpdateNotifier handles PackageInstaller success, abort, and failure codes', () async {
      final container = ProviderContainer();
      addTearDown(container.dispose);

      final notifier = container.read(updateProvider.notifier);

      await notifier.handleAndroidInstallEvent(
        const AndroidInstallEvent(status: AndroidInstallStatus.aborted, code: 3),
      );
      expect(container.read(updateProvider).phase, AppUpdatePhase.downloaded);
      expect(container.read(updateProvider).errorMessage, isNull);

      await notifier.handleAndroidInstallEvent(
        const AndroidInstallEvent(
          status: AndroidInstallStatus.failure,
          code: 5,
          message: 'signatures do not match',
        ),
      );
      expect(container.read(updateProvider).phase, AppUpdatePhase.error);
      expect(container.read(updateProvider).errorMessage, contains('подписи'));

      await notifier.handleAndroidInstallEvent(
        const AndroidInstallEvent(status: AndroidInstallStatus.failure, code: 6),
      );
      expect(container.read(updateProvider).phase, AppUpdatePhase.error);
      expect(container.read(updateProvider).errorMessage, contains('места'));

      await notifier.handleAndroidInstallEvent(
        const AndroidInstallEvent(status: AndroidInstallStatus.failure, code: 4),
      );
      expect(container.read(updateProvider).phase, AppUpdatePhase.error);
      expect(container.read(updateProvider).errorMessage, contains('повреждён'));

      await notifier.handleAndroidInstallEvent(
        const AndroidInstallEvent(status: AndroidInstallStatus.success),
      );
      expect(container.read(updateProvider).phase, AppUpdatePhase.upToDate);
      expect(container.read(updateProvider).availableRelease, isNull);
    });

    test('PlatformUpdaterBridge uses PackageInstaller.Session and abandons stale sessions', () {
      final src = File(
        'android/app/src/standard/kotlin/com/pyure/player/PlatformUpdaterBridge.kt',
      ).readAsStringSync();
      expect(src, contains('PackageInstaller.SessionParams'));
      expect(src, contains('abandonSession'));
      expect(src, contains('RECEIVER_NOT_EXPORTED'));
    });
  });

  group('v3.8 clean release notes & top-aligned sharp widget', () {
    test('AppReleaseInfo strips markdown symbols, files list, and commit markers', () {
      final info = AppReleaseInfo.fromGitHubJson({
        'tag_name': 'v3.8',
        'html_url': 'https://github.com/mopspashka/Pyure/releases/tag/v3.8',
        'body':
            '### What\'s new (v3.8)\n'
            '**Cleaned up** `release` notes.\n\n'
            'Убрана **лишняя** разметка.\n\n'
            '### Files / Файлы\n'
            '- `Pyure-3.8.0-android.apk` — Android 7+\n\n'
            '<!-- pyure-commit: 1234567890abcdef -->',
        'assets': const <Object>[],
      });
      expect(info, isNotNull);
      expect(info!.buildCommit, '1234567890abcdef');
      expect(info.notes, isNot(contains('###')));
      expect(info.notes, isNot(contains('**')));
      expect(info.notes, isNot(contains('`')));
      expect(info.notes, isNot(contains('Files')));
      expect(info.notes, isNot(contains('android.apk')));
      expect(info.notes, contains('Cleaned up release notes.'));
      expect(info.notes, contains('Убрана лишняя разметка.'));
    });

    test('PyureWidgetProvider defines computeMinSafeTopDp for higher alignment', () {
      final src = File(
        'android/app/src/main/kotlin/com/pyure/player/PyureWidgetProvider.kt',
      ).readAsStringSync();
      expect(src, contains('computeMinSafeTopDp'));
    });
  });
}

class _RecordingBridge implements SystemMediaBridge {
  MediaControlCallbacks? boundCallbacks;
  Track? lastTrack;
  bool? lastPlaying;
  int activatedCount = 0;
  int stoppedCount = 0;
  bool disposed = false;

  @override
  void bindCallbacks(MediaControlCallbacks callbacks) {
    boundCallbacks = callbacks;
  }

  @override
  Future<void> activateAudioSession() async {
    activatedCount++;
  }

  @override
  Future<void> updateTrackMetadata(Track? track, Duration duration) async {
    lastTrack = track;
  }

  @override
  Future<void> updatePlaybackState({
    required bool hasTrack,
    required bool isPlaying,
    required bool isLoading,
    required Duration position,
  }) async {
    lastPlaying = isPlaying;
  }

  @override
  Future<void> stopAndDismiss() async {
    stoppedCount++;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}
