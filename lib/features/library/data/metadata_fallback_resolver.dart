import '../../../core/models/album.dart';
import '../../../core/models/album_sort_order.dart';
import '../../../core/models/track.dart';
import '../../../core/platform/music_source.dart';
import '../../../core/utils/audio_formats.dart';
import '../../../core/utils/formatters.dart';

/// Результат нормализации метаданных одного MP3-файла.
class ResolvedMetadata {
  const ResolvedMetadata({
    required this.title,
    required this.artist,
    required this.album,
    required this.albumKey,
    this.trackNumber,
  });

  final String title;
  final String artist;
  final String album;
  final String albumKey;
  final int? trackNumber;
}

/// Фолбэк-резолвер для неполных или отсутствующих ID3-тегов.
abstract final class MetadataFallbackResolver {
  static const String noAlbumTitle = 'Без альбома';
  static const String noAlbumKey = '__no_album__';
  static const String singlesAlbumTitle = 'Отдельное';
  static const String singlesAlbumKey = '__singles__';
  static const String unknownArtist = 'Неизвестный исполнитель';
  static const String variousArtists = 'Разные исполнители';

  static final RegExp _singlesWordPattern = RegExp(
    r'(?:^|[^a-zа-я0-9])(синглы|сингл|отдельное|отдельные|singles|enkeltspor)(?:$|[^a-zа-я0-9])',
  );
  static final RegExp _trailingSinglePattern = RegExp(
    r'(?:^|[\s\-–—(\[•/|])single(?:[\s)\]]*$)',
  );

  /// Возвращает `true`, если название альбома обозначает сборник синглов
  /// (например «Нежеголь - Синглы», «Синглы», «Singles», «Artist - Single»).
  static bool isSinglesCollectionTitle(String title) {
    final norm = normalizeSearchText(title);
    if (norm.isEmpty) return false;
    return _singlesWordPattern.hasMatch(norm) ||
        _trailingSinglePattern.hasMatch(norm);
  }

  /// Возвращает `true` для виртуального альбома «Отдельное» и альбомов-сборников синглов.
  static bool isSinglesCollectionAlbum(Album album) {
    return album.key == singlesAlbumKey ||
        isSinglesCollectionTitle(album.title);
  }

  static ResolvedMetadata resolve({
    required ScannedAudioEntry entry,
    String? tagTitle,
    String? tagArtist,
    String? tagAlbum,
    int? tagTrackNumber,
  }) {
    final cleanTagTitle = _cleanText(tagTitle);
    final cleanTagArtist = _cleanText(tagArtist);
    final cleanTagAlbum = _cleanText(tagAlbum);

    late final String resolvedTitle;
    late final String resolvedArtist;

    if (cleanTagTitle != null) {
      resolvedTitle = cleanTagTitle;
      resolvedArtist = cleanTagArtist ?? unknownArtist;
    } else {
      final parsed = _parseFileName(entry.fileName);
      resolvedTitle = parsed.title;
      resolvedArtist = cleanTagArtist ?? parsed.artist ?? unknownArtist;
    }

    final String resolvedAlbum;
    if (cleanTagAlbum != null) {
      resolvedAlbum = cleanTagAlbum;
    } else if (entry.isRootLevel || entry.parentFolderName.trim().isEmpty) {
      resolvedAlbum = noAlbumTitle;
    } else {
      resolvedAlbum = entry.parentFolderName.trim();
    }

    final albumKey = resolvedAlbum == noAlbumTitle
        ? noAlbumKey
        : 'album:${resolvedAlbum.toLowerCase()}';

    return ResolvedMetadata(
      title: resolvedTitle,
      artist: resolvedArtist,
      album: resolvedAlbum,
      albumKey: albumKey,
      trackNumber: tagTrackNumber,
    );
  }

  /// Разбирает имя файла без расширения: при наличии `Исполнитель - Трек`
  /// разделяет исполнителя и название.
  static ({String? artist, String title}) _parseFileName(String fileName) {
    final dotIndex = fileName.lastIndexOf('.');
    final baseName = dotIndex > 0 ? fileName.substring(0, dotIndex) : fileName;
    final trimmed = baseName.trim();

    if (trimmed.isEmpty) {
      return (artist: null, title: fileName);
    }

    for (final separator in const [' - ', ' – ', ' — ']) {
      final idx = trimmed.indexOf(separator);
      if (idx > 0) {
        final left = trimmed.substring(0, idx).trim();
        final right = trimmed.substring(idx + separator.length).trim();
        if (left.isNotEmpty && right.isNotEmpty) {
          return (artist: left, title: right);
        }
      }
    }

    return (artist: null, title: trimmed);
  }

  static String? _cleanText(String? raw) {
    if (raw == null) return null;
    final trimmed = raw.replaceAll('\u0000', '').trim();
    return trimmed.isEmpty ? null : trimmed;
  }

