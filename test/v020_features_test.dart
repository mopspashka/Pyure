import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'package:pyure/app/app.dart';
import 'package:pyure/core/database/app_database.dart';
import 'package:pyure/core/models/audio_output_device.dart';
import 'package:pyure/core/models/playlist.dart';
import 'package:pyure/core/models/search_by_mode.dart';
import 'package:pyure/core/models/track.dart';
import 'package:pyure/core/models/track_sort_order.dart';
import 'package:pyure/core/platform/music_source.dart';
import 'package:pyure/core/platform/portable_storage.dart';
import 'package:pyure/core/platform/windows_music_source.dart';
import 'package:pyure/core/preferences/app_preferences.dart';
import 'package:pyure/core/update/app_updater_service.dart';
import 'package:pyure/core/utils/cue_parser.dart';
import 'package:pyure/core/utils/m3u_codec.dart';
import 'package:pyure/features/library/data/folder_tree.dart';
import 'package:pyure/features/library/data/library_scanner_service.dart';
import 'package:pyure/features/library/presentation/folders_tab.dart';
import 'package:pyure/features/library/presentation/library_provider.dart';
import 'package:pyure/features/player/data/audio_playback_backend.dart';
import 'package:pyure/features/player/domain/playback_models.dart';
import 'package:pyure/features/player/data/system_media_bridge.dart';
import 'package:pyure/features/player/presentation/now_playing_sheet.dart';
import 'package:pyure/features/player/presentation/player_provider.dart';
import 'package:pyure/features/playlists/presentation/playlists_tab.dart';
import 'package:pyure/features/update/presentation/update_provider.dart';

