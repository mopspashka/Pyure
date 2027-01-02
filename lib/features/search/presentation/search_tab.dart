import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/album.dart';
import '../../../core/models/search_by_mode.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../library/presentation/album_detail_screen.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/widgets/artwork_box.dart';
import '../../library/presentation/widgets/track_tile.dart';
import '../../navigation/presentation/navigation_provider.dart';
import '../../player/presentation/player_provider.dart';

/// Вкладка «Поиск» по локальной библиотеке с фильтром
/// «По исполнителю / По названию / По альбому» без зависимости от регистра.
class SearchTab extends ConsumerStatefulWidget {
  const SearchTab({super.key});

  @override
  ConsumerState<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends ConsumerState<SearchTab> {
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: ref.read(searchQueryProvider),
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _clearQuery() {
    _controller.clear();
    ref.read(searchQueryProvider.notifier).clear();
  }

  void _openAlbum(Album album) {
    Navigator.of(context).push<void>(
      MaterialPageRoute<void>(
        builder: (_) => AlbumDetailScreen(album: album),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final searchBy = ref.watch(searchByModeProvider);
    final playback = ref.watch(
      playerProvider.select(
        (st) => (uri: st.currentTrack?.sourceUri, isPlaying: st.isPlaying),
      ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final hPad = isWide ? 28.0 : 16.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, isWide ? 24 : 16, hPad, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    s.searchTitle,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 12),
                  _SearchInput(
                    controller: _controller,
                    searchBy: searchBy,
                    onChanged: (value) =>
                        ref.read(searchQueryProvider.notifier).setQuery(value),
                    onClear: _clearQuery,
                  ),
                  const SizedBox(height: 10),
                  Row(
                    children: [
                      Expanded(
                        child: _SearchFilterButton(
                          icon: Icons.person_outline_rounded,
                          label: s.searchByArtist,
                          selected: searchBy == SearchByMode.artist,
                          onTap: () => ref
                              .read(searchByModeProvider.notifier)
                              .toggleArtist(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _SearchFilterButton(
                          icon: Icons.title_rounded,
                          label: s.searchByTitle,
                          selected: searchBy == SearchByMode.title,
                          onTap: () => ref
                              .read(searchByModeProvider.notifier)
                              .toggleTitle(),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: _SearchFilterButton(
                          icon: Icons.album_outlined,
                          label: s.searchByAlbum,
                          selected: searchBy == SearchByMode.album,
                          onTap: () => ref
                              .read(searchByModeProvider.notifier)
                              .toggleAlbum(),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: _buildBody(
                context: context,
                theme: theme,
                pyure: pyure,
                isWide: isWide,
                hPad: hPad,
                searchBy: searchBy,
                playback: playback,
              ),
            ),
          ],
        );
      },
    );
  }

  Widget _centeredScrollableBody({
    required double hPad,
    required Widget child,
  }) {
    return LayoutBuilder(
      builder: (context, constraints) {
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: hPad, vertical: 16),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              minHeight: (constraints.maxHeight - 32).clamp(
                0.0,
                double.infinity,
              ),
            ),
            child: Center(child: child),
          ),
        );
      },
    );
  }

  Widget _buildBody({
    required BuildContext context,
    required ThemeData theme,
    required PyureThemeExtension pyure,
    required bool isWide,
    required double hPad,
    required SearchByMode searchBy,
    required ({String? uri, bool isPlaying}) playback,
  }) {
    final s = AppStrings.of(context);
    final query = ref.watch(searchQueryProvider);
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return _centeredScrollableBody(
        hPad: hPad,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.manage_search_rounded,
              size: 48,
              color: pyure.subtleText,
            ),
            const SizedBox(height: 12),
            Text(
              s.offlineSearchEmptyTitle,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              s.offlineSearchEmptySubtitle,
              style: theme.textTheme.bodyMedium?.copyWith(
                color: pyure.subtleText,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      );
    }

    final normQuery = normalizeSearchText(trimmed);
    final albums = ref.watch(libraryProvider.select((st) => st.albums));
    final matchingAlbums = albums
        .where((album) {
          final displayTitle = s.albumDisplayTitle(album);
          final displayArtist = s.albumDisplayArtist(album);
          return switch (searchBy) {
            SearchByMode.all =>
              matchesNormalizedSearch(displayTitle, normQuery) ||
                  matchesNormalizedSearch(displayArtist, normQuery),
            SearchByMode.artist => matchesNormalizedSearch(
              displayArtist,
              normQuery,
            ),
            SearchByMode.title => false,
            SearchByMode.album => matchesNormalizedSearch(
              displayTitle,
              normQuery,
            ),
          };
        })
        .toList(growable: false);

    final searchTracksAsync = ref.watch(
      searchResultsProvider((query: trimmed, by: searchBy)),
    );

    return searchTracksAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (err, _) => Center(child: Text(s.searchError(err))),
      data: (tracks) {
        if (matchingAlbums.isEmpty && tracks.isEmpty) {
          return _centeredScrollableBody(
            hPad: hPad,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.search_off_rounded,
                  size: 46,
                  color: pyure.subtleText,
                ),
                const SizedBox(height: 10),
                Text(
                  s.nothingFoundForQuery(trimmed),
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                  textAlign: TextAlign.center,
                ),
              ],
            ),
          );
        }

        return SmoothScrollArea(
          thumbVisibility: isWide,
          builder: (context, controller) {
            return CustomScrollView(
              controller: controller,
              scrollCacheExtent: const ScrollCacheExtent.pixels(600),
              slivers: [
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 12, hPad, 0),
                  sliver: SliverToBoxAdapter(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (matchingAlbums.isNotEmpty) ...[
                          Text(
                            s.albumsCountHeader(matchingAlbums.length),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: pyure.subtleText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 10),
                          SizedBox(
                            height: 168,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              itemCount: matchingAlbums.length,
                              separatorBuilder: (_, _) =>
                                  const SizedBox(width: 12),
                              itemBuilder: (context, index) {
                                final album = matchingAlbums[index];
                                return SizedBox(
                                  width: 126,
                                  child: Card(
                                    clipBehavior: Clip.antiAlias,
                                    child: InkWell(
                                      onTap: () => _openAlbum(album),
                                      child: Padding(
                                        padding: const EdgeInsets.all(8),
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            ArtworkBox(
                                              artworkPath: album.artworkPath,
                                              collagePaths:
                                                  album.collageArtworkPaths,
                                              size: 98,
                                              borderRadius: 0,
                                              iconSize: 32,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              s.albumDisplayTitle(album),
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              s.trackCount(album.trackCount),
                                              style: theme.textTheme.labelSmall
                                                  ?.copyWith(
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
                              },
                            ),
                          ),
                          const SizedBox(height: 18),
                        ],
                        if (tracks.isNotEmpty) ...[
                          Text(
                            s.tracksCountHeader(tracks.length),
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: pyure.subtleText,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ),
                  ),
                ),
                if (tracks.isNotEmpty)
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(hPad, 0, hPad, 24),
                    sliver: SliverFixedExtentList.builder(
                      itemExtent: 68,
                      itemCount: tracks.length,
                      itemBuilder: (context, i) {
                        final track = tracks[i];
                        final isActive = playback.uri == track.sourceUri;
                        return TrackTile(
                          track: track,
                          isActive: isActive,
                          isPlaying: isActive && playback.isPlaying,
                          onTap: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(tracks, initialIndex: i),
                        );
                      },
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

class _SearchFilterButton extends StatelessWidget {
  const _SearchFilterButton({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final fg = selected
        ? theme.colorScheme.onPrimaryContainer
        : theme.colorScheme.onSurface;

    return Material(
      color: selected
          ? theme.colorScheme.primaryContainer
          : theme.colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
        side: BorderSide(
          color: selected ? theme.colorScheme.primary : pyure.cardBorder,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 36,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(icon, size: 15, color: fg),
                    const SizedBox(width: 5),
                    Text(
                      label,
                      maxLines: 1,
                      softWrap: false,
                      style: theme.textTheme.labelMedium?.copyWith(
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: fg,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchInput extends StatelessWidget {
  const _SearchInput({
    required this.controller,
    required this.searchBy,
    required this.onChanged,
    required this.onClear,
  });

  final TextEditingController controller;
  final SearchByMode searchBy;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final hint = switch (searchBy) {
      SearchByMode.artist => s.offlineHintArtist,
      SearchByMode.title => s.offlineHintTitle,
      SearchByMode.album => s.offlineHintAlbum,
      SearchByMode.all => s.offlineHintAll,
    };
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: value.text.isNotEmpty
                ? IconButton(
                    tooltip: s.clear,
                    icon: const Icon(Icons.close_rounded),
                    onPressed: onClear,
                  )
                : null,
          ),
        );
      },
    );
  }
}
