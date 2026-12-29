import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/track_sort_order.dart';
import '../../../core/widgets/alphabet_scrollbar.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../player/presentation/player_provider.dart';
import 'library_provider.dart';
import 'widgets/track_tile.dart';

/// Вкладка «Треки»: полный список с сортировкой и запуском очереди.
class TracksTab extends ConsumerWidget {
  const TracksTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final lib = ref.watch(
      libraryProvider.select(
        (s) => (
          tracks: s.tracks,
          sortOrder: s.sortOrder,
          isScanning: s.isScanning,
          selectedFolder: s.selectedFolder,
        ),
      ),
    );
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
                  Text(
                    s.tracksTitle,
                    style: theme.textTheme.headlineSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (lib.tracks.isNotEmpty) ...[
                    const SizedBox(height: 2),
                    Text(
                      s.trackCount(lib.tracks.length),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: pyure.subtleText,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                  const SizedBox(height: 12),
                  Column(
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: _TrackSortButton(
                              label: s.trackSortLabel(TrackSortOrder.artist),
                              selected: lib.sortOrder == TrackSortOrder.artist,
                              onTap: () => ref
                                  .read(libraryProvider.notifier)
                                  .setSortOrder(TrackSortOrder.artist),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _TrackSortButton(
                              label: s.trackSortLabel(TrackSortOrder.title),
                              selected: lib.sortOrder == TrackSortOrder.title,
                              onTap: () => ref
                                  .read(libraryProvider.notifier)
                                  .setSortOrder(TrackSortOrder.title),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          Expanded(
                            child: _TrackSortButton(
                              label: s.trackSortLabel(TrackSortOrder.album),
                              selected: lib.sortOrder == TrackSortOrder.album,
                              onTap: () => ref
                                  .read(libraryProvider.notifier)
                                  .setSortOrder(TrackSortOrder.album),
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: _TrackSortButton(
                              label: s.trackSortLabel(TrackSortOrder.addedAt),
                              selected: lib.sortOrder == TrackSortOrder.addedAt,
                              onTap: () => ref
                                  .read(libraryProvider.notifier)
                                  .setSortOrder(TrackSortOrder.addedAt),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  if (lib.isScanning) ...[
                    const SizedBox(height: 12),
                    const _TracksScanProgressBar(),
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
                              Icons.queue_music_rounded,
                              size: 48,
                              color: pyure.subtleText,
                            ),
                            const SizedBox(height: 12),
                            Text(
                              s.noIndexedTracks,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Text(
                              s.pickFolderAndRescanHint,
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
                      initialScrollOffset: ref
                          .read(appPreferencesProvider)
                          .getScrollOffset('tracks'),
                      onScrollOffsetChanged: (offset) => ref
                          .read(appPreferencesProvider)
                          .setScrollOffset('tracks', offset),
                      builder: (context, controller) {
                        final showAlpha =
                            lib.tracks.length >= 12 &&
                            lib.sortOrder != TrackSortOrder.addedAt;
                        final alphaEntries = showAlpha
                            ? buildAlphabetIndex([
                                for (final t in lib.tracks)
                                  switch (lib.sortOrder) {
                                    TrackSortOrder.artist => t.artist,
                                    TrackSortOrder.album => t.album,
                                    _ => t.title,
                                  },
                              ])
                            : const <({String letter, int itemIndex})>[];
                        final rightPad = alphaEntries.length >= 3
                            ? hPad + 36
                            : hPad - 4;

                        return Stack(
                          children: [
                            ListView.builder(
                              key: const PageStorageKey<String>(
                                'tracks_scroll',
                              ),
                              controller: controller,
                              scrollCacheExtent: const ScrollCacheExtent.pixels(
                                600,
                              ),
                              padding: EdgeInsets.fromLTRB(
                                hPad - 4,
                                8,
                                rightPad,
                                20,
                              ),
                              itemExtent: 68,
                              itemCount: lib.tracks.length,
                              itemBuilder: (context, index) {
                                final track = lib.tracks[index];
                                final isActive =
                                    playback.uri == track.sourceUri;
                                return TrackTile(
                                  track: track,
                                  isActive: isActive,
                                  isPlaying: isActive && playback.isPlaying,
                                  onTap: () => ref
                                      .read(playerProvider.notifier)
                                      .playQueue(
                                        lib.tracks,
                                        initialIndex: index,
                                      ),
                                );
                              },
                            ),
                            if (alphaEntries.length >= 3)
                              AlphabetScrollbar(
                                entries: alphaEntries,
                                onJumpToIndex: (idx) {
                                  if (!controller.hasClients) return;
                                  final target = (idx * 68.0).clamp(
                                    0.0,
                                    controller.position.maxScrollExtent,
                                  );
                                  controller.jumpTo(target);
                                },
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

class _TrackSortButton extends StatelessWidget {
  const _TrackSortButton({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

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
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  softWrap: false,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: selected
                        ? theme.colorScheme.onPrimaryContainer
                        : theme.colorScheme.onSurface,
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TracksScanProgressBar extends ConsumerWidget {
  const _TracksScanProgressBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final fraction = ref.watch(libraryProvider.select((s) => s.scanFraction));
    return LinearProgressIndicator(value: fraction);
  }
}
