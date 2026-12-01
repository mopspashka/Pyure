import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../models/track.dart';
import 'audio_formats.dart';
import 'formatters.dart';
import 'text_encoding.dart';

/// Элемент, разобранный из `.m3u` / `.m3u8` файла.
@immutable
class M3uEntry {
  const M3uEntry({
    required this.location,
    this.title,
    this.artist,
    this.durationMs = 0,
    this.cueStartMs,
    this.cueEndMs,
  });

  final String location;
  final String? title;
  final String? artist;
  final int durationMs;
  final int? cueStartMs;
  final int? cueEndMs;
}

/// Результат разбора плейлиста M3U / M3U8.
@immutable
class ParsedM3uPlaylist {
  const ParsedM3uPlaylist({
    this.playlistName,
    this.entries = const [],
  });

  final String? playlistName;
  final List<M3uEntry> entries;
}

/// Кодек импорта и экспорта плейлистов `.m3u` / `.m3u8`.
abstract final class M3uCodec {
  /// Кодирует список треков в формат M3U8 (UTF-8).
  static String encode(
    List<Track> tracks, {
    String? playlistName,
    String? baseDirPath,
  }) {
    final sb = StringBuffer()..writeln('#EXTM3U');
    if (playlistName != null && playlistName.trim().isNotEmpty) {
      sb.writeln('#PLAYLIST:${playlistName.trim()}');
    }

    for (final track in tracks) {
      final sec = track.durationMs > 0 ? (track.durationMs / 1000).round() : -1;
      final displayArtist = track.artist.trim();
      final displayTitle = track.title.trim();
      final extTitle = displayArtist.isNotEmpty
          ? '$displayArtist - $displayTitle'
          : displayTitle;
      sb.writeln('#EXTINF:$sec,$extTitle');
      if (track.isCueTrack) {
        sb.writeln(
          '#PYURE-CUE:${track.cueStartMs ?? 0}:${track.cueEndMs ?? ''}',
        );
      }

      var outputLocation = track.isCueTrack ? track.sourceUri : track.mediaSourceUri;
      if (baseDirPath != null &&
          baseDirPath.isNotEmpty &&
          !isRemoteHttpSource(outputLocation) &&
          !outputLocation.startsWith('content://')) {
        try {
          final rel = p.relative(outputLocation, from: baseDirPath);
          if (rel.isNotEmpty && !p.isAbsolute(rel)) {
            outputLocation = rel;
          }
        } catch (_) {}
      }
      sb.writeln(outputLocation);
    }

    return sb.toString();
  }

  /// Разбирает байты `.m3u` / `.m3u8` с автоопределением кодировки.
  static ParsedM3uPlaylist parseBytes(Uint8List bytes, {String? baseDirPath}) {
    return parse(decodeTextAutoEncoding(bytes), baseDirPath: baseDirPath);
  }

  /// Разбирает текстовое содержимое `.m3u` / `.m3u8`.
  static ParsedM3uPlaylist parse(String content, {String? baseDirPath}) {
    final lines = content.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'));
    String? playlistName;
    final entries = <M3uEntry>[];

    String? pendingArtist;
    String? pendingTitle;
    int pendingDurationMs = 0;
    int? pendingCueStart;
    int? pendingCueEnd;

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      if (line.startsWith('#')) {
        final upper = line.toUpperCase();
        if (upper.startsWith('#PLAYLIST:')) {
          final candidate = line.substring('#PLAYLIST:'.length).trim();
          if (candidate.isNotEmpty) playlistName = candidate;
        } else if (upper.startsWith('#EXTINF:')) {
          final payload = line.substring('#EXTINF:'.length);
          final comma = payload.indexOf(',');
          if (comma >= 0) {
            final secStr = payload.substring(0, comma).trim().split(' ').first;
            final sec = num.tryParse(secStr);
            pendingDurationMs = (sec != null && sec > 0) ? (sec * 1000).round() : 0;
            final fullTitle = payload.substring(comma + 1).trim();
            final dash = _splitArtistTitle(fullTitle);
            pendingArtist = dash.artist;
            pendingTitle = dash.title;
          }
        } else if (upper.startsWith('#PYURE-CUE:')) {
          final parts = line.substring('#PYURE-CUE:'.length).split(':');
          if (parts.isNotEmpty) {
            pendingCueStart = int.tryParse(parts[0].trim());
            pendingCueEnd = parts.length > 1 && parts[1].trim().isNotEmpty
                ? int.tryParse(parts[1].trim())
                : null;
          }
        }
        continue;
      }

      var resolvedLocation = line;
      if (resolvedLocation.startsWith('file://')) {
        final uri = Uri.tryParse(resolvedLocation);
        if (uri != null) {
          try {
            resolvedLocation = uri.toFilePath();
          } catch (_) {}
        }
      } else if (!isRemoteHttpSource(resolvedLocation) &&
          !resolvedLocation.startsWith('content://') &&
          baseDirPath != null &&
          baseDirPath.isNotEmpty &&
          !p.isAbsolute(resolvedLocation)) {
        resolvedLocation = p.normalize(p.join(baseDirPath, resolvedLocation));
      }

      entries.add(
        M3uEntry(
          location: resolvedLocation,
          title: pendingTitle,
          artist: pendingArtist,
          durationMs: pendingDurationMs,
          cueStartMs: pendingCueStart,
          cueEndMs: pendingCueEnd,
        ),
      );
      pendingArtist = null;
      pendingTitle = null;
      pendingDurationMs = 0;
      pendingCueStart = null;
      pendingCueEnd = null;
    }

