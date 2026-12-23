import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/album.dart';
import '../../../core/widgets/backdrop_photo_background.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../player/presentation/mini_player.dart';
import '../../player/presentation/now_playing_sheet.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlists/presentation/playlist_picker_sheet.dart';
import '../data/metadata_fallback_resolver.dart';
import 'artist_detail_screen.dart';
import 'library_provider.dart';
import 'widgets/artwork_box.dart';
import 'widgets/track_tile.dart';

/// Экран выбранного альбома с фоновой фотографией и списком треков.
class AlbumDetailScreen extends ConsumerWidget {
  const AlbumDetailScreen({required this.album, super.key});

  final Album album;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final isSinglesAlbum = album.key == MetadataFallbackResolver.singlesAlbumKey;
    final showTrackArtworks =
        MetadataFallbackResolver.isSinglesCollectionAlbum(album);
    final displayTitle = s.albumDisplayTitle(album);
    final tracksAsync = ref.watch(albumTracksProvider(album.key));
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
                title: Text(displayTitle),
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
                              child: Text(s.tracksLoadError(error)),
                            ),
                            data: (tracks) {
                              return SmoothScrollArea(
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
                                      12,
                                      hPad,
                                      20,
                                    ),
                                    sliver: SliverToBoxAdapter(
                                      child: isWide
                                          ? Row(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.end,
                                              children: [
                                                GestureDetector(
                                                  onTap:
                                                      (album.artworkPath !=
                                                              null &&
                                                          album
                                                              .artworkPath!
                                                              .isNotEmpty)
                                                      ? () =>
                                                            showFullscreenArtwork(
                                                              context,
                                                              artworkPath: album
                                                                  .artworkPath!,
                                                              title:
                                                                  displayTitle,
                                                            )
                                                      : null,
                                                  child: ArtworkBox(
                                                    artworkPath:
                                                        album.artworkPath,
                                                    size: 180,
                                                    borderRadius: 0,
                                                    iconSize: 64,
                                                  ),
                                                ),
                                                const SizedBox(width: 24),
                                                Expanded(
                                                  child: _AlbumHeaderMeta(
                                                    album: album,
                                                    trackCount: tracks.length,
                                                    onAddToPlaylist: tracks.isEmpty
                                                        ? null
                                                        : () => showAddToPlaylistSheet(
                                                            context,
                                                            tracks: tracks,
                                                          ),
                                                    onPlayAll: tracks.isEmpty
                                                        ? null
                                                        : () => ref
                                                              .read(
                                                                playerProvider
                                                                    .notifier,
                                                              )
                                                              .playQueue(
                                                                tracks,
                                                                initialIndex: 0,
                                                                queueAlbumKey:
                                                                    album.key,
                                                              ),
                                                  ),
                                                ),
                                              ],
                                            )
                                          : Column(
                                              children: [
                                                Center(
                                                  child: GestureDetector(
                                                    onTap:
                                                        (album.artworkPath !=
                                                                null &&
                                                            album
                                                                .artworkPath!
                                                                .isNotEmpty)
                                                        ? () =>
                                                              showFullscreenArtwork(
                                                                context,
                                                                artworkPath:
                                                                    album
                                                                        .artworkPath!,
                                                                title:
                                                                    displayTitle,
                                                              )
                                                        : null,
                                                    child: ArtworkBox(
                                                      artworkPath:
                                                          album.artworkPath,
                                                      size: 200,
                                                      borderRadius: 0,
                                                      iconSize: 64,
                                                    ),
                                                  ),
                                                ),
                                                const SizedBox(height: 18),
                                                _AlbumHeaderMeta(
                                                  album: album,
                                                  trackCount: tracks.length,
                                                  centered: true,
                                                  onAddToPlaylist: tracks.isEmpty
                                                      ? null
                                                      : () => showAddToPlaylistSheet(
                                                          context,
                                                          tracks: tracks,
                                                        ),
                                                  onPlayAll: tracks.isEmpty
                                                      ? null
                                                      : () => ref
                                                            .read(
                                                              playerProvider
                                                                  .notifier,
                                                            )
                                                            .playQueue(
                                                              tracks,
                                                              initialIndex: 0,
                                                              queueAlbumKey:
                                                                  album.key,
                                                            ),
                                                ),
                                              ],
                                            ),
                                    ),
                                  ),
                                  const SliverToBoxAdapter(
                                    child: Divider(height: 1),
                                  ),
                                  if (tracks.isEmpty)
                                    SliverFillRemaining(
                                      hasScrollBody: false,
                                      child: Center(
                                        child: Text(
                                          s.albumEmpty,
                                          style: theme.textTheme.bodyMedium
                                              ?.copyWith(
                                                color: pyure.subtleText,
                                              ),
                                        ),
                                      ),
                                    )
                                  else
                                      SliverPadding(
                                        padding: EdgeInsets.fromLTRB(
                                          hPad - 4,
                                          8,
                                          hPad - 4,
                                          playback.hasTrack
                                              ? 24
                                              : 24 + bottomInset,
                                        ),
                                        sliver: SliverFixedExtentList.builder(
                                        itemExtent: showTrackArtworks ? 68 : 64,
                                        itemCount: tracks.length,
                                        itemBuilder: (context, index) {
                                          final track = tracks[index];
                                          final isActive =
                                              playback.uri == track.sourceUri;
                                          String? singlesSubtitle;
                                          if (isSinglesAlbum) {
                                            final hasDistinctAlbum =
                                                track.album.isNotEmpty &&
                                                track.album !=
                                                    MetadataFallbackResolver
                                                        .noAlbumTitle &&
                                                track.album.toLowerCase() !=
                                                    track.title.toLowerCase();
                                            singlesSubtitle = hasDistinctAlbum
                                                ? '${track.artist} • ${track.album}'
                                                : track.artist;
                                          }
                                          return TrackTile(
                                            track: track,
                                            showAlbum: false,
                                            showTrackNumber: !showTrackArtworks,
                                            subtitleOverride: singlesSubtitle,
                                            isActive: isActive,
                                            isPlaying:
                                                isActive &&
                                                playback.isPlaying,
                                            onAddToPlaylist: () =>
                                                showAddToPlaylistSheet(
                                                  context,
                                                  tracks: [track],
                                                ),
                                            onTap: () => ref
                                                .read(playerProvider.notifier)
                                                .playQueue(
                                                  tracks,
                                                  initialIndex: index,
                                                  queueAlbumKey: album.key,
                                                ),
                                          );
                                        },
                                      ),
                                    ),
                                ],
                              );
                                },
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

