import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/album.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/audio_formats.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/backdrop_photo_background.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../player/presentation/mini_player.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlists/presentation/playlist_picker_sheet.dart';
import 'album_detail_screen.dart';
import 'library_provider.dart';
import 'widgets/artwork_box.dart';
import 'widgets/track_tile.dart';

/// Экран исполнителя: все его альбомы и треки из локальной библиотеки.
class ArtistDetailScreen extends ConsumerWidget {
  const ArtistDetailScreen({required this.artistName, super.key});

  final String artistName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final normTarget = normalizeSearchText(artistName);

    final lib = ref.watch(
      libraryProvider.select((st) => (albums: st.albums, tracks: st.tracks)),
    );
    final playback = ref.watch(
      playerProvider.select(
        (st) => (
          uri: st.currentTrack?.sourceUri,
          isPlaying: st.isPlaying,
          hasTrack: st.hasTrack,
        ),
      ),
    );

    final artistTracks = lib.tracks
        .where((t) => normalizeSearchText(t.artist) == normTarget)
        .toList(growable: false);

    final artistTrackAlbumKeys = <String>{
      for (final t in artistTracks) t.albumKey,
    };
    final artistAlbums = lib.albums
        .where(
          (a) =>
              normalizeSearchText(a.artist) == normTarget ||
              artistTrackAlbumKeys.contains(a.key),
        )
        .toList(growable: false);

