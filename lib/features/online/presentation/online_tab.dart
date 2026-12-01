import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../library/presentation/widgets/track_tile.dart';
import '../../navigation/presentation/navigation_provider.dart';
import '../../player/presentation/player_provider.dart';
import '../../playlists/presentation/playlist_picker_sheet.dart';
import 'online_provider.dart';

/// Вкладка «Онлайн»: сохранённые треки с бесплатных открытых площадок.
class OnlineTab extends ConsumerStatefulWidget {
  const OnlineTab({super.key});

  @override
  ConsumerState<OnlineTab> createState() => _OnlineTabState();
}

class _OnlineTabState extends ConsumerState<OnlineTab> {
  final TextEditingController _filterController = TextEditingController();
  String _filter = '';

  @override
  void dispose() {
    _filterController.dispose();
    super.dispose();
  }

  Future<void> _removeTrack(Track track) async {
    await ref.read(onlineLibraryProvider.notifier).removeTrack(track.sourceUri);
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Удалено из «Онлайн»: ${track.title}'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final onlineState = ref.watch(onlineLibraryProvider);
    final playback = ref.watch(
      playerProvider.select(
        (s) => (uri: s.currentTrack?.sourceUri, isPlaying: s.isPlaying),
      ),
    );

    final normQuery = normalizeSearchText(_filter);
    final tracks = normQuery.isEmpty
        ? onlineState.tracks
        : onlineState.tracks
              .where(
                (t) =>
                    matchesNormalizedSearch(t.title, normQuery) ||
                    matchesNormalizedSearch(t.artist, normQuery) ||
                    matchesNormalizedSearch(t.parentFolderName, normQuery),
              )
              .toList(growable: false);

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
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Онлайн',
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              onlineState.tracks.isEmpty
                                  ? 'Добавленные онлайн-треки'
                                  : formatTrackCount(onlineState.tracks.length),
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: pyure.subtleText,
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (tracks.isNotEmpty) ...[
                        FilledButton.icon(
                          onPressed: () => ref
                              .read(playerProvider.notifier)
                              .playQueue(tracks, initialIndex: 0),
                          icon: const Icon(Icons.play_arrow_rounded, size: 18),
                          label: const Text('Слушать'),
                        ),
                        const SizedBox(width: 8),
                      ],
                      FilledButton.tonalIcon(
                        onPressed: () => ref
                            .read(navigationProvider.notifier)
                            .openOnlineSearch(),
                        icon: const Icon(Icons.search_rounded, size: 18),
                        label: const Text('Найти треки'),
                      ),
                    ],
                  ),
                  if (onlineState.tracks.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _filterController,
                      onChanged: (v) => setState(() => _filter = v),
                      decoration: InputDecoration(
                        hintText: 'Фильтр по добавленным трекам...',
                        prefixIcon: const Icon(Icons.filter_list_rounded),
                        suffixIcon: _filter.isNotEmpty
                            ? IconButton(
                                tooltip: 'Очистить',
                                icon: const Icon(Icons.close_rounded),
                                onPressed: () {
                                  _filterController.clear();
                                  setState(() => _filter = '');
                                },
                              )
                            : null,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: onlineState.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : onlineState.tracks.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.cloud_queue_rounded,
                                size: 52,
                                color: pyure.subtleText,
                              ),
                              const SizedBox(height: 14),
                              Text(
                                'Онлайн-библиотека пока пуста',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Ищите музыку на 10 открытых площадках (Archive.org, Audius, Openverse CC, ccMixter, Funkwhale, HearThis.at, Wikimedia, Радио, SomaFM, iTunes) — добавленные треки появятся здесь.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: pyure.subtleText,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 18),
                              FilledButton.icon(
                                onPressed: () => ref
                                    .read(navigationProvider.notifier)
                                    .openOnlineSearch(),
                                icon: const Icon(Icons.search_rounded),
                                label: const Text('Перейти к онлайн-поиску'),
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : tracks.isEmpty
                  ? Center(
                      child: Text(
                        'Ничего не найдено в «Онлайн» по запросу «$_filter»',
                        style: theme.textTheme.bodyMedium?.copyWith(
                          color: pyure.subtleText,
                        ),
                        textAlign: TextAlign.center,
                      ),
                    )
                  : SmoothScrollArea(
                      thumbVisibility: isWide,
                      builder: (context, controller) {
                        return CustomScrollView(
                          controller: controller,
                          scrollCacheExtent: const ScrollCacheExtent.pixels(600),
                          slivers: [
                            SliverPadding(
                              padding: EdgeInsets.fromLTRB(
                                hPad,
                                8,
                                hPad,
                                24,
                              ),
                              sliver: SliverFixedExtentList.builder(
                                itemExtent: 70,
                                itemCount: tracks.length,
                                itemBuilder: (context, index) {
                                  final track = tracks[index];
                                  final isActive =
                                      playback.uri == track.sourceUri;
                                  return TrackTile(
                                    track: track,
                                    isActive: isActive,
                                    isPlaying: isActive && playback.isPlaying,
                                    onAddToPlaylist: () =>
                                        showAddToPlaylistSheet(
                                          context,
                                          tracks: [track],
                                        ),
                                    subtitleOverride:
                                        '${track.artist} • ${track.parentFolderName}',
                                    onTap: () => ref
                                        .read(playerProvider.notifier)
                                        .playQueue(tracks, initialIndex: index),
                                    trailing: IconButton(
                                      tooltip: 'Удалить из «Онлайн»',
                                      icon: const Icon(
                                        Icons.delete_outline_rounded,
                                        size: 20,
                                      ),
                                      onPressed: () => _removeTrack(track),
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
          ],
        );
      },
    );
  }
}