class _AlbumHeaderMeta extends StatelessWidget {
  const _AlbumHeaderMeta({
    required this.album,
    required this.trackCount,
    required this.onPlayAll,
    this.onAddToPlaylist,
    this.centered = false,
  });

  final Album album;
  final int trackCount;
  final VoidCallback? onPlayAll;
  final VoidCallback? onAddToPlaylist;
  final bool centered;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final displayTitle = s.albumDisplayTitle(album);
    final displayArtist = s.albumDisplayArtist(album);
    final canOpenArtist =
        album.artist.trim().isNotEmpty &&
        album.artist != MetadataFallbackResolver.variousArtists;

    return Column(
      crossAxisAlignment: centered
          ? CrossAxisAlignment.center
          : CrossAxisAlignment.start,
      children: [
        Text(
          displayTitle,
          style: theme.textTheme.headlineSmall?.copyWith(
            fontWeight: FontWeight.w700,
          ),
          textAlign: centered ? TextAlign.center : TextAlign.start,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
        ),
        const SizedBox(height: 6),
        Wrap(
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 6,
          children: [
            if (canOpenArtist)
              InkWell(
                onTap: () => Navigator.of(context).push<void>(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        ArtistDetailScreen(artistName: album.artist),
                  ),
                ),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Text(
                    displayArtist,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: theme.colorScheme.primary,
                      fontWeight: FontWeight.w600,
                      decoration: TextDecoration.underline,
                      decorationColor: theme.colorScheme.primary.withValues(
                        alpha: 0.4,
                      ),
                    ),
                  ),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Text(
                  displayArtist,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: pyure.subtleText,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            Text(
              '• ${s.trackCount(trackCount)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: pyure.subtleText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          alignment: centered ? WrapAlignment.center : WrapAlignment.start,
          children: [
            FilledButton.icon(
              onPressed: onPlayAll,
              icon: const Icon(Icons.play_arrow_rounded),
              label: Text(s.play),
            ),
            if (onAddToPlaylist != null)
              IconButton.outlined(
                tooltip: s.addAlbumToPlaylist,
                onPressed: onAddToPlaylist,
                icon: const Icon(Icons.playlist_add_rounded),
              ),
          ],
        ),
      ],
    );
  }
}
