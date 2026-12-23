import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:audio_metadata_reader/audio_metadata_reader.dart';
import 'package:path/path.dart' as p;

import '../../../core/database/app_database.dart';
import '../../../core/models/track.dart';
import '../../../core/platform/music_source.dart';
import '../../../core/platform/portable_storage.dart';
import '../../../core/utils/audio_formats.dart';
import '../../../core/utils/cue_parser.dart';
import '../../../core/utils/formatters.dart';
import 'metadata_fallback_resolver.dart';

/// Прогресс сканирования музыкальной папки.
class ScanProgress {
  const ScanProgress({
    required this.totalFound,
    required this.processed,
    required this.currentFileName,
  });

  final int totalFound;
  final int processed;
  final String currentFileName;

  double? get fraction => totalFound > 0 ? processed / totalFound : null;
}

typedef _RawId3Payload = ({
  String? title,
  String? artist,
  String? album,
  int? trackNumber,
  int durationMs,
  String? artworkPath,
  bool hasLeadingId3v2,
  bool isPartialRead,
});

/// Сервис индексации MP3-файлов, чтения ID3-тегов и кэширования обложек.
class LibraryScannerService {
  LibraryScannerService({
    required this.storageSource,
    required this.database,
    this.overrideArtworkDir,
  });

  final MusicStorageSource storageSource;
  final AppDatabase database;
  final Directory? overrideArtworkDir;

  /// Корректирует длительность CBR MP3 при префиксном чтении заголовка,
  /// зная длину прочитанного префикса и полный размер исходного файла.
  static int estimatePartialCbrDurationMs({
    required int prefixDurationMs,
    required int prefixLengthBytes,
    required int fullFileSizeBytes,
    required int bitrateBps,
  }) {
    if (prefixDurationMs <= 0 ||
        bitrateBps <= 0 ||
        fullFileSizeBytes <= prefixLengthBytes) {
      return prefixDurationMs;
    }
    final audioInPrefixBytes = (prefixDurationMs / 1000.0) * (bitrateBps / 8.0);
    final headerOverhead = (prefixLengthBytes - audioInPrefixBytes).clamp(
      0.0,
      prefixLengthBytes.toDouble(),
    );
    final totalAudioBytes = (fullFileSizeBytes - headerOverhead).clamp(
      0.0,
      fullFileSizeBytes.toDouble(),
    );
    return ((8.0 * totalAudioBytes / bitrateBps) * 1000.0).round();
  }

  /// Проверяет, выглядит ли длительность трека отсутствующей или обрезанной
  /// (например `0:01` на файле в несколько мегабайт после префиксного чтения).
  static bool isSuspiciousDuration(int durationMs, int fileSizeBytes) {
    if (durationMs <= 0) return true;
    if (durationMs < 1000 && fileSizeBytes >= 32768) return true;
    if (durationMs < 5000 && fileSizeBytes >= 384 * 1024) return true;
    if (durationMs < 10000 && fileSizeBytes >= 1024 * 1024) return true;
    return false;
  }

  static bool _needsFullFileForDuration(String fileName) {
    final ext = resolveAudioExtension(fileName, fallback: '');
    return ext == '.ogg' || ext == '.oga' || ext == '.opus';
  }

  Future<void> scanFolder(
    MusicFolderRef folder, {
    required void Function(ScanProgress progress) onProgress,
  }) async {
    await scanFolders([folder], onProgress: onProgress);
  }

