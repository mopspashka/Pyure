import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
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

/// Встроенная обложка — иконка приложения Pyure (для альбома «Отдельное» и сборников синглов).
const String kAppIconArtworkUri = 'asset:assets/images/app_icon.png';

bool isAssetArtworkPath(String? path) =>
    path != null && path.startsWith('asset:');

String assetArtworkPath(String uri) =>
    uri.startsWith('asset:') ? uri.substring('asset:'.length) : uri;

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
    // Sony DSF "fmt " chunk starts at byte 28:
    // 52: channel_num (4B), 56: sampling_frequency (4B),
    // 60: bits_per_sample (4B), 64: sample_count (8B).
    final sampleRate = bd.getUint32(56, Endian.little);
    final sampleCount = bd.getUint64(64, Endian.little);
    final durationMs = sampleRate > 0
        ? ((sampleCount / sampleRate) * 1000.0).round()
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

/// Проверяет наличие валидного VBR-заголовка (Xing/Info/VBRI с ненулевым числом фреймов)
/// в первом MPEG-фрейме MP3-файла.
bool hasValidMp3VbrHeaderSync(File file, int length) {
  if (length < 128) return false;
  RandomAccessFile? raf;
  try {
    raf = file.openSync();
    final id3 = _skipId3v2AndExtractTlen(raf, length);
    if (id3.offset >= length) return false;
    final scanLen = math.min(length - id3.offset, 65536);
    if (scanLen < 4) return false;
    raf.setPositionSync(id3.offset);
    final buf = raf.readSync(scanLen);
    final frame = _findFirstMpegFrameInBuffer(
      buf,
      hasMoreFileBytes: id3.offset + buf.length < length,
    );
    if (frame == null) return false;
    final vbrFrames = _readVbrFrameCount(buf, frame.offset, frame.header);
    return vbrFrames != null && vbrFrames > 0;
  } catch (_) {
    return false;
  } finally {
    try {
      raf?.closeSync();
    } catch (_) {}
  }
}

/// Резервный pure-Dart парсер длительности аудиофайла для случаев,
/// когда `audio_metadata_reader` вернул `0` или неполную длительность.
int readAudioDurationMsSync(File file, {int? fullFileSizeBytes}) {
  RandomAccessFile? raf;
  try {
    final actualLen = file.lengthSync();
    if (actualLen <= 0) return 0;
    final fullSize =
        (fullFileSizeBytes != null && fullFileSizeBytes > actualLen)
        ? fullFileSizeBytes
        : actualLen;
    final isPartial = actualLen < fullSize;
    final ext = resolveAudioExtension(file.path, fallback: '');

    raf = file.openSync();
    final headLen = math.min(actualLen, 16);
    final head = raf.readSync(headLen);

    if (_matchesAscii(head, 0, 'RIFF') && _matchesAscii(head, 8, 'WAVE')) {
      return _readWavDurationMs(raf, actualLen, fullSize: fullSize);
    }
    if (_matchesAscii(head, 0, 'FORM') &&
        (_matchesAscii(head, 8, 'AIFF') || _matchesAscii(head, 8, 'AIFC'))) {
      return _readAiffDurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 4, 'ftyp')) {
      return _readMp4DurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 0, 'OggS')) {
      return isPartial ? 0 : _readOggOrOpusDurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 0, 'wvpk')) {
      return _readWavPackDurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 0, 'MAC ')) {
      return _readApeDurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 0, 'FRM8') && _matchesAscii(head, 12, 'DSD ')) {
      return _readDffDurationMs(raf, actualLen);
    }
    if (_matchesAscii(head, 0, 'DSD ')) {
      return readDsfMetadataSync(file)?.durationMs ?? 0;
    }
    if (_matchesGuid(head, 0, _asfHeaderGuid)) {
      return _readAsfDurationMs(raf, actualLen);
    }

    final id3 = _skipId3v2AndExtractTlen(raf, actualLen);
    if (id3.offset + 4 <= actualLen) {
      raf.setPositionSync(id3.offset);
      final afterId3 = raf.readSync(math.min(actualLen - id3.offset, 4));
      if (_matchesAscii(afterId3, 0, 'fLaC')) {
        return _readFlacDurationMs(raf, id3.offset, actualLen);
      }
    }

    switch (ext) {
      case '.flac':
        return _readFlacDurationMs(raf, id3.offset, actualLen);
      case '.wav' || '.wave':
        return _readWavDurationMs(raf, actualLen, fullSize: fullSize);
      case '.aiff' || '.aif' || '.aifc':
        return _readAiffDurationMs(raf, actualLen);
      case '.m4a' || '.m4b' || '.alac':
        return _readMp4DurationMs(raf, actualLen);
      case '.ogg' || '.oga' || '.opus':
        return isPartial ? 0 : _readOggOrOpusDurationMs(raf, actualLen);
      case '.wv':
        return _readWavPackDurationMs(raf, actualLen);
      case '.ape':
        return _readApeDurationMs(raf, actualLen);
      case '.dff':
        return _readDffDurationMs(raf, actualLen);
      case '.dsf':
        return readDsfMetadataSync(file)?.durationMs ?? 0;
      case '.wma':
        return _readAsfDurationMs(raf, actualLen);
      case '.aac':
        return _readAdtsDurationMs(
          raf,
          actualLen: actualLen,
          fullSize: fullSize,
          isPartial: isPartial,
          id3EndOffset: id3.offset,
        );
      case '.mp3':
        return _readMp3DurationMs(
          raf,
          actualLen: actualLen,
          fullSize: fullSize,
          isPartial: isPartial,
          id3EndOffset: id3.offset,
          tlenMs: id3.tlenMs,
        );
      default:
        if (id3.offset > 0 || ext.isEmpty) {
          return _readMp3DurationMs(
            raf,
            actualLen: actualLen,
            fullSize: fullSize,
            isPartial: isPartial,
            id3EndOffset: id3.offset,
            tlenMs: id3.tlenMs,
          );
        }
        return 0;
    }
  } catch (_) {
    return 0;
  } finally {
    try {
      raf?.closeSync();
    } catch (_) {}
  }
}

