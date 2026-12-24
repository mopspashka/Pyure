import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/database/app_database.dart';
import '../../../core/models/album.dart';
import '../../../core/models/album_sort_order.dart';
import '../../../core/models/search_by_mode.dart';
import '../../../core/models/track.dart';
import '../../../core/models/track_sort_order.dart';
import '../../../core/platform/background_scan_guard.dart';
import '../../../core/platform/music_source.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/utils/formatters.dart';
import '../data/library_scanner_service.dart';
import '../data/metadata_fallback_resolver.dart';

/// Провайдер настроек (переопределяется в `main.dart` и тестах).
final appPreferencesProvider = Provider<AppPreferences>((ref) {
  throw UnimplementedError('AppPreferences must be overridden in ProviderScope');
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final db = AppDatabase();
  ref.onDispose(() {
    unawaited(db.close());
  });
  return db;
});

final musicStorageSourceProvider = Provider<MusicStorageSource>((ref) {
  return createMusicStorageSource();
});

final backgroundScanGuardProvider = Provider<BackgroundScanGuard>((ref) {
  return createBackgroundScanGuard();
});

final libraryScannerProvider = Provider<LibraryScannerService>((ref) {
  return LibraryScannerService(
    storageSource: ref.watch(musicStorageSourceProvider),
    database: ref.watch(appDatabaseProvider),
  );
});

@immutable
class LibraryState {
  const LibraryState({
    this.selectedFolders = const [],
    this.tracks = const [],
    this.albums = const [],
    this.sortOrder = TrackSortOrder.title,
    this.albumSortOrder = AlbumSortOrder.artist,
    this.isInitialLoading = true,
    this.isScanning = false,
    this.scanProcessed = 0,
    this.scanTotal = 0,
    this.currentScanFile = '',
    this.errorMessage,
  });

  final List<MusicFolderRef> selectedFolders;
  MusicFolderRef? get selectedFolder =>
      selectedFolders.isEmpty ? null : selectedFolders.first;
  final List<Track> tracks;
  final List<Album> albums;
  final TrackSortOrder sortOrder;
  final AlbumSortOrder albumSortOrder;
  final bool isInitialLoading;
  final bool isScanning;
  final int scanProcessed;
  final int scanTotal;
  final String currentScanFile;
  final String? errorMessage;

  double? get scanFraction => scanTotal > 0 ? scanProcessed / scanTotal : null;

  LibraryState copyWith({
    List<MusicFolderRef>? selectedFolders,
    bool clearFolders = false,
    List<Track>? tracks,
    List<Album>? albums,
    TrackSortOrder? sortOrder,
    AlbumSortOrder? albumSortOrder,
    bool? isInitialLoading,
    bool? isScanning,
    int? scanProcessed,
    int? scanTotal,
    String? currentScanFile,
    String? errorMessage,
    bool clearError = false,
  }) {
    return LibraryState(
      selectedFolders: clearFolders
          ? const []
          : (selectedFolders ?? this.selectedFolders),
      tracks: tracks ?? this.tracks,
      albums: albums ?? this.albums,
      sortOrder: sortOrder ?? this.sortOrder,
      albumSortOrder: albumSortOrder ?? this.albumSortOrder,
      isInitialLoading: isInitialLoading ?? this.isInitialLoading,
      isScanning: isScanning ?? this.isScanning,
      scanProcessed: scanProcessed ?? this.scanProcessed,
      scanTotal: scanTotal ?? this.scanTotal,
      currentScanFile: currentScanFile ?? this.currentScanFile,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class LibraryNotifier extends Notifier<LibraryState> {
  @override
  LibraryState build() {
    final prefs = ref.watch(appPreferencesProvider);
    final initialFolders = prefs.getSelectedFolders();
    final initialSort = prefs.getTrackSortOrder();
    final initialAlbumSort = prefs.getAlbumSortOrder();

    Future.microtask(_loadCachedLibrary);

    return LibraryState(
      selectedFolders: initialFolders,
      sortOrder: initialSort,
      albumSortOrder: initialAlbumSort,
    );
  }

  Future<void> _loadCachedLibrary() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final tracks = await db.getAllTracks(sortOrder: state.sortOrder);
      if (!ref.mounted) return;
      state = state.copyWith(
        tracks: tracks,
        albums: MetadataFallbackResolver.aggregateAlbums(
          tracks,
          sortOrder: state.albumSortOrder,
        ),
        isInitialLoading: false,
        clearError: true,
      );
      if (state.selectedFolders.isNotEmpty) {
        unawaited(_silentStartupSync());
      }
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isInitialLoading: false,
        errorMessage: 'Не удалось загрузить библиотеку: $e',
      );
    }
  }

