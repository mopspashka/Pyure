import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/models/album.dart';
import '../../../core/models/search_by_mode.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../library/presentation/album_detail_screen.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/widgets/artwork_box.dart';
import '../../library/presentation/widgets/track_tile.dart';
import '../../navigation/presentation/navigation_provider.dart';
import '../../online/data/online_music_service.dart';
import '../../online/presentation/online_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlists/presentation/playlist_picker_sheet.dart';

/// Вкладка «Поиск» с переключением «Оффлайн / Онлайн» и фильтром
/// «По исполнителю / По названию» без зависимости от регистра.
class SearchTab extends ConsumerStatefulWidget {
  const SearchTab({super.key});

  @override
  ConsumerState<SearchTab> createState() => _SearchTabState();
}

class _SearchTabState extends ConsumerState<SearchTab> {
  late final TextEditingController _offlineController;
  late final TextEditingController _onlineController;
  Timer? _onlineDebounce;

  static const List<({String label, String query})> _quickTags = [
    (label: 'Популярное', query: ''),
    (label: 'Metal', query: 'metal'),
    (label: 'Rock', query: 'rock'),
    (label: 'Punk', query: 'punk'),
    (label: 'Synthwave', query: 'synthwave'),
    (label: 'Lo-Fi', query: 'lofi'),
    (label: 'Ambient', query: 'ambient'),
    (label: 'Jazz', query: 'jazz'),
    (label: 'Classical', query: 'classical'),
  ];

  @override
  void initState() {
    super.initState();
    _offlineController = TextEditingController(
      text: ref.read(searchQueryProvider),
    );
    _onlineController = TextEditingController(
      text: ref.read(onlineSearchProvider).query,
    );
  }

  @override
  void dispose() {
    _onlineDebounce?.cancel();
    _offlineController.dispose();
    _onlineController.dispose();
    super.dispose();
  }

  void _clearOfflineQuery() {
    _offlineController.clear();
    ref.read(searchQueryProvider.notifier).clear();
  }

  void _onOnlineQueryChanged(String value) {
    _onlineDebounce?.cancel();
    _onlineDebounce = Timer(const Duration(milliseconds: 450), () {
      if (mounted) {
        ref.read(onlineSearchProvider.notifier).search(value);
      }
    });
  }

  void _submitOnlineSearch([String? overrideQuery]) {
    _onlineDebounce?.cancel();
    final target = overrideQuery ?? _onlineController.text;
    if (overrideQuery != null && _onlineController.text != overrideQuery) {
      _onlineController.text = overrideQuery;
      _onlineController.selection = TextSelection.fromPosition(
        TextPosition(offset: overrideQuery.length),
      );
    }
    ref.read(onlineSearchProvider.notifier).search(target);
  }