void main() {
  initDesktopDatabaseIfNeeded();

  group('Portable Windows и JsonFileKeyValueStore', () {
    test('определяет маркер portable и сохраняет настройки в локальный JSON', () async {
      final dir = Directory.systemTemp.createTempSync('pyure_portable_test_');
      try {
        expect(PortableStorage.detectPortableInDirectory(dir), isFalse);
        File(p.join(dir.path, 'portable')).createSync();
        expect(PortableStorage.detectPortableInDirectory(dir), isTrue);

        final prefsFile = File(p.join(dir.path, 'pyure_data', 'pyure_prefs.json'));
        final store = await JsonFileKeyValueStore.open(prefsFile);
        final prefs = AppPreferences.fromStore(store);

        await prefs.setReplayGainMode(ReplayGainMode.track);
        await prefs.setAudioDeviceId('wasapi/fiio');
        await prefs.setVolume(0.65);

        final reopened = AppPreferences.fromStore(
          await JsonFileKeyValueStore.open(prefsFile),
        );
        expect(reopened.getReplayGainMode(), ReplayGainMode.track);
        expect(reopened.getAudioDeviceId(), 'wasapi/fiio');
        expect(reopened.getVolume(), closeTo(0.65, 0.001));
      } finally {
        dir.deleteSync(recursive: true);
      }
    });

    test('selectReleaseAsset выбирает portable.zip в Portable Windows режиме', () {
      const release = AppReleaseInfo(
        tagName: 'v0.2.0',
        version: '0.2.0',
        releaseUrl: kGitHubReleasesPageUrl,
        notes: 'Release notes',
        assets: [
          AppReleaseAsset(
            name: 'Pyure-0.2.0-windows-x64-setup.exe',
            downloadUrl: 'https://example.com/setup.exe',
            sizeBytes: 18000000,
          ),
          AppReleaseAsset(
            name: 'Pyure-0.2.0-windows-x64-portable.zip',
            downloadUrl: 'https://example.com/portable.zip',
            sizeBytes: 19000000,
          ),
        ],
      );

      expect(
        selectReleaseAsset(
          release,
          AppUpdateTargetPlatform.windows,
          isPortableWindows: true,
        )?.name,
        'Pyure-0.2.0-windows-x64-portable.zip',
      );
      expect(
        selectReleaseAsset(
          release,
          AppUpdateTargetPlatform.windows,
          isPortableWindows: false,
        )?.name,
        'Pyure-0.2.0-windows-x64-setup.exe',
      );
    });
  });

  group('SHA-256 верификация обновлений', () {
    test('parseSha256Sums разбирает стандартный формат sha256sum', () {
      final hashA = 'a' * 64;
      final hashB = 'B' * 64;
      final parsed = parseSha256Sums('''
# Release checksums
$hashA  Pyure-0.2.0-android.apk
$hashB *dist/Pyure-0.2.0-windows-x64-setup.exe
''');

      expect(parsed['pyure-0.2.0-android.apk'], hashA);
      expect(
        parsed['pyure-0.2.0-windows-x64-setup.exe'],
        hashB.toLowerCase(),
      );
    });

    test('downloadAsset принимает совпавший SHA-256 и отклоняет подменённый файл', () async {
      await HttpOverrides.runWithHttpOverrides(() async {
        final payload = List<int>.generate(1100 * 1024, (i) => (i * 7) & 0xFF);
        final validHash = sha256.convert(payload).toString();
        final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        server.listen((req) {
          req.response.contentLength = payload.length;
          req.response.add(payload);
          req.response.close();
        });
        final tempDir = Directory.systemTemp.createTempSync('pyure_sha_upd_');
        try {
          final service = AppUpdaterService();
          final asset = AppReleaseAsset(
            name: 'Pyure-0.2.0-windows-x64-setup.exe',
            downloadUrl:
                'http://127.0.0.1:${server.port}/Pyure-0.2.0-windows-x64-setup.exe',
            sizeBytes: payload.length,
          );

          final okFile = await service.downloadAsset(
            asset: asset,
            targetDir: tempDir,
            expectedSha256: validHash,
            handle: UpdateDownloadHandle(),
            onProgress: (_, _) {},
          );
          expect(okFile.existsSync(), isTrue);

          await expectLater(
            service.downloadAsset(
              asset: asset,
              targetDir: tempDir,
              expectedSha256: '0' * 64,
              handle: UpdateDownloadHandle(),
              onProgress: (_, _) {},
            ),
            throwsA(isA<FormatException>()),
          );
          expect(
            File('${okFile.path}.part').existsSync(),
            isFalse,
          );
        } finally {
          await server.close(force: true);
          tempDir.deleteSync(recursive: true);
        }
      }, _RealHttpOverrides());
    });
  });

  group('CUE-листы и кодировки', () {
    test('CueSheetParser разбирает UTF-8 и Windows-1251 листы и таймкоды 75 fps', () {
      expect(CueSheetParser.cueTimeToMs(6, 9, 20), 369267);

      const utfCue = '''
REM DATE 1994
PERFORMER "Darkthrone"
TITLE "Transilvanian Hunger"
FILE "CDImage.wav" WAVE
  TRACK 01 AUDIO
    TITLE "Transilvanian Hunger"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "Over fjell og gjennom torner"
    INDEX 00 06:07:50
    INDEX 01 06:09:20
''';
      final sheet = CueSheetParser.parse(utfCue);
      expect(sheet, isNotNull);
      expect(sheet!.albumTitle, 'Transilvanian Hunger');
      expect(sheet.albumArtist, 'Darkthrone');
      expect(sheet.tracks.length, 2);
      expect(sheet.tracks[0].startMs, 0);
      expect(sheet.tracks[0].endMs, 369267);
      expect(sheet.tracks[1].startMs, 369267);
      expect(sheet.tracks[1].endMs, isNull);

      // Проверка Windows-1251 кириллицы: "Кино" / "Группа крови".
      final cp1251Bytes = Uint8List.fromList([
        ...ascii.encode('PERFORMER "'),
        0xCA, 0xE8, 0xED, 0xEE, // Кино
        ...ascii.encode('"\r\nTITLE "'),
        0xC3, 0xF0, 0xF3, 0xEF, 0xEF, 0xE0, // Группа
        ...ascii.encode('"\r\nFILE "Disc.flac" WAVE\r\n  TRACK 01 AUDIO\r\n    TITLE "'),
        0xD2, 0xF0, 0xE5, 0xEA, // Трек
        ...ascii.encode('"\r\n    INDEX 01 00:00:00\r\n'),
      ]);
      final ruSheet = CueSheetParser.parseBytes(cp1251Bytes);
      expect(ruSheet, isNotNull);
      expect(ruSheet!.albumArtist, 'Кино');
      expect(ruSheet.albumTitle, 'Группа');
      expect(ruSheet.tracks.first.title, 'Трек');

      // Сопоставление WAV в CUE с реальным .flac файлом.
      final matched = CueSheetParser.matchAudioEntry<String>(
        'CDImage.wav',
        const ['CDImage.flac'],
        (f) => f,
      );
      expect(matched, 'CDImage.flac');
    });

    test('LibraryScannerService делит целый файл по .cue на виртуальные треки', () async {
      final dir = Directory.systemTemp.createTempSync('pyure_cue_scan_');
      try {
        final albumDir = Directory(p.join(dir.path, 'Pantera', 'Far Beyond'))
          ..createSync(recursive: true);
        final audioFile = File(p.join(albumDir.path, 'AlbumImage.flac'));
        // Записываем минимальный непустой файл (парсер фолбэкнет без падений).
        audioFile.writeAsBytesSync(Uint8List(256));

        final cueFile = File(p.join(albumDir.path, 'AlbumImage.cue'));
        cueFile.writeAsStringSync('''
PERFORMER "Pantera"
TITLE "Far Beyond Driven"
FILE "AlbumImage.wav" WAVE
  TRACK 01 AUDIO
    TITLE "Strength Beyond Strength"
    INDEX 01 00:00:00
  TRACK 02 AUDIO
    TITLE "Becoming"
    INDEX 01 03:38:00
''');

        final db = AppDatabase(overridePath: p.join(dir.path, 'lib.db'));
        final storage = WindowsMusicStorageSource();
        final scanner = LibraryScannerService(
          storageSource: storage,
          database: db,
          overrideArtworkDir: Directory(p.join(dir.path, 'art')),
        );
        final folder = MusicFolderRef(
          uri: dir.path,
          displayName: 'Music',
          isSafTree: false,
        );

        await scanner.scanFolder(folder, onProgress: (_) {});
        final tracks = await db.getAllTracks(sortOrder: TrackSortOrder.album);
        expect(tracks.length, 2);
        expect(tracks[0].title, 'Strength Beyond Strength');
        expect(tracks[0].sourceUri, '${audioFile.path}#cue=1');
        expect(tracks[0].mediaSourceUri, audioFile.path);
        expect(tracks[0].cueStartMs, 0);
        expect(tracks[0].cueEndMs, 218000);
        expect(tracks[0].durationMs, 218000);
        expect(tracks[0].relativeFolderPath, 'Pantera/Far Beyond');
        expect(tracks[1].cueStartMs, 218000);
        expect(tracks[1].cueEndMs, isNull);
        await db.close();
      } finally {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {
          // Windows FFI sqlite может удерживать файл 10-50мс после close() в тестах.
        }
      }
    });
  });

  group('ReplayGain, Аудиовыход, Gapless, CUE-воспроизведение и Таймер сна', () {
    test('PlayerNotifier управляет ReplayGain, устройством вывода, gapless и таймером сна', () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      final backend = _FakePlaybackBackend();

      const tracks = [
        Track(
          id: 1,
          title: 'Part I',
          artist: 'Band',
          album: 'Concept',
          albumKey: 'album:concept',
          trackNumber: 1,
          sourceUri: r'C:\Music\01.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Music',
          durationMs: 120000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 5000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Part II',
          artist: 'Band',
          album: 'Concept',
          albumKey: 'album:concept',
          trackNumber: 2,
          sourceUri: r'C:\Music\02.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Music',
          durationMs: 150000,
          addedAtEpochMs: 1001,
          fileSizeBytes: 5100,
          lastModifiedMs: 1001,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(tracks)),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      await Future<void>.delayed(const Duration(milliseconds: 10));

      // 1. ReplayGain & Audio Device
      await notifier.setReplayGainMode(ReplayGainMode.track);
      expect(container.read(playerProvider).replayGainMode, ReplayGainMode.track);
      expect(backend.lastReplayGainMode, ReplayGainMode.track);

      await notifier.setAudioDevice('wasapi/dac');
      expect(container.read(playerProvider).selectedAudioDeviceId, 'wasapi/dac');
      expect(backend.lastAudioDeviceId, 'wasapi/dac');

      // 2. True Gapless: старт трека 1 планирует трек 2, событие advance переключает без повторного open()
      await notifier.playQueue(tracks, initialIndex: 0, queueAlbumKey: 'album:concept');
      await Future<void>.delayed(Duration.zero);
      expect(backend.queuedNextSource, r'C:\Music\02.flac');
      final opensBeforeGapless = backend.openCalls.length;

      backend.emitGaplessAdvance(r'C:\Music\02.flac');
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).currentIndex, 1);
      expect(container.read(playerProvider).currentTrack?.title, 'Part II');
      expect(backend.openCalls.length, opensBeforeGapless);

      // 3. Таймер сна "После текущего трека" отключает gapless-предзагрузку и останавливает по завершении
      notifier.setSleepAfterCurrentTrack();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).sleepAfterCurrentTrack, isTrue);
      expect(backend.queuedNextSource, isNull);

      backend.emitCompleted();
      await Future<void>.delayed(Duration.zero);
      expect(container.read(playerProvider).isPlaying, isFalse);
      expect(container.read(playerProvider).hasSleepTimer, isFalse);

      // 4. Таймер сна по длительности
      await notifier.togglePlayPause();
      expect(container.read(playerProvider).isPlaying, isTrue);
      notifier.setSleepTimer(const Duration(milliseconds: 40));
      expect(container.read(playerProvider).hasSleepTimer, isTrue);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(container.read(playerProvider).isPlaying, isFalse);
      expect(container.read(playerProvider).hasSleepTimer, isFalse);
    });

    test('PlayerNotifier бесшовно переключает смежные CUE-треки внутри одного файла', () async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      final backend = _FakePlaybackBackend();

      const cueTracks = [
        Track(
          id: 10,
          title: 'Intro Cue',
          artist: 'Band',
          album: 'Live LP',
          albumKey: 'album:live lp',
          trackNumber: 1,
          sourceUri: r'C:\Music\Live.flac#cue=1',
          folderUri: r'C:\Music',
          parentFolderName: 'Live',
          durationMs: 100000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 50000,
          lastModifiedMs: 1000,
          cueStartMs: 0,
          cueEndMs: 100000,
        ),
        Track(
          id: 11,
          title: 'Second Cue',
          artist: 'Band',
          album: 'Live LP',
          albumKey: 'album:live lp',
          trackNumber: 2,
          sourceUri: r'C:\Music\Live.flac#cue=2',
          folderUri: r'C:\Music',
          parentFolderName: 'Live',
          durationMs: 140000,
          addedAtEpochMs: 1001,
          fileSizeBytes: 50000,
          lastModifiedMs: 1000,
          cueStartMs: 100000,
          cueEndMs: 240000,
        ),
      ];

      final container = ProviderContainer(
        overrides: [
          appPreferencesProvider.overrideWithValue(AppPreferences(sp)),
          appDatabaseProvider.overrideWithValue(_FakeAppDatabase(cueTracks)),
          musicStorageSourceProvider.overrideWithValue(_FakeMusicStorageSource()),
          audioPlaybackBackendProvider.overrideWithValue(backend),
          systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
        ],
      );
      addTearDown(() async {
        container.dispose();
        await backend.dispose();
      });

      final notifier = container.read(playerProvider.notifier);
      await notifier.playQueue(cueTracks, initialIndex: 0, queueAlbumKey: 'album:live lp');
      expect(backend.openCalls.last.$1, r'C:\Music\Live.flac');
      expect(container.read(playerProvider).duration, const Duration(milliseconds: 100000));

      // Пересечение границы cueEndMs = 100000 без вызова повторного open().
      final openCount = backend.openCalls.length;
      backend.emitPosition(const Duration(milliseconds: 100500));
      await Future<void>.delayed(Duration.zero);

      expect(container.read(playerProvider).currentIndex, 1);
      expect(container.read(playerProvider).currentTrack?.title, 'Second Cue');
      expect(container.read(playerProvider).duration, const Duration(milliseconds: 140000));
      expect(backend.openCalls.length, openCount);

      // Перемотка внутри второго CUE-трека (+15s) физически перематывает на cueStartMs + 15s (115s).
      await notifier.seek(const Duration(seconds: 15));
      expect(backend.seekCalls.last, const Duration(seconds: 115));
    });
  });

  group('Дерево папок, SQLite v3 плейлисты и M3U/M3U8', () {
    test('LibraryFolderTreeBuilder строит вложенные папки и навигацию FoldersTab', () async {
      const tracks = [
        Track(
          id: 1,
          title: 'Kathaarian Life Code',
          artist: 'Darkthrone',
          album: 'A Blaze in the Northern Sky',
          albumKey: 'album:blaze',
          trackNumber: 1,
          sourceUri: r'C:\Music\Metal\Black\Darkthrone\01.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Darkthrone',
          relativeFolderPath: 'Metal/Black/Darkthrone',
          durationMs: 639000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 10000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Root Track',
          artist: 'Solo',
          album: 'Без альбома',
          albumKey: '__no_album__',
          sourceUri: r'C:\Music\solo.mp3',
          folderUri: r'C:\Music',
          parentFolderName: '',
          relativeFolderPath: '',
          durationMs: 180000,
          addedAtEpochMs: 1001,
          fileSizeBytes: 5000,
          lastModifiedMs: 1001,
        ),
      ];

      final tree = LibraryFolderTreeBuilder.build(
        tracks: tracks,
        rootName: 'Musikk',
      );
      expect(tree.subfolders.length, 1);
      expect(tree.subfolders.first.name, 'Metal');
      expect(tree.directTracks.length, 1);
      expect(tree.totalTrackCount, 2);

      final darkthroneNode = LibraryFolderTreeBuilder.resolveNode(
        tree,
        'Metal/Black/Darkthrone',
      );
      expect(darkthroneNode.directTracks.single.title, 'Kathaarian Life Code');
    });

    test('Миграция SQLite v2 -> v3, операции над плейлистами и M3U8 кодек', () async {
      final dir = Directory.systemTemp.createTempSync('pyure_db_v3_test_');
      try {
        final dbPath = p.join(dir.path, 'mig.db');
        // Создаём БД старой схемы v2 без relative_folder_path / cue_start_ms / playlists.
        final legacyDb = await openDatabase(
          dbPath,
          version: 2,
          onCreate: (db, version) async {
            await db.execute('''
              CREATE TABLE tracks (
                id INTEGER PRIMARY KEY AUTOINCREMENT,
                title TEXT NOT NULL,
                artist TEXT NOT NULL,
                album TEXT NOT NULL,
                album_key TEXT NOT NULL,
                title_norm TEXT NOT NULL,
                artist_norm TEXT NOT NULL,
                album_norm TEXT NOT NULL,
                track_number INTEGER,
                source_uri TEXT NOT NULL UNIQUE,
                folder_uri TEXT NOT NULL,
                parent_folder_name TEXT NOT NULL,
                duration_ms INTEGER NOT NULL,
                artwork_path TEXT,
                added_at_epoch_ms INTEGER NOT NULL,
                file_size_bytes INTEGER NOT NULL,
                last_modified_ms INTEGER NOT NULL
              )
            ''');
            await db.insert('tracks', {
              'title': 'Legacy Song',
              'artist': 'Artist',
              'album': 'Old Album',
              'album_key': 'album:old album',
              'title_norm': 'legacy song',
              'artist_norm': 'artist',
              'album_norm': 'old album',
              'track_number': 1,
              'source_uri': r'C:\Music\Old Album\legacy.mp3',
              'folder_uri': r'C:\Music',
              'parent_folder_name': 'Old Album',
              'duration_ms': 200000,
              'artwork_path': null,
              'added_at_epoch_ms': 1000,
              'file_size_bytes': 4000,
              'last_modified_ms': 1000,
            });
          },
        );
        await legacyDb.close();

        final db = AppDatabase(overridePath: dbPath);
        final loaded = await db.getAllTracks();
        expect(loaded.length, 1);
        expect(loaded.first.title, 'Legacy Song');
        expect(loaded.first.cueStartMs, isNull);

        // CRUD плейлистов в реальной SQLite.
        const addedTrack = Track(
          id: 2,
          title: 'Second Track',
          artist: 'Кино',
          album: 'Звезда',
          albumKey: 'album:звезда',
          sourceUri: r'C:\Music\Kino\second.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Kino',
          relativeFolderPath: 'Kino',
          durationMs: 245000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 9000,
          lastModifiedMs: 2000,
        );

        final created = await db.createPlaylist(
          'Ночной драйв',
          initialTracks: [loaded.first, addedTrack],
        );
        expect(created.name, 'Ночной драйв');
        expect(created.trackCount, 2);

        await db.reorderPlaylistTrack(created.id, 1, 0);
        final reordered = await db.getPlaylistTracks(created.id);
        expect(reordered.map((t) => t.title).toList(), [
          'Second Track',
          'Legacy Song',
        ]);

        // M3U8 export -> parse -> resolve round-trip.
        final m3u8 = M3uCodec.encode(
          reordered,
          playlistName: 'Ночной драйв',
          baseDirPath: r'C:\Music',
        );
        final parsed = M3uCodec.parse(m3u8, baseDirPath: r'C:\Music');
        expect(parsed.playlistName, 'Ночной драйв');
        expect(parsed.entries.length, 2);
        final resolved = M3uCodec.resolveEntries(
          parsed: parsed,
          libraryTracks: [loaded.first, addedTrack],
          onlineTracks: const [],
        );
        expect(resolved.length, 2);
        expect(resolved.first.title, 'Second Track');

        await db.removeTrackFromPlaylist(created.id, 0);
        expect((await db.getPlaylistTracks(created.id)).length, 1);
        await db.renamePlaylist(created.id, 'Избранное');
        expect((await db.getPlaylists()).single.name, 'Избранное');
        await db.deletePlaylist(created.id);
        expect(await db.getPlaylists(), isEmpty);

        await db.close();
      } finally {
        try {
          dir.deleteSync(recursive: true);
        } catch (_) {}
      }
    });

    testWidgets('UI вкладок Папки, Плейлисты и Настройки работают корректно', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      const tracks = [
        Track(
          id: 1,
          title: 'Freezing Moon',
          artist: 'Mayhem',
          album: 'De Mysteriis Dom Sathanas',
          albumKey: 'album:mysteriis',
          trackNumber: 1,
          sourceUri: r'C:\Music\Black\Mayhem\01.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Mayhem',
          relativeFolderPath: 'Black/Mayhem',
          durationMs: 382000,
          addedAtEpochMs: 1000,
          fileSizeBytes: 8000,
          lastModifiedMs: 1000,
        ),
        Track(
          id: 2,
          title: 'Funeral Fog',
          artist: 'Mayhem',
          album: 'De Mysteriis Dom Sathanas',
          albumKey: 'album:mysteriis',
          trackNumber: 2,
          sourceUri: r'C:\Music\Black\Mayhem\02.flac',
          folderUri: r'C:\Music',
          parentFolderName: 'Mayhem',
          relativeFolderPath: 'Black/Mayhem',
          durationMs: 347000,
          addedAtEpochMs: 2000,
          fileSizeBytes: 7500,
          lastModifiedMs: 1000,
        ),
      ];
      final db = _FakeAppDatabase(tracks);
      final backend = _FakePlaybackBackend();
      addTearDown(backend.dispose);

      tester.view.physicalSize = const Size(900, 800);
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
            audioPlaybackBackendProvider.overrideWithValue(backend),
            systemMediaBridgeProvider.overrideWithValue(NoopSystemMediaBridge()),
          ],
          child: const PyureApp(),
        ),
      );
      await tester.pumpAndSettle();

      // 1. Открываем вкладку «Ещё» -> «Папки» и углубляемся по папкам Black -> Mayhem.
      await tester.tap(find.text('Ещё'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Папки'));
      await tester.pumpAndSettle();
      expect(find.byType(FoldersTab), findsOneWidget);
      expect(find.text('Black'), findsOneWidget);
      await tester.tap(find.text('Black'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Mayhem'));
      await tester.pumpAndSettle();
      expect(find.text('Freezing Moon'), findsOneWidget);

      // 2. Возвращаемся в «Ещё» -> «Плейлисты», создаём плейлист.
      await tester.tap(find.text('Ещё').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Плейлисты'));
      await tester.pumpAndSettle();
      expect(find.byType(PlaylistsTab), findsOneWidget);
      await tester.tap(find.text('Создать'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Best Black Metal');
      await tester.tap(find.widgetWithText(FilledButton, 'Создать').last);
      await tester.pumpAndSettle();
      expect(find.text('Best Black Metal'), findsOneWidget);

      // 3. Открываем «Настройки» и переключаем ReplayGain + Audio Output.
      await tester.tap(find.text('Настройки'));
      await tester.pumpAndSettle();
      expect(find.text('ReplayGain (нормализация громкости)'), findsOneWidget);
      expect(find.text('Устройство аудиовывода'), findsOneWidget);
      await tester.tap(find.text('По треку'));
      await tester.pumpAndSettle();
      expect(backend.lastReplayGainMode, ReplayGainMode.track);
      await tester.tap(find.byTooltip('Закрыть'));
      await tester.pumpAndSettle();

      // 4. Запускаем трек, открываем NowPlayingSheet -> Таймер сна + Добавить в плейлист.
      await tester.tap(find.text('Альбомы'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('De Mysteriis Dom Sathanas'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Freezing Moon'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Freezing Moon').last);
      await tester.pumpAndSettle();
      expect(find.byType(NowPlayingSheet), findsOneWidget);

      await tester.tap(find.byTooltip('Добавить в плейлист'));
      await tester.pumpAndSettle();
      expect(find.text('Best Black Metal'), findsOneWidget);
      await tester.tap(find.text('Best Black Metal'));
      await tester.pumpAndSettle();
      expect(
        (await db.getPlaylistTracks(1)).single.title,
        'Freezing Moon',
      );

      await tester.tap(find.byTooltip('Таймер сна'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('После текущего трека'));
      await tester.pumpAndSettle();
      expect(find.text('Остановка после текущего трека'), findsOneWidget);
    });

    testWidgets('F-Droid режим полностью скрывает UI самообновления и не ходит в GitHub API', (
      tester,
    ) async {
      final spyService = _FdroidSpyUpdaterService();
      final container = ProviderContainer(
        overrides: [appUpdaterServiceProvider.overrideWithValue(spyService)],
      );
      addTearDown(container.dispose);

      await container.read(updateProvider.notifier).checkForUpdates(silent: false);
      final updateState = container.read(updateProvider);
      expect(updateState.selfUpdateEnabled, isFalse);
      expect(updateState.phase, AppUpdatePhase.idle);
      expect(spyService.fetchCalled, isFalse);

      SharedPreferences.setMockInitialValues({'app_language': 'ru'});
      final sp = await SharedPreferences.getInstance();
      final db = _FakeAppDatabase(const []);
      final backend = _FakePlaybackBackend();
      addTearDown(backend.dispose);

      tester.view.physicalSize = const Size(412, 915);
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
            audioPlaybackBackendProvider.overrideWithValue(backend),
            systemMediaBridgeProvider.overrideWithValue(
              NoopSystemMediaBridge(),
            ),
            appUpdaterServiceProvider.overrideWithValue(spyService),
            updateProvider.overrideWith(_DisabledUpdateNotifier.new),
          ],
          child: const PyureApp(),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byIcon(Icons.system_update_rounded), findsNothing);

      await tester.tap(find.byTooltip('Настройки'));
      await tester.pumpAndSettle();
      expect(find.text('Обновления'), findsNothing);
      expect(find.textContaining('ReplayGain'), findsOneWidget);
    });
  });
}

class _DisabledUpdateNotifier extends UpdateNotifier {
  @override
  AppUpdateState build() => const AppUpdateState(selfUpdateEnabled: false);
}

class _FdroidSpyUpdaterService extends AppUpdaterService {
  bool fetchCalled = false;

  @override
  bool get isSelfUpdateSupported => false;

  @override
  Future<({String version, String? androidCacheDir})> readInstalledAppInfo() async =>
      (version: kCurrentAppVersion, androidCacheDir: null);

  @override
  Future<AppReleaseInfo?> fetchLatestRelease({
    String apiUrl = kGitHubLatestReleaseApi,
  }) async {
    fetchCalled = true;
    return null;
  }
}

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
  Future<void> updateTrackDuration(String sourceUri, int durationMs) async {
    if (durationMs <= 0) return;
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
    final created = track.copyWith(id: _nextOnlineId++);
    onlineTracks.insert(0, created);
    return created;
  }

  @override
  Future<void> deleteOnlineTrack(String sourceUri) async {
    onlineTracks.removeWhere((t) => t.sourceUri == sourceUri);
  }

  @override
  Future<List<Track>> searchOnlineTracks(String query) async =>
      getOnlineTracks();

  @override
  Future<List<UserPlaylist>> getPlaylists() async {
    return _playlists
        .map((p) {
          final list = _playlistTracks[p.id] ?? const [];
          return p.copyWith(trackCount: list.length);
        })
        .toList(growable: false);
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
  Future<void> renamePlaylist(int playlistId, String newName) async {}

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
    _playlistTracks.putIfAbsent(playlistId, () => <Track>[]).addAll(newTracks);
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
      final moved = list.removeAt(oldIndex);
      list.insert(newIndex, moved);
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
  Future<String> resolvePlayableSource(String sourceUri) async =>
      sourceUri.replaceFirst(RegExp(r'#cue=\d+$'), '');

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
  ReplayGainMode? lastReplayGainMode;
  String? lastAudioDeviceId;
  String? queuedNextSource;
  final List<(String source, bool play, Duration? initialSeek)> openCalls = [];
  final List<Duration> seekCalls = [];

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
    AudioOutputDevice(id: 'wasapi/dac', label: 'FiiO K7 USB DAC'),
  ];
  @override
  Duration get currentDuration => Duration.zero;

  void emitCompleted() => _completed.add(true);
  void emitPosition(Duration pos) => _position.add(pos);
  void emitGaplessAdvance(String source) => _gaplessAdvance.add(source);

  @override
  Future<void> open(
    String source, {
    required bool play,
    Duration? initialSeek,
  }) async {
    openCalls.add((source, play, initialSeek));
    currentPlaying = play;
    _playing.add(play);
  }

  @override
  Future<void> setNextGaplessSource(
    String? nextSource, {
    Duration? initialSeek,
  }) async {
    queuedNextSource = nextSource;
  }

  @override
  Future<void> play() async {
    currentPlaying = true;
    _playing.add(true);
  }

  @override
  Future<void> pause() async {
    currentPlaying = false;
    _playing.add(false);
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

class _RealHttpOverrides extends HttpOverrides {}
