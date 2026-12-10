import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/models/search_by_mode.dart';
import '../../../core/models/track.dart';
import '../../library/presentation/library_provider.dart';
import '../../navigation/presentation/navigation_provider.dart';
import '../data/online_music_service.dart';

final onlineMusicServiceProvider = Provider<OnlineMusicService>((ref) {
  final service = OnlineMusicService();
  ref.onDispose(service.dispose);
  return service;
});

@immutable
class OnlineLibraryState {
  const OnlineLibraryState({
    this.tracks = const [],
    this.savedUrls = const <String>{},
    this.isLoading = true,
  });

  final List<Track> tracks;
  final Set<String> savedUrls;
  final bool isLoading;

  bool containsUrl(String url) => savedUrls.contains(url);

  OnlineLibraryState copyWith({
    List<Track>? tracks,
    Set<String>? savedUrls,
    bool? isLoading,
  }) {
    return OnlineLibraryState(
      tracks: tracks ?? this.tracks,
      savedUrls: savedUrls ?? this.savedUrls,
      isLoading: isLoading ?? this.isLoading,
    );
  }
}

final onlineLibraryProvider =
    NotifierProvider<OnlineLibraryNotifier, OnlineLibraryState>(
      OnlineLibraryNotifier.new,
    );

class OnlineLibraryNotifier extends Notifier<OnlineLibraryState> {
  @override
  OnlineLibraryState build() {
    Future.microtask(reload);
    return const OnlineLibraryState();
  }

  Future<void> reload() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final tracks = await db.getOnlineTracks();
      if (!ref.mounted) return;
      state = OnlineLibraryState(
        tracks: List<Track>.unmodifiable(tracks),
        savedUrls: Set<String>.unmodifiable(
          tracks.map((t) => t.sourceUri),
        ),
        isLoading: false,
      );
    } catch (_) {
      if (!ref.mounted) return;
      state = state.copyWith(isLoading: false);
    }
  }

  Future<Track?> addTrack(Track track) async {
    final db = ref.read(appDatabaseProvider);
    final saved = await db.upsertOnlineTrack(track);
    if (!ref.mounted) return saved;
    final filtered = state.tracks
        .where((t) => t.sourceUri != saved.sourceUri)
        .toList();
    final updated = [saved, ...filtered];
    state = OnlineLibraryState(
      tracks: List<Track>.unmodifiable(updated),
      savedUrls: Set<String>.unmodifiable(
        updated.map((t) => t.sourceUri),
      ),
      isLoading: false,
    );
    return saved;
  }

  Future<void> removeTrack(String sourceUri) async {
    final db = ref.read(appDatabaseProvider);
    await db.deleteOnlineTrack(sourceUri);
    if (!ref.mounted) return;
    final updated = state.tracks
        .where((t) => t.sourceUri != sourceUri)
        .toList(growable: false);
    state = OnlineLibraryState(
      tracks: List<Track>.unmodifiable(updated),
      savedUrls: Set<String>.unmodifiable(
        updated.map((t) => t.sourceUri),
      ),
      isLoading: false,
    );
  }

  Future<bool> toggleOnlineResult(OnlineTrackResult result) async {
    if (state.containsUrl(result.streamUrl)) {
      await removeTrack(result.streamUrl);
      return false;
    } else {
      await addTrack(result.toLibraryTrack());
      return true;
    }
  }
}

@immutable
class OnlineSearchState {
  const OnlineSearchState({
    this.query = '',
    this.selectedPlatform = OnlineMusicPlatform.all,
    this.results = const [],
    this.isSearching = false,
    this.hasRequested = false,
    this.errorMessage,
  });

  final String query;
  final OnlineMusicPlatform selectedPlatform;
  final List<OnlineTrackResult> results;
  final bool isSearching;
  final bool hasRequested;
  final String? errorMessage;

  OnlineSearchState copyWith({
    String? query,
    OnlineMusicPlatform? selectedPlatform,
    List<OnlineTrackResult>? results,
    bool? isSearching,
    bool? hasRequested,
    String? errorMessage,
    bool clearError = false,
  }) {
    return OnlineSearchState(
      query: query ?? this.query,
      selectedPlatform: selectedPlatform ?? this.selectedPlatform,
      results: results ?? this.results,
      isSearching: isSearching ?? this.isSearching,
      hasRequested: hasRequested ?? this.hasRequested,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

final onlineSearchProvider =
    NotifierProvider<OnlineSearchNotifier, OnlineSearchState>(
      OnlineSearchNotifier.new,
    );

class OnlineSearchNotifier extends Notifier<OnlineSearchState> {
  int _generation = 0;

  @override
  OnlineSearchState build() => const OnlineSearchState();

  Future<void> setPlatform(OnlineMusicPlatform platform) async {
    if (state.selectedPlatform == platform) return;
    state = state.copyWith(selectedPlatform: platform);
    await search(state.query);
  }

  Future<void> search(String query, {SearchByMode? searchBy}) async {
    final myGen = ++_generation;
    final currentBy = ref.read(searchByModeProvider);
    final effectiveBy = searchBy ?? currentBy;
    state = state.copyWith(
      query: query,
      isSearching: true,
      hasRequested: true,
      clearError: true,
    );

    try {
      final service = ref.read(onlineMusicServiceProvider);
      final items = await service.search(
        query: query,
        platform: state.selectedPlatform,
        searchBy: effectiveBy,
      );
      if (!ref.mounted || myGen != _generation) return;
      state = state.copyWith(
        results: List<OnlineTrackResult>.unmodifiable(items),
        isSearching: false,
      );
    } catch (e) {
      if (!ref.mounted || myGen != _generation) return;
      state = state.copyWith(
        isSearching: false,
        errorMessage: 'Ошибка онлайн-поиска: $e',
      );
    }
  }
}