bool _matchesAscii(Uint8List bytes, int offset, String ascii) {
  if (offset < 0 || offset + ascii.length > bytes.length) return false;
  for (var i = 0; i < ascii.length; i++) {
    if (bytes[offset + i] != ascii.codeUnitAt(i)) return false;
  }
  return true;
}

int _readUint16BE(Uint8List b, int o) => (b[o] << 8) | b[o + 1];

int _readUint32BE(Uint8List b, int o) =>
    (b[o] << 24) | (b[o + 1] << 16) | (b[o + 2] << 8) | b[o + 3];

int _readUint64BE(Uint8List b, int o) =>
    (b[o] << 56) |
    (b[o + 1] << 48) |
    (b[o + 2] << 40) |
    (b[o + 3] << 32) |
    (b[o + 4] << 24) |
    (b[o + 5] << 16) |
    (b[o + 6] << 8) |
    b[o + 7];

int _readUint16LE(Uint8List b, int o) => b[o] | (b[o + 1] << 8);

int _readUint32LE(Uint8List b, int o) =>
    b[o] | (b[o + 1] << 8) | (b[o + 2] << 16) | (b[o + 3] << 24);

int _readInt64LE(Uint8List b, int o) =>
    ByteData.sublistView(b, o, o + 8).getInt64(0, Endian.little);

({int offset, int? tlenMs}) _skipId3v2AndExtractTlen(
  RandomAccessFile raf,
  int fileLength,
) {
  var offset = 0;
  int? tlenMs;
  while (offset + 10 <= fileLength) {
    raf.setPositionSync(offset);
    final hdr = raf.readSync(10);
    if (hdr.length < 10 ||
        hdr[0] != 0x49 ||
        hdr[1] != 0x44 ||
        hdr[2] != 0x33 ||
        (hdr[6] & 0x80) != 0 ||
        (hdr[7] & 0x80) != 0 ||
        (hdr[8] & 0x80) != 0 ||
        (hdr[9] & 0x80) != 0) {
      break;
    }
    final majorVersion = hdr[3];
    final tagSize =
        (hdr[9] & 0x7F) |
        ((hdr[8] & 0x7F) << 7) |
        ((hdr[7] & 0x7F) << 14) |
        ((hdr[6] & 0x7F) << 21);
    final hasFooter = majorVersion == 4 && (hdr[5] & 0x10) != 0;
    final bodyOffset = offset + 10;
    if (tlenMs == null &&
        tagSize > 0 &&
        tagSize <= 2 * 1024 * 1024 &&
        bodyOffset + tagSize <= fileLength &&
        (majorVersion == 3 || majorVersion == 4)) {
      final body = raf.readSync(tagSize);
      tlenMs = _extractTlenFromId3v2Body(body, majorVersion);
    }
    offset += 10 + tagSize + (hasFooter ? 10 : 0);
  }
  return (offset: offset, tlenMs: tlenMs);
}

int? _extractTlenFromId3v2Body(Uint8List data, int majorVersion) {
  var offset = 0;
  while (offset + 10 <= data.length) {
    if (data[offset] == 0) break;
    final frameId = String.fromCharCodes(data.sublist(offset, offset + 4));
    final int size;
    if (majorVersion == 4) {
      size =
          (data[offset + 7] & 0x7F) |
          ((data[offset + 6] & 0x7F) << 7) |
          ((data[offset + 5] & 0x7F) << 14) |
          ((data[offset + 4] & 0x7F) << 21);
    } else {
      size = _readUint32BE(data, offset + 4);
    }
    offset += 10;
    if (size <= 0 || offset + size > data.length) break;
    if (frameId == 'TLEN') {
      final raw = _decodeId3Text(data.sublist(offset, offset + size));
      final parsed = raw != null ? int.tryParse(raw.trim()) : null;
      if (parsed != null && parsed > 0) return parsed;
    }
    offset += size;
  }
  return null;
}

typedef _MpegFrameHeader = ({
  int version,
  int layer,
  int bitrateKbps,
  int sampleRate,
  int padding,
  int channelMode,
  int frameLength,
  int samplesPerFrame,
  int sideInfoBytes,
});