  Future<void> _toggleSaveOnlineTrack(OnlineTrackResult item) async {
    final added = await ref
        .read(onlineLibraryProvider.notifier)
        .toggleOnlineResult(item);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            added
                ? 'Добавлено во вкладку «Онлайн»: ${item.title}'
                : 'Удалено из «Онлайн»: ${item.title}',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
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
    final scope = ref.watch(searchScopeProvider);
    final searchBy = ref.watch(searchByModeProvider);
    final playback = ref.watch(
      playerProvider.select(
        (s) => (uri: s.currentTrack?.sourceUri, isPlaying: s.isPlaying),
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
                  Row(
                    children: [
                      Text(
                        'Поиск',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const Spacer(),
                      SegmentedButton<SearchScope>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment<SearchScope>(
                            value: SearchScope.offline,
                            label: Text('Оффлайн'),
                            icon: Icon(Icons.folder_outlined, size: 17),
                          ),
                          ButtonSegment<SearchScope>(
                            value: SearchScope.online,
                            label: Text('Онлайн'),
                            icon: Icon(Icons.public_rounded, size: 17),
                          ),
                        ],
                        selected: <SearchScope>{scope},
                        onSelectionChanged: (selection) {
                          ref
                              .read(searchScopeProvider.notifier)
                              .setScope(selection.first);
                        },
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  if (scope == SearchScope.offline)
                    _OfflineSearchInput(
                      controller: _offlineController,
                      searchBy: searchBy,
                      onChanged: (value) =>
                          ref.read(searchQueryProvider.notifier).setQuery(value),
                      onClear: _clearOfflineQuery,
                    )
                  else
                    _OnlineSearchInput(
                      controller: _onlineController,
                      searchBy: searchBy,
                      onChanged: _onOnlineQueryChanged,
                      onSubmitted: () => _submitOnlineSearch(),
                      onClear: () {
                        _onlineDebounce?.cancel();
                        _onlineController.clear();
                        ref.read(onlineSearchProvider.notifier).search('');
                      },
                    ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        avatar: const Icon(
                          Icons.person_outline_rounded,
                          size: 16,
                        ),
                        label: const Text('По исполнителю'),
                        selected: searchBy == SearchByMode.artist,
                        onSelected: (_) {
                          ref
                              .read(searchByModeProvider.notifier)
                              .toggleArtist();
                          if (scope == SearchScope.online &&
                              ref.read(onlineSearchProvider).hasRequested) {
                            _submitOnlineSearch();
                          }
                        },
                      ),
                      FilterChip(
                        avatar: const Icon(Icons.title_rounded, size: 16),
                        label: const Text('По названию'),
                        selected: searchBy == SearchByMode.title,
                        onSelected: (_) {
                          ref.read(searchByModeProvider.notifier).toggleTitle();
                          if (scope == SearchScope.online &&
                              ref.read(onlineSearchProvider).hasRequested) {
                            _submitOnlineSearch();
                          }
                        },
                      ),
                    ],
                  ),
                  if (scope == SearchScope.online) ...[
                    const SizedBox(height: 8),
                    const _PlatformChipsBar(),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: scope == SearchScope.offline
                  ? _buildOfflineBody(
                      context: context,
                      theme: theme,
                      pyure: pyure,
                      isWide: isWide,
                      hPad: hPad,
                      searchBy: searchBy,
                      playback: playback,
                    )
                  : _buildOnlineBody(
                      context: context,
                      theme: theme,
                      pyure: pyure,
                      isWide: isWide,
                      hPad: hPad,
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

  Widget _buildOfflineBody({
    required BuildContext context,
    required ThemeData theme,
    required PyureThemeExtension pyure,
    required bool isWide,
    required double hPad,
    required SearchByMode searchBy,
    required ({String? uri, bool isPlaying}) playback,
  }) {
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
              'Мгновенный оффлайн-поиск',
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w600,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              'Ищите треки и альбомы по исполнителю или названию в любом регистре',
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
    final albums = ref.watch(libraryProvider.select((s) => s.albums));
    final matchingAlbums = albums
        .where((album) {
          return switch (searchBy) {
            SearchByMode.all =>
              matchesNormalizedSearch(album.title, normQuery) ||
                  matchesNormalizedSearch(album.artist, normQuery),
            SearchByMode.artist => matchesNormalizedSearch(
              album.artist,
              normQuery,
            ),
            SearchByMode.title => matchesNormalizedSearch(
              album.title,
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
      error: (err, _) => Center(child: Text('Ошибка поиска: $err')),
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
                  'Ничего не найдено по запросу «$trimmed»',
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
                            'Альбомы (${matchingAlbums.length})',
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
                                              size: 98,
                                              borderRadius: 8,
                                              iconSize: 32,
                                            ),
                                            const SizedBox(height: 6),
                                            Text(
                                              album.title,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                            Text(
                                              formatTrackCount(
                                                album.trackCount,
                                              ),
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
                            'Треки (${tracks.length})',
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
                          onAddToPlaylist: () => showAddToPlaylistSheet(
                            context,
                            tracks: [track],
                          ),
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

  Widget _buildOnlineBody({
    required BuildContext context,
    required ThemeData theme,
    required PyureThemeExtension pyure,
    required bool isWide,
    required double hPad,
    required ({String? uri, bool isPlaying}) playback,
  }) {
    final onlineSearch = ref.watch(onlineSearchProvider);
    final savedUrls = ref.watch(
      onlineLibraryProvider.select((s) => s.savedUrls),
    );

    if (!onlineSearch.hasRequested) {
      return _centeredScrollableBody(
        hPad: hPad,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 540),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                Icons.travel_explore_rounded,
                size: 48,
                color: pyure.subtleText,
              ),
              const SizedBox(height: 12),
              Text(
                'Поиск по 10 открытым музыкальным площадкам',
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 6),
              Text(
                'Archive.org, Audius, Openverse (CC), ccMixter, Funkwhale, HearThis.at, Wikimedia Commons, Radio Browser, SomaFM и iTunes (30с).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: pyure.subtleText,
                  height: 1.4,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  for (final tag in _quickTags)
                    ActionChip(
                      label: Text(tag.label),
                      onPressed: () => _submitOnlineSearch(tag.query),
                    ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    if (onlineSearch.isSearching) {
      return _centeredScrollableBody(
        hPad: hPad,
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 12),
            Text('Ищем на бесплатных площадках...'),
          ],
        ),
      );
    }

    if (onlineSearch.errorMessage != null && onlineSearch.results.isEmpty) {
      return _centeredScrollableBody(
        hPad: hPad,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              Icons.cloud_off_rounded,
              size: 46,
              color: pyure.subtleText,
            ),
            const SizedBox(height: 10),
            Text(
              onlineSearch.errorMessage!,
              style: theme.textTheme.bodyMedium,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            FilledButton.tonal(
              onPressed: () => _submitOnlineSearch(),
              child: const Text('Повторить'),
            ),
          ],
        ),
      );
    }

    final results = onlineSearch.results;
    if (results.isEmpty) {
      return _centeredScrollableBody(
        hPad: hPad,
        child: Text(
          'Ничего не найдено на выбранных площадках',
          style: theme.textTheme.titleMedium?.copyWith(
            color: pyure.subtleText,
          ),
          textAlign: TextAlign.center,
        ),
      );
    }

    final queueTracks = List<Track>.unmodifiable([
      for (final item in results) item.toLibraryTrack(),
    ]);

    return SmoothScrollArea(
      thumbVisibility: isWide,
      builder: (context, controller) {
        return CustomScrollView(
          controller: controller,
          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(hPad, 10, hPad, 24),
              sliver: SliverFixedExtentList.builder(
                itemExtent: 72,
                itemCount: results.length,
                itemBuilder: (context, i) {
                  final item = results[i];
                  final track = queueTracks[i];
                  final isActive = playback.uri == item.streamUrl;
                  final isSaved = savedUrls.contains(item.streamUrl);

                  return TrackTile(
                    track: track,
                    isActive: isActive,
                    isPlaying: isActive && playback.isPlaying,
                    subtitleOverride:
                        '${item.artist} • ${item.displaySourceLabel}',
                    onTap: () => ref
                        .read(playerProvider.notifier)
                        .playQueue(queueTracks, initialIndex: i),
                    trailing: IconButton(
                      tooltip: isSaved
                          ? 'Удалить из «Онлайн»'
                          : 'Добавить в «Онлайн»',
                      icon: Icon(
                        isSaved
                            ? Icons.check_circle_rounded
                            : Icons.add_circle_outline_rounded,
                        color: isSaved
                            ? theme.colorScheme.primary
                            : pyure.subtleText,
                        size: 22,
                      ),
                      onPressed: () => _toggleSaveOnlineTrack(item),
                    ),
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

class _OfflineSearchInput extends StatelessWidget {
  const _OfflineSearchInput({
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
    final hint = switch (searchBy) {
      SearchByMode.artist => 'Исполнитель альбома или трека...',
      SearchByMode.title => 'Название альбома или трека...',
      SearchByMode.all => 'Трек, исполнителя или альбом...',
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
                    tooltip: 'Очистить',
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

class _OnlineSearchInput extends StatelessWidget {
  const _OnlineSearchInput({
    required this.controller,
    required this.searchBy,
    required this.onChanged,
    required this.onSubmitted,
    required this.onClear,
  });

  final TextEditingController controller;
  final SearchByMode searchBy;
  final ValueChanged<String> onChanged;
  final VoidCallback onSubmitted;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final hint = switch (searchBy) {
      SearchByMode.artist => 'Исполнитель на 10 открытых площадках...',
      SearchByMode.title => 'Название трека или альбома онлайн...',
      SearchByMode.all => 'Трек, группа или радио (10 площадок)...',
    };
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: controller,
      builder: (context, value, _) {
        return TextField(
          controller: controller,
          onChanged: onChanged,
          onSubmitted: (_) => onSubmitted(),
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: hint,
            prefixIcon: const Icon(Icons.public_rounded),
            suffixIcon: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (value.text.isNotEmpty)
                  IconButton(
                    tooltip: 'Очистить',
                    icon: const Icon(Icons.close_rounded),
                    onPressed: onClear,
                  ),
                IconButton(
                  tooltip: 'Найти онлайн',
                  icon: const Icon(Icons.search_rounded),
                  onPressed: onSubmitted,
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PlatformChipsBar extends ConsumerWidget {
  const _PlatformChipsBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final selectedPlatform = ref.watch(
      onlineSearchProvider.select((s) => s.selectedPlatform),
    );

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final platform in OnlineMusicPlatform.values) ...[
            ChoiceChip(
              label: Text(platform.labelRu),
              selected: selectedPlatform == platform,
              onSelected: (_) =>
                  ref.read(onlineSearchProvider.notifier).setPlatform(platform),
            ),
            if (platform != OnlineMusicPlatform.values.last)
              const SizedBox(width: 8),
          ],
        ],
      ),
    );
  }
}
