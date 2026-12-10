import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../../../core/models/search_by_mode.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';

/// Открытые и публичные площадки для поиска и прослушивания музыки без ключей и подписок.
enum OnlineMusicPlatform {
  all(labelRu: 'Все площадки', badge: 'Все'),
  youtube(labelRu: 'YouTube', badge: 'YouTube'),
  archive(labelRu: 'Archive.org', badge: 'Archive.org'),
  audius(labelRu: 'Audius', badge: 'Audius'),
  openverse(labelRu: 'Openverse (CC)', badge: 'CC Music'),
  ccmixter(labelRu: 'ccMixter', badge: 'ccMixter'),
  funkwhale(labelRu: 'Funkwhale', badge: 'Funkwhale'),
  hearthis(labelRu: 'HearThis.at', badge: 'HearThis.at'),
  wikimedia(labelRu: 'Wikimedia', badge: 'Wikimedia'),
  radio(labelRu: 'Радио (LIVE)', badge: 'LIVE'),
  somafm(labelRu: 'SomaFM (LIVE)', badge: 'SomaFM');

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
    this.isLiveStream = false,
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
  final bool isLiveStream;

  String get displaySourceLabel {
    if (isLiveStream) {
      final base = platform == OnlineMusicPlatform.somafm
          ? 'SomaFM LIVE'
          : 'Радио LIVE';
      return licenseLabel != null && licenseLabel!.isNotEmpty
          ? '$base · $licenseLabel'
          : base;
    }
    if (licenseLabel != null && licenseLabel!.isNotEmpty) {
      return '${platform.badge} · $licenseLabel';
    }
    return platform.badge;
  }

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
      durationMs: isLiveStream ? 0 : durationMs,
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

/// Клиент поиска музыки по 10 открытым и публичным каталогам без API-ключей:
/// YouTube, Archive.org, Audius, Openverse (CC), ccMixter, Funkwhale, HearThis.at,
/// Wikimedia Commons, Radio Browser и SomaFM.
class OnlineMusicService {
  OnlineMusicService({HttpClient Function()? httpClientFactory})
    : _httpClientFactory = httpClientFactory ?? _defaultClient;

  final HttpClient Function() _httpClientFactory;
  yt.YoutubeExplode? _youtube;
  final Map<String, ({String url, int cachedAtMs})> _ytStreamCache = {};
  List<Map<String, dynamic>>? _cachedSomaChannels;
  int _somaCachedAtMs = 0;

  yt.YoutubeExplode get _ytClient => _youtube ??= yt.YoutubeExplode();

  void dispose() {
    _youtube?.close();
    _youtube = null;
  }

  static HttpClient _defaultClient() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 10);

  static const String _userAgent = 'Mozilla/5.0 Pyure/0.1.8';