const List<int> _mpeg1L1Bitrates = [
  0, 32, 64, 96, 128, 160, 192, 224, 256, 288, 320, 352, 384, 416, 448, 0,
];
const List<int> _mpeg1L2Bitrates = [
  0, 32, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 384, 0,
];
const List<int> _mpeg1L3Bitrates = [
  0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0,
];
const List<int> _mpeg2L1Bitrates = [
  0, 32, 48, 56, 64, 80, 96, 112, 128, 144, 160, 176, 192, 224, 256, 0,
];
const List<int> _mpeg2L23Bitrates = [
  0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0,
];

_MpegFrameHeader? _parseMpegFrameHeader(Uint8List buf, int offset) {
  if (offset < 0 || offset + 4 > buf.length) return null;
  final b0 = buf[offset];
  final b1 = buf[offset + 1];
  if (b0 != 0xFF || (b1 & 0xE0) != 0xE0) return null;

  final version = (b1 >> 3) & 0x03; // 0=2.5, 1=reserved, 2=2, 3=1
  final layer = (b1 >> 1) & 0x03; // 0=reserved, 1=III, 2=II, 3=I
  if (version == 1 || layer == 0) return null;

  final b2 = buf[offset + 2];
  final bitrateIdx = (b2 >> 4) & 0x0F;
  final sampleRateIdx = (b2 >> 2) & 0x03;
  final padding = (b2 >> 1) & 0x01;
  if (bitrateIdx == 0 || bitrateIdx == 15 || sampleRateIdx == 3) return null;

  final baseRates = switch (version) {
    3 => const [44100, 48000, 32000],
    2 => const [22050, 24000, 16000],
    _ => const [11025, 12000, 8000],
  };
  final sampleRate = baseRates[sampleRateIdx];

  final int bitrateKbps;
  if (version == 3) {
    bitrateKbps = switch (layer) {
      3 => _mpeg1L1Bitrates[bitrateIdx],
      2 => _mpeg1L2Bitrates[bitrateIdx],
      _ => _mpeg1L3Bitrates[bitrateIdx],
    };
  } else {
    bitrateKbps = layer == 3
        ? _mpeg2L1Bitrates[bitrateIdx]
        : _mpeg2L23Bitrates[bitrateIdx];
  }
  if (bitrateKbps <= 0) return null;

  final int samplesPerFrame;
  final int frameLength;
  if (layer == 3) {
    samplesPerFrame = 384;
    frameLength =
        (((12 * bitrateKbps * 1000) ~/ sampleRate) + padding) * 4;
  } else if (layer == 2) {
    samplesPerFrame = 1152;
    frameLength = ((144 * bitrateKbps * 1000) ~/ sampleRate) + padding;
  } else {
    samplesPerFrame = version == 3 ? 1152 : 576;
    final coef = version == 3 ? 144 : 72;
    frameLength = ((coef * bitrateKbps * 1000) ~/ sampleRate) + padding;
  }
  if (frameLength < 4) return null;

  final channelMode = (buf[offset + 3] >> 6) & 0x03;
  final isMono = channelMode == 3;
  final sideInfoBytes = version == 3
      ? (isMono ? 17 : 32)
      : (isMono ? 9 : 17);

  return (
    version: version,
    layer: layer,
    bitrateKbps: bitrateKbps,
    sampleRate: sampleRate,
    padding: padding,
    channelMode: channelMode,
    frameLength: frameLength,
    samplesPerFrame: samplesPerFrame,
    sideInfoBytes: sideInfoBytes,
  );
}

int? _readVbrFrameCount(
  Uint8List buf,
  int frameOffset,
  _MpegFrameHeader header,
) {
  final xingPos = frameOffset + 4 + header.sideInfoBytes;
  if (xingPos + 12 <= buf.length &&
      (_matchesAscii(buf, xingPos, 'Xing') ||
          _matchesAscii(buf, xingPos, 'Info'))) {
    final flags = _readUint32BE(buf, xingPos + 4);
    if ((flags & 0x01) != 0) {
      final frames = _readUint32BE(buf, xingPos + 8);
      if (frames > 0) return frames;
    }
  }
  final vbriPos = frameOffset + 4 + 32;
  if (vbriPos + 18 <= buf.length && _matchesAscii(buf, vbriPos, 'VBRI')) {
    final frames = _readUint32BE(buf, vbriPos + 14);
    if (frames > 0) return frames;
  }
  return null;
}

({int offset, _MpegFrameHeader header})? _findFirstMpegFrameInBuffer(
  Uint8List buf, {
  required bool hasMoreFileBytes,
}) {
  for (var i = 0; i <= buf.length - 4; i++) {
    if (buf[i] != 0xFF) continue;
    final header = _parseMpegFrameHeader(buf, i);
    if (header == null) continue;
    final vbrFrames = _readVbrFrameCount(buf, i, header);
    if (vbrFrames != null && vbrFrames > 0) {
      return (offset: i, header: header);
    }
    final nextOffset = i + header.frameLength;
    if (nextOffset + 4 <= buf.length) {
      final next = _parseMpegFrameHeader(buf, nextOffset);
      if (next != null &&
          next.version == header.version &&
          next.layer == header.layer &&
          next.sampleRate == header.sampleRate) {
        return (offset: i, header: header);
      }
      continue;
    }
    if (!hasMoreFileBytes) {
      return (offset: i, header: header);
    }
  }
  return null;
}