  Future<bool> scanFolders(
    List<MusicFolderRef> folders, {
    required void Function(ScanProgress progress) onProgress,
    bool skipIfUnchanged = false,
    bool repairMissingDurations = false,
    Set<String>? keepFolderUris,
  }) async {
    onProgress(
      const ScanProgress(totalFound: 0, processed: 0, currentFileName: ''),
    );

    if (folders.isEmpty) {
      await database.deleteAllTracks();
      return true;
    }

    final scannedItems =
        <({MusicFolderRef folder, ScannedAudioEntry entry})>[];
    final seenEntryUris = <String>{};
    for (final folder in folders) {
      final folderEntries = await storageSource.listMp3Entries(folder);
      for (final entry in folderEntries) {
        if (seenEntryUris.add(entry.sourceUri)) {
          scannedItems.add((folder: folder, entry: entry));
        }
      }
    }

    final existingByUri = await database.getExistingTrackIndex();
    if (skipIfUnchanged &&
        !_hasQuickFileChanges(
          scannedItems,
          existingByUri,
          repairMissingDurations: repairMissingDurations,
        )) {
      return false;
    }
    final artworkDir = await _ensureArtworkDir();
    final knownArtworkFiles = await _listExistingArtworkNames(artworkDir);
    final siblingCoverFutures = <String, Future<String?>>{};

    // Разбираем .cue листы (по одному разу на каждый .cue URI) и сопоставляем
    // с аудиофайлами в той же папке внутри соответствующей корневой директории.
    final entriesByFolder = <String, List<ScannedAudioEntry>>{};
    for (final item in scannedItems) {
      final groupKey = '${item.folder.uri}::${item.entry.relativeFolderPath}';
      entriesByFolder
          .putIfAbsent(groupKey, () => <ScannedAudioEntry>[])
          .add(item.entry);
    }

    final parsedCueCache = <String, Future<CueSheet?>>{};
    final cueTracksByAudioUri =
        <String, ({ScannedCueRef cue, List<CueTrackEntry> cueTracks})>{};

    for (final folderEntries in entriesByFolder.values) {
      final seenCueUris = <String>{};
      final cueRefs = <ScannedCueRef>[];
      for (final entry in folderEntries) {
        for (final cueRef in entry.siblingCueFiles) {
          if (seenCueUris.add(cueRef.uri)) {
            cueRefs.add(cueRef);
          }
        }
      }
      if (cueRefs.isEmpty) continue;

      for (final cueRef in cueRefs) {
        final sheet = await parsedCueCache.putIfAbsent(cueRef.uri, () async {
          final bytes = await storageSource.readBytes(cueRef.uri);
          if (bytes == null || bytes.isEmpty) return null;
          return CueSheetParser.parseBytes(
            bytes,
            fallbackAlbum: folderEntries.first.parentFolderName,
          );
        });
        if (sheet == null || sheet.tracks.isEmpty) continue;

        final groupedByFile = <String, List<CueTrackEntry>>{};
        for (final ct in sheet.tracks) {
          final matchedEntry = CueSheetParser.matchAudioEntry<ScannedAudioEntry>(
            ct.audioFileName,
            folderEntries,
            (e) => e.fileName,
          );
          if (matchedEntry == null) continue;
          groupedByFile
              .putIfAbsent(matchedEntry.sourceUri, () => <CueTrackEntry>[])
              .add(ct);
        }

        for (final kv in groupedByFile.entries) {
          cueTracksByAudioUri[kv.key] = (
            cue: cueRef,
            cueTracks: List<CueTrackEntry>.unmodifiable(kv.value),
          );
        }
      }
    }

    final activeSourceUris = <String>{};
    final toParse =
        <
          ({
            int index,
            MusicFolderRef folder,
            ScannedAudioEntry entry,
            ExistingTrackRecord? existing,
            ({ScannedCueRef cue, List<CueTrackEntry> cueTracks})? cueInfo,
          })
        >[];
    final nowEpochMs = DateTime.now().millisecondsSinceEpoch;
    var processedCount = 0;

    bool hasValidArt(ExistingTrackRecord? rec) {
      final art = rec?.artworkPath;
      return art == null ||
          art.isEmpty ||
          knownArtworkFiles.contains(p.basename(art));
    }

    for (var i = 0; i < scannedItems.length; i++) {
      final folder = scannedItems[i].folder;
      final entry = scannedItems[i].entry;
      final cueInfo = cueTracksByAudioUri[entry.sourceUri];

      if (cueInfo != null) {
        final combinedModMs = math.max(entry.modifiedMs, cueInfo.cue.modifiedMs);
        var allVirtualUnchanged = true;
        for (final ct in cueInfo.cueTracks) {
          final virtualUri = '${entry.sourceUri}#cue=${ct.trackNumber}';
          activeSourceUris.add(virtualUri);
          final existingCueRec = existingByUri[virtualUri];
          final unchanged =
              existingCueRec != null &&
              existingCueRec.fileSizeBytes == entry.sizeBytes &&
              existingCueRec.lastModifiedMs == combinedModMs &&
              existingCueRec.relativeFolderPath == entry.relativeFolderPath &&
              existingCueRec.cueStartMs == ct.startMs &&
              existingCueRec.durationMs > 0 &&
              hasValidArt(existingCueRec);
          if (!unchanged) {
            allVirtualUnchanged = false;
          }
        }
        if (allVirtualUnchanged) {
          processedCount++;
          continue;
        }
        toParse.add((
          index: i,
          folder: folder,
          entry: entry,
          existing: null,
          cueInfo: cueInfo,
        ));
        continue;
      }

      activeSourceUris.add(entry.sourceUri);
      final existing = existingByUri[entry.sourceUri];
      final isUnchanged =
          existing != null &&
          existing.fileSizeBytes == entry.sizeBytes &&
          existing.lastModifiedMs == entry.modifiedMs &&
          existing.relativeFolderPath == entry.relativeFolderPath &&
          existing.cueStartMs == null &&
          !isSuspiciousDuration(existing.durationMs, entry.sizeBytes) &&
          hasValidArt(existing);

      if (isUnchanged) {
        processedCount++;
        continue;
      }
      toParse.add((
        index: i,
        folder: folder,
        entry: entry,
        existing: existing,
        cueInfo: null,
      ));
    }

    onProgress(
      ScanProgress(
        totalFound: scannedItems.length,
        processed: processedCount,
        currentFileName: scannedItems.isNotEmpty
            ? scannedItems.first.entry.fileName
            : '',
      ),
    );

    final updatedOrNewTracks = <Track>[];
    if (toParse.isNotEmpty) {
      final workerCount = Platform.numberOfProcessors.clamp(2, 4);
      final pool = await _MetadataWorkerPool.start(workerCount);
      final queue = Queue.of(toParse);
      var lastProgressEmitMs = 0;

      Future<void> runWorkerLoop() async {
        while (queue.isNotEmpty) {
          final task = queue.removeFirst();
          final folder = task.folder;
          final entry = task.entry;
          final existing = task.existing;
          final cueInfo = task.cueInfo;

          var raw = await storageSource.withMetadataFile<_RawId3Payload?>(
            entry,
            (file, fullSizeBytes) => pool.parse(
              filePath: file.path,
              artworkDirPath: artworkDir.path,
              fullFileSizeBytes: fullSizeBytes,
            ),
          );

          final needsFullReadFallback =
              entry.sizeBytes > 0 &&
              entry.sizeBytes <= 96 * 1024 * 1024 &&
              (raw == null ||
                  (raw.isPartialRead &&
                      (isSuspiciousDuration(raw.durationMs, entry.sizeBytes) ||
                          _needsFullFileForDuration(entry.fileName) ||
                          (!raw.hasLeadingId3v2 &&
                              raw.title == null &&
                              raw.artworkPath == null))));
          if (needsFullReadFallback) {
            raw = await storageSource.withReadableFile<_RawId3Payload?>(
              entry.sourceUri,
              (file) => pool.parse(
                filePath: file.path,
                artworkDirPath: artworkDir.path,
                fullFileSizeBytes: entry.sizeBytes,
              ),
            );
          }

          var artworkPath = raw?.artworkPath;
          if (artworkPath == null && entry.siblingCoverUri != null) {
            final coverUri = entry.siblingCoverUri!;
            artworkPath = await siblingCoverFutures.putIfAbsent(
              coverUri,
              () async {
                final bytes = await storageSource.readBytes(coverUri);
                if (bytes == null || bytes.isEmpty) return null;
                return _cacheCoverBytes(artworkDir, bytes);
              },
            );
          }

          if (cueInfo != null) {
            final combinedModMs = math.max(
              entry.modifiedMs,
              cueInfo.cue.modifiedMs,
            );
            final totalFileDurMs = raw?.durationMs ?? 0;
            for (var cIdx = 0; cIdx < cueInfo.cueTracks.length; cIdx++) {
              final ct = cueInfo.cueTracks[cIdx];
              final virtualUri = '${entry.sourceUri}#cue=${ct.trackNumber}';
              final prevRec = existingByUri[virtualUri];
              final segDurMs = ct.endMs != null
                  ? math.max(0, ct.endMs! - ct.startMs)
                  : (totalFileDurMs > ct.startMs
                        ? totalFileDurMs - ct.startMs
                        : 0);
              final resolvedCueAlbum = ct.album.trim();
              final albumKey = resolvedCueAlbum.isEmpty
                  ? MetadataFallbackResolver.noAlbumKey
                  : 'album:${resolvedCueAlbum.toLowerCase()}';
              updatedOrNewTracks.add(
                Track(
                  id: prevRec?.id ?? 0,
                  title: ct.title,
                  artist: ct.artist,
                  album: resolvedCueAlbum,
                  albumKey: albumKey,
                  trackNumber: ct.trackNumber,
                  sourceUri: virtualUri,
                  folderUri: folder.uri,
                  parentFolderName: entry.parentFolderName,
                  relativeFolderPath: entry.relativeFolderPath,
                  durationMs: segDurMs,
                  artworkPath: artworkPath,
                  addedAtEpochMs:
                      prevRec?.addedAtEpochMs ??
                      nowEpochMs + task.index * 100 + cIdx,
                  fileSizeBytes: entry.sizeBytes,
                  lastModifiedMs: combinedModMs,
                  cueStartMs: ct.startMs,
                  cueEndMs: ct.endMs,
                ),
              );
            }
          } else {
            final resolved = MetadataFallbackResolver.resolve(
              entry: entry,
              tagTitle: raw?.title,
              tagArtist: raw?.artist,
              tagAlbum: raw?.album,
              tagTrackNumber: raw?.trackNumber,
            );

            updatedOrNewTracks.add(
              Track(
                id: existing?.id ?? 0,
                title: resolved.title,
                artist: resolved.artist,
                album: resolved.album,
                albumKey: resolved.albumKey,
                trackNumber: resolved.trackNumber,
                sourceUri: entry.sourceUri,
                folderUri: folder.uri,
                parentFolderName: entry.parentFolderName,
                relativeFolderPath: entry.relativeFolderPath,
                durationMs: raw?.durationMs ?? 0,
                artworkPath: artworkPath,
                addedAtEpochMs:
                    existing?.addedAtEpochMs ?? nowEpochMs + task.index,
                fileSizeBytes: entry.sizeBytes,
                lastModifiedMs: entry.modifiedMs,
              ),
            );
          }

          processedCount++;
          final nowMs = DateTime.now().millisecondsSinceEpoch;
          if (nowMs - lastProgressEmitMs >= 75 ||
              processedCount == scannedItems.length) {
            lastProgressEmitMs = nowMs;
            onProgress(
              ScanProgress(
                totalFound: scannedItems.length,
                processed: processedCount,
                currentFileName: entry.fileName,
              ),
            );
          }
        }
      }

      try {
        await Future.wait([
          for (var w = 0; w < workerCount; w++) runWorkerLoop(),
        ]);
      } finally {
        await pool.dispose();
      }
    }

    final hasDeletions =
        activeSourceUris.length != existingByUri.length ||
        existingByUri.keys.any((uri) => !activeSourceUris.contains(uri));
    if (updatedOrNewTracks.isEmpty && !hasDeletions) {
      return false;
    }

    await database.syncFoldersTracks(
      folderUris: <String>{for (final f in folders) f.uri},
      updatedOrNewTracks: updatedOrNewTracks,
      activeSourceUris: activeSourceUris,
      keepFolderUris: keepFolderUris,
    );
    return true;
  }

