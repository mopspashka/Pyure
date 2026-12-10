import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:youtube_explode_dart/youtube_explode_dart.dart' as yt;

import '../../../core/models/search_by_mode.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';

/// Площадки онлайн-поиска музыки.
enum OnlineMusicPlatform {
  all(labelRu: 'Все', badge: 'YouTube'),
  youtube(labelRu: 'YouTube', badge: 'YouTube');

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

/// Клиент онлайн-поиска и воспроизведения полных треков с YouTube / YouTube Music
/// без API-ключей и аккаунтов.
class OnlineMusicService {
  OnlineMusicService();

  yt.YoutubeExplode? _youtube;
  final Map<String, ({String url, int cachedAtMs})> _ytStreamCache = {};

  yt.YoutubeExplode get _ytClient => _youtube ??= yt.YoutubeExplode();

  void dispose() {
    _youtube?.close();
    _youtube = null;
  }

  Future<List<OnlineTrackResult>> search({
    required String query,
    OnlineMusicPlatform platform = OnlineMusicPlatform.all,
    SearchByMode searchBy = SearchByMode.all,
  }) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return const [];
    }

    final results = await _searchYouTube(trimmed);
    return _filterByMode(results, trimmed, searchBy);
  }

  List<OnlineTrackResult> _filterByMode(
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
        hits = matchesNormalizedSearch(item.artist, normQuery);
      } else {
        hits = matchesNormalizedSearch(item.title, normQuery);
      }
      if (hits) {
        matched.add(item);
      }
    }
    return matched;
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
    final seenIds = <String>{};
    final scored = <({OnlineTrackResult item, int score, int order})>[];
    var order = 0;

    for (final video in searchList) {
      if (video.isLive) continue;
      final duration = video.duration;
      if (duration != null && duration.inSeconds < 35) {
        // Пропускаем короткие Shorts и обрезки.
        continue;
      }

      final id = video.id.value;
      if (!seenIds.add(id)) continue;

      final parsed = parseYouTubeTitleArtist(
        rawTitle: video.title,
        rawAuthor: video.author,
      );
      if (parsed.title.isEmpty) continue;

      final isTopic = RegExp(
        r'\s*-\s*Topic$',
        caseSensitive: false,
      ).hasMatch(video.author);
      final lowerTitle = video.title.toLowerCase();
      final sec = duration?.inSeconds ?? 0;

      // Поднимаем официальные треки YouTube Music и обычные песни (1–12 мин),
      // а многочасовые подкасты/записи опускаем ниже.
      var score = 0;
      if (isTopic) score += 3;
      if (lowerTitle.contains('official audio') ||
          lowerTitle.contains('audio') ||
          lowerTitle.contains('lyrics')) {
        score += 1;
      }
      if (sec >= 60 && sec <= 720) {
        score += 2;
      } else if (sec > 1800) {
        score -= 2;
      }

      scored.add((
        item: OnlineTrackResult(
          id: 'youtube:$id',
          platform: OnlineMusicPlatform.youtube,
          title: parsed.title,
          artist: parsed.artist,
          album: 'YouTube',
          streamUrl: 'https://www.youtube.com/watch?v=$id',
          artworkUrl: video.thumbnails.highResUrl,
          durationMs: duration?.inMilliseconds ?? 0,
        ),
        score: score,
        order: order++,
      ));
      if (scored.length >= 30) break;
    }

    scored.sort((a, b) {
      final byScore = b.score.compareTo(a.score);
      return byScore != 0 ? byScore : a.order.compareTo(b.order);
    });
    return [for (final entry in scored) entry.item];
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