int _readMp3DurationMs(
  RandomAccessFile raf, {
  required int actualLen,
  required int fullSize,
  required bool isPartial,
  required int id3EndOffset,
  required int? tlenMs,
}) {
  if (id3EndOffset >= actualLen) {
    return tlenMs ?? 0;
  }

  final scanLen = math.min(actualLen - id3EndOffset, 131072);
  if (scanLen < 4) return tlenMs ?? 0;

  raf.setPositionSync(id3EndOffset);
  final buf = raf.readSync(scanLen);
  final first = _findFirstMpegFrameInBuffer(
    buf,
    hasMoreFileBytes: id3EndOffset + buf.length < actualLen,
  );
  if (first == null) return tlenMs ?? 0;

  final header = first.header;
  final firstFramePos = id3EndOffset + first.offset;

  final vbrFrames = _readVbrFrameCount(buf, first.offset, header);
  if (vbrFrames != null && vbrFrames > 0) {
    final vbrMs =
        (vbrFrames * header.samplesPerFrame * 1000) ~/ header.sampleRate;
    final approxAudioBytes = (fullSize - firstFramePos).clamp(0, fullSize);
    final looksCorrupt =
        approxAudioBytes > 65536 &&
        vbrMs > 0 &&
        (approxAudioBytes * 1000) ~/ vbrMs > 80000;
    if (vbrMs > 0 && !looksCorrupt) {
      return vbrMs;
    }
  }

  if (!isPartial && actualLen <= 48 * 1024 * 1024) {
    final walkedMs = _walkMp3FramesDurationMs(
      raf,
      startPos: firstFramePos,
      fileLength: actualLen,
      expectedVersion: header.version,
      expectedLayer: header.layer,
      expectedSampleRate: header.sampleRate,
    );
    if (walkedMs > 0) return walkedMs;
  }

  var trailingTagBytes = 0;
  if (!isPartial && actualLen >= firstFramePos + 128) {
    raf.setPositionSync(actualLen - 128);
    final tail = raf.readSync(3);
    if (_matchesAscii(tail, 0, 'TAG')) {
      trailingTagBytes = 128;
    }
  }

  final audioBytes = (fullSize - firstFramePos - trailingTagBytes).clamp(
    0,
    fullSize,
  );
  var cbrBitrateKbps = header.bitrateKbps;
  if (vbrFrames != null) {
    final nextOff = first.offset + header.frameLength;
    if (nextOff + 4 <= buf.length) {
      final nextHdr = _parseMpegFrameHeader(buf, nextOff);
      if (nextHdr != null &&
          nextHdr.version == header.version &&
          nextHdr.layer == header.layer &&
          nextHdr.sampleRate == header.sampleRate &&
          nextHdr.bitrateKbps > 0) {
        cbrBitrateKbps = nextHdr.bitrateKbps;
      }
    }
  }
  final bitrateBps = cbrBitrateKbps * 1000;
  if (bitrateBps > 0 && audioBytes > 0) {
    return (audioBytes * 8 * 1000) ~/ bitrateBps;
  }
  return tlenMs ?? 0;
}

int _walkMp3FramesDurationMs(
  RandomAccessFile raf, {
  required int startPos,
  required int fileLength,
  required int expectedVersion,
  required int expectedLayer,
  required int expectedSampleRate,
}) {
  const chunkSize = 65536;
  var bufferStart = startPos;
  raf.setPositionSync(bufferStart);
  var buffer = raf.readSync(math.min(chunkSize, fileLength - bufferStart));
  var absPos = startPos;
  var totalSamples = 0;
  var frameCount = 0;

  while (absPos + 4 <= fileLength) {
    var rel = absPos - bufferStart;
    if (rel < 0 || rel + 4 > buffer.length) {
      if (absPos >= fileLength) break;
      bufferStart = absPos;
      raf.setPositionSync(bufferStart);
      buffer = raf.readSync(math.min(chunkSize, fileLength - bufferStart));
      rel = 0;
      if (buffer.length < 4) break;
    }

    if ((fileLength - absPos == 128 && _matchesAscii(buffer, rel, 'TAG')) ||
        (rel + 8 <= buffer.length && _matchesAscii(buffer, rel, 'APETAGEX'))) {
      break;
    }

    final frame = _parseMpegFrameHeader(buffer, rel);
    if (frame != null &&
        frame.version == expectedVersion &&
        frame.layer == expectedLayer &&
        frame.sampleRate == expectedSampleRate) {
      if (absPos + frame.frameLength > fileLength) break;
      totalSamples += frame.samplesPerFrame;
      frameCount++;
      absPos += frame.frameLength;
      continue;
    }

    var resynced = false;
    final resyncLimit = math.min(buffer.length - 4, rel + 4096);
    for (var probe = rel + 1; probe <= resyncLimit; probe++) {
      if (buffer[probe] != 0xFF) continue;
      final candidate = _parseMpegFrameHeader(buffer, probe);
      if (candidate != null &&
          candidate.version == expectedVersion &&
          candidate.layer == expectedLayer &&
          candidate.sampleRate == expectedSampleRate) {
        absPos = bufferStart + probe;
        resynced = true;
        break;
      }
    }
    if (!resynced) break;
  }

  if (frameCount == 0 || totalSamples <= 0) return 0;
  return (totalSamples * 1000) ~/ expectedSampleRate;
}

