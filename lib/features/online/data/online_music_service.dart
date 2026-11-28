import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../../../core/models/track.dart';

/// Открытые и легальные площадки бесплатной музыки без API-ключей и подписок.
enum OnlineMusicPlatform {
  all(labelRu: 'Все площадки', badge: 'Все'),
  audius(labelRu: 'Audius', badge: 'Audius'),
  openverse(labelRu: 'Openverse (CC)', badge: 'CC Music'),
  archive(labelRu: 'Internet Archive', badge: 'Archive.org');

  const OnlineMusicPlatform({required this.labelRu, required this.badge});

  final String labelRu;
  final String badge;
}

@immutable
class OnlineTrackResult {
  const OnlineTrackResult({
    required this.id,
    required this.platform,
    required this.title,
    required this.artist,
    required this.album,
    required this.streamUrl,
    required this.durationMs,
    this.artworkUrl,
    this.licenseLabel,
  });

  final String id;
  final OnlineMusicPlatform platform;
  final String title;
  final String artist;
  final String album;
  final String streamUrl;
  final String? artworkUrl;
  final int durationMs;
  final String? licenseLabel;

  String get displaySourceLabel => licenseLabel != null && licenseLabel!.isNotEmpty
      ? '${platform.badge} · $licenseLabel'
      : platform.badge;

  Track toLibraryTrack({int? addedAtEpochMs}) {
    final cleanAlbum = album.trim().isEmpty ? platform.labelRu : album.trim();
    return Track(
      id: 0,
      title: title,
      artist: artist,
      album: cleanAlbum,
      albumKey: 'online:${platform.name}:${cleanAlbum.toLowerCase()}',
      sourceUri: streamUrl,
      folderUri: 'online:${platform.name}',
      parentFolderName: displaySourceLabel,
      durationMs: durationMs,
      artworkPath: artworkUrl,
      addedAtEpochMs:
          addedAtEpochMs ?? DateTime.now().millisecondsSinceEpoch,
      fileSizeBytes: 0,
      lastModifiedMs: 0,
    );
  }
}

/// Разбирает длительность из форматов вроде `"235.57"` (секунды) или `"03:45"` / `"1:02:10"`.
int parseFlexibleDurationMs(Object? raw) {
  if (raw == null) return 0;
  if (raw is num) {
    return raw <= 0 ? 0 : (raw * 1000).round();
  }
  final text = raw.toString().trim();
  if (text.isEmpty) return 0;
  if (text.contains(':')) {
    final parts = text.split(':');
    var totalSeconds = 0.0;
    for (final part in parts) {
      final value = double.tryParse(part.trim());
      if (value == null) return 0;
      totalSeconds = totalSeconds * 60 + value;
    }
    return totalSeconds <= 0 ? 0 : (totalSeconds * 1000).round();
  }
  final seconds = double.tryParse(text);
  if (seconds == null || seconds <= 0) return 0;
  return (seconds * 1000).round();
}

/// Клиент поиска бесплатной легальной музыки по открытым площадкам:
/// Audius, Openverse (Creative Commons / Jamendo CC) и Internet Archive.
class OnlineMusicService {
  OnlineMusicService({HttpClient Function()? httpClientFactory})
    : _httpClientFactory = httpClientFactory ?? _defaultClient;

  final HttpClient Function() _httpClientFactory;

