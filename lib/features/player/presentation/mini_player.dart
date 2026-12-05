import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../library/presentation/widgets/artwork_box.dart';
import 'now_playing_sheet.dart';
import 'player_provider.dart';
import 'sleep_timer_sheet.dart';

/// Закреплённый мини-плеер внизу экрана с градиентом в тон обложки и быстрым управлением.
class MiniPlayerBar extends ConsumerWidget {
  const MiniPlayerBar({required this.isWide, super.key});

  final bool isWide;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final snap = ref.watch(
      playerProvider.select(
        (s) => (
          track: s.currentTrack,
          isPlaying: s.isPlaying,
          isLoading: s.isLoadingTrack,
          volume: s.volume,
          ambientColor: s.ambientColor,
          hasSleepTimer: s.hasSleepTimer,
          sleepEndsAt: s.sleepTimerEndsAt,
          sleepAfterTrack: s.sleepAfterCurrentTrack,
        ),
      ),
    );
    final track = snap.track;

    final glowColor =
        snap.ambientColor?.withValues(alpha: 0.22) ?? pyure.playerGlowColor;

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        const _MiniPlayerProgressBar(),
        InkWell(
          onTap: track == null
              ? null
              : () => showPyureNowPlayingSheet(context),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 350),
            height: 70,
            padding: EdgeInsets.symmetric(horizontal: isWide ? 20 : 12),
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.centerLeft,
                end: Alignment.centerRight,
                colors: [
                  pyure.miniPlayerSurface,
                  Color.alphaBlend(glowColor, pyure.miniPlayerSurface),
                ],
              ),
            ),
            child: Row(
              children: [
                ArtworkBox(
                  artworkPath: track?.artworkPath,
                  size: 46,
                  borderRadius: 10,
                  iconSize: 22,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        track?.title ?? s.nothingPlaying,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        track?.artist ?? s.pickTrackHint,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pyure.subtleText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                if (snap.hasSleepTimer) ...[
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(10),
                      onTap: () => showSleepTimerSheet(context),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 3,
                        ),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primary.withValues(
                            alpha: 0.14,
                          ),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.bedtime_rounded,
                              size: 13,
                              color: theme.colorScheme.primary,
                            ),
                            const SizedBox(width: 4),
                            SleepTimerCountdownText(
                              endsAt: snap.sleepEndsAt,
                              afterTrack: snap.sleepAfterTrack,
                              compact: true,
                              style: theme.textTheme.labelSmall?.copyWith(
                                color: theme.colorScheme.primary,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ],
                if (isWide && track != null) ...[
                  Icon(
                    snap.volume == 0
                        ? Icons.volume_off_rounded
                        : Icons.volume_up_rounded,
                    size: 18,
                    color: pyure.subtleText,
                  ),
                  SizedBox(
                    width: 110,
                    child: SliderTheme(
                      data: SliderTheme.of(context).copyWith(
                        trackHeight: 2.5,
                        thumbShape: const RoundSliderThumbShape(
                          enabledThumbRadius: 5,
                        ),
                        overlayShape: const RoundSliderOverlayShape(
                          overlayRadius: 12,
                        ),
                      ),
                      child: Slider(
                        value: snap.volume,
                        onChanged: (v) =>
                            ref.read(playerProvider.notifier).setVolume(v),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                if (isWide)
                  IconButton(
                    tooltip: s.previousTrack,
                    onPressed: track == null
                        ? null
                        : () => ref.read(playerProvider.notifier).previous(),
                    icon: const Icon(Icons.skip_previous_rounded),
                  ),
                IconButton.filledTonal(
                  tooltip: snap.isPlaying ? s.pauseTooltip : s.playTooltip,
                  onPressed: track == null
                      ? null
                      : () =>
                            ref.read(playerProvider.notifier).togglePlayPause(),
                  icon: snap.isLoading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          snap.isPlaying
                              ? Icons.pause_rounded
                              : Icons.play_arrow_rounded,
                        ),
                ),
                IconButton(
                  tooltip: s.nextTrack,
                  onPressed: track == null
                      ? null
                      : () => ref.read(playerProvider.notifier).next(),
                  icon: const Icon(Icons.skip_next_rounded),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _MiniPlayerProgressBar extends ConsumerWidget {
  const _MiniPlayerProgressBar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final progress = ref.watch(
      playerProvider.select(
        (s) => s.hasTrack ? s.progressFraction : 0.0,
      ),
    );

    return RepaintBoundary(
      child: LinearProgressIndicator(
        value: progress,
        minHeight: 2.5,
        backgroundColor: theme.colorScheme.surfaceContainerHighest,
        valueColor: AlwaysStoppedAnimation<Color>(theme.colorScheme.primary),
      ),
    );
  }
}
