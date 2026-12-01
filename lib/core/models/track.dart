import 'package:flutter/foundation.dart';

/// Метаданные индексированного трека (локального, виртуального CUE или онлайн-потока).
@immutable
class Track {
  const Track({
    required this.id,
    required this.title,
    required this.artist,
    required this.album,
    required this.albumKey,
    required this.sourceUri,
    required this.folderUri,
    required this.parentFolderName,
    required this.durationMs,
    required this.addedAtEpochMs,
    required this.fileSizeBytes,
    required this.lastModifiedMs,
    this.relativeFolderPath = '',
    this.trackNumber,
    this.artworkPath,
    this.cueStartMs,
    this.cueEndMs,
  });

  final int id;
  final String title;
  final String artist;
  final String album;
  final String albumKey;
  final int? trackNumber;

  /// Уникальный идентификатор трека: путь ФС / `content://` URI
  /// (для CUE-треков — с суффиксом `#cue=<N>`).
  final String sourceUri;

  /// Корневая папка библиотеки (или дерево SAF).
  final String folderUri;

  final String parentFolderName;

  /// Относительный путь папки от корня библиотеки (например `Metal/Darkthrone`).
  final String relativeFolderPath;

  final int durationMs;
  final String? artworkPath;
  final int addedAtEpochMs;
  final int fileSizeBytes;
  final int lastModifiedMs;

  /// Границы сегмента для виртуальных CUE-треков (в миллисекундах).
  final int? cueStartMs;
  final int? cueEndMs;

  static final RegExp _cueSuffixPattern = RegExp(r'#cue=\d+$');

  bool get isCueTrack => cueStartMs != null;

  /// Физический URI исходного аудиофайла (без суффикса `#cue=N`).
  String get mediaSourceUri => sourceUri.replaceFirst(_cueSuffixPattern, '');

  Duration get cueStartDuration => Duration(milliseconds: cueStartMs ?? 0);

  Duration? get cueEndDuration =>
      cueEndMs != null ? Duration(milliseconds: cueEndMs!) : null;

  factory Track.fromMap(Map<String, Object?> map) {
    return Track(
      id: map['id'] as int,
      title: map['title'] as String,
      artist: map['artist'] as String,
      album: map['album'] as String,
      albumKey: map['album_key'] as String,
      trackNumber: map['track_number'] as int?,
      sourceUri: map['source_uri'] as String,
      folderUri: map['folder_uri'] as String,
      parentFolderName: map['parent_folder_name'] as String,
      relativeFolderPath: (map['relative_folder_path'] as String?) ?? '',
      durationMs: map['duration_ms'] as int,
      artworkPath: map['artwork_path'] as String?,
      addedAtEpochMs: map['added_at_epoch_ms'] as int,
      fileSizeBytes: map['file_size_bytes'] as int,
      lastModifiedMs: map['last_modified_ms'] as int,
      cueStartMs: map['cue_start_ms'] as int?,
      cueEndMs: map['cue_end_ms'] as int?,
    );
  }

  Map<String, Object?> toInsertMap() {
    return {
      'title': title,
      'artist': artist,
      'album': album,
      'album_key': albumKey,
      'title_norm': title.toLowerCase(),
      'artist_norm': artist.toLowerCase(),
      'album_norm': album.toLowerCase(),
      'track_number': trackNumber,
      'source_uri': sourceUri,
      'folder_uri': folderUri,
      'parent_folder_name': parentFolderName,
      'relative_folder_path': relativeFolderPath,
      'duration_ms': durationMs,
      'artwork_path': artworkPath,
      'added_at_epoch_ms': addedAtEpochMs,
      'file_size_bytes': fileSizeBytes,
      'last_modified_ms': lastModifiedMs,
      'cue_start_ms': cueStartMs,
      'cue_end_ms': cueEndMs,
    };
  }

  Track copyWith({
    int? id,
    String? title,
    String? artist,
    String? album,
    String? albumKey,
    int? trackNumber,
    String? sourceUri,
    String? folderUri,
    String? parentFolderName,
    String? relativeFolderPath,
    int? durationMs,
    String? artworkPath,
    int? addedAtEpochMs,
    int? fileSizeBytes,
    int? lastModifiedMs,
    int? cueStartMs,
    int? cueEndMs,
  }) {
    return Track(
      id: id ?? this.id,
      title: title ?? this.title,
      artist: artist ?? this.artist,
      album: album ?? this.album,
      albumKey: albumKey ?? this.albumKey,
      trackNumber: trackNumber ?? this.trackNumber,
      sourceUri: sourceUri ?? this.sourceUri,
      folderUri: folderUri ?? this.folderUri,
      parentFolderName: parentFolderName ?? this.parentFolderName,
      relativeFolderPath: relativeFolderPath ?? this.relativeFolderPath,
      durationMs: durationMs ?? this.durationMs,
      artworkPath: artworkPath ?? this.artworkPath,
      addedAtEpochMs: addedAtEpochMs ?? this.addedAtEpochMs,
      fileSizeBytes: fileSizeBytes ?? this.fileSizeBytes,
      lastModifiedMs: lastModifiedMs ?? this.lastModifiedMs,
      cueStartMs: cueStartMs ?? this.cueStartMs,
      cueEndMs: cueEndMs ?? this.cueEndMs,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is Track &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          title == other.title &&
          artist == other.artist &&
          album == other.album &&
          albumKey == other.albumKey &&
          trackNumber == other.trackNumber &&
          sourceUri == other.sourceUri &&
          folderUri == other.folderUri &&
          parentFolderName == other.parentFolderName &&
          relativeFolderPath == other.relativeFolderPath &&
          durationMs == other.durationMs &&
          artworkPath == other.artworkPath &&
          addedAtEpochMs == other.addedAtEpochMs &&
          fileSizeBytes == other.fileSizeBytes &&
          lastModifiedMs == other.lastModifiedMs &&
          cueStartMs == other.cueStartMs &&
          cueEndMs == other.cueEndMs;

  @override
  int get hashCode => Object.hash(
    id,
    title,
    artist,
    album,
    albumKey,
    trackNumber,
    sourceUri,
    folderUri,
    parentFolderName,
    relativeFolderPath,
    durationMs,
    artworkPath,
    addedAtEpochMs,
    fileSizeBytes,
    lastModifiedMs,
    cueStartMs,
    cueEndMs,
  );
}
