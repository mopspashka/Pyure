import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import '../models/playlist.dart';
import '../models/search_by_mode.dart';
import '../models/track.dart';
import '../models/track_sort_order.dart';
import '../platform/portable_storage.dart';
import '../utils/audio_formats.dart';
import '../utils/formatters.dart';

/// Инициализирует FFI-драйвер SQLite для десктопных платформ.
void initDesktopDatabaseIfNeeded() {
  if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  }
}

/// Метаданные существующей записи в БД для инкрементального пересканирования.
class ExistingTrackRecord {
  const ExistingTrackRecord({
    required this.id,
    required this.sourceUri,
    required this.fileSizeBytes,
    required this.lastModifiedMs,
    required this.addedAtEpochMs,
    this.durationMs = 0,
    this.artworkPath,
    this.relativeFolderPath = '',
    this.cueStartMs,
  });

  final int id;
  final String sourceUri;
  final int fileSizeBytes;
  final int lastModifiedMs;
  final int addedAtEpochMs;
  final int durationMs;
  final String? artworkPath;
  final String relativeFolderPath;
  final int? cueStartMs;
}

/// Локальное хранилище треков и плейлистов на базе SQLite (`sqflite` + `sqflite_common_ffi`).
class AppDatabase {
  AppDatabase({this.overridePath});

  final String? overridePath;
  Database? _db;

  static const int _schemaVersion = 3;