    return ParsedM3uPlaylist(
      playlistName: playlistName,
      entries: List.unmodifiable(entries),
    );
  }

  /// Сопоставляет записи M3U с имеющимися локальными/онлайн треками
  /// или формирует корректные [Track] записи для прямых URL и локальных путей.
  static List<Track> resolveEntries({
    required ParsedM3uPlaylist parsed,
    required List<Track> libraryTracks,
    required List<Track> onlineTracks,
  }) {
    final byUriLower = <String, Track>{};
    final byMediaUriLower = <String, Track>{};
    final byBasenameLower = <String, List<Track>>{};

    void indexTracks(List<Track> list) {
      for (final t in list) {
        byUriLower.putIfAbsent(t.sourceUri.toLowerCase(), () => t);
        byMediaUriLower.putIfAbsent(t.mediaSourceUri.toLowerCase(), () => t);
        final base = p.basename(t.mediaSourceUri).toLowerCase();
        if (base.isNotEmpty) {
          byBasenameLower.putIfAbsent(base, () => <Track>[]).add(t);
        }
      }
    }

    indexTracks(libraryTracks);
    indexTracks(onlineTracks);

    final resolved = <Track>[];
    final nowMs = DateTime.now().millisecondsSinceEpoch;

    for (var i = 0; i < parsed.entries.length; i++) {
      final entry = parsed.entries[i];
      final locLower = entry.location.toLowerCase();
      final exact = byUriLower[locLower] ?? byMediaUriLower[locLower];
      if (exact != null) {
        resolved.add(exact);
        continue;
      }

      if (!isRemoteHttpSource(entry.location)) {
        final base = p.basename(entry.location.replaceAll('\\', '/')).toLowerCase();
        final matches = byBasenameLower[base];
        if (matches != null && matches.isNotEmpty) {
          if (entry.cueStartMs != null) {
            final cueMatch = matches.where(
              (m) => m.cueStartMs == entry.cueStartMs,
            );
            if (cueMatch.isNotEmpty) {
              resolved.add(cueMatch.first);
              continue;
            }
          }
          if (matches.length == 1) {
            resolved.add(matches.first);
            continue;
          }
        }
      }

      if (isRemoteHttpSource(entry.location) ||
          isSupportedAudioFileName(entry.location)) {
        final fallbackTitle = entry.title?.isNotEmpty == true
            ? entry.title!
            : p.basenameWithoutExtension(entry.location);
        final fallbackArtist = entry.artist?.isNotEmpty == true
            ? entry.artist!
            : 'Неизвестный исполнитель';
        final isOnline = isRemoteHttpSource(entry.location);
        resolved.add(
          Track(
            id: 0,
            title: fallbackTitle,
            artist: fallbackArtist,
            album: isOnline ? 'M3U Поток' : 'M3U',
            albumKey: isOnline ? 'online:m3u' : 'm3u:import',
            sourceUri: entry.location,
            folderUri: isOnline ? 'online:m3u' : p.dirname(entry.location),
            parentFolderName: isOnline
                ? 'M3U'
                : p.basename(p.dirname(entry.location)),
            relativeFolderPath: '',
            durationMs: entry.durationMs,
            addedAtEpochMs: nowMs + i,
            fileSizeBytes: 0,
            lastModifiedMs: nowMs,
            cueStartMs: entry.cueStartMs,
            cueEndMs: entry.cueEndMs,
          ),
        );
      }
    }

    return resolved;
  }

  static ({String? artist, String title}) _splitArtistTitle(String raw) {
    for (final sep in const [' - ', ' – ', ' — ']) {
      final idx = raw.indexOf(sep);
      if (idx > 0) {
        final left = raw.substring(0, idx).trim();
        final right = raw.substring(idx + sep.length).trim();
        if (left.isNotEmpty && right.isNotEmpty) {
          return (artist: left, title: right);
        }
      }
    }
    return (artist: null, title: raw);
  }
}

/// Нормализует путь папки в единый относительный вид с `/` разделителями.
String normalizeRelativeFolderPath(String raw) {
  final parts = raw
      .replaceAll('\\', '/')
      .split('/')
      .map((s) => s.trim())
      .where((s) => s.isNotEmpty && s != '.');
  return parts.join('/');
}

/// Проверяет равенство без учёта регистра при нормализации.
String normalizePlaylistName(String name) => normalizeSearchText(name);
