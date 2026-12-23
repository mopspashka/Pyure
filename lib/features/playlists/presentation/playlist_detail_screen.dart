import 'dart:convert';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/playlist.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/backdrop_photo_background.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/widgets/track_tile.dart';
import '../../player/presentation/mini_player.dart';
import '../../player/presentation/player_provider.dart';
import 'name_prompt_dialog.dart';
import 'playlists_provider.dart';

/// Экран содержимого плейлиста с изменением порядка, импортом/экспортом M3U8.
class PlaylistDetailScreen extends ConsumerStatefulWidget {
  const PlaylistDetailScreen({required this.playlist, super.key});

  final UserPlaylist playlist;

  @override
  ConsumerState<PlaylistDetailScreen> createState() =>
      _PlaylistDetailScreenState();
}

class _PlaylistDetailScreenState extends ConsumerState<PlaylistDetailScreen> {
  Future<void> _exportM3u8(UserPlaylist playlist, List<Track> tracks) async {
    final s = AppStrings.of(context);
    try {
      final baseDir = tracks.isNotEmpty && !tracks.first.folderUri.startsWith('content://')
          ? tracks.first.folderUri
          : null;
      final content = await ref
          .read(playlistsProvider.notifier)
          .exportM3u8Content(playlist, baseDirPath: baseDir);
      final safeName = playlist.name
          .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
          .trim();
      final fileName = '${safeName.isEmpty ? 'playlist' : safeName}.m3u8';
      final savedUri = await FilePicker.saveFile(
        dialogTitle: s.exportM3u8DialogTitle,
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        mimeType: 'audio/x-mpegurl',
      );
      if (savedUri == null || !mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(s.playlistSavedSnack(p.basename(savedUri.path))),
            duration: const Duration(seconds: 2),
          ),
        );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(s.loadError(e))),
        );
    }
  }

  Future<void> _renamePlaylist(UserPlaylist playlist) async {
    final s = AppStrings.of(context);
    final newName = await showPlaylistNameDialog(
      context,
      title: s.renamePlaylist,
      confirmLabel: s.save,
      initialValue: playlist.name,
    );
    if (newName != null && newName.trim().isNotEmpty) {
      await ref
          .read(playlistsProvider.notifier)
          .renamePlaylist(playlist.id, newName.trim());
    }
  }

  Future<void> _showPickTracksDialog(UserPlaylist playlist) async {
    final s = AppStrings.of(context);
    final all = ref.read(libraryProvider).tracks;
    if (all.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(s.libraryHasNoTracksSnack)),
      );
      return;
    }
    final picked = await showDialog<Track>(
      context: context,
      builder: (ctx) => _QuickTrackPickerDialog(allTracks: all),
    );
    if (picked != null && mounted) {
      await ref
          .read(playlistsProvider.notifier)
          .addTracksToPlaylist(playlist.id, <Track>[picked]);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);

    final playlists = ref.watch(playlistsProvider).playlists;
    var currentPlaylist = widget.playlist;
    for (final pl in playlists) {
      if (pl.id == widget.playlist.id) {
        currentPlaylist = pl;
        break;
      }
    }

    final tracksAsync = ref.watch(playlistTracksProvider(currentPlaylist.id));
    final playback = ref.watch(
      playerProvider.select(
        (s) => (
          uri: s.currentTrack?.sourceUri,
          isPlaying: s.isPlaying,
          hasTrack: s.hasTrack,
        ),
      ),
    );

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isWide = constraints.maxWidth >= 720;
            final hPad = isWide ? 28.0 : 16.0;
            final bottomInset = MediaQuery.viewPaddingOf(context).bottom;

            return Scaffold(
              extendBodyBehindAppBar: true,
              appBar: AppBar(
                backgroundColor: const Color(0x660C0C0D),
                title: Text(currentPlaylist.name),
                actions: [
                  IconButton(
                    tooltip: s.addTrack,
                    icon: const Icon(Icons.add_rounded),
                    onPressed: () => _showPickTracksDialog(currentPlaylist),
                  ),
                  IconButton(
                    tooltip: s.rename,
                    icon: const Icon(Icons.edit_outlined),
                    onPressed: () => _renamePlaylist(currentPlaylist),
                  ),
                ],
              ),
              body: Stack(
                fit: StackFit.expand,
                children: [
                  const BackdropPhotoBackground(),
                  SafeArea(
                    bottom: false,
                    child: Column(
                      children: [
                        Expanded(
                          child: tracksAsync.when(
                            loading: () => const Center(
                              child: CircularProgressIndicator(),
                            ),
                            error: (error, _) => Center(
                              child: Text(s.loadError(error)),
                            ),
                            data: (tracks) {
                              return Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.fromLTRB(
                                      hPad,
                                      12,
                                      hPad,
                                      14,
                                    ),
                                    child: Wrap(
                                      spacing: 10,
                                      runSpacing: 8,
                                      crossAxisAlignment:
                                          WrapCrossAlignment.center,
                                      children: [
                                        Text(
                                          s.trackCount(tracks.length),
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: pyure.subtleText,
                                              ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton.icon(
                                          onPressed: tracks.isEmpty
                                              ? null
                                              : () => ref
                                                    .read(
                                                      playerProvider.notifier,
                                                    )
                                                    .playQueue(
                                                      tracks,
                                                      initialIndex: 0,
                                                    ),
                                          icon: const Icon(
                                            Icons.play_arrow_rounded,
                                            size: 18,
                                          ),
                                          label: Text(s.play),
                                        ),
                                        OutlinedButton.icon(
                                          onPressed: tracks.isEmpty
                                              ? null
                                              : () => _exportM3u8(
                                                  currentPlaylist,
                                                  tracks,
                                                ),
                                          icon: const Icon(
                                            Icons.download_rounded,
                                            size: 18,
                                          ),
                                          label: Text(s.exportM3u8),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  Expanded(
                                    child: tracks.isEmpty
                                        ? Center(
                                            child: Padding(
                                              padding: EdgeInsets.symmetric(
                                                horizontal: hPad,
                                              ),
                                              child: Column(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  Text(
                                                    s.playlistEmpty,
                                                    style: theme
                                                        .textTheme
                                                        .titleMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 6),
                                                  Text(
                                                    s.playlistEmptyHint,
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          color:
                                                              pyure.subtleText,
                                                        ),
                                                    textAlign: TextAlign.center,
                                                  ),
                                                ],
                                              ),
                                            ),
                                          )
                                        : ReorderableListView.builder(
                                            buildDefaultDragHandles: false,
                                            padding: EdgeInsets.fromLTRB(
                                              hPad - 4,
                                              8,
                                              hPad - 4,
                                              playback.hasTrack
                                                  ? 20
                                                  : 20 + bottomInset,
                                            ),
                                            itemCount: tracks.length,
                                            onReorderItem: (oldIndex, newIndex) {
                                              ref
                                                  .read(
                                                    playlistsProvider.notifier,
                                                  )
                                                  .reorderTrack(
                                                    currentPlaylist.id,
                                                    oldIndex,
                                                    newIndex,
                                                  );
                                            },
                                            itemBuilder: (context, index) {
                                              final track = tracks[index];
                                              final isActive =
                                                  playback.uri ==
                                                  track.sourceUri;
                                              return SizedBox(
                                                key: ValueKey<String>(
                                                  'pl_${currentPlaylist.id}_${index}_${track.sourceUri}',
                                                ),
                                                height: 68,
                                                child: TrackTile(
                                                  track: track,
                                                  isActive: isActive,
                                                  isPlaying:
                                                      isActive &&
                                                      playback.isPlaying,
                                                  onTap: () => ref
                                                      .read(
                                                        playerProvider.notifier,
                                                      )
                                                      .playQueue(
                                                        tracks,
                                                        initialIndex: index,
                                                      ),
                                                  trailing: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      IconButton(
                                                        tooltip:
                                                            s.removeFromPlaylist,
                                                        icon: const Icon(
                                                          Icons
                                                              .delete_outline_rounded,
                                                          size: 19,
                                                        ),
                                                        onPressed: () => ref
                                                            .read(
                                                              playlistsProvider
                                                                  .notifier,
                                                            )
                                                            .removeTrackAt(
                                                              currentPlaylist
                                                                  .id,
                                                              index,
                                                            ),
                                                      ),
                                                      ReorderableDragStartListener(
                                                        index: index,
                                                        child: Padding(
                                                          padding:
                                                              const EdgeInsets.symmetric(
                                                                horizontal: 6,
                                                                vertical: 8,
                                                              ),
                                                          child: Icon(
                                                            Icons
                                                                .drag_handle_rounded,
                                                            size: 20,
                                                            color:
                                                                pyure.subtleText,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        if (playback.hasTrack)
                          ColoredBox(
                            color: pyure.miniPlayerSurface,
                            child: SafeArea(
                              top: false,
                              left: false,
                              right: false,
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Divider(height: 1),
                                  MiniPlayerBar(isWide: isWide),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}

class _QuickTrackPickerDialog extends StatefulWidget {
  const _QuickTrackPickerDialog({required this.allTracks});

  final List<Track> allTracks;

  @override
  State<_QuickTrackPickerDialog> createState() =>
      _QuickTrackPickerDialogState();
}

class _QuickTrackPickerDialogState extends State<_QuickTrackPickerDialog> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final norm = normalizeSearchText(_query);
    final filtered = norm.isEmpty
        ? widget.allTracks
        : widget.allTracks
              .where(
                (t) =>
                    matchesNormalizedSearch(t.title, norm) ||
                    matchesNormalizedSearch(t.artist, norm) ||
                    matchesNormalizedSearch(t.album, norm),
              )
              .toList(growable: false);

    return AlertDialog(
      title: Text(s.addTrackToPlaylistTitle),
      content: SizedBox(
        width: 440,
        height: 420,
        child: Column(
          children: [
            TextField(
              autofocus: true,
              decoration: InputDecoration(
                hintText: s.filterByTitleOrArtistHint,
                prefixIcon: const Icon(Icons.search_rounded),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length,
                itemBuilder: (context, idx) {
                  final t = filtered[idx];
                  return ListTile(
                    title: Text(
                      t.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${t.artist} • ${t.album}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: pyure.subtleText),
                    ),
                    onTap: () => Navigator.of(context).pop(t),
                  );
                },
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(s.close),
        ),
      ],
    );
  }
}