  static bool _hasQuickFileChanges(
    List<({MusicFolderRef folder, ScannedAudioEntry entry})> scannedItems,
    Map<String, ExistingTrackRecord> existingByUri, {
    bool repairMissingDurations = false,
  }) {
    final basePattern = RegExp(r'#cue=\d+$');
    final existingByBase =
        <
          String,
          ({
            int sizeBytes,
            int lastModifiedMs,
            bool hasCue,
            bool needsDurationRepair,
          })
        >{};
    for (final kv in existingByUri.entries) {
      final isCue = basePattern.hasMatch(kv.key);
      final baseUri = isCue ? kv.key.replaceFirst(basePattern, '') : kv.key;
      final prev = existingByBase[baseUri];
      final recNeedsRepair = isCue
          ? kv.value.durationMs <= 0
          : isSuspiciousDuration(kv.value.durationMs, kv.value.fileSizeBytes);
      existingByBase[baseUri] = (
        sizeBytes: kv.value.fileSizeBytes,
        lastModifiedMs: kv.value.lastModifiedMs,
        hasCue: (prev?.hasCue ?? false) || isCue,
        needsDurationRepair: (prev?.needsDurationRepair ?? false) || recNeedsRepair,
      );
    }

    if (scannedItems.length != existingByBase.length) {
      return true;
    }

    for (final item in scannedItems) {
      final entry = item.entry;
      final existing = existingByBase[entry.sourceUri];
      if (existing == null) return true;
      if (existing.sizeBytes != entry.sizeBytes) {
        return true;
      }
      if (existing.hasCue && entry.siblingCueFiles.isEmpty) {
        return true;
      }
      if (!existing.hasCue && entry.siblingCueFiles.isNotEmpty) {
        return true;
      }
      var expectedModMs = entry.modifiedMs;
      if (existing.hasCue) {
        for (final cue in entry.siblingCueFiles) {
          if (cue.modifiedMs > expectedModMs) {
            expectedModMs = cue.modifiedMs;
          }
        }
      }
      if (existing.lastModifiedMs != expectedModMs) {
        return true;
      }
      if (repairMissingDurations && existing.needsDurationRepair) {
        return true;
      }
    }
    return false;
  }