  Future<List<OnlineTrackResult>> search({
    required String query,
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
    SearchByMode searchBy = SearchByMode.all,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return fetchDiscovery(platform: platform);
    }

    final providers = switch (platform) {
      OnlineMusicPlatform.all => const [
        OnlineMusicPlatform.youtube,
        OnlineMusicPlatform.archive,
        OnlineMusicPlatform.audius,
        OnlineMusicPlatform.openverse,
        OnlineMusicPlatform.ccmixter,
        OnlineMusicPlatform.funkwhale,
        OnlineMusicPlatform.hearthis,
        OnlineMusicPlatform.wikimedia,
        OnlineMusicPlatform.radio,
        OnlineMusicPlatform.somafm,
      ],
      _ => [platform],
    };

    var hadAnySuccess = false;
    Object? lastError;

    final perProvider = await Future.wait([
      for (final p in providers)
        () async {
          try {
            final res = switch (p) {
              OnlineMusicPlatform.youtube => await _searchYouTube(trimmed),
              OnlineMusicPlatform.audius => await _searchAudius(trimmed),
              OnlineMusicPlatform.openverse => await _searchOpenverse(trimmed),
              OnlineMusicPlatform.archive => await _searchArchive(
                trimmed,
                searchBy: searchBy,
              ),
              OnlineMusicPlatform.ccmixter => await _searchCcMixter(trimmed),
              OnlineMusicPlatform.funkwhale => await _searchFunkwhale(trimmed),
              OnlineMusicPlatform.hearthis => await _searchHearThis(trimmed),
              OnlineMusicPlatform.wikimedia => await _searchWikimedia(trimmed),
              OnlineMusicPlatform.radio => await _searchRadio(trimmed),
              OnlineMusicPlatform.somafm => await _searchSomaFm(trimmed),
              OnlineMusicPlatform.all => const <OnlineTrackResult>[],
            };
            hadAnySuccess = true;
            return _filterAndScoreByMode(res, trimmed, searchBy);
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

  List<OnlineTrackResult> _filterAndScoreByMode(
    List<OnlineTrackResult> items,
    String query,
    SearchByMode searchBy,
  ) {
    if (searchBy == SearchByMode.all) return items;
    final normQuery = normalizeSearchText(query);
    if (normQuery.isEmpty) return items;

    final matched = <OnlineTrackResult>[];
    for (final item in items) {
      final bool hits;
      if (searchBy == SearchByMode.artist) {
        hits = matchesNormalizedSearch(item.artist, normQuery) ||
            (item.artist == 'Archive.org' &&
                matchesNormalizedSearch(item.album, normQuery));
      } else {
        hits = matchesNormalizedSearch(item.title, normQuery) ||
            matchesNormalizedSearch(item.album, normQuery);
      }
      if (hits) {
        matched.add(item);
      }
    }
    return matched;
  }

  Future<List<OnlineTrackResult>> fetchDiscovery({
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
  }) async {
    final results = <List<OnlineTrackResult>>[];
    Object? lastError;
    var hadSuccess = false;

    Future<void> runStep(Future<List<OnlineTrackResult>> Function() fn) async {
      try {
        results.add(await fn());
        hadSuccess = true;
      } catch (e) {
        lastError = e;
      }
    }

    switch (platform) {
      case OnlineMusicPlatform.all:
        await Future.wait([
          runStep(_fetchAudiusTrending),
          runStep(() => _searchFunkwhale('electronic')),
          runStep(() => _searchOpenverse('ambient')),
          runStep(() => _searchSomaFm('')),
        ]);
      case OnlineMusicPlatform.audius:
        await runStep(_fetchAudiusTrending);
      case OnlineMusicPlatform.openverse:
        await runStep(() => _searchOpenverse('ambient'));
      case OnlineMusicPlatform.archive:
        await runStep(() => _searchArchive('ambient'));
      case OnlineMusicPlatform.ccmixter:
        await runStep(() => _searchCcMixter('chill'));
      case OnlineMusicPlatform.funkwhale:
        await runStep(() => _searchFunkwhale('electronic'));
      case OnlineMusicPlatform.hearthis:
        await runStep(_fetchHearThisFeed);
      case OnlineMusicPlatform.wikimedia:
        await runStep(() => _searchWikimedia('Beethoven'));
      case OnlineMusicPlatform.radio:
        await runStep(() => _searchRadio('rock'));
      case OnlineMusicPlatform.somafm:
        await runStep(() => _searchSomaFm(''));
      case OnlineMusicPlatform.youtube:
        await runStep(() => _searchYouTube('official audio'));
    }

    if (!hadSuccess && lastError != null) {
      throw lastError!;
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
        throw HttpException('HTTP ${response.statusCode}', uri: uri);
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

  // ---------------------------------------------------------------------------
  // Audius
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchAudius(String query) async {
    final uri = Uri.https('api.audius.co', '/v1/tracks/search', {
      'query': query,
      'app_name': 'Pyure',
    });
    return parseAudiusResponse(await _getJson(uri));
  }

  Future<List<OnlineTrackResult>> _fetchAudiusTrending() async {
    final uri = Uri.https('api.audius.co', '/v1/tracks/trending', {
      'app_name': 'Pyure',
      'time': 'week',
    });
    return parseAudiusResponse(await _getJson(uri))
        .take(15)
        .toList(growable: false);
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
      if (out.length >= 15) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Openverse (Creative Commons / Jamendo CC)
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchOpenverse(String query) async {
    final uri = Uri.https('api.openverse.org', '/v1/audio/', {
      'q': query,
      'category': 'music',
      'page_size': '20',
    });
    return parseOpenverseResponse(await _getJson(uri));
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
      if (!url.toLowerCase().startsWith('https://')) continue;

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
          artworkUrl:
              (thumb != null && thumb.startsWith('https://')) ? thumb : null,
          durationMs: durationMs > 0 ? durationMs : 0,
          licenseLabel: licenseText,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // ccMixter (Creative Commons музыка и ремиксы, Referer добавляется в бэкенде)
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchCcMixter(String query) async {
    final uri = Uri.https('ccmixter.org', '/api/query', {
      'f': 'json',
      'search': query,
      'limit': '15',
    });
    return parseCcMixterResponse(await _getJson(uri));
  }

  static List<OnlineTrackResult> parseCcMixterResponse(dynamic decoded) {
    if (decoded is! List) return const [];
    final out = <OnlineTrackResult>[];

    for (final raw in decoded) {
      if (raw is! Map) continue;
      final title = (raw['upload_name'] as String?)?.trim() ?? '';
      final artist = (raw['user_name'] as String?)?.trim() ?? 'ccMixter';
      if (title.isEmpty) continue;

      final files = raw['files'];
      if (files is! List) continue;
      String? mp3Url;
      var durationMs = 0;
      for (final f in files) {
        if (f is! Map) continue;
        final url = (f['download_url'] as String?)?.trim() ?? '';
        final lower = url.toLowerCase();
        if (!lower.startsWith('https://')) continue;
        if (lower.endsWith('.mp3') ||
            lower.endsWith('.ogg') ||
            lower.endsWith('.flac')) {
          mp3Url = url;
          final fmtInfo = f['file_format_info'];
          if (fmtInfo is Map) {
            durationMs = parseFlexibleDurationMs(fmtInfo['ps']);
          }
          break;
        }
      }
      if (mp3Url == null) continue;

      final lic = (raw['license_name'] as String?)?.trim();
      final uploadId = raw['upload_id']?.toString() ?? mp3Url;
      out.add(
        OnlineTrackResult(
          id: 'ccmixter:$uploadId',
          platform: OnlineMusicPlatform.ccmixter,
          title: title,
          artist: artist,
          album: 'ccMixter',
          streamUrl: mp3Url,
          durationMs: durationMs,
          licenseLabel: (lic != null && lic.isNotEmpty) ? lic : 'CC',
        ),
      );
      if (out.length >= 15) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Funkwhale (Fediverse open audio — Tanukitunes)
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchFunkwhale(String query) async {
    final uri = Uri.https('tanukitunes.com', '/api/v1/tracks/', {
      'playable': 'true',
      'q': query,
      'page_size': '15',
    });
    return parseFunkwhaleResponse(
      await _getJson(uri),
      baseOrigin: 'https://tanukitunes.com',
    );
  }

  static List<OnlineTrackResult> parseFunkwhaleResponse(
    dynamic decoded, {
    String baseOrigin = 'https://tanukitunes.com',
  }) {
    if (decoded is! Map<String, dynamic>) return const [];
    final results = decoded['results'];
    if (results is! List) return const [];

    final out = <OnlineTrackResult>[];
    for (final raw in results) {
      if (raw is! Map) continue;
      final title = (raw['title'] as String?)?.trim() ?? '';
      if (title.isEmpty) continue;

      String? listenUrl = (raw['listen_url'] as String?)?.trim();
      var durationMs = 0;
      final uploads = raw['uploads'];
      if (uploads is List && uploads.isNotEmpty && uploads.first is Map) {
        final u0 = uploads.first as Map;
        listenUrl ??= (u0['listen_url'] as String?)?.trim();
        durationMs = parseFlexibleDurationMs(u0['duration']);
      }
      if (listenUrl == null || listenUrl.isEmpty) continue;
      final fullStreamUrl = listenUrl.startsWith('http')
          ? listenUrl
          : '$baseOrigin$listenUrl';

      final artistMap = raw['artist'];
      final artist = artistMap is Map
          ? ((artistMap['name'] as String?)?.trim() ?? 'Funkwhale')
          : 'Funkwhale';

      final albumMap = raw['album'];
      final album = albumMap is Map
          ? ((albumMap['title'] as String?)?.trim() ?? 'Funkwhale')
          : 'Funkwhale';

      String? artworkUrl;
      if (albumMap is Map && albumMap['cover'] is Map) {
        final urls = albumMap['cover']['urls'];
        if (urls is Map) {
          artworkUrl =
              (urls['medium_square_crop'] as String?) ??
              (urls['large_square_crop'] as String?) ??
              (urls['original'] as String?);
        }
      }

      out.add(
        OnlineTrackResult(
          id: 'funkwhale:${raw['id'] ?? fullStreamUrl}',
          platform: OnlineMusicPlatform.funkwhale,
          title: title,
          artist: artist,
          album: album,
          streamUrl: fullStreamUrl,
          artworkUrl:
              (artworkUrl != null && artworkUrl.startsWith('https://'))
                  ? artworkUrl
                  : null,
          durationMs: durationMs,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // HearThis.at
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchHearThis(String query) async {
    final uri = Uri.https('api-v2.hearthis.at', '/search/', {
      't': query,
      'page': '1',
      'count': '12',
    });
    return parseHearThisResponse(await _getJson(uri));
  }

  Future<List<OnlineTrackResult>> _fetchHearThisFeed() async {
    final uri = Uri.https('api-v2.hearthis.at', '/feed/', {
      'type': 'popular',
      'page': '1',
      'count': '12',
    });
    return parseHearThisResponse(await _getJson(uri));
  }

  static List<OnlineTrackResult> parseHearThisResponse(dynamic decoded) {
    if (decoded is! List) return const [];
    final out = <OnlineTrackResult>[];

    for (final raw in decoded) {
      if (raw is! Map) continue;
      final title = (raw['title'] as String?)?.trim() ?? '';
      final stream = (raw['stream_url'] as String?)?.trim() ?? '';
      if (title.isEmpty || !stream.toLowerCase().startsWith('https://')) {
        continue;
      }

      final user = raw['user'];
      final artist = user is Map
          ? ((user['username'] as String?)?.trim() ?? 'HearThis')
          : 'HearThis';
      final genre = (raw['genre'] as String?)?.trim();
      final durationMs = parseFlexibleDurationMs(raw['duration']);
      final art =
          (raw['artwork_url'] as String?)?.trim() ??
          (raw['thumb'] as String?)?.trim();
      final license = (raw['license'] as String?)?.trim();

      out.add(
        OnlineTrackResult(
          id: 'hearthis:${raw['id'] ?? stream}',
          platform: OnlineMusicPlatform.hearthis,
          title: title,
          artist: artist,
          album: (genre != null && genre.isNotEmpty) ? genre : 'HearThis.at',
          streamUrl: stream,
          artworkUrl: (art != null && art.startsWith('https://')) ? art : null,
          durationMs: durationMs,
          licenseLabel: (license != null && license.isNotEmpty)
              ? license.toUpperCase()
              : null,
        ),
      );
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Internet Archive
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchArchive(
    String query, {
    SearchByMode searchBy = SearchByMode.all,
  }) async {
    final safeTerm = query.replaceAll('"', '').trim();
    if (safeTerm.isEmpty) return const [];

    const exclusions =
        '-collection:(podcasts OR librivoxaudio OR oldtimeradio OR newsandpublicaffairs)';
    final boostClause = switch (searchBy) {
      SearchByMode.artist =>
        '(creator:("$safeTerm")^10 OR title:("$safeTerm")^3 OR "$safeTerm")',
      SearchByMode.title =>
        '(title:("$safeTerm")^10 OR description:("$safeTerm")^2 OR "$safeTerm")',
      SearchByMode.all =>
        '(title:("$safeTerm")^6 OR creator:("$safeTerm")^6 OR description:("$safeTerm")^3 OR "$safeTerm")',
    };

    final exactUri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': 'mediatype:audio AND $exclusions AND $boostClause',
      'fl[]': ['identifier', 'title', 'creator'],
      'rows': '5',
      'page': '1',
      'output': 'json',
    });
    final popularUri = Uri.https('archive.org', '/advancedsearch.php', {
      'q': 'mediatype:audio AND $exclusions AND ("$safeTerm" OR ($safeTerm))',
      'fl[]': ['identifier', 'title', 'creator'],
      'sort[]': 'downloads desc',
      'rows': '5',
      'page': '1',
      'output': 'json',
    });

    final responses = await Future.wait([
      _getJson(exactUri).catchError((_) => null),
      _getJson(popularUri).catchError((_) => null),
    ]);

    final seenIds = <String>{};
    final mergedDocs = <Map<dynamic, dynamic>>[];
    final bucketLists = <List<dynamic>>[];
    for (final dec in responses) {
      if (dec is Map<String, dynamic> &&
          dec['response'] is Map &&
          dec['response']['docs'] is List) {
        bucketLists.add(dec['response']['docs'] as List<dynamic>);
      }
    }
    var maxLen = 0;
    for (final l in bucketLists) {
      if (l.length > maxLen) maxLen = l.length;
    }
    for (var i = 0; i < maxLen; i++) {
      for (final list in bucketLists) {
        if (i >= list.length) continue;
        final doc = list[i];
        if (doc is! Map) continue;
        final ident = (doc['identifier'] as String?)?.trim() ?? '';
        if (ident.isNotEmpty && seenIds.add(ident)) {
          mergedDocs.add(doc);
        }
      }
    }
    if (mergedDocs.isEmpty) return const [];

    final metaFutures = <Future<List<OnlineTrackResult>>>[];
    for (final doc in mergedDocs.take(5)) {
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
    return _interleaveAndDedupe(nested).take(25).toList(growable: false);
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
              lower.endsWith('.ogg') ||
              lower.endsWith('.m4a') ||
              lower.endsWith('.opus')) ||
          (lower.endsWith('_vbr.mp3') && candidates.isNotEmpty)) {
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
      if (candidates.length >= 10) break;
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

  // ---------------------------------------------------------------------------
  // Wikimedia Commons
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchWikimedia(String query) async {
    final uri = Uri.https('commons.wikimedia.org', '/w/api.php', {
      'action': 'query',
      'generator': 'search',
      'gsrsearch': '$query filetype:audio',
      'gsrnamespace': '6',
      'gsrlimit': '16',
      'prop': 'imageinfo',
      'iiprop': 'url|mime|size',
      'format': 'json',
    });
    return parseWikimediaResponse(await _getJson(uri));
  }

  static final RegExp _pronunciationPrefix = RegExp(
    r'^File:(LL-Q|[a-z]{2,3}(-[a-z]{2,3})?[-_])',
    caseSensitive: false,
  );

  static List<OnlineTrackResult> parseWikimediaResponse(dynamic decoded) {
    if (decoded is! Map<String, dynamic>) return const [];
    final queryObj = decoded['query'];
    if (queryObj is! Map) return const [];
    final pages = queryObj['pages'];
    if (pages is! Map) return const [];

    final out = <OnlineTrackResult>[];
    for (final rawPage in pages.values) {
      if (rawPage is! Map) continue;
      final rawTitle = (rawPage['title'] as String?)?.trim() ?? '';
      if (rawTitle.isEmpty || _pronunciationPrefix.hasMatch(rawTitle)) {
        continue;
      }

      final infos = rawPage['imageinfo'];
      if (infos is! List || infos.isEmpty) continue;
      final info = infos.first;
      if (info is! Map) continue;
      final url = (info['url'] as String?)?.trim() ?? '';
      final size = (info['size'] as num?)?.toInt() ?? 0;
      if (!url.toLowerCase().startsWith('https://')) continue;
      if (size > 0 && size < 150 * 1024) continue;

      final cleanTitle = _prettyFilename(
        rawTitle.replaceFirst(RegExp(r'^File:', caseSensitive: false), ''),
      );
      String artist = 'Wikimedia Commons';
      String trackTitle = cleanTitle;
      for (final sep in const [' - ', ' – ', ' — ']) {
        final idx = cleanTitle.indexOf(sep);
        if (idx > 0) {
          artist = cleanTitle.substring(0, idx).trim();
          trackTitle = cleanTitle.substring(idx + sep.length).trim();
          break;
        }
      }

      out.add(
        OnlineTrackResult(
          id: 'wikimedia:$cleanTitle',
          platform: OnlineMusicPlatform.wikimedia,
          title: trackTitle.isEmpty ? cleanTitle : trackTitle,
          artist: artist,
          album: 'Wikimedia Commons',
          streamUrl: url,
          durationMs: 0,
          licenseLabel: 'Public Domain / CC',
        ),
      );
      if (out.length >= 12) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // Radio Browser (живые HTTPS-радиостанции)
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchRadio(String query) async {
    final nameUri = Uri.https(
      'de1.api.radio-browser.info',
      '/json/stations/search',
      {
        'name': query,
        'limit': '10',
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
      },
    );
    final tagUri = Uri.https(
      'de1.api.radio-browser.info',
      '/json/stations/search',
      {
        'tag': query.toLowerCase(),
        'limit': '10',
        'hidebroken': 'true',
        'order': 'clickcount',
        'reverse': 'true',
      },
    );

    final batches = await Future.wait([
      _getJson(nameUri).catchError((_) => const <dynamic>[]),
      _getJson(tagUri).catchError((_) => const <dynamic>[]),
    ]);
    return parseRadioBrowserResponse([
      if (batches[0] is List) ...batches[0] as List,
      if (batches[1] is List) ...batches[1] as List,
    ]);
  }

  static List<OnlineTrackResult> parseRadioBrowserResponse(dynamic decoded) {
    if (decoded is! List) return const [];
    final out = <OnlineTrackResult>[];
    final seenUrls = <String>{};

    for (final raw in decoded) {
      if (raw is! Map) continue;
      final name = (raw['name'] as String?)?.trim() ?? '';
      final url =
          (raw['url_resolved'] as String?)?.trim() ??
          (raw['url'] as String?)?.trim() ??
          '';
      if (name.isEmpty || !url.toLowerCase().startsWith('https://')) continue;
      if (name.length > 90 || !seenUrls.add(url)) continue;

      final tags = (raw['tags'] as String?)?.trim() ?? '';
      final codec = (raw['codec'] as String?)?.trim() ?? '';
      final bitrate = (raw['bitrate'] as num?)?.toInt() ?? 0;
      final favicon = (raw['favicon'] as String?)?.trim();
      final country = (raw['countrycode'] as String?)?.trim() ?? '';

      final tagList = tags
          .split(',')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .take(2)
          .join(', ');
      final metaParts = <String>[
        if (codec.isNotEmpty && bitrate > 0) '$codec $bitrate kbps',
        if (country.isNotEmpty) country,
      ];

      out.add(
        OnlineTrackResult(
          id: 'radio:${raw['stationuuid'] ?? url}',
          platform: OnlineMusicPlatform.radio,
          title: name,
          artist: tagList.isNotEmpty ? tagList : 'Интернет-радио',
          album: 'Radio Browser',
          streamUrl: url,
          artworkUrl: (favicon != null && favicon.startsWith('https://'))
              ? favicon
              : null,
          durationMs: 0,
          licenseLabel: metaParts.isNotEmpty ? metaParts.join(' · ') : null,
          isLiveStream: true,
        ),
      );
      if (out.length >= 10) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // SomaFM (тематические каналы без рекламы)
  // ---------------------------------------------------------------------------

  Future<List<OnlineTrackResult>> _searchSomaFm(String query) async {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    var channels = _cachedSomaChannels;
    if (channels == null || nowMs - _somaCachedAtMs > 600000) {
      final decoded = await _getJson(
        Uri.https('api.somafm.com', '/channels.json'),
      );
      if (decoded is Map<String, dynamic> && decoded['channels'] is List) {
        channels = (decoded['channels'] as List)
            .whereType<Map<Object?, Object?>>()
            .map((m) => Map<String, dynamic>.from(m))
            .toList(growable: false);
        _cachedSomaChannels = channels;
        _somaCachedAtMs = nowMs;
      } else {
        return const [];
      }
    }
    return parseSomaFmChannels(channels, query: query);
  }

  static List<OnlineTrackResult> parseSomaFmChannels(
    List<dynamic> channels, {
    String query = '',
  }) {
    final normQuery = normalizeSearchText(query);
    final out = <OnlineTrackResult>[];

    for (final raw in channels) {
      if (raw is! Map) continue;
      final id = (raw['id'] as String?)?.trim() ?? '';
      final title = (raw['title'] as String?)?.trim() ?? '';
      if (id.isEmpty || title.isEmpty) continue;

      final genre = (raw['genre'] as String?)?.trim() ?? '';
      final desc = (raw['description'] as String?)?.trim() ?? '';
      final dj = (raw['dj'] as String?)?.trim() ?? '';

      if (normQuery.isNotEmpty &&
          !matchesNormalizedSearch(title, normQuery) &&
          !matchesNormalizedSearch(genre, normQuery) &&
          !matchesNormalizedSearch(desc, normQuery) &&
          !matchesNormalizedSearch(dj, normQuery)) {
        continue;
      }

      final art =
          (raw['largeimage'] as String?)?.trim() ??
          (raw['image'] as String?)?.trim();
      final streamUrl = 'https://ice2.somafm.com/$id-128-mp3';

      out.add(
        OnlineTrackResult(
          id: 'somafm:$id',
          platform: OnlineMusicPlatform.somafm,
          title: title,
          artist: dj.isNotEmpty ? dj : 'SomaFM',
          album: 'SomaFM',
          streamUrl: streamUrl,
          artworkUrl:
              (art != null && art.startsWith('https://')) ? art : null,
          durationMs: 0,
          licenseLabel: genre.isNotEmpty ? genre : null,
          isLiveStream: true,
        ),
      );
      if (out.length >= 12) break;
    }
    return out;
  }

  // ---------------------------------------------------------------------------
  // YouTube / YouTube Music (полные треки без API-ключей, постоянные ссылки)
  // ---------------------------------------------------------------------------

  static String? extractYouTubeVideoId(String uri) {
    final trimmed = uri.trim();
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    final host = parsed.host.toLowerCase();
    if (host == 'youtu.be') {
      final seg = parsed.pathSegments.isNotEmpty ? parsed.pathSegments.first : '';
      return _isValidYouTubeId(seg) ? seg : null;
    }
    if (host == 'youtube.com' ||
        host == 'www.youtube.com' ||
        host == 'm.youtube.com' ||
        host == 'music.youtube.com') {
      final v = parsed.queryParameters['v'];
      if (v != null && _isValidYouTubeId(v)) return v;
    }
    return null;
  }

  static bool _isValidYouTubeId(String id) {
    return RegExp(r'^[A-Za-z0-9_-]{11}$').hasMatch(id);
  }

  /// Разделяет заголовок YouTube вида `"Pantera - Floods (Official Audio)"`
  /// и чистит суффикс `" - Topic"` у автоканалов YouTube Music.
  static ({String artist, String title}) parseYouTubeTitleArtist({
    required String rawTitle,
    required String rawAuthor,
  }) {
    final cleanAuthor = rawAuthor
        .replaceFirst(RegExp(r'\s*-\s*Topic$', caseSensitive: false), '')
        .trim();
    final titleTrimmed = rawTitle.trim();
    final isTopicChannel =
        RegExp(r'\s*-\s*Topic$', caseSensitive: false).hasMatch(rawAuthor);

    if (isTopicChannel && cleanAuthor.isNotEmpty) {
      return (artist: cleanAuthor, title: titleTrimmed);
    }

    final sepMatch = RegExp(r'\s+[–—-]\s+').firstMatch(titleTrimmed);
    if (sepMatch != null) {
      final left = titleTrimmed.substring(0, sepMatch.start).trim();
      final right = titleTrimmed.substring(sepMatch.end).trim();
      if (left.isNotEmpty && right.isNotEmpty) {
        return (artist: left, title: right);
      }
    }

    return (
      artist: cleanAuthor.isNotEmpty ? cleanAuthor : 'YouTube',
      title: titleTrimmed,
    );
  }

  Future<List<OnlineTrackResult>> _searchYouTube(String query) async {
    final searchList = await _ytClient.search.search(query);
    final out = <OnlineTrackResult>[];

    for (final video in searchList) {
      if (video.isLive) continue;
      final duration = video.duration;
      if (duration != null && duration.inSeconds < 35) {
        // Пропускаем короткие Shorts и обрезки.
        continue;
      }

      final parsed = parseYouTubeTitleArtist(
        rawTitle: video.title,
        rawAuthor: video.author,
      );
      if (parsed.title.isEmpty) continue;

      final id = video.id.value;
      out.add(
        OnlineTrackResult(
          id: 'youtube:$id',
          platform: OnlineMusicPlatform.youtube,
          title: parsed.title,
          artist: parsed.artist,
          album: 'YouTube',
          streamUrl: 'https://www.youtube.com/watch?v=$id',
          artworkUrl: video.thumbnails.highResUrl,
          durationMs: duration?.inMilliseconds ?? 0,
        ),
      );
      if (out.length >= 18) break;
    }
    return out;
  }

  /// Если [uri] — постоянная ссылка на YouTube (`https://www.youtube.com/watch?v=...`),
  /// возвращает свежий прямой аудиопоток (с кэшированием в памяти).
  /// Для всех остальных локальных и HTTP-источников возвращает [uri] без изменений.
  Future<String> resolveStreamUrl(String uri) async {
    final videoId = extractYouTubeVideoId(uri);
    if (videoId == null) return uri;

    final nowMs = DateTime.now().millisecondsSinceEpoch;
    final cached = _ytStreamCache[videoId];
    if (cached != null && nowMs - cached.cachedAtMs < 20 * 60 * 1000) {
      return cached.url;
    }

    yt.StreamManifest? manifest;
    try {
      manifest = await _ytClient.videos.streams.getManifest(
        videoId,
        requireWatchPage: false,
      );
    } catch (_) {
      manifest = null;
    }

    if (manifest == null || manifest.audioOnly.isEmpty) {
      manifest = await _ytClient.videos.streams.getManifest(
        videoId,
        ytClients: [yt.YoutubeApiClient.ios, yt.YoutubeApiClient.tv],
      );
    }

    if (manifest.audioOnly.isEmpty) {
      throw StateError('Аудиопоток YouTube недоступен');
    }

    final best = manifest.audioOnly.withHighestBitrate();
    final directUrl = best.url.toString();
    _ytStreamCache[videoId] = (url: directUrl, cachedAtMs: nowMs);
    return directUrl;
  }
}
