import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import 'text_encoding.dart';

/// Один виртуальный трек внутри файла `.cue`.
@immutable
class CueTrackEntry {
  const CueTrackEntry({
    required this.trackNumber,
    required this.audioFileName,
    required this.title,
    required this.artist,
    required this.album,
    required this.startMs,
    this.endMs,
  });

  final int trackNumber;
  final String audioFileName;
  final String title;
  final String artist;
  final String album;
  final int startMs;
  final int? endMs;
}

/// Результат разбора файла CUE.
@immutable
class CueSheet {
  const CueSheet({
    required this.albumTitle,
    required this.albumArtist,
    required this.tracks,
  });

  final String albumTitle;
  final String albumArtist;
  final List<CueTrackEntry> tracks;
}

class _RawCueTrack {
  _RawCueTrack({
    required this.trackNumber,
    required this.audioFileName,
  });

  final int trackNumber;
  final String audioFileName;
  String? title;
  String? artist;
  int? index01Ms;
}

/// Парсер `.cue` листов (UTF-8, UTF-16 LE/BE, Windows-1251).
abstract final class CueSheetParser {
  static final RegExp _fileQuotedRe = RegExp(
    r'^FILE\s+"([^"]+)"(?:\s+\S+)?\s*$',
    caseSensitive: false,
  );
  static final RegExp _fileUnquotedRe = RegExp(
    r'^FILE\s+(.+?)(?:\s+(?:WAVE|MP3|AIFF|BINARY|MOTOROLA))?\s*$',
    caseSensitive: false,
  );
  static final RegExp _trackRe = RegExp(
    r'^TRACK\s+(\d+)\s+(\S+)\s*$',
    caseSensitive: false,
  );
  static final RegExp _indexRe = RegExp(
    r'^INDEX\s+(\d+)\s+(\d+):(\d{1,2}):(\d{1,2})\s*$',
    caseSensitive: false,
  );

  /// Декодирует байты `.cue` файла и разбирает треки.
  static CueSheet? parseBytes(Uint8List bytes, {String fallbackAlbum = ''}) {
    final text = decodeTextAutoEncoding(bytes);
    return parse(text, fallbackAlbum: fallbackAlbum);
  }