  Future<Set<String>> _listExistingArtworkNames(Directory artDir) async {
    final names = <String>{};
    try {
      await for (final entity in artDir.list(followLinks: false)) {
        if (entity is File) {
          names.add(p.basename(entity.path));
        }
      }
    } catch (_) {}
    return names;
  }

  Future<Directory> _ensureArtworkDir() async {
    if (overrideArtworkDir != null) {
      if (!await overrideArtworkDir!.exists()) {
        await overrideArtworkDir!.create(recursive: true);
      }
      return overrideArtworkDir!;
    }
    final supportDir = await PortableStorage.resolveDataDirectory();
    final artDir = Directory(p.join(supportDir.path, 'pyure_artwork'));
    if (!await artDir.exists()) {
      await artDir.create(recursive: true);
    }
    return artDir;
  }

  Future<String> _cacheCoverBytes(Directory artDir, Uint8List bytes) async {
    final path = _resolveArtworkFilePath(artDir.path, bytes);
    final file = File(path);
    if (!await file.exists()) {
      await _writeFileAtomic(file, bytes);
    }
    return file.path;
  }
}

String _resolveArtworkFilePath(String artDirPath, Uint8List bytes) {
  final isPng =
      bytes.length >= 4 &&
      bytes[0] == 0x89 &&
      bytes[1] == 0x50 &&
      bytes[2] == 0x4E &&
      bytes[3] == 0x47;
  final ext = isPng ? 'png' : 'jpg';
  return p.join(artDirPath, '${stableBytesHash(bytes)}.$ext');
}