int _readFlacDurationMs(RandomAccessFile raf, int startOffset, int fileLength) {
  var pos = startOffset;
  if (pos + 4 > fileLength) return 0;
  raf.setPositionSync(pos);
  final magic = raf.readSync(4);
  if (!_matchesAscii(magic, 0, 'fLaC')) return 0;
  pos += 4;

  while (pos + 4 <= fileLength) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(4);
    if (hdr.length < 4) break;
    final isLast = (hdr[0] & 0x80) != 0;
    final blockType = hdr[0] & 0x7F;
    final blockLen = (hdr[1] << 16) | (hdr[2] << 8) | hdr[3];
    pos += 4;
    if (blockLen < 0 || pos + blockLen > fileLength) break;

    if (blockType == 0 && blockLen >= 34) {
      final info = raf.readSync(34);
      if (info.length >= 34) {
        final sampleRate =
            (info[10] << 12) | (info[11] << 4) | (info[12] >> 4);
        final totalSamples =
            ((info[13] & 0x0F) << 32) |
            (info[14] << 24) |
            (info[15] << 16) |
            (info[16] << 8) |
            info[17];
        if (sampleRate > 0 && totalSamples > 0) {
          return (totalSamples * 1000) ~/ sampleRate;
        }
      }
    }
    pos += blockLen;
    if (isLast) break;
  }
  return 0;
}

int _readWavDurationMs(
  RandomAccessFile raf,
  int actualLen, {
  required int fullSize,
}) {
  if (actualLen < 12) return 0;
  var pos = 12;
  int? byteRate;
  int? dataSize;

  while (pos + 8 <= actualLen) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(8);
    if (hdr.length < 8) break;
    final id = String.fromCharCodes(hdr.sublist(0, 4));
    final chunkSize = _readUint32LE(hdr, 4);
    pos += 8;

    if (id == 'fmt ' && chunkSize >= 16 && pos + 16 <= actualLen) {
      final fmt = raf.readSync(16);
      if (fmt.length >= 12) {
        byteRate = _readUint32LE(fmt, 8);
      }
    } else if (id == 'data') {
      if (chunkSize > 0 && chunkSize < 0xFFFFFFFF) {
        dataSize = chunkSize;
      } else if (fullSize > pos) {
        dataSize = fullSize - pos;
      }
      break;
    }

    if (chunkSize <= 0 || chunkSize > fullSize) break;
    pos += chunkSize + (chunkSize & 1);
  }

  if (byteRate != null && byteRate > 0 && dataSize != null && dataSize > 0) {
    return (dataSize * 1000) ~/ byteRate;
  }
  return 0;
}

int _readAiffDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 12) return 0;
  var pos = 12;

  while (pos + 8 <= actualLen) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(8);
    if (hdr.length < 8) break;
    final id = String.fromCharCodes(hdr.sublist(0, 4));
    final chunkSize = _readUint32BE(hdr, 4);
    pos += 8;

    if (id == 'COMM' && chunkSize >= 18 && pos + 18 <= actualLen) {
      final comm = raf.readSync(18);
      if (comm.length >= 18) {
        final numSampleFrames = _readUint32BE(comm, 2);
        final sampleRate = _decodeIeee80Extended(comm, 8);
        if (numSampleFrames > 0 && sampleRate > 0) {
          return ((numSampleFrames * 1000) / sampleRate).round();
        }
      }
      break;
    }

    if (chunkSize <= 0 || pos + chunkSize > actualLen) break;
    pos += chunkSize + (chunkSize & 1);
  }
  return 0;
}

double _decodeIeee80Extended(Uint8List b, int o) {
  final sign = (b[o] & 0x80) != 0 ? -1.0 : 1.0;
  final exponent = ((b[o] & 0x7F) << 8) | b[o + 1];
  final hiMantissa = _readUint32BE(b, o + 2);
  final loMantissa = _readUint32BE(b, o + 6);
  if (exponent == 0 && hiMantissa == 0 && loMantissa == 0) return 0.0;
  if (exponent == 0x7FFF) return 0.0;
  final mantissa = (hiMantissa * 4294967296.0) + loMantissa;
  final normalized = mantissa / 9223372036854775808.0; // 2^63
  return sign * normalized * math.pow(2.0, exponent - 16383);
}