    String? heroArtwork;
    for (final a in artistAlbums) {
      final path = a.artworkPath;
      if (path != null && path.isNotEmpty && !isAssetArtworkPath(path)) {
        heroArtwork = path;
        break;
      }
    }
    if (heroArtwork == null) {
      for (final t in artistTracks) {
        final path = t.artworkPath;
        if (path != null && path.isNotEmpty && !isAssetArtworkPath(path)) {
          heroArtwork = path;
          break;
        }
      }
    }
    if (heroArtwork == null) {
      for (final a in artistAlbums) {
        final path = a.artworkPath;
        if (path != null && path.isNotEmpty) {
          heroArtwork = path;
          break;
        }
      }
    }
    if (heroArtwork == null) {
      for (final t in artistTracks) {
        final path = t.artworkPath;
        if (path != null && path.isNotEmpty) {
          heroArtwork = path;
          break;
        }
      }
    }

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
                title: Text(artistName),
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
                          child: artistTracks.isEmpty && artistAlbums.isEmpty
                              ? Center(
                                  child: Padding(
                                    padding: EdgeInsets.symmetric(
                                      horizontal: hPad,
                                    ),
                                    child: Text(
                                      s.artistNoTracks,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(color: pyure.subtleText),
                                      textAlign: TextAlign.center,
                                    ),
                                  ),
                                )
                              : SmoothScrollArea(
                                  thumbVisibility: isWide,
                                  builder: (context, controller) {
                                    return CustomScrollView(
                                      controller: controller,
                                      scrollCacheExtent:
                                          const ScrollCacheExtent.pixels(600),
                                      slivers: [
                                        SliverPadding(
                                          padding: EdgeInsets.fromLTRB(
                                            hPad,
                                            14,
                                            hPad,
                                            20,
                                          ),
                                          sliver: SliverToBoxAdapter(
                                            child: Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                ArtworkBox(
                                                  artworkPath: heroArtwork,
                                                  size: isWide ? 148 : 108,
                                                  iconSize: 48,
                                                ),
                                                const SizedBox(width: 18),
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    children: [
                                                      Text(
                                                        s.artistTitle
                                                            .toUpperCase(),
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: pyure
                                                                  .subtleText,
                                                              letterSpacing:
                                                                  1.0,
                                                            ),
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        artistName,
                                                        style: theme
                                                            .textTheme
                                                            .headlineSmall
                                                            ?.copyWith(
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w700,
                                                            ),
                                                        maxLines: 2,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                      const SizedBox(height: 4),
                                                      Text(
                                                        '${s.albumCountShort(artistAlbums.length)} • ${s.trackCount(artistTracks.length)}',
                                                        style: theme
                                                            .textTheme
                                                            .bodySmall
                                                            ?.copyWith(
                                                              color: pyure
                                                                  .subtleText,
                                                            ),
                                                      ),
                                                      const SizedBox(
                                                        height: 14,
                                                      ),
                                                      Wrap(
                                                        spacing: 8,
                                                        runSpacing: 8,
                                                        children: [
                                                          FilledButton.icon(
                                                            onPressed:
                                                                artistTracks
                                                                    .isEmpty
                                                                ? null
                                                                : () => ref
                                                                      .read(
                                                                        playerProvider
                                                                            .notifier,
                                                                      )
                                                                      .playQueue(
                                                                        artistTracks,
                                                                        initialIndex:
                                                                            0,
                                                                      ),
                                                            icon: const Icon(
                                                              Icons
                                                                  .play_arrow_rounded,
                                                              size: 18,
                                                            ),
                                                            label: Text(s.play),
                                                          ),
                                                          if (artistTracks
                                                              .isNotEmpty)
                                                            IconButton.outlined(
                                                              tooltip: s
                                                                  .addToPlaylist,
                                                              onPressed: () =>
                                                                  showAddToPlaylistSheet(
                                                                    context,
                                                                    tracks:
                                                                        artistTracks,
                                                                  ),
                                                              icon: const Icon(
                                                                Icons
                                                                    .playlist_add_rounded,
                                                              ),
                                                            ),
                                                        ],
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                        const SliverToBoxAdapter(
                                          child: Divider(height: 1),
                                        ),
                                        if (artistAlbums.isNotEmpty)
                                          SliverPadding(
                                            padding: EdgeInsets.fromLTRB(
                                              hPad,
                                              16,
                                              hPad,
                                              8,
                                            ),
                                            sliver: SliverToBoxAdapter(
                                              child: Column(
                                                crossAxisAlignment:
                                                    CrossAxisAlignment.start,
                                                children: [
                                                  Text(
                                                    s.albumsCountHeader(
                                                      artistAlbums.length,
                                                    ),
                                                    style: theme
                                                        .textTheme
                                                        .titleSmall
                                                        ?.copyWith(
                                                          color:
                                                              pyure.subtleText,
                                                          fontWeight:
                                                              FontWeight.w600,
                                                        ),
                                                  ),
                                                  const SizedBox(height: 10),
                                                  SizedBox(
                                                    height: 174,
                                                    child: ListView.separated(
                                                      scrollDirection:
                                                          Axis.horizontal,
                                                      itemCount:
                                                          artistAlbums.length,
                                                      separatorBuilder:
                                                          (_, _) =>
                                                              const SizedBox(
                                                                width: 12,
                                                              ),
                                                      itemBuilder: (context, idx) {
                                                        final album =
                                                            artistAlbums[idx];
                                                        return _ArtistAlbumCard(
                                                          album: album,
                                                          onTap: () =>
                                                              Navigator.of(
                                                                context,
                                                              ).push<void>(
                                                                MaterialPageRoute<
                                                                  void
                                                                >(
                                                                  builder: (_) =>
                                                                      AlbumDetailScreen(
                                                                        album:
                                                                            album,
                                                                      ),
                                                                ),
                                                              ),
                                                        );
                                                      },
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        if (artistTracks.isNotEmpty) ...[
                                          SliverPadding(
                                            padding: EdgeInsets.fromLTRB(
                                              hPad,
                                              14,
                                              hPad,
                                              6,
                                            ),
                                            sliver: SliverToBoxAdapter(
                                              child: Text(
                                                s.tracksCountHeader(
                                                  artistTracks.length,
                                                ),
                                                style: theme
                                                    .textTheme
                                                    .titleSmall
                                                    ?.copyWith(
                                                      color: pyure.subtleText,
                                                      fontWeight:
                                                          FontWeight.w600,
                                                    ),
                                              ),
                                            ),
                                          ),
                                          SliverPadding(
                                            padding: EdgeInsets.fromLTRB(
                                              hPad - 4,
                                              4,
                                              hPad - 4,
                                              playback.hasTrack
                                                  ? 24
                                                  : 24 + bottomInset,
                                            ),
                                            sliver:
                                                SliverFixedExtentList.builder(
                                                  itemExtent: 66,
                                                  itemCount:
                                                      artistTracks.length,
                                                  itemBuilder: (context, idx) {
                                                    final track =
                                                        artistTracks[idx];
                                                    final isActive =
                                                        playback.uri ==
                                                        track.sourceUri;
                                                    return TrackTile(
                                                      track: track,
                                                      isActive: isActive,
                                                      isPlaying:
                                                          isActive &&
                                                          playback.isPlaying,
                                                      onAddToPlaylist: () =>
                                                          showAddToPlaylistSheet(
                                                            context,
                                                            tracks: <Track>[
                                                              track,
                                                            ],
                                                          ),
                                                      onTap: () => ref
                                                          .read(
                                                            playerProvider
                                                                .notifier,
                                                          )
                                                          .playQueue(
                                                            artistTracks,
                                                            initialIndex: idx,
                                                          ),
                                                    );
                                                  },
                                                ),
                                          ),
                                        ],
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

class _ArtistAlbumCard extends StatelessWidget {
  const _ArtistAlbumCard({required this.album, required this.onTap});

  final Album album;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);

    return SizedBox(
      width: 132,
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(8),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ArtworkBox(
                  artworkPath: album.artworkPath,
                  size: 108,
                  iconSize: 34,
                ),
                const SizedBox(height: 6),
                Text(
                  s.albumDisplayTitle(album),
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                Text(
                  s.trackCount(album.trackCount),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                  maxLines: 1,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