Future<void> _writeFileAtomic(File targetFile, Uint8List bytes) async {
  final tmp = File(
    '${targetFile.path}.${DateTime.now().microsecondsSinceEpoch}.tmp',
  );
  try {
    await tmp.writeAsBytes(bytes, flush: false);
    if (!await targetFile.exists()) {
      await tmp.rename(targetFile.path);
    } else {
      await tmp.delete();
    }
  } catch (_) {
    if (await tmp.exists()) {
      try {
        await tmp.delete();
      } catch (_) {}
    }
  }
}

class _MetadataWorkerPool {
  _MetadataWorkerPool._(this._workers);

  final List<_IsolateWorker> _workers;
  int _nextWorker = 0;

  static Future<_MetadataWorkerPool> start(int count) async {
    final workers = await Future.wait([
      for (var i = 0; i < count; i++) _IsolateWorker.spawn(i),
    ]);
    return _MetadataWorkerPool._(workers);
  }

  Future<_RawId3Payload?> parse({
    required String filePath,
    required String artworkDirPath,
    required int fullFileSizeBytes,
  }) {
    final worker = _workers[_nextWorker];
    _nextWorker = (_nextWorker + 1) % _workers.length;
    return worker.parse(
      filePath: filePath,
      artworkDirPath: artworkDirPath,
      fullFileSizeBytes: fullFileSizeBytes,
    );
  }