  static HttpClient _defaultClient() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 10);

  static const String _userAgent = 'Pyure/0.1.6';

  Future<List<OnlineTrackResult>> search({
    required String query,
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return fetchDiscovery(platform: platform);
    }

    final providers = switch (platform) {
      OnlineMusicPlatform.all => const [
        OnlineMusicPlatform.audius,
        OnlineMusicPlatform.openverse,
        OnlineMusicPlatform.archive,
      ],
      OnlineMusicPlatform.audius => const [OnlineMusicPlatform.audius],
      OnlineMusicPlatform.openverse => const [OnlineMusicPlatform.openverse],
      OnlineMusicPlatform.archive => const [OnlineMusicPlatform.archive],
    };

    var hadAnySuccess = false;
    Object? lastError;

    final perProvider = await Future.wait([
      for (final p in providers)
        () async {
          try {
            final res = switch (p) {
              OnlineMusicPlatform.audius => await _searchAudius(trimmed),
              OnlineMusicPlatform.openverse => await _searchOpenverse(trimmed),
              OnlineMusicPlatform.archive => await _searchArchive(trimmed),
              OnlineMusicPlatform.all => const <OnlineTrackResult>[],
            };
            hadAnySuccess = true;
            return res;
          } catch (e) {
            lastError = e;
            return const <OnlineTrackResult>[];
          }
        }(),
    ]);

    if (!hadAnySuccess && lastError != null) {
      throw lastError!;
    }
    return _interleaveAndDedupe(perProvider);
  }

  Future<List<OnlineTrackResult>> fetchDiscovery({
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
  }) async {
    final results = <List<OnlineTrackResult>>[];
    Object? lastError;
    var hadSuccess = false;

    if (platform == OnlineMusicPlatform.all ||
        platform == OnlineMusicPlatform.audius) {
      try {
        results.add(await _fetchAudiusTrending());
        hadSuccess = true;
      } catch (e) {
        lastError = e;
      }
    }
    if (platform == OnlineMusicPlatform.openverse) {
      try {
        results.add(await _searchOpenverse('ambient'));
        hadSuccess = true;
      } catch (e) {
        lastError = e;
      }
    }
    if (platform == OnlineMusicPlatform.archive) {
      try {
        results.add(await _searchArchive('ambient'));
        hadSuccess = true;
      } catch (e) {
        lastError = e;
      }
    }

    if (!hadSuccess && lastError != null) {
      throw lastError;
    }
    return _interleaveAndDedupe(results);
  }

  List<OnlineTrackResult> _interleaveAndDedupe(
    List<List<OnlineTrackResult>> buckets,
  ) {
    final seenUrls = <String>{};
    final out = <OnlineTrackResult>[];
    var maxLen = 0;
    for (final b in buckets) {
      if (b.length > maxLen) maxLen = b.length;
    }
    for (var i = 0; i < maxLen; i++) {
      for (final b in buckets) {
        if (i >= b.length) continue;
        final item = b[i];
        if (seenUrls.add(item.streamUrl)) {
          out.add(item);
        }
      }
    }
    return out;
  }

  Future<dynamic> _getJson(Uri uri) async {
    final client = _httpClientFactory();
    try {
      final request = await client
          .getUrl(uri)
          .timeout(const Duration(seconds: 12));
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.headers.set(HttpHeaders.userAgentHeader, _userAgent);
      final response = await request.close().timeout(const Duration(seconds: 12));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException(
          'HTTP ${response.statusCode}',
          uri: uri,
        );
      }
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 12));
      return jsonDecode(body);
    } finally {
      client.close(force: true);
    }
  }

  Future<List<OnlineTrackResult>> _searchAudius(String query) async {
    final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
      'query': query,
      'app_name': 'Pyure',
    });
    final decoded = await _getJson(uri);
    return parseAudiusResponse(decoded);
  }

  Future<List<OnlineTrackResult>> _fetchAudiusTrending() async {
    final uri = Uri.https('api.audius.co', '/v1/tracks/trending', {
      'app_name': 'Pyure',
      'time': 'week',
    });
    final decoded = await _getJson(uri);
    return parseAudiusResponse(decoded).take(25).toList(growable: false);
  }

  static List<OnlineTrackResult> parseAudiusResponse(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return const [];
    final data = decoded['data'];
    if (data is! List) return const [];

    final out = <OnlineTrackResult>[];
    for (final raw in data) {
      if (raw is! Map) continue;
      if (raw['is_streamable'] == false) continue;
      final id = (raw['id'] as String?)?.trim() ?? '';
      final title = (raw['title'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      final user = raw['user'];
      final artist = user is Map
          ? ((user['name'] as String?)?.trim() ?? 'Unknown artist')
          : 'Unknown artist';
      final durationSec = (raw['duration'] as num?)?.toInt() ?? 0;
      String? artUrl;
      final art = raw['artwork'];
      if (art is Map) {
        artUrl =
            (art['480x480'] as String?) ??
            (art['150x150'] as String?) ??
            (art['1000x1000'] as String?);
      }
      final genre = (raw['genre'] as String?)?.trim();
      final streamUri = Uri.https('api.audius.co', '/v1/tracks/$id/stream', {
        'app_name': 'Pyure',
      }).toString();

      out.add(
        OnlineTrackResult(
          id: 'audius:$id',
          platform: OnlineMusicPlatform.audius,
          title: title,
          artist: artist,
          album: (genre != null && genre.isNotEmpty) ? genre : 'Audius',
          streamUrl: streamUri,
          artworkUrl: artUrl,
          durationMs: durationSec > 0 ? durationSec * 1000 : 0,
        ),
      );
      if (out.length >= 25) break;
    }
    return out;
  }

  Future<List<OnlineTrackResult>> _searchOpenverse(String query) async {
    final uri = Uri.https('api.openverse.org', '/v1/audio/', {
      'q': query,
      'category': 'music',
      'page_size': '20',
    });
    final decoded = await _getJson(uri);
    return parseOpenverseResponse(decoded);
  }

  static List<OnlineTrackResult> parseOpenverseResponse(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return const [];
    final results = decoded['results'];
    if (results is! List) return const [];

    final out = <OnlineTrackResult>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final id = (raw['id'] as String?)?.trim() ?? '';
      final title = (raw['title'] as String?)?.trim() ?? '';
      final url = (raw['url'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty || url.isEmpty) continue;

      final artist = (raw['creator'] as String?)?.trim();
      final audioSet = raw['audio_set'];
      final album = audioSet is Map
          ? (audioSet['title'] as String?)?.trim()
          : null;
      final thumb = (raw['thumbnail'] as String?)?.trim();
      final durationMs = (raw['duration'] as num?)?.toInt() ?? 0;
      final license = (raw['license'] as String?)?.trim();
      final source = (raw['source'] as String?)?.trim();

      final licenseText = license != null && license.isNotEmpty
          ? 'CC ${license.toUpperCase()}'
          : (source != null && source.isNotEmpty ? source : null);

      out.add(
        OnlineTrackResult(
          id: 'openverse:$id',
          platform: OnlineMusicPlatform.openverse,
          title: title,
          artist: (artist != null && artist.isNotEmpty) ? artist : 'CC Artist',
          album: (album != null && album.isNotEmpty) ? album : 'Openverse CC',
          streamUrl: url,
          artworkUrl: (thumb != null && thumb.isNotEmpty) ? thumb : null,
          durationMs: durationMs > 0 ? durationMs : 0,
          licenseLabel: licenseText,
        ),
      );
    }
    return out;
  }

  Future<List<OnlineTrackResult>> _searchArchive(String query) async {
    final safeTerm = query.replaceAll('"', '').trim();
    if (safeTerm.isEmpty) return const [];

    final q =
        'mediatype:audio AND (collection:netlabels OR collection:opensource_audio OR subject:music) AND ($safeTerm)';
    final searchUri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': q,
      'fl[]': ['identifier', 'title', 'creator', 'licenseurl'],
      'rows': '5',
      'page': '1',
      'output': 'json',
    });

    final decoded = await _getJson(searchUri);
    if (decoded is! Map<String, dynamic>) return const [];
    final resp = decoded['response'];
    if (resp is! Map) return const [];
    final docs = resp['docs'];
    if (docs is! List || docs.isEmpty) return const [];

    final metaFutures = <Future<List<OnlineTrackResult>>>[];
    for (final doc in docs.take(4)) {
      if (doc is! Map) continue;
      final ident = (doc['identifier'] as String?)?.trim() ?? '';
      if (ident.isEmpty) continue;
      final fallbackTitle = (doc['title'] as String?)?.trim() ?? ident;
      final rawCreator = doc['creator'];
      final fallbackArtist = rawCreator is List
          ? rawCreator.whereType<String>().join(', ')
          : ((rawCreator as String?)?.trim() ?? 'Archive.org');

      metaFutures.add(() async {
        try {
          final meta = await _getJson(
            Uri.https('archive.org', '/metadata/$ident'),
          );
          return parseArchiveItemMetadata(
            identifier: ident,
            fallbackAlbum: fallbackTitle,
            fallbackArtist: fallbackArtist,
            metadataJson: meta,
          );
        } catch (_) {
          return const <OnlineTrackResult>[];
        }
      }());
    }

    final nested = await Future.wait(metaFutures);
    return [for (final list in nested) ...list].take(20).toList(growable: false);
  }

  static List<OnlineTrackResult> parseArchiveItemMetadata({
    required String identifier,
    required String fallbackAlbum,
    required String fallbackArtist,
    required dynamic metadataJson,
  }) {
    if (metadataJson is! Map<String, dynamic>) return const [];
    final server = (metadataJson['server'] as String?)?.trim() ?? '';
    final dir = (metadataJson['dir'] as String?)?.trim() ?? '';
    final files = metadataJson['files'];
    if (server.isEmpty || dir.isEmpty || files is! List) return const [];

    final normalizedDir = dir.startsWith('/') ? dir : '/$dir';
    final thumbUrl = 'https://archive.org/services/img/$identifier';

    final candidates = <OnlineTrackResult>[];
    for (final raw in files) {
      if (raw is! Map) continue;
      final fileName = (raw['name'] as String?)?.trim() ?? '';
      final lower = fileName.toLowerCase();
      if (!(lower.endsWith('.mp3') ||
              lower.endsWith('.flac') ||
              lower.endsWith('.ogg')) ||
          lower.endsWith('_vbr.mp3') && candidates.isNotEmpty) {
        continue;
      }

      final cleanPath = fileName.startsWith('/')
          ? fileName.substring(1)
          : fileName;
      final streamUri = Uri.https(server, '$normalizedDir/$cleanPath').toString();

      final trackTitle = (raw['title'] as String?)?.trim();
      final trackCreator = (raw['creator'] as String?)?.trim() ??
          (raw['artist'] as String?)?.trim();
      final resolvedTitle = (trackTitle != null && trackTitle.isNotEmpty)
          ? trackTitle
          : _prettyFilename(fileName);
      final durationMs = parseFlexibleDurationMs(raw['length']);

      candidates.add(
        OnlineTrackResult(
          id: 'archive:$identifier:$fileName',
          platform: OnlineMusicPlatform.archive,
          title: resolvedTitle,
          artist: (trackCreator != null && trackCreator.isNotEmpty)
              ? trackCreator
              : fallbackArtist,
          album: fallbackAlbum,
          streamUrl: streamUri,
          artworkUrl: thumbUrl,
          durationMs: durationMs,
          licenseLabel: 'Archive',
        ),
      );
      if (candidates.length >= 5) break;
    }
    return candidates;
  }

  static String _prettyFilename(String fileName) {
    final slash = fileName.lastIndexOf('/');
    final base = slash >= 0 ? fileName.substring(slash + 1) : fileName;
    final dot = base.lastIndexOf('.');
    final noExt = dot > 0 ? base.substring(0, dot) : base;
    return noExt.replaceAll('_', ' ').trim();
  }
}