  /// Группирует список треков в список альбомов для вкладки «Альбомы».
  /// Альбомы, состоящие только из одного трека, объединяются в общий альбом «Отдельное».
  static List<Album> aggregateAlbums(
    List<Track> tracks, {
    AlbumSortOrder sortOrder = AlbumSortOrder.artist,
  }) {
    final grouped = <String, List<Track>>{};
    for (final track in tracks) {
      grouped.putIfAbsent(track.albumKey, () => <Track>[]).add(track);
    }

    final albums = <Album>[];
    final singlesTracks = <Track>[];

    for (final entry in grouped.entries) {
      final albumTracks = entry.value;
      if (albumTracks.length == 1) {
        singlesTracks.add(albumTracks.first);
        continue;
      }

      final first = albumTracks.first;
      final distinctArtists = <String>{};
      final useAppIconCover = isSinglesCollectionTitle(first.album);
      String? artwork = useAppIconCover ? kAppIconArtworkUri : null;
      for (final track in albumTracks) {
        distinctArtists.add(track.artist);
        if (!useAppIconCover && (artwork == null || artwork.isEmpty)) {
          final path = track.artworkPath;
          if (path != null && path.isNotEmpty) {
            artwork = path;
          }
        }
      }

      final albumArtist = distinctArtists.length == 1
          ? distinctArtists.first
          : variousArtists;

      albums.add(
        Album(
          key: entry.key,
          title: first.album,
          artist: albumArtist,
          trackCount: albumTracks.length,
          folderUri: first.folderUri,
          artworkPath: artwork,
        ),
      );
    }

    if (singlesTracks.isNotEmpty) {
      singlesTracks.sort((a, b) {
        final artistCmp = compareLatinThenCyrillic(a.artist, b.artist);
        if (artistCmp != 0) return artistCmp;
        return compareLatinThenCyrillic(a.title, b.title);
      });

      final distinctArtists = <String>{};
      for (final track in singlesTracks) {
        distinctArtists.add(track.artist);
      }

      final singlesArtist = distinctArtists.length == 1
          ? distinctArtists.first
          : variousArtists;

      albums.add(
        Album(
          key: singlesAlbumKey,
          title: singlesAlbumTitle,
          artist: singlesArtist,
          trackCount: singlesTracks.length,
          folderUri: singlesTracks.first.folderUri,
          artworkPath: kAppIconArtworkUri,
        ),
      );
    }

    return sortAlbums(albums, sortOrder);
  }

  /// Возвращает треки для выбранного альбома (включая виртуальный альбом «Отдельное»).
  static List<Track> resolveTracksForAlbum(
    List<Track> allTracks,
    String albumKey,
  ) {
    if (albumKey == singlesAlbumKey) {
      final counts = <String, int>{};
      for (final track in allTracks) {
        counts[track.albumKey] = (counts[track.albumKey] ?? 0) + 1;
      }
      final singles = allTracks
          .where((t) => counts[t.albumKey] == 1)
          .toList();
      singles.sort((a, b) {
        final artistCmp = compareLatinThenCyrillic(a.artist, b.artist);
        if (artistCmp != 0) return artistCmp;
        return compareLatinThenCyrillic(a.title, b.title);
      });
      return List<Track>.unmodifiable(singles);
    }

    final albumTracks = allTracks
        .where((t) => t.albumKey == albumKey)
        .toList();
    albumTracks.sort((a, b) {
      final numCmp = (a.trackNumber ?? 999999).compareTo(
        b.trackNumber ?? 999999,
      );
      if (numCmp != 0) return numCmp;
      return a.title.toLowerCase().compareTo(b.title.toLowerCase());
    });
    return List<Track>.unmodifiable(albumTracks);
  }

  /// Сортирует альбомы по выбранному порядку:
  /// сначала латиница A–Z, затем кириллица А–Я.
  static List<Album> sortAlbums(List<Album> albums, AlbumSortOrder sortOrder) {
    final sorted = List<Album>.from(albums);
    sorted.sort((a, b) {
      switch (sortOrder) {
        case AlbumSortOrder.artist:
          final artistCmp = compareLatinThenCyrillic(a.artist, b.artist);
          if (artistCmp != 0) return artistCmp;
          if (a.key == noAlbumKey && b.key != noAlbumKey) return 1;
          if (b.key == noAlbumKey && a.key != noAlbumKey) return -1;
          return compareLatinThenCyrillic(a.title, b.title);
        case AlbumSortOrder.title:
          if (a.key == noAlbumKey && b.key != noAlbumKey) return 1;
          if (b.key == noAlbumKey && a.key != noAlbumKey) return -1;
          final titleCmp = compareLatinThenCyrillic(a.title, b.title);
          if (titleCmp != 0) return titleCmp;
          return compareLatinThenCyrillic(a.artist, b.artist);
      }
    });
    return sorted;
  }
}