  bool _startupSyncStarted = false;

  /// Тихая инкрементальная проверка новых/удалённых файлов при запуске.
  /// Если на диске ничего не изменилось, завершается мгновенно без чтения тегов
  /// и не тревожит UI.
  Future<void> _silentStartupSync() async {
    if (_startupSyncStarted) return;
    _startupSyncStarted = true;
    await Future<void>.delayed(const Duration(milliseconds: 350));
    if (!ref.mounted || state.isScanning) return;

    final folders = state.selectedFolders;
    if (folders.isEmpty) return;

    try {
      const targetRepairVersion = 2;
      final prefs = ref.read(appPreferencesProvider);
      final needsDurationRepair =
          prefs.getDurationRepairVersion() < targetRepairVersion;
      final storage = ref.read(musicStorageSourceProvider);
      final accessible = <MusicFolderRef>[];
      for (final folder in folders) {
        final hasAccess = await storage.hasPersistedAccess(folder);
        if (!ref.mounted || state.isScanning) return;
        if (hasAccess) accessible.add(folder);
      }
      if (accessible.isEmpty) return;

      final scanner = ref.read(libraryScannerProvider);
      final changed = await scanner.scanFolders(
        accessible,
        skipIfUnchanged: true,
        repairMissingDurations: needsDurationRepair,
        keepFolderUris: <String>{for (final f in folders) f.uri},
        onProgress: (_) {},
      );
      if (needsDurationRepair && ref.mounted) {
        await prefs.setDurationRepairVersion(targetRepairVersion);
      }
      if (!changed || !ref.mounted) return;

      final db = ref.read(appDatabaseProvider);
      final tracks = await db.getAllTracks(sortOrder: state.sortOrder);
      if (!ref.mounted) return;

      state = state.copyWith(
        tracks: tracks,
        albums: MetadataFallbackResolver.aggregateAlbums(
          tracks,
          sortOrder: state.albumSortOrder,
        ),
      );
    } catch (_) {
      // Тихий автоскан не должен показывать ошибки при запуске.
    }
  }

  /// Добавляет корневую папку с музыкой (или заменяет, если список был пуст)
  /// и запускает сканирование всей библиотеки.
  Future<void> pickFolderAndScan() => addFolderAndScan();

  Future<void> addFolderAndScan() async {
    if (state.isScanning) return;
    final storage = ref.read(musicStorageSourceProvider);

    try {
      final folder = await storage.pickMusicFolder();
      if (folder == null || !ref.mounted) return;

      final updatedFolders = await ref
          .read(appPreferencesProvider)
          .addSelectedFolder(folder);
      if (!ref.mounted) return;

      state = state.copyWith(selectedFolders: updatedFolders, clearError: true);
      await _runScan(updatedFolders);
    } catch (e) {
      if (!ref.mounted) return;
      final hint = defaultTargetPlatform == TargetPlatform.android
          ? ' Выберите конкретную папку с музыкой (например Music), а не корень памяти.'
          : '';
      state = state.copyWith(
        errorMessage: 'Не удалось выбрать папку: $e$hint',
      );
    }
  }