  Future<void> dispose() async {
    for (final worker in _workers) {
      worker.dispose();
    }
  }
}

class _IsolateWorker {
  _IsolateWorker._(this._isolate, this._sendPort, this._receivePort);

  final Isolate _isolate;
  final SendPort _sendPort;
  final ReceivePort _receivePort;
  final Map<int, Completer<_RawId3Payload?>> _pending = {};
  int _nextTaskId = 0;

  static Future<_IsolateWorker> spawn(int workerIndex) async {
    final initPort = ReceivePort();
    final isolate = await Isolate.spawn(_workerEntry, (
      port: initPort.sendPort,
      workerIndex: workerIndex,
    ));
    final sendPort = await initPort.first as SendPort;
    initPort.close();

    final responsePort = ReceivePort();
    sendPort.send(responsePort.sendPort);
    final worker = _IsolateWorker._(isolate, sendPort, responsePort);
    responsePort.listen(worker._onMessage);
    return worker;
  }

  void _onMessage(dynamic message) {
    final res = message as ({int id, _RawId3Payload? payload});
    final completer = _pending.remove(res.id);
    completer?.complete(res.payload);
  }

  Future<_RawId3Payload?> parse({
    required String filePath,
    required String artworkDirPath,
    required int fullFileSizeBytes,
  }) {
    final id = _nextTaskId++;
    final completer = Completer<_RawId3Payload?>();
    _pending[id] = completer;
    _sendPort.send((
      id: id,
      filePath: filePath,
      artworkDirPath: artworkDirPath,
      fullFileSizeBytes: fullFileSizeBytes,
    ));
    return completer.future;
  }

  void dispose() {
    for (final completer in _pending.values) {
      if (!completer.isCompleted) {
        completer.complete(null);
      }
    }
    _pending.clear();
    _sendPort.send(null);
    _receivePort.close();
    _isolate.kill(priority: Isolate.beforeNextEvent);
  }
}

void _workerEntry(({SendPort port, int workerIndex}) init) {
  final inbox = ReceivePort();
  init.port.send(inbox.sendPort);
  SendPort? replyPort;

  inbox.listen((dynamic message) {
    if (message is SendPort) {
      replyPort = message;
      return;
    }
    if (message == null) {
      inbox.close();
      return;
    }
    final req = message as ({
      int id,
      String filePath,
      String artworkDirPath,
      int fullFileSizeBytes,
    });
    final payload = _parseTrackSync(
      filePath: req.filePath,
      artworkDirPath: req.artworkDirPath,
      fullFileSizeBytes: req.fullFileSizeBytes,
      workerIndex: init.workerIndex,
    );
    replyPort?.send((id: req.id, payload: payload));
  });
}

