import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/track.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../navigation/presentation/navigation_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlists/presentation/playlist_picker_sheet.dart';
import '../data/folder_tree.dart';
import 'library_provider.dart';
import 'widgets/artwork_box.dart';
import 'widgets/track_tile.dart';

/// Вкладка «Папки»: просмотр музыки по иерархии папок на носителе.
class FoldersTab extends ConsumerWidget {
  const FoldersTab({super.key});

  String? _parentPath(String currentPath) {
    if (currentPath.isEmpty) return null;
    final idx = currentPath.lastIndexOf('/');
    return idx <= 0 ? '' : currentPath.substring(0, idx);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final lib = ref.watch(
      libraryProvider.select(
        (st) => (
          tracks: st.tracks,
          rootFolders: st.selectedFolders,
          isScanning: st.isScanning,
        ),
      ),
    );
    final currentPath = ref.watch(folderBrowserPathProvider);
    final playback = ref.watch(
      playerProvider.select(
        (st) => (uri: st.currentTrack?.sourceUri, isPlaying: st.isPlaying),
      ),
    );

    final rootName = lib.rootFolders.length == 1
        ? lib.rootFolders.first.displayName
        : (lib.rootFolders.length > 1
              ? s.libraryRootName
              : s.rootFolderFallback);
    final rootNode = LibraryFolderTreeBuilder.build(
      tracks: lib.tracks,
      rootName: rootName,
      rootFolders: lib.rootFolders,
    );
    final node = LibraryFolderTreeBuilder.resolveNode(rootNode, currentPath);
    if (node.relativePath != currentPath) {
      Future.microtask(() {
        if (context.mounted) {
          ref.read(folderBrowserPathProvider.notifier).setPath(node.relativePath);
        }
      });
    }

    final breadcrumbs = node.relativePath.isEmpty
        ? const <String>[]
        : node.relativePath.split('/');
    final recursiveTracks = node.collectAllTracksRecursive();

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final hPad = isWide ? 28.0 : 16.0;
        final totalRows = node.subfolders.length + node.directTracks.length;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, isWide ? 24 : 16, hPad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      if (node.relativePath.isNotEmpty) ...[
                        IconButton(
                          tooltip: s.upOneLevel,
                          onPressed: () {
                            final parent = _parentPath(node.relativePath);
                            if (parent != null) {
                              ref
                                  .read(folderBrowserPathProvider.notifier)
                                  .setPath(parent);
                            }
                          },
                          icon: const Icon(Icons.arrow_back_rounded),
                        ),
                        const SizedBox(width: 4),
                      ],
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              node.relativePath.isEmpty
                                  ? s.foldersTitle
                                  : node.name,
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (lib.tracks.isNotEmpty) ...[
                              const SizedBox(height: 2),
                              Text(
                                '${s.folderCount(node.subfolders.length)} • ${s.trackCount(node.totalTrackCount)}',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: pyure.subtleText,
                                ),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ],
                          ],
                        ),
                      ),
                      if (recursiveTracks.isNotEmpty) ...[
                        IconButton(
                          tooltip: s.addFolderToPlaylist,
                          onPressed: () => showAddToPlaylistSheet(
                            context,
                            tracks: recursiveTracks,
                          ),
                          icon: const Icon(Icons.playlist_add_rounded),
                        ),
                        const SizedBox(width: 4),
                        FilledButton.icon(
                          onPressed: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(recursiveTracks, initialIndex: 0),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: Text(s.play),
                        ),
                      ],
                    ],
                  ),
                  if (breadcrumbs.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          ActionChip(
                            label: Text(rootNode.name),
                            avatar: const Icon(Icons.home_outlined, size: 16),
                            onPressed: () => ref
                                .read(folderBrowserPathProvider.notifier)
                                .setPath(''),
                          ),
                          for (var i = 0; i < breadcrumbs.length; i++) ...[
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 4),
                              child: Icon(
                                Icons.chevron_right_rounded,
                                size: 16,
                                color: pyure.subtleText,
                              ),
                            ),
                            ActionChip(
                              label: Text(breadcrumbs[i]),
                              onPressed: () {
                                final target = breadcrumbs
                                    .sublist(0, i + 1)
                                    .join('/');
                                ref
                                    .read(folderBrowserPathProvider.notifier)
                                    .setPath(target);
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: lib.tracks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.folder_open_rounded,
                              size: 48,
                              color: pyure.subtleText,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.foldersEmptyTitle,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.foldersEmptySubtitle,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: pyure.subtleText,
                              ),
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    )
                  : SmoothScrollArea(
                      thumbVisibility: isWide,
                      builder: (context, controller) {
                        return ListView.builder(
                          key: PageStorageKey<String>(
                            'folders_scroll_${node.relativePath}',
                          ),
                          controller: controller,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                          padding: EdgeInsets.fromLTRB(
                            hPad - 4,
                            8,
                            hPad - 4,
                            20,
                          ),
                          itemExtent: 68,
                          itemCount: totalRows,
                          itemBuilder: (context, index) {
                            if (index < node.subfolders.length) {
                              final sub = node.subfolders[index];
                              return _FolderRowTile(
                                folder: sub,
                                onTap: () => ref
                                    .read(folderBrowserPathProvider.notifier)
                                    .setPath(sub.relativePath),
                                onPlayAll: () {
                                  final subTracks =
                                      sub.collectAllTracksRecursive();
                                  if (subTracks.isNotEmpty) {
                                    ref
                                        .read(playerProvider.notifier)
                                        .playQueue(subTracks, initialIndex: 0);
                                  }
                                },
                              );
                            }

                            final trackIdx = index - node.subfolders.length;
                            final track = node.directTracks[trackIdx];
                            final isActive = playback.uri == track.sourceUri;
                            return TrackTile(
                              track: track,
                              isActive: isActive,
                              isPlaying: isActive && playback.isPlaying,
                              onTap: () => ref
                                  .read(playerProvider.notifier)
                                  .playQueue(
                                    node.directTracks,
                                    initialIndex: trackIdx,
                                  ),
                              onAddToPlaylist: () => showAddToPlaylistSheet(
                                context,
                                tracks: <Track>[track],
                              ),
                            );
                          },
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

class _FolderRowTile extends StatelessWidget {
  const _FolderRowTile({
    required this.folder,
    required this.onTap,
    required this.onPlayAll,
  });

  final LibraryFolderNode folder;
  final VoidCallback onTap;
  final VoidCallback onPlayAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);

    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        child: Row(
          children: [
            Stack(
              alignment: Alignment.bottomRight,
              children: [
                folder.artworkPath != null
                    ? ArtworkBox(
                        artworkPath: folder.artworkPath,
                        size: 46,
                        borderRadius: 9,
                        iconSize: 22,
                      )
                    : Container(
                        width: 46,
                        height: 46,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.surfaceContainerHigh,
                          borderRadius: BorderRadius.circular(9),
                          border: Border.all(color: pyure.cardBorder),
                        ),
                        child: Icon(
                          Icons.folder_rounded,
                          color: pyure.accentSilver,
                          size: 24,
                        ),
                      ),
                if (folder.artworkPath != null)
                  Container(
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(5),
                    ),
                    child: Icon(
                      Icons.folder_rounded,
                      size: 12,
                      color: pyure.accentSilver,
                    ),
                  ),
              ],
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    folder.name,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    folder.subfolders.isEmpty
                        ? s.trackCount(folder.totalTrackCount)
                        : '${s.subfolderCountShort(folder.subfolders.length)} • ${s.trackCount(folder.totalTrackCount)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: pyure.subtleText,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ],
              ),
            ),
            IconButton(
              tooltip: s.playFolder,
              icon: const Icon(Icons.play_arrow_rounded),
              onPressed: onPlayAll,
            ),
            Icon(
              Icons.chevron_right_rounded,
              color: pyure.subtleText,
              size: 20,
            ),
          ],
        ),
      ),
    );
  }
}