  Future<Database> _getDb() async {
    if (_db != null && _db!.isOpen) return _db!;

    final String dbPath;
    if (overridePath != null) {
      dbPath = overridePath!;
    } else {
      final dataDir = await PortableStorage.resolveDataDirectory();
      dbPath = p.join(dataDir.path, 'pyure_library.db');
    }

    _db = await openDatabase(
      dbPath,
      version: _schemaVersion,
      onConfigure: (db) async {
        await db.rawQuery('PRAGMA foreign_keys = ON');
        await db.rawQuery('PRAGMA journal_mode = WAL');
        await db.rawQuery('PRAGMA synchronous = NORMAL');
        await db.rawQuery('PRAGMA temp_store = MEMORY');
      },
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
            relative_folder_path TEXT NOT NULL DEFAULT '',
            duration_ms INTEGER NOT NULL,
            artwork_path TEXT,
            added_at_epoch_ms INTEGER NOT NULL,
            file_size_bytes INTEGER NOT NULL,
            last_modified_ms INTEGER NOT NULL,
            cue_start_ms INTEGER,
            cue_end_ms INTEGER
          )
        ''');
        await db.execute(
          'CREATE INDEX idx_tracks_album_key ON tracks (album_key)',
        );
        await db.execute(
          'CREATE INDEX idx_tracks_title_norm ON tracks (title_norm)',
        );
        await db.execute(
          'CREATE INDEX idx_tracks_artist_norm ON tracks (artist_norm)',
        );
        await db.execute(
          'CREATE INDEX idx_tracks_album_norm ON tracks (album_norm)',
        );
        await db.execute(
          'CREATE INDEX idx_tracks_added_at ON tracks (added_at_epoch_ms DESC)',
        );
        await _createOnlineTracksTable(db);
        await _createPlaylistsTables(db);
      },
      onUpgrade: (db, oldVersion, newVersion) async {
        if (oldVersion < 2) {
          await _createOnlineTracksTable(db);
        }
        if (oldVersion < 3) {
          await _ensureV3Columns(db, 'tracks');
          await _createOnlineTracksTable(db);
          await _ensureV3Columns(db, 'online_tracks');
          await _createPlaylistsTables(db);
        }
      },
    );
    return _db!;
  }

  Future<void> _ensureV3Columns(Database db, String tableName) async {
    final info = await db.rawQuery('PRAGMA table_info($tableName)');
    if (info.isEmpty) return;
    final cols = {for (final r in info) r['name'] as String};
    if (!cols.contains('relative_folder_path')) {
      await db.execute(
        "ALTER TABLE $tableName ADD COLUMN relative_folder_path TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!cols.contains('cue_start_ms')) {
      await db.execute(
        'ALTER TABLE $tableName ADD COLUMN cue_start_ms INTEGER',
      );
    }
    if (!cols.contains('cue_end_ms')) {
      await db.execute(
        'ALTER TABLE $tableName ADD COLUMN cue_end_ms INTEGER',
      );
    }
  }

  Future<void> _createOnlineTracksTable(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS online_tracks (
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
        relative_folder_path TEXT NOT NULL DEFAULT '',
        duration_ms INTEGER NOT NULL,
        artwork_path TEXT,
        added_at_epoch_ms INTEGER NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        last_modified_ms INTEGER NOT NULL,
        cue_start_ms INTEGER,
        cue_end_ms INTEGER
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_online_tracks_title_norm ON online_tracks (title_norm)',
    );
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_online_tracks_added_at ON online_tracks (added_at_epoch_ms DESC)',
    );
  }

  Future<void> _createPlaylistsTables(Database db) async {
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlists (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        created_at_epoch_ms INTEGER NOT NULL,
        updated_at_epoch_ms INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE TABLE IF NOT EXISTS playlist_tracks (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        playlist_id INTEGER NOT NULL REFERENCES playlists(id) ON DELETE CASCADE,
        position INTEGER NOT NULL,
        source_uri TEXT NOT NULL,
        title TEXT NOT NULL,
        artist TEXT NOT NULL,
        album TEXT NOT NULL,
        album_key TEXT NOT NULL,
        track_number INTEGER,
        folder_uri TEXT NOT NULL,
        parent_folder_name TEXT NOT NULL,
        relative_folder_path TEXT NOT NULL DEFAULT '',
        duration_ms INTEGER NOT NULL,
        artwork_path TEXT,
        added_at_epoch_ms INTEGER NOT NULL,
        file_size_bytes INTEGER NOT NULL,
        last_modified_ms INTEGER NOT NULL,
        cue_start_ms INTEGER,
        cue_end_ms INTEGER
      )
    ''');
    await db.execute(
      'CREATE INDEX IF NOT EXISTS idx_playlist_tracks_pid ON playlist_tracks (playlist_id, position)',
    );
  }

  Future<Map<String, ExistingTrackRecord>> getExistingTrackIndex() async {
    final db = await _getDb();
    final rows = await db.query(
      'tracks',
      columns: const [
        'id',
        'source_uri',
        'file_size_bytes',
        'last_modified_ms',
        'added_at_epoch_ms',
        'duration_ms',
        'artwork_path',
        'relative_folder_path',
        'cue_start_ms',
      ],
    );

    final map = <String, ExistingTrackRecord>{};
    for (final row in rows) {
      final uri = row['source_uri'] as String;
      map[uri] = ExistingTrackRecord(
        id: row['id'] as int,
        sourceUri: uri,
        fileSizeBytes: row['file_size_bytes'] as int,
        lastModifiedMs: row['last_modified_ms'] as int,
        addedAtEpochMs: row['added_at_epoch_ms'] as int,
        durationMs: (row['duration_ms'] as int?) ?? 0,
        artworkPath: row['artwork_path'] as String?,
        relativeFolderPath: (row['relative_folder_path'] as String?) ?? '',
        cueStartMs: row['cue_start_ms'] as int?,
      );
    }
    return map;
  }

  /// Синхронизирует библиотеку с текущим набором треков одной папки.
  Future<void> syncFolderTracks({
    required String folderUri,
    required List<Track> updatedOrNewTracks,
    required Set<String> activeSourceUris,
  }) async {
    await syncFoldersTracks(
      folderUris: <String>{folderUri},
      updatedOrNewTracks: updatedOrNewTracks,
      activeSourceUris: activeSourceUris,
    );
  }

  /// Синхронизирует библиотеку с текущим набором треков нескольких корневых папок:
  /// обновляет изменённые, добавляет новые и удаляет отсутствующие файлы.
  Future<void> syncFoldersTracks({
    required Set<String> folderUris,
    required List<Track> updatedOrNewTracks,
    required Set<String> activeSourceUris,
  }) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      final existingRows = await txn.query(
        'tracks',
        columns: const ['id', 'source_uri', 'folder_uri'],
      );
      final idsToDelete = <int>[];
      final existingIdByUri = <String, int>{};

      for (final row in existingRows) {
        final id = row['id'] as int;
        final uri = row['source_uri'] as String;
        final rowFolder = row['folder_uri'] as String;
        if (!folderUris.contains(rowFolder) || !activeSourceUris.contains(uri)) {
          idsToDelete.add(id);
        } else {
          existingIdByUri[uri] = id;
        }
      }

      final batch = txn.batch();
      if (idsToDelete.isNotEmpty) {
        const chunkSize = 400;
        for (var i = 0; i < idsToDelete.length; i += chunkSize) {
          final end = (i + chunkSize < idsToDelete.length)
              ? i + chunkSize
              : idsToDelete.length;
          final slice = idsToDelete.sublist(i, end);
          final placeholders = List.filled(slice.length, '?').join(',');
          batch.delete(
            'tracks',
            where: 'id IN ($placeholders)',
            whereArgs: slice,
          );
        }
      }

      for (final track in updatedOrNewTracks) {
        final values = track.toInsertMap();
        final existingId = existingIdByUri[track.sourceUri];
        if (existingId != null) {
          batch.update(
            'tracks',
            values,
            where: 'id = ?',
            whereArgs: [existingId],
          );
        } else {
          batch.insert(
            'tracks',
            values,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      await batch.commit(noResult: true);
    });
  }

  /// Удаляет из локальной библиотеки все треки, принадлежащие указанной корневой папке.
  Future<void> deleteTracksForFolder(String folderUri) async {
    final db = await _getDb();
    await db.delete(
      'tracks',
      where: 'folder_uri = ?',
      whereArgs: [folderUri],
    );
  }

  /// Полностью очищает локальные треки (когда удалены все корневые папки).
  Future<void> deleteAllTracks() async {
    final db = await _getDb();
    await db.delete('tracks');
  }

  /// Обновляет длительность трека в базе библиотеки и снимках плейлистов.
  Future<void> updateTrackDuration(String sourceUri, int durationMs) async {
    if (durationMs <= 0 || sourceUri.isEmpty) return;
    final db = await _getDb();
    await db.update(
      'tracks',
      {'duration_ms': durationMs},
      where: 'source_uri = ?',
      whereArgs: [sourceUri],
    );
    await db.update(
      'playlist_tracks',
      {'duration_ms': durationMs},
      where: 'source_uri = ?',
      whereArgs: [sourceUri],
    );
  }

  Future<List<Track>> getAllTracks({
    TrackSortOrder sortOrder = TrackSortOrder.title,
  }) async {
    final db = await _getDb();
    final orderBy = switch (sortOrder) {
      TrackSortOrder.title => 'title_norm ASC, artist_norm ASC',
      TrackSortOrder.album =>
        'album_norm ASC, COALESCE(track_number, 999999) ASC, title_norm ASC',
      TrackSortOrder.addedAt => 'added_at_epoch_ms DESC, id DESC',
    };

    final rows = await db.query('tracks', orderBy: orderBy);
    return rows.map(Track.fromMap).toList(growable: false);
  }

  Future<List<Track>> getTracksByAlbum(String albumKey) async {
    final db = await _getDb();
    final rows = await db.query(
      'tracks',
      where: 'album_key = ?',
      whereArgs: [albumKey],
      orderBy: 'COALESCE(track_number, 999999) ASC, title_norm ASC',
    );
    return rows.map(Track.fromMap).toList(growable: false);
  }

  Future<Track?> findTrackByIdOrUri({int? id, String? sourceUri}) async {
    final db = await _getDb();
    if (sourceUri != null &&
        sourceUri.isNotEmpty &&
        isRemoteHttpSource(sourceUri)) {
      final onlineRows = await db.query(
        'online_tracks',
        where: 'source_uri = ?',
        whereArgs: [sourceUri],
        limit: 1,
      );
      if (onlineRows.isNotEmpty) return Track.fromMap(onlineRows.first);
    }
    if (id != null && !(sourceUri != null && isRemoteHttpSource(sourceUri))) {
      final rows = await db.query(
        'tracks',
        where: 'id = ?',
        whereArgs: [id],
        limit: 1,
      );
      if (rows.isNotEmpty) return Track.fromMap(rows.first);
    }
    if (sourceUri != null && sourceUri.isNotEmpty) {
      final rows = await db.query(
        'tracks',
        where: 'source_uri = ?',
        whereArgs: [sourceUri],
        limit: 1,
      );
      if (rows.isNotEmpty) return Track.fromMap(rows.first);
      final onlineRows = await db.query(
        'online_tracks',
        where: 'source_uri = ?',
        whereArgs: [sourceUri],
        limit: 1,
      );
      if (onlineRows.isNotEmpty) return Track.fromMap(onlineRows.first);
    }
    return null;
  }

  Future<List<Track>> getOnlineTracks() async {
    final db = await _getDb();
    final rows = await db.query(
      'online_tracks',
      orderBy: 'added_at_epoch_ms DESC, id DESC',
    );
    return rows.map(Track.fromMap).toList(growable: false);
  }

  Future<Track> upsertOnlineTrack(Track track) async {
    final db = await _getDb();
    final values = track.toInsertMap();
    final existing = await db.query(
      'online_tracks',
      columns: const ['id'],
      where: 'source_uri = ?',
      whereArgs: [track.sourceUri],
      limit: 1,
    );
    if (existing.isNotEmpty) {
      final existingId = existing.first['id'] as int;
      await db.update(
        'online_tracks',
        values,
        where: 'id = ?',
        whereArgs: [existingId],
      );
      return track.copyWith(id: existingId);
    }
    final newId = await db.insert('online_tracks', values);
    return track.copyWith(id: newId);
  }

  Future<void> deleteOnlineTrack(String sourceUri) async {
    final db = await _getDb();
    await db.delete(
      'online_tracks',
      where: 'source_uri = ?',
      whereArgs: [sourceUri],
    );
  }

  Future<List<Track>> searchOnlineTracks(String query) async {
    final normalized = query.trim().toLowerCase();
    if (normalized.isEmpty) return getOnlineTracks();

    final escaped = normalized
        .replaceAll(r'\', r'\\')
        .replaceAll('%', r'\%')
        .replaceAll('_', r'\_');
    final pattern = '%$escaped%';

    final db = await _getDb();
    final rows = await db.query(
      'online_tracks',
      where:
          "title_norm LIKE ? ESCAPE '\\' "
          "OR artist_norm LIKE ? ESCAPE '\\' "
          "OR album_norm LIKE ? ESCAPE '\\'",
      whereArgs: [pattern, pattern, pattern],
      orderBy: 'added_at_epoch_ms DESC, id DESC',
    );
    return rows.map(Track.fromMap).toList(growable: false);
  }

  /// Мгновенный регистронезависимый поиск (кириллица/латиница/ё→е)
  /// с фильтрацией по исполнителю или названию альбома/трека.
  Future<List<Track>> searchTracks(
    String query, {
    SearchByMode by = SearchByMode.all,
  }) async {
    final normQuery = normalizeSearchText(query);
    if (normQuery.isEmpty) return const [];

    final db = await _getDb();
    final rows = await db.query(
      'tracks',
      orderBy: 'title_norm ASC, artist_norm ASC',
    );
    final out = <Track>[];
    for (final row in rows) {
      final track = Track.fromMap(row);
      final matches = switch (by) {
        SearchByMode.all =>
          matchesNormalizedSearch(track.title, normQuery) ||
              matchesNormalizedSearch(track.artist, normQuery) ||
              matchesNormalizedSearch(track.album, normQuery),
        SearchByMode.artist => matchesNormalizedSearch(track.artist, normQuery),
        SearchByMode.title =>
          matchesNormalizedSearch(track.title, normQuery) ||
              matchesNormalizedSearch(track.album, normQuery),
      };
      if (matches) {
        out.add(track);
      }
    }
    return out;
  }

  // -------------------- Локальные плейлисты --------------------

  Future<List<UserPlaylist>> getPlaylists() async {
    final db = await _getDb();
    final rows = await db.rawQuery('''
      SELECT
        p.id,
        p.name,
        p.created_at_epoch_ms,
        p.updated_at_epoch_ms,
        COUNT(pt.id) AS track_count,
        (
          SELECT pt2.artwork_path
          FROM playlist_tracks pt2
          WHERE pt2.playlist_id = p.id AND pt2.artwork_path IS NOT NULL AND pt2.artwork_path != ''
          ORDER BY pt2.position ASC, pt2.id ASC
          LIMIT 1
        ) AS artwork_path
      FROM playlists p
      LEFT JOIN playlist_tracks pt ON pt.playlist_id = p.id
      GROUP BY p.id
      ORDER BY p.updated_at_epoch_ms DESC, p.id DESC
    ''');
    return rows
        .map(
          (r) => UserPlaylist(
            id: r['id'] as int,
            name: r['name'] as String,
            trackCount: (r['track_count'] as num?)?.toInt() ?? 0,
            createdAtEpochMs: r['created_at_epoch_ms'] as int,
            updatedAtEpochMs: r['updated_at_epoch_ms'] as int,
            artworkPath: r['artwork_path'] as String?,
          ),
        )
        .toList(growable: false);
  }

  Future<UserPlaylist> createPlaylist(
    String name, {
    List<Track> initialTracks = const [],
  }) async {
    final db = await _getDb();
    final now = DateTime.now().millisecondsSinceEpoch;
    final cleanName = name.trim().isEmpty ? 'Новый плейлист' : name.trim();
    final playlistId = await db.transaction((txn) async {
      final pid = await txn.insert('playlists', {
        'name': cleanName,
        'created_at_epoch_ms': now,
        'updated_at_epoch_ms': now,
      });
      final batch = txn.batch();
      for (var i = 0; i < initialTracks.length; i++) {
        batch.insert(
          'playlist_tracks',
          _playlistTrackRowMap(pid, i, initialTracks[i]),
        );
      }
      if (initialTracks.isNotEmpty) {
        await batch.commit(noResult: true);
      }
      return pid;
    });

    String? art;
    for (final t in initialTracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        art = t.artworkPath;
        break;
      }
    }
    return UserPlaylist(
      id: playlistId,
      name: cleanName,
      trackCount: initialTracks.length,
      createdAtEpochMs: now,
      updatedAtEpochMs: now,
      artworkPath: art,
    );
  }

  Future<void> renamePlaylist(int playlistId, String newName) async {
    final cleanName = newName.trim();
    if (cleanName.isEmpty) return;
    final db = await _getDb();
    await db.update(
      'playlists',
      {
        'name': cleanName,
        'updated_at_epoch_ms': DateTime.now().millisecondsSinceEpoch,
      },
      where: 'id = ?',
      whereArgs: [playlistId],
    );
  }

  Future<void> deletePlaylist(int playlistId) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      await txn.delete(
        'playlist_tracks',
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
      );
      await txn.delete('playlists', where: 'id = ?', whereArgs: [playlistId]);
    });
  }

  Future<List<Track>> getPlaylistTracks(int playlistId) async {
    final db = await _getDb();
    final rows = await db.query(
      'playlist_tracks',
      where: 'playlist_id = ?',
      whereArgs: [playlistId],
      orderBy: 'position ASC, id ASC',
    );
    if (rows.isEmpty) return const [];

    final uris = rows.map((r) => r['source_uri'] as String).toSet().toList();
    final liveByUri = <String, Track>{};
    const chunkSize = 400;
    for (var i = 0; i < uris.length; i += chunkSize) {
      final slice = uris.sublist(
        i,
        (i + chunkSize < uris.length) ? i + chunkSize : uris.length,
      );
      final placeholders = List.filled(slice.length, '?').join(',');
      final libRows = await db.query(
        'tracks',
        where: 'source_uri IN ($placeholders)',
        whereArgs: slice,
      );
      for (final lr in libRows) {
        final t = Track.fromMap(lr);
        liveByUri[t.sourceUri] = t;
      }
      final onlineRows = await db.query(
        'online_tracks',
        where: 'source_uri IN ($placeholders)',
        whereArgs: slice,
      );
      for (final orow in onlineRows) {
        final t = Track.fromMap(orow);
        liveByUri.putIfAbsent(t.sourceUri, () => t);
      }
    }

    return rows
        .map((row) {
          final snapshot = Track.fromMap(row);
          return liveByUri[snapshot.sourceUri] ?? snapshot;
        })
        .toList(growable: false);
  }

  Future<void> addTracksToPlaylist(int playlistId, List<Track> tracks) async {
    if (tracks.isEmpty) return;
    final db = await _getDb();
    await db.transaction((txn) async {
      final maxRes = await txn.rawQuery(
        'SELECT COALESCE(MAX(position), -1) AS max_pos FROM playlist_tracks WHERE playlist_id = ?',
        [playlistId],
      );
      var nextPos = ((maxRes.first['max_pos'] as num?)?.toInt() ?? -1) + 1;
      final batch = txn.batch();
      for (final track in tracks) {
        batch.insert(
          'playlist_tracks',
          _playlistTrackRowMap(playlistId, nextPos++, track),
        );
      }
      await batch.commit(noResult: true);
      await txn.update(
        'playlists',
        {'updated_at_epoch_ms': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  Future<void> removeTrackFromPlaylist(int playlistId, int position) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'playlist_tracks',
        columns: const ['id'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
        orderBy: 'position ASC, id ASC',
      );
      if (position < 0 || position >= rows.length) return;
      final rowId = rows[position]['id'] as int;
      await txn.delete('playlist_tracks', where: 'id = ?', whereArgs: [rowId]);

      final batch = txn.batch();
      var newPos = 0;
      for (var i = 0; i < rows.length; i++) {
        if (i == position) continue;
        batch.update(
          'playlist_tracks',
          {'position': newPos++},
          where: 'id = ?',
          whereArgs: [rows[i]['id']],
        );
      }
      await batch.commit(noResult: true);
      await txn.update(
        'playlists',
        {'updated_at_epoch_ms': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  Future<void> reorderPlaylistTrack(
    int playlistId,
    int oldIndex,
    int newIndex,
  ) async {
    final db = await _getDb();
    await db.transaction((txn) async {
      final rows = await txn.query(
        'playlist_tracks',
        columns: const ['id'],
        where: 'playlist_id = ?',
        whereArgs: [playlistId],
        orderBy: 'position ASC, id ASC',
      );
      if (oldIndex < 0 ||
          oldIndex >= rows.length ||
          newIndex < 0 ||
          newIndex >= rows.length ||
          oldIndex == newIndex) {
        return;
      }
      final mutable = List<Map<String, Object?>>.from(rows);
      final moved = mutable.removeAt(oldIndex);
      mutable.insert(newIndex, moved);

      final batch = txn.batch();
      for (var i = 0; i < mutable.length; i++) {
        batch.update(
          'playlist_tracks',
          {'position': i},
          where: 'id = ?',
          whereArgs: [mutable[i]['id']],
        );
      }
      await batch.commit(noResult: true);
      await txn.update(
        'playlists',
        {'updated_at_epoch_ms': DateTime.now().millisecondsSinceEpoch},
        where: 'id = ?',
        whereArgs: [playlistId],
      );
    });
  }

  static Map<String, Object?> _playlistTrackRowMap(
    int playlistId,
    int position,
    Track track,
  ) {
    return {
      'playlist_id': playlistId,
      'position': position,
      'source_uri': track.sourceUri,
      'title': track.title,
      'artist': track.artist,
      'album': track.album,
      'album_key': track.albumKey,
      'track_number': track.trackNumber,
      'folder_uri': track.folderUri,
      'parent_folder_name': track.parentFolderName,
      'relative_folder_path': track.relativeFolderPath,
      'duration_ms': track.durationMs,
      'artwork_path': track.artworkPath,
      'added_at_epoch_ms': track.addedAtEpochMs,
      'file_size_bytes': track.fileSizeBytes,
      'last_modified_ms': track.lastModifiedMs,
      'cue_start_ms': track.cueStartMs,
      'cue_end_ms': track.cueEndMs,
    };
  }

  Future<void> close() async {
    await _db?.close();
    _db = null;
  }
}