  /// Удаляет одну из корневых папок и очищает её треки из локальной БД.
  Future<void> removeFolder(String folderUri) async {
    if (state.isScanning) return;
    final updatedFolders = await ref
        .read(appPreferencesProvider)
        .removeSelectedFolder(folderUri);
    final db = ref.read(appDatabaseProvider);
    if (updatedFolders.isEmpty) {
      await db.deleteAllTracks();
    } else {
      await db.deleteTracksForFolder(folderUri);
    }
    final tracks = await db.getAllTracks(sortOrder: state.sortOrder);
    if (!ref.mounted) return;

    state = state.copyWith(
      selectedFolders: updatedFolders,
      tracks: tracks,
      albums: MetadataFallbackResolver.aggregateAlbums(
        tracks,
        sortOrder: state.albumSortOrder,
      ),
      clearError: true,
    );
  }

  Future<void> rescanLibrary() async {
    if (state.isScanning) return;
    final folders = state.selectedFolders;
    if (folders.isEmpty) {
      await addFolderAndScan();
      return;
    }

    final storage = ref.read(musicStorageSourceProvider);
    final accessible = <MusicFolderRef>[];
    final inaccessibleNames = <String>[];
    for (final folder in folders) {
      final hasAccess = await storage.hasPersistedAccess(folder);
      if (!ref.mounted) return;
      if (hasAccess) {
        accessible.add(folder);
      } else {
        inaccessibleNames.add(folder.displayName);
      }
    }

    if (accessible.isEmpty) {
      state = state.copyWith(
        errorMessage:
            'Доступ к папке утрачен (${inaccessibleNames.join(', ')}). Выберите папку заново.',
      );
      return;
    }

    await _runScan(accessible);
    if (!ref.mounted) return;
    if (inaccessibleNames.isNotEmpty) {
      state = state.copyWith(
        errorMessage:
            'Нет доступа к папкам: ${inaccessibleNames.join(', ')}. Выберите их заново.',
      );
    }
  }

  Future<void> _runScan(List<MusicFolderRef> folders) async {
    state = state.copyWith(
      isScanning: true,
      scanProcessed: 0,
      scanTotal: 0,
      currentScanFile: '',
      clearError: true,
    );

    final scanGuard = ref.read(backgroundScanGuardProvider);
    final guardLabel = folders.length == 1
        ? folders.first.displayName
        : '${folders.first.displayName} (+${folders.length - 1})';
    await scanGuard.startScan(folderName: guardLabel);
    var lastGuardNotifyMs = 0;
    var lastKnownTotal = 0;

    try {
      final scanner = ref.read(libraryScannerProvider);
      await scanner.scanFolders(
        folders,
        keepFolderUris: <String>{for (final f in state.selectedFolders) f.uri},
        onProgress: (progress) {
          if (!ref.mounted) return;
          state = state.copyWith(
            scanProcessed: progress.processed,
            scanTotal: progress.totalFound,
            currentScanFile: progress.currentFileName,
          );
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          final discoveredTotal =
              lastKnownTotal == 0 && progress.totalFound > 0;
          final reachedEnd =
              progress.totalFound > 0 &&
              progress.processed >= progress.totalFound;
          if (discoveredTotal ||
              reachedEnd ||
              nowMs - lastGuardNotifyMs >= 450) {
            lastGuardNotifyMs = nowMs;
            lastKnownTotal = progress.totalFound;
            unawaited(
              scanGuard.updateProgress(
                processed: progress.processed,
                total: progress.totalFound,
                fileName: progress.currentFileName,
              ),
            );
          }
        },
      );

      final db = ref.read(appDatabaseProvider);
      final tracks = await db.getAllTracks(sortOrder: state.sortOrder);
      if (!ref.mounted) return;

      state = state.copyWith(
        tracks: tracks,
        albums: MetadataFallbackResolver.aggregateAlbums(
          tracks,
          sortOrder: state.albumSortOrder,
        ),
        isScanning: false,
        isInitialLoading: false,
        clearError: true,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isScanning: false,
        errorMessage: 'Ошибка сканирования: $e',
      );
    } finally {
      await scanGuard.stopScan();
    }
  }