_RawId3Payload? _parseTrackSync({
  required String filePath,
  required String artworkDirPath,
  required int fullFileSizeBytes,
  required int workerIndex,
}) {
  try {
    final file = File(filePath);
    final actualLen = file.lengthSync();
    final effectiveFullSize = fullFileSizeBytes > actualLen
        ? fullFileSizeBytes
        : actualLen;
    final isPartialRead = fullFileSizeBytes > 0 && actualLen < fullFileSizeBytes;
    final hasLeadingId3 = _fileStartsWithId3(file, actualLen);
    final ext = resolveAudioExtension(filePath, fallback: '');

    if (ext == '.dsf') {
      final dsf = readDsfMetadataSync(file);
      if (dsf != null) {
        String? dsfArtworkPath;
        if (dsf.artworkBytes != null && dsf.artworkBytes!.isNotEmpty) {
          dsfArtworkPath = _writeCoverBytesSync(
            artworkDirPath: artworkDirPath,
            coverBytes: dsf.artworkBytes!,
            workerIndex: workerIndex,
          );
        }
        return (
          title: dsf.title,
          artist: dsf.artist,
          album: dsf.album,
          trackNumber: dsf.trackNumber,
          durationMs: dsf.durationMs,
          artworkPath: dsfArtworkPath,
          hasLeadingId3v2: false,
          isPartialRead: isPartialRead,
        );
      }
    }

    String? tagTitle;
    String? tagArtist;
    String? tagAlbum;
    int? tagTrackNumber;
    int? tagBitrate;
    var durationMs = 0;
    String? artworkPath;

    try {
      final metadata = readMetadata(file, getImage: true);
      tagTitle = metadata.title;
      tagArtist = metadata.artist;
      tagAlbum = metadata.album;
      tagTrackNumber = metadata.trackNumber;
      tagBitrate = metadata.bitrate;
      durationMs = metadata.duration?.inMilliseconds ?? 0;

      if (metadata.pictures.isNotEmpty) {
        final coverBytes = metadata.pictures.first.bytes;
        if (coverBytes.isNotEmpty) {
          artworkPath = _writeCoverBytesSync(
            artworkDirPath: artworkDirPath,
            coverBytes: coverBytes,
            workerIndex: workerIndex,
          );
        }
      }
    } catch (_) {}

    if (isPartialRead) {
      final parsedMs = readAudioDurationMsSync(
        file,
        fullFileSizeBytes: effectiveFullSize,
      );
      if (ext == '.mp3') {
        if (parsedMs >= 1000) {
          durationMs = parsedMs;
        } else if (durationMs > 0 && tagBitrate != null && tagBitrate > 0) {
          final hasVbrHeader = hasValidMp3VbrHeaderSync(file, actualLen);
          if (!hasVbrHeader) {
            final normalizedBps = tagBitrate < 1000
                ? tagBitrate * 1000
                : tagBitrate;
            durationMs = LibraryScannerService.estimatePartialCbrDurationMs(
              prefixDurationMs: durationMs,
              prefixLengthBytes: actualLen,
              fullFileSizeBytes: effectiveFullSize,
              bitrateBps: normalizedBps,
            );
          }
        }
      } else if (parsedMs >= 1000 &&
          (durationMs <= 0 ||
              LibraryScannerService.isSuspiciousDuration(
                durationMs,
                effectiveFullSize,
              ) ||
              parsedMs > durationMs * 2)) {
        durationMs = parsedMs;
      }
    } else if (durationMs <= 0 ||
        LibraryScannerService.isSuspiciousDuration(
          durationMs,
          effectiveFullSize,
        )) {
      final fallbackMs = readAudioDurationMsSync(
        file,
        fullFileSizeBytes: effectiveFullSize,
      );
      if (fallbackMs > durationMs &&
          (fallbackMs >= 1000 || (durationMs <= 0 && fallbackMs > 0))) {
        durationMs = fallbackMs;
      }
    }

    return (
      title: tagTitle,
      artist: tagArtist,
      album: tagAlbum,
      trackNumber: tagTrackNumber,
      durationMs: durationMs,
      artworkPath: artworkPath,
      hasLeadingId3v2: hasLeadingId3,
      isPartialRead: isPartialRead,
    );
  } catch (_) {
    return null;
  }
}

String? _writeCoverBytesSync({
  required String artworkDirPath,
  required Uint8List coverBytes,
  required int workerIndex,
}) {
  final targetPath = _resolveArtworkFilePath(artworkDirPath, coverBytes);
  final targetFile = File(targetPath);
  if (!targetFile.existsSync()) {
    final tmp = File('$targetPath.w$workerIndex.tmp');
    try {
      tmp.writeAsBytesSync(coverBytes, flush: false);
      if (!targetFile.existsSync()) {
        tmp.renameSync(targetPath);
      } else {
        tmp.deleteSync();
      }
    } catch (_) {
      if (tmp.existsSync()) {
        try {
          tmp.deleteSync();
        } catch (_) {}
      }
    }
  }
  return targetFile.existsSync() ? targetPath : null;
}

bool _fileStartsWithId3(File file, int length) {
  if (length < 10) return false;
  final raf = file.openSync();
  try {
    final hdr = raf.readSync(3);
    return hdr.length == 3 && hdr[0] == 0x49 && hdr[1] == 0x44 && hdr[2] == 0x33;
  } finally {
    raf.closeSync();
  }
}
