import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

/// Поддерживаемые локальные аудиоформаты (включая распространённые кодеки
/// мобильных/ПК плееров и форматы аппаратных Hi-Fi плееров).
const Set<String> kSupportedAudioExtensions = <String>{
  '.mp3',
  '.flac',
  '.m4a',
  '.m4b',
  '.aac',
  '.alac',
  '.ogg',
  '.oga',
  '.opus',
  '.wav',
  '.wave',
  '.aiff',
  '.aif',
  '.aifc',
  '.wma',
  '.ape',
  '.wv',
  '.mpc',
  '.tta',
  '.dsf',
  '.dff',
  '.mka',
  '.weba',
};

/// Проверяет, поддерживается ли имя файла аудиобиблиотекой Pyure.
bool isSupportedAudioFileName(String fileName) {
  final base = p.basename(fileName).toLowerCase();
  if (base.isEmpty || base.startsWith('._')) {
    return false;
  }
  final ext = p.extension(base);
  return ext.isNotEmpty && kSupportedAudioExtensions.contains(ext);
}

/// Извлекает расширение аудиофайла в нижнем регистре (например `.flac`) или
/// возвращает [fallback], если расширение определить не удалось.
String resolveAudioExtension(
  String nameOrUri, {
  String fallback = '.mp3',
}) {
  var candidate = nameOrUri;
  final parsed = Uri.tryParse(nameOrUri);
  if (parsed != null && parsed.pathSegments.isNotEmpty) {
    candidate = parsed.pathSegments.last;
  }
  final ext = p.extension(candidate).toLowerCase();
  if (kSupportedAudioExtensions.contains(ext)) {
    return ext;
  }
  return fallback;
}

/// Проверяет, является ли источник удалённым потоком HTTP/HTTPS.
bool isRemoteHttpSource(String sourceUri) {
  final lower = sourceUri.trim().toLowerCase();
  return lower.startsWith('https://') || lower.startsWith('http://');
}

/// Результат разбора заголовка Sony DSF (`DSD `) и встроенного ID3v2-тега.
typedef DsfMetadataResult = ({
  String? title,
  String? artist,
  String? album,
  int? trackNumber,
  int durationMs,
  Uint8List? artworkBytes,
});

/// Извлекает длительность и опциональные ID3v2-теги из файла `.dsf`.
DsfMetadataResult? readDsfMetadataSync(File file) {
  final length = file.lengthSync();
  if (length < 92) return null;

  final raf = file.openSync();
  try {
    final hdr = raf.readSync(92);
    if (hdr.length < 92) return null;
    // "DSD " magic + "fmt " chunk magic at offset 28.
    if (hdr[0] != 0x44 ||
        hdr[1] != 0x53 ||
        hdr[2] != 0x44 ||
        hdr[3] != 0x20 ||
        hdr[28] != 0x66 ||
        hdr[29] != 0x6D ||
        hdr[30] != 0x74 ||
        hdr[31] != 0x20) {
      return null;
    }

    final bd = ByteData.sublistView(hdr);
    final metadataOffset = bd.getUint64(20, Endian.little);
    final sampleRate = bd.getUint32(52, Endian.little);
    final sampleCount = bd.getUint64(60, Endian.little);
    final durationMs = sampleRate > 0
        ? ((sampleCount * 1000) ~/ sampleRate)
        : 0;

    String? title;
    String? artist;
    String? album;
    int? trackNumber;
    Uint8List? artworkBytes;

    if (metadataOffset > 0 && metadataOffset + 10 <= length) {
      raf.setPositionSync(metadataOffset);
      final id3Hdr = raf.readSync(10);
      if (id3Hdr.length == 10 &&
          id3Hdr[0] == 0x49 &&
          id3Hdr[1] == 0x44 &&
          id3Hdr[2] == 0x33) {
        final majorVersion = id3Hdr[3];
        final tagSize =
            (id3Hdr[9] & 0x7F) |
            ((id3Hdr[8] & 0x7F) << 7) |
            ((id3Hdr[7] & 0x7F) << 14) |
            ((id3Hdr[6] & 0x7F) << 21);
        final safeSize = tagSize.clamp(0, 16 * 1024 * 1024);
        final remaining = length - (metadataOffset + 10);
        final toRead = safeSize < remaining ? safeSize : remaining;
        if (toRead > 0) {
          final body = raf.readSync(toRead);
          final parsed = _parseSimpleId3v2Frames(body, majorVersion);
          title = parsed.title;
          artist = parsed.artist;
          album = parsed.album;
          trackNumber = parsed.trackNumber;
          artworkBytes = parsed.artworkBytes;
        }
      }
    }

    return (
      title: title,
      artist: artist,
      album: album,
      trackNumber: trackNumber,
      durationMs: durationMs,
      artworkBytes: artworkBytes,
    );
  } catch (_) {
    return null;
  } finally {
    raf.closeSync();
  }
}