  /// Разбирает текстовое содержимое `.cue` листа.
  static CueSheet? parse(String content, {String fallbackAlbum = ''}) {
    final lines = content.replaceFirst('\uFEFF', '').split(RegExp(r'\r?\n'));

    String? discTitle;
    String? discArtist;
    String? currentFile;
    _RawCueTrack? currentTrack;
    final rawTracks = <_RawCueTrack>[];

    for (final rawLine in lines) {
      final line = rawLine.trim();
      if (line.isEmpty) continue;

      final upper = line.toUpperCase();
      if (upper.startsWith('REM ')) {
        continue;
      }

      if (upper.startsWith('FILE ')) {
        final qMatch = _fileQuotedRe.firstMatch(line);
        if (qMatch != null) {
          currentFile = _crossPlatformBasename(qMatch.group(1)!);
        } else {
          final uMatch = _fileUnquotedRe.firstMatch(line);
          if (uMatch != null) {
            currentFile = _crossPlatformBasename(uMatch.group(1)!);
          }
        }
        continue;
      }

      final trackMatch = _trackRe.firstMatch(line);
      if (trackMatch != null) {
        final mode = (trackMatch.group(2) ?? '').toUpperCase();
        if (mode == 'AUDIO' && currentFile != null && currentFile.isNotEmpty) {
          final trackNum = int.tryParse(trackMatch.group(1)!) ?? rawTracks.length + 1;
          currentTrack = _RawCueTrack(
            trackNumber: trackNum,
            audioFileName: currentFile,
          );
          rawTracks.add(currentTrack);
        } else {
          currentTrack = null;
        }
        continue;
      }

      if (upper.startsWith('TITLE ')) {
        final value = _extractTagValue(line.substring(6));
        if (value != null) {
          if (currentTrack == null) {
            discTitle ??= value;
          } else {
            currentTrack.title ??= value;
          }
        }
        continue;
      }

      if (upper.startsWith('PERFORMER ')) {
        final value = _extractTagValue(line.substring(10));
        if (value != null) {
          if (currentTrack == null) {
            discArtist ??= value;
          } else {
            currentTrack.artist ??= value;
          }
        }
        continue;
      }

      if (currentTrack != null && upper.startsWith('INDEX ')) {
        final idxMatch = _indexRe.firstMatch(line);
        if (idxMatch != null) {
          final idxNum = int.tryParse(idxMatch.group(1)!);
          if (idxNum == 1) {
            final mm = int.parse(idxMatch.group(2)!);
            final ss = int.parse(idxMatch.group(3)!);
            final ff = int.parse(idxMatch.group(4)!);
            currentTrack.index01Ms = cueTimeToMs(mm, ss, ff);
          }
        }
      }
    }

    final validTracks = rawTracks
        .where((t) => t.index01Ms != null)
        .toList(growable: false);
    if (validTracks.isEmpty) return null;

    final resolvedAlbum = (discTitle != null && discTitle.isNotEmpty)
        ? discTitle
        : (fallbackAlbum.isNotEmpty ? fallbackAlbum : 'CUE Album');
    final resolvedAlbumArtist = (discArtist != null && discArtist.isNotEmpty)
        ? discArtist
        : 'Неизвестный исполнитель';

    // Рассчитываем границы endMs в пределах каждого физического FILE.
    final out = <CueTrackEntry>[];
    for (var i = 0; i < validTracks.length; i++) {
      final item = validTracks[i];
      final startMs = item.index01Ms!;
      int? endMs;
      if (i + 1 < validTracks.length &&
          validTracks[i + 1].audioFileName.toLowerCase() ==
              item.audioFileName.toLowerCase()) {
        final nextStart = validTracks[i + 1].index01Ms!;
        if (nextStart > startMs) {
          endMs = nextStart;
        }
      }

      final trackTitle = (item.title != null && item.title!.isNotEmpty)
          ? item.title!
          : 'Трек ${item.trackNumber.toString().padLeft(2, '0')}';
      final trackArtist = (item.artist != null && item.artist!.isNotEmpty)
          ? item.artist!
          : resolvedAlbumArtist;

      out.add(
        CueTrackEntry(
          trackNumber: item.trackNumber,
          audioFileName: item.audioFileName,
          title: trackTitle,
          artist: trackArtist,
          album: resolvedAlbum,
          startMs: startMs,
          endMs: endMs,
        ),
      );
    }

    return CueSheet(
      albumTitle: resolvedAlbum,
      albumArtist: resolvedAlbumArtist,
      tracks: List.unmodifiable(out),
    );
  }

  /// Переводит таймкод CUE `MM:SS:FF` (75 кадров/сек) в миллисекунды.
  static int cueTimeToMs(int minutes, int seconds, int frames) {
    return (minutes * 60 + seconds) * 1000 + ((frames * 1000) / 75.0).round();
  }

  static String _crossPlatformBasename(String raw) {
    final normalized = raw.trim().replaceAll('\\', '/');
    return normalized.split('/').last.trim();
  }

  /// Сопоставляет `FILE "..."` из `.cue` с реальным аудиофайлом в той же папке
  /// (сначала точное имя без учёта регистра, затем совпадающий basename при пережатии WAV->FLAC/APE).
  static T? matchAudioEntry<T>(
    String cueFileName,
    List<T> candidates,
    String Function(T entry) fileNameOf,
  ) {
    final targetLower = _crossPlatformBasename(cueFileName).toLowerCase();
    if (targetLower.isEmpty) return null;

    for (final c in candidates) {
      if (fileNameOf(c).trim().toLowerCase() == targetLower) {
        return c;
      }
    }

    final targetStem = p.basenameWithoutExtension(targetLower);
    if (targetStem.isEmpty) return null;
    final stemMatches = candidates
        .where(
          (c) =>
              p.basenameWithoutExtension(fileNameOf(c).trim().toLowerCase()) ==
              targetStem,
        )
        .toList(growable: false);
    if (stemMatches.length == 1) {
      return stemMatches.first;
    }
    return null;
  }

  static String? _extractTagValue(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('"')) {
      final lastQuote = trimmed.lastIndexOf('"');
      if (lastQuote > 0) {
        final inner = trimmed.substring(1, lastQuote).trim();
        return inner.isEmpty ? null : inner;
      }
    }
    return trimmed;
  }
}