int _readMp4DurationMs(RandomAccessFile raf, int actualLen) {
  var pos = 0;
  while (pos + 8 <= actualLen) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(8);
    if (hdr.length < 8) break;
    final size32 = _readUint32BE(hdr, 0);
    final type = String.fromCharCodes(hdr.sublist(4, 8));

    var headerSize = 8;
    var boxSize = size32;
    if (size32 == 1) {
      if (pos + 16 > actualLen) break;
      final ext = raf.readSync(8);
      if (ext.length < 8) break;
      boxSize = _readUint64BE(ext, 0);
      headerSize = 16;
    } else if (size32 == 0) {
      boxSize = actualLen - pos;
    }
    if (boxSize < headerSize || pos + boxSize > actualLen) break;

    if (type == 'moov') {
      final mvhdMs = _readMvhdInsideMoov(
        raf,
        start: pos + headerSize,
        end: pos + boxSize,
      );
      if (mvhdMs > 0) return mvhdMs;
    }
    pos += boxSize;
  }
  return 0;
}

int _readMvhdInsideMoov(
  RandomAccessFile raf, {
  required int start,
  required int end,
}) {
  var pos = start;
  while (pos + 8 <= end) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(8);
    if (hdr.length < 8) break;
    final size32 = _readUint32BE(hdr, 0);
    final type = String.fromCharCodes(hdr.sublist(4, 8));

    var headerSize = 8;
    var boxSize = size32;
    if (size32 == 1) {
      if (pos + 16 > end) break;
      final ext = raf.readSync(8);
      if (ext.length < 8) break;
      boxSize = _readUint64BE(ext, 0);
      headerSize = 16;
    } else if (size32 == 0) {
      boxSize = end - pos;
    }
    if (boxSize < headerSize || pos + boxSize > end) break;

    if (type == 'mvhd') {
      final payloadStart = pos + headerSize;
      final payloadLen = boxSize - headerSize;
      if (payloadLen >= 20) {
        raf.setPositionSync(payloadStart);
        final payload = raf.readSync(math.min(payloadLen, 32));
        if (payload.isEmpty) return 0;
        final version = payload[0];
        if (version == 0 && payload.length >= 20) {
          final timescale = _readUint32BE(payload, 12);
          final duration = _readUint32BE(payload, 16);
          if (timescale > 0 && duration > 0) {
            return (duration * 1000) ~/ timescale;
          }
        } else if (version == 1 && payload.length >= 32) {
          final timescale = _readUint32BE(payload, 20);
          final duration = _readUint64BE(payload, 24);
          if (timescale > 0 &&
              duration > 0 &&
              duration < 0x1FFFFFFFFFFFFF) {
            return (duration * 1000) ~/ timescale;
          }
        }
      }
      return 0;
    }
    pos += boxSize;
  }
  return 0;
}

int _readOggOrOpusDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 36) return 0;
  raf.setPositionSync(0);
  final hdr = raf.readSync(27);
  if (hdr.length < 27 || !_matchesAscii(hdr, 0, 'OggS')) return 0;

  final serial = _readUint32LE(hdr, 14);
  final segCount = hdr[26];
  if (27 + segCount + 16 > actualLen) return 0;

  raf.setPositionSync(27 + segCount);
  final pkt = raf.readSync(16);
  if (pkt.length < 16) return 0;

  final int sampleRate;
  final int preSkip;
  if (pkt[0] == 0x01 && _matchesAscii(pkt, 1, 'vorbis')) {
    sampleRate = _readUint32LE(pkt, 12);
    preSkip = 0;
  } else if (_matchesAscii(pkt, 0, 'OpusHead')) {
    sampleRate = 48000;
    preSkip = _readUint16LE(pkt, 10);
  } else {
    return 0;
  }
  if (sampleRate <= 0) return 0;

  final tailLen = math.min(actualLen, 65536);
  raf.setPositionSync(actualLen - tailLen);
  final tail = raf.readSync(tailLen);
  for (var i = tail.length - 27; i >= 0; i--) {
    if (tail[i] != 0x4F ||
        tail[i + 1] != 0x67 ||
        tail[i + 2] != 0x67 ||
        tail[i + 3] != 0x53) {
      continue;
    }
    if (tail[i + 4] != 0) continue;
    if (_readUint32LE(tail, i + 14) != serial) continue;
    final granule = _readInt64LE(tail, i + 6);
    if (granule > preSkip && granule < 0x1FFFFFFFFFFFFF) {
      return ((granule - preSkip) * 1000) ~/ sampleRate;
    }
  }
  return 0;
}

int _readWavPackDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 32) return 0;
  raf.setPositionSync(0);
  final hdr = raf.readSync(32);
  if (hdr.length < 32 || !_matchesAscii(hdr, 0, 'wvpk')) return 0;

  final totalSamples = _readUint32LE(hdr, 12);
  final flags = _readUint32LE(hdr, 24);
  if (totalSamples == 0 || totalSamples == 0xFFFFFFFF) return 0;

  const sampleRates = [
    6000, 8000, 9600, 11025, 12000, 16000, 22050, 24000,
    32000, 44100, 48000, 64000, 88200, 96000, 192000,
  ];
  final srIdx = (flags >> 23) & 0x0F;
  if (srIdx >= sampleRates.length) return 0;
  return (totalSamples * 1000) ~/ sampleRates[srIdx];
}

