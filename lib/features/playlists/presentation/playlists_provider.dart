import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/m3u_codec.dart';
import '../../library/presentation/library_provider.dart';
import '../../online/presentation/online_provider.dart';

@immutable
class PlaylistsState {
  const PlaylistsState({
    this.playlists = const [],
    this.isLoading = true,
    this.errorMessage,
  });

  final List<UserPlaylist> playlists;
  final bool isLoading;
  final String? errorMessage;

  PlaylistsState copyWith({
    List<UserPlaylist>? playlists,
    bool? isLoading,
    String? errorMessage,
    bool clearError = false,
  }) {
    return PlaylistsState(
      playlists: playlists ?? this.playlists,
      isLoading: isLoading ?? this.isLoading,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
    );
  }
}

class PlaylistsNotifier extends Notifier<PlaylistsState> {
  @override
  PlaylistsState build() {
    Future.microtask(_reload);
    return const PlaylistsState();
  }

  Future<void> _reload() async {
    try {
      final db = ref.read(appDatabaseProvider);
      final items = await db.getPlaylists();
      if (!ref.mounted) return;
      state = state.copyWith(
        playlists: List<UserPlaylist>.unmodifiable(items),
        isLoading: false,
        clearError: true,
      );
    } catch (e) {
      if (!ref.mounted) return;
      state = state.copyWith(
        isLoading: false,
        errorMessage: 'Не удалось загрузить плейлисты: $e',
      );
    }
  }

  Future<UserPlaylist> createPlaylist(
    String name, {
    List<Track> initialTracks = const [],
  }) async {
    final db = ref.read(appDatabaseProvider);
    final created = await db.createPlaylist(name, initialTracks: initialTracks);
    await _reload();
    return created;
  }

  Future<void> renamePlaylist(int playlistId, String newName) async {
    await ref.read(appDatabaseProvider).renamePlaylist(playlistId, newName);
    await _reload();
  }

  Future<void> deletePlaylist(int playlistId) async {
    await ref.read(appDatabaseProvider).deletePlaylist(playlistId);
    await _reload();
  }

  Future<void> addTracksToPlaylist(int playlistId, List<Track> tracks) async {
    if (tracks.isEmpty) return;
    await ref.read(appDatabaseProvider).addTracksToPlaylist(playlistId, tracks);
    await _reload();
  }

  Future<void> removeTrackAt(int playlistId, int position) async {
    await ref
        .read(appDatabaseProvider)
        .removeTrackFromPlaylist(playlistId, position);
    await _reload();
  }

  Future<void> reorderTrack(int playlistId, int oldIndex, int newIndex) async {
    await ref
        .read(appDatabaseProvider)
        .reorderPlaylistTrack(playlistId, oldIndex, newIndex);
    await _reload();
  }

  Future<({UserPlaylist playlist, int totalEntries, int matchedCount})>
  importM3uBytes({
    required Uint8List bytes,
    required String fileName,
    String? baseDirPath,
  }) async {
    final parsed = M3uCodec.parseBytes(bytes, baseDirPath: baseDirPath);
    final libraryTracks = ref.read(libraryProvider).tracks;
    final onlineTracks = ref.read(onlineLibraryProvider).tracks;
    final tracks = M3uCodec.resolveEntries(
      parsed: parsed,
      libraryTracks: libraryTracks,
      onlineTracks: onlineTracks,
    );

    final fallbackName = p.basenameWithoutExtension(fileName).trim();
    final name = (parsed.playlistName != null && parsed.playlistName!.isNotEmpty)
        ? parsed.playlistName!
        : (fallbackName.isNotEmpty ? fallbackName : 'Импорт M3U');

    final created = await createPlaylist(name, initialTracks: tracks);
    return (
      playlist: created,
      totalEntries: parsed.entries.length,
      matchedCount: tracks.length,
    );
  }

  Future<String> exportM3u8Content(
    UserPlaylist playlist, {
    String? baseDirPath,
  }) async {
    final tracks = await ref
        .read(appDatabaseProvider)
        .getPlaylistTracks(playlist.id);
    return M3uCodec.encode(
      tracks,
      playlistName: playlist.name,
      baseDirPath: baseDirPath,
    );
  }
}

final playlistsProvider = NotifierProvider<PlaylistsNotifier, PlaylistsState>(
  PlaylistsNotifier.new,
);

/// Провайдер треков конкретного плейлиста (обновляется при правках плейлистов).
final playlistTracksProvider = FutureProvider.family<List<Track>, int>((
  ref,
  playlistId,
) async {
  ref.watch(playlistsProvider);
  ref.watch(libraryProvider.select((s) => s.tracks.length));
  return ref.read(appDatabaseProvider).getPlaylistTracks(playlistId);
});