  Future<void> setSortOrder(TrackSortOrder order) async {
    if (state.sortOrder == order) return;
    await ref.read(appPreferencesProvider).setTrackSortOrder(order);
    final db = ref.read(appDatabaseProvider);
    final tracks = await db.getAllTracks(sortOrder: order);
    if (!ref.mounted) return;

    state = state.copyWith(
      sortOrder: order,
      tracks: tracks,
      albums: MetadataFallbackResolver.aggregateAlbums(
        tracks,
        sortOrder: state.albumSortOrder,
      ),
    );
  }

  Future<void> setAlbumSortOrder(AlbumSortOrder order) async {
    if (state.albumSortOrder == order) return;
    await ref.read(appPreferencesProvider).setAlbumSortOrder(order);
    if (!ref.mounted) return;

    state = state.copyWith(
      albumSortOrder: order,
      albums: MetadataFallbackResolver.sortAlbums(state.albums, order),
    );
  }

  /// Обновляет длительность одного трека в состоянии библиотеки без пересканирования
  /// (используется для самовосстановления длительности во время воспроизведения).
  void updateTrackDurationLocally(String sourceUri, int durationMs) {
    if (durationMs <= 0 || sourceUri.isEmpty) return;
    final idx = state.tracks.indexWhere((t) => t.sourceUri == sourceUri);
    if (idx < 0 || state.tracks[idx].durationMs == durationMs) return;

    final updated = List<Track>.from(state.tracks);
    updated[idx] = updated[idx].copyWith(durationMs: durationMs);
    state = state.copyWith(tracks: List<Track>.unmodifiable(updated));
  }
}

final libraryProvider = NotifierProvider<LibraryNotifier, LibraryState>(
  LibraryNotifier.new,
);

/// Провайдер треков конкретного альбома, отсортированных по номеру трека.
final albumTracksProvider = FutureProvider.family<List<Track>, String>((
  ref,
  albumKey,
) async {
  // Пересчитываем при изменении состава библиотеки или длительности треков.
  final allTracks = ref.watch(libraryProvider.select((s) => s.tracks));
  if (allTracks.isNotEmpty) {
    return MetadataFallbackResolver.resolveTracksForAlbum(allTracks, albumKey);
  }
  final db = ref.read(appDatabaseProvider);
  if (albumKey == MetadataFallbackResolver.singlesAlbumKey) {
    final dbTracks = await db.getAllTracks();
    return MetadataFallbackResolver.resolveTracksForAlbum(dbTracks, albumKey);
  }
  return db.getTracksByAlbum(albumKey);
});

/// Провайдер результатов мгновенного поиска по библиотеке.
final searchResultsProvider = FutureProvider.family<
  List<Track>,
  ({String query, SearchByMode by})
>((ref, args) async {
  final tracks = ref.watch(libraryProvider.select((s) => s.tracks));
  final normQuery = normalizeSearchText(args.query);
  if (normQuery.isEmpty) return const [];
  if (tracks.isEmpty) {
    return ref.read(appDatabaseProvider).searchTracks(args.query, by: args.by);
  }
  final out = <Track>[];
  for (final track in tracks) {
    final matches = switch (args.by) {
      SearchByMode.all =>
        matchesNormalizedSearch(track.title, normQuery) ||
            matchesNormalizedSearch(track.artist, normQuery) ||
            matchesNormalizedSearch(track.album, normQuery),
      SearchByMode.artist => matchesNormalizedSearch(track.artist, normQuery),
      SearchByMode.title => matchesNormalizedSearch(track.title, normQuery),
      SearchByMode.album => matchesNormalizedSearch(track.album, normQuery),
    };
    if (matches) {
      out.add(track);
    }
  }
  return out;
});