int _readApeDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 76) return 0;
  raf.setPositionSync(0);
  final desc = raf.readSync(16);
  if (desc.length < 16 || !_matchesAscii(desc, 0, 'MAC ')) return 0;

  final version = _readUint16LE(desc, 4);
  if (version < 3980) return 0;
  final descriptorBytes = _readUint32LE(desc, 8);
  if (descriptorBytes < 52 || descriptorBytes + 24 > actualLen) return 0;

  raf.setPositionSync(descriptorBytes);
  final hdr = raf.readSync(24);
  if (hdr.length < 24) return 0;

  final blocksPerFrame = _readUint32LE(hdr, 4);
  final finalFrameBlocks = _readUint32LE(hdr, 8);
  final totalFrames = _readUint32LE(hdr, 12);
  final sampleRate = _readUint32LE(hdr, 20);
  if (totalFrames == 0 || blocksPerFrame == 0 || sampleRate == 0) return 0;

  final totalSamples = (totalFrames - 1) * blocksPerFrame + finalFrameBlocks;
  return (totalSamples * 1000) ~/ sampleRate;
}

int _readDffDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 16) return 0;
  raf.setPositionSync(0);
  final form = raf.readSync(16);
  if (form.length < 16 ||
      !_matchesAscii(form, 0, 'FRM8') ||
      !_matchesAscii(form, 12, 'DSD ')) {
    return 0;
  }

  var pos = 16;
  var sampleRate = 0;
  var channels = 0;
  var dsdDataSize = 0;

  while (pos + 12 <= actualLen) {
    raf.setPositionSync(pos);
    final hdr = raf.readSync(12);
    if (hdr.length < 12) break;
    final id = String.fromCharCodes(hdr.sublist(0, 4));
    final size = _readUint64BE(hdr, 4);
    pos += 12;
    if (size < 0 || pos + size > actualLen) break;

    if (id == 'PROP' && size >= 4) {
      raf.setPositionSync(pos);
      final snd = raf.readSync(4);
      if (_matchesAscii(snd, 0, 'SND ')) {
        var sub = pos + 4;
        final subEnd = pos + size;
        while (sub + 12 <= subEnd) {
          raf.setPositionSync(sub);
          final subHdr = raf.readSync(12);
          if (subHdr.length < 12) break;
          final subId = String.fromCharCodes(subHdr.sublist(0, 4));
          final subSize = _readUint64BE(subHdr, 4);
          sub += 12;
          if (subSize < 0 || sub + subSize > subEnd) break;
          if (subId == 'FS  ' && subSize >= 4) {
            final fsBytes = raf.readSync(4);
            if (fsBytes.length >= 4) {
              sampleRate = _readUint32BE(fsBytes, 0);
            }
          } else if (subId == 'CHNL' && subSize >= 2) {
            final chBytes = raf.readSync(2);
            if (chBytes.length >= 2) {
              channels = _readUint16BE(chBytes, 0);
            }
          }
          sub += subSize + (subSize & 1);
        }
      }
    } else if (id == 'DSD ') {
      dsdDataSize = size;
    }

    if (sampleRate > 0 && channels > 0 && dsdDataSize > 0) {
      return (dsdDataSize * 8 * 1000) ~/ (channels * sampleRate);
    }
    pos += size + (size & 1);
  }
  return 0;
}

const List<int> _asfHeaderGuid = [
  0x30, 0x26, 0xB2, 0x75, 0x8E, 0x66, 0xCF, 0x11,
  0xA6, 0xD9, 0x00, 0xAA, 0x00, 0x62, 0xCE, 0x6C,
];

const List<int> _asfFilePropsGuid = [
  0xA1, 0xDC, 0xAB, 0x8C, 0x47, 0xA9, 0xCF, 0x11,
  0x8E, 0xE4, 0x00, 0xC0, 0x0C, 0x20, 0x53, 0x65,
];

bool _matchesGuid(Uint8List bytes, int offset, List<int> guid) {
  if (offset < 0 || offset + 16 > bytes.length) return false;
  for (var i = 0; i < 16; i++) {
    if (bytes[offset + i] != guid[i]) return false;
  }
  return true;
}

int _readUint64LE(Uint8List b, int o) {
  final lo = _readUint32LE(b, o);
  final hi = _readUint32LE(b, o + 4);
  if (hi > 0x1FFFFF) return -1;
  return (hi << 32) | lo;
}