({
  String? title,
  String? artist,
  String? album,
  int? trackNumber,
  Uint8List? artworkBytes,
})
_parseSimpleId3v2Frames(Uint8List data, int majorVersion) {
  if (majorVersion < 3 || majorVersion > 4) {
    return (
      title: null,
      artist: null,
      album: null,
      trackNumber: null,
      artworkBytes: null,
    );
  }

  String? title;
  String? artist;
  String? album;
  int? trackNumber;
  Uint8List? artworkBytes;

  var offset = 0;
  while (offset + 10 <= data.length) {
    if (data[offset] == 0) break;
    final idBytes = data.sublist(offset, offset + 4);
    final frameId = String.fromCharCodes(idBytes);
    final int size;
    if (majorVersion == 4) {
      size =
          (data[offset + 7] & 0x7F) |
          ((data[offset + 6] & 0x7F) << 7) |
          ((data[offset + 5] & 0x7F) << 14) |
          ((data[offset + 4] & 0x7F) << 21);
    } else {
      size =
          (data[offset + 4] << 24) |
          (data[offset + 5] << 16) |
          (data[offset + 6] << 8) |
          data[offset + 7];
    }
    offset += 10;
    if (size <= 0 || offset + size > data.length) break;
    final payload = data.sublist(offset, offset + size);
    offset += size;

    switch (frameId) {
      case 'TIT2':
        title ??= _decodeId3Text(payload);
      case 'TPE1':
      case 'TPE2':
        artist ??= _decodeId3Text(payload);
      case 'TALB':
        album ??= _decodeId3Text(payload);
      case 'TRCK':
        final rawTrack = _decodeId3Text(payload);
        if (rawTrack != null) {
          final slash = rawTrack.indexOf('/');
          final part = slash > 0 ? rawTrack.substring(0, slash) : rawTrack;
          trackNumber ??= int.tryParse(part.trim());
        }
      case 'APIC':
        artworkBytes ??= _extractApicImage(payload);
    }
  }

  return (
    title: title,
    artist: artist,
    album: album,
    trackNumber: trackNumber,
    artworkBytes: artworkBytes,
  );
}

String? _decodeId3Text(Uint8List payload) {
  if (payload.length < 2) return null;
  final encoding = payload[0];
  final body = payload.sublist(1);
  String raw;
  switch (encoding) {
    case 0: // ISO-8859-1
      raw = latin1.decode(body, allowInvalid: true);
    case 1: // UTF-16 with BOM
    case 2: // UTF-16BE
      raw = _decodeUtf16(body, defaultLittleEndian: false);
    case 3: // UTF-8
      raw = utf8.decode(body, allowMalformed: true);
    default:
      raw = utf8.decode(body, allowMalformed: true);
  }
  final cleaned = raw.replaceAll('\u0000', '').trim();
  return cleaned.isEmpty ? null : cleaned;
}

String _decodeUtf16(Uint8List bytes, {required bool defaultLittleEndian}) {
  if (bytes.length < 2) return '';
  var start = 0;
  var le = defaultLittleEndian;
  if (bytes[0] == 0xFF && bytes[1] == 0xFE) {
    le = true;
    start = 2;
  } else if (bytes[0] == 0xFE && bytes[1] == 0xFF) {
    le = false;
    start = 2;
  }
  final units = <int>[];
  for (var i = start; i + 1 < bytes.length; i += 2) {
    final unit = le
        ? (bytes[i] | (bytes[i + 1] << 8))
        : ((bytes[i] << 8) | bytes[i + 1]);
    if (unit == 0) break;
    units.add(unit);
  }
  return String.fromCharCodes(units);
}

Uint8List? _extractApicImage(Uint8List payload) {
  if (payload.length < 6) return null;
  final encoding = payload[0];
  var pos = 1;
  while (pos < payload.length && payload[pos] != 0) {
    pos++;
  }
  pos += 2; // Skip NUL + picture type byte.
  if (pos >= payload.length) return null;

  if (encoding == 1 || encoding == 2) {
    while (pos + 1 < payload.length &&
        !(payload[pos] == 0 && payload[pos + 1] == 0)) {
      pos += 2;
    }
    pos += 2;
  } else {
    while (pos < payload.length && payload[pos] != 0) {
      pos++;
    }
    pos += 1;
  }
  if (pos >= payload.length) return null;
  return payload.sublist(pos);
}