int _readAsfDurationMs(RandomAccessFile raf, int actualLen) {
  if (actualLen < 30) return 0;
  raf.setPositionSync(0);
  final hdr = raf.readSync(30);
  if (hdr.length < 30 || !_matchesGuid(hdr, 0, _asfHeaderGuid)) return 0;

  final headerObjSize = _readUint64LE(hdr, 16);
  final objectCount = _readUint32LE(hdr, 24);
  if (headerObjSize < 30 || objectCount <= 0) return 0;

  final limit = math.min(actualLen, headerObjSize);
  var pos = 30;
  for (var i = 0; i < objectCount && pos + 24 <= limit; i++) {
    raf.setPositionSync(pos);
    final objHdr = raf.readSync(24);
    if (objHdr.length < 24) break;
    final objSize = _readUint64LE(objHdr, 16);
    if (objSize < 24 || pos + objSize > limit) break;

    if (_matchesGuid(objHdr, 0, _asfFilePropsGuid) && objSize >= 88) {
      raf.setPositionSync(pos);
      final props = raf.readSync(88);
      if (props.length >= 88) {
        final playDuration = _readUint64LE(props, 64);
        final preroll = _readUint64LE(props, 80);
        if (playDuration > 0 && preroll >= 0) {
          final ms = (playDuration ~/ 10000) - preroll;
          return ms > 0 ? ms : 0;
        }
      }
      break;
    }
    pos += objSize;
  }
  return 0;
}

const List<int> _adtsSampleRates = [
  96000, 88200, 64000, 48000, 44100, 32000, 24000,
  22050, 16000, 12000, 11025, 8000, 7350,
];

({int sampleRate, int frameLength})? _parseAdtsHeader(Uint8List buf, int o) {
  if (o < 0 || o + 7 > buf.length) return null;
  if (buf[o] != 0xFF || (buf[o + 1] & 0xF6) != 0xF0) return null;
  final srIdx = (buf[o + 2] >> 2) & 0x0F;
  if (srIdx >= _adtsSampleRates.length) return null;
  final frameLen =
      ((buf[o + 3] & 0x03) << 11) |
      (buf[o + 4] << 3) |
      ((buf[o + 5] >> 5) & 0x07);
  if (frameLen < 7) return null;
  return (sampleRate: _adtsSampleRates[srIdx], frameLength: frameLen);
}

int _readAdtsDurationMs(
  RandomAccessFile raf, {
  required int actualLen,
  required int fullSize,
  required bool isPartial,
  required int id3EndOffset,
}) {
  if (id3EndOffset + 7 > actualLen) return 0;
  final scanLen = math.min(actualLen - id3EndOffset, 65536);
  raf.setPositionSync(id3EndOffset);
  final buf = raf.readSync(scanLen);

  int? firstOffset;
  int? sampleRate;
  int? firstFrameLen;
  for (var i = 0; i <= buf.length - 7; i++) {
    if (buf[i] != 0xFF) continue;
    final h = _parseAdtsHeader(buf, i);
    if (h == null) continue;
    final nextOff = i + h.frameLength;
    if (nextOff + 7 <= buf.length) {
      final next = _parseAdtsHeader(buf, nextOff);
      if (next != null && next.sampleRate == h.sampleRate) {
        firstOffset = i;
        sampleRate = h.sampleRate;
        firstFrameLen = h.frameLength;
        break;
      }
      continue;
    }
    if (!isPartial && id3EndOffset + buf.length >= actualLen) {
      firstOffset = i;
      sampleRate = h.sampleRate;
      firstFrameLen = h.frameLength;
      break;
    }
  }
  if (firstOffset == null || sampleRate == null || firstFrameLen == null) {
    return 0;
  }

  final firstAbs = id3EndOffset + firstOffset;
  if (!isPartial && actualLen <= 48 * 1024 * 1024) {
    const chunkSize = 65536;
    var bufferStart = firstAbs;
    raf.setPositionSync(bufferStart);
    var buffer = raf.readSync(math.min(chunkSize, actualLen - bufferStart));
    var absPos = firstAbs;
    var frameCount = 0;
    while (absPos + 7 <= actualLen) {
      var rel = absPos - bufferStart;
      if (rel < 0 || rel + 7 > buffer.length) {
        bufferStart = absPos;
        raf.setPositionSync(bufferStart);
        buffer = raf.readSync(math.min(chunkSize, actualLen - bufferStart));
        rel = 0;
        if (buffer.length < 7) break;
      }
      final h = _parseAdtsHeader(buffer, rel);
      if (h == null || h.sampleRate != sampleRate) break;
      if (absPos + h.frameLength > actualLen) break;
      frameCount++;
      absPos += h.frameLength;
    }
    if (frameCount > 0) {
      return (frameCount * 1024 * 1000) ~/ sampleRate;
    }
  }

  var sampleBytes = 0;
  var sampleFrames = 0;
  var probe = firstOffset;
  while (probe + 7 <= buf.length && sampleFrames < 64) {
    final h = _parseAdtsHeader(buf, probe);
    if (h == null || h.sampleRate != sampleRate) break;
    sampleBytes += h.frameLength;
    sampleFrames++;
    probe += h.frameLength;
  }
  final avgFrameLen = sampleFrames > 0
      ? sampleBytes / sampleFrames
      : firstFrameLen.toDouble();
  if (avgFrameLen <= 0) return 0;

  final audioBytes = (fullSize - firstAbs).clamp(0, fullSize);
  final estimatedFrames = audioBytes / avgFrameLen;
  return ((estimatedFrames * 1024 * 1000) / sampleRate).round();
}
