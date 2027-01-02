import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/models/album.dart';
import '../../../core/preferences/app_preferences.dart';
import '../../../core/utils/audio_formats.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/backdrop_photo_background.dart';
import '../../library/data/metadata_fallback_resolver.dart';
import '../../library/presentation/album_detail_screen.dart';
import '../../library/presentation/artist_detail_screen.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/widgets/artwork_box.dart';
import '../domain/playback_models.dart';
import 'equalizer_sheet.dart';
import 'player_provider.dart';
import 'sleep_timer_sheet.dart';

bool _isNowPlayingSheetOpen = false;

/// `true`, если полноэкранный плеер уже открыт.
bool get isPyureNowPlayingSheetOpen => _isNowPlayingSheetOpen;

/// Открывает раскрывающийся полноэкранный плеер (без дублирования экранов).
Future<void> showPyureNowPlayingSheet(BuildContext context) {
  if (_isNowPlayingSheetOpen) {
    return Future<void>.value();
  }
  _isNowPlayingSheetOpen = true;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: double.infinity),
    backgroundColor: Colors.transparent,
    builder: (_) => const NowPlayingSheet(),
  ).whenComplete(() {
    _isNowPlayingSheetOpen = false;
  });
}

/// Полноэкранный плеер с фоновой фотографией и управлением воспроизведением.
class NowPlayingSheet extends ConsumerWidget {
  const NowPlayingSheet({super.key});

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
          duration: s.duration,
          audioQuality: s.audioQuality,
          volume: s.volume,
          repeatMode: s.repeatMode,
          equalizer: s.equalizer,
          sleepEndsAt: s.sleepTimerEndsAt,
          sleepAfterTrack: s.sleepAfterCurrentTrack,
          hasSleepTimer: s.hasSleepTimer,
          errorMessage: s.errorMessage,
        ),
      ),
    );
    final track = snap.track;

    if (track == null) {
      return const SizedBox.shrink();
    }

    return CallbackShortcuts(
      bindings: <ShortcutActivator, VoidCallback>{
        const SingleActivator(LogicalKeyboardKey.escape): () =>
            Navigator.of(context).maybePop(),
      },
      child: Focus(
        autofocus: true,
        child: DecoratedBox(
          decoration: BoxDecoration(color: theme.scaffoldBackgroundColor),
          child: Stack(
              fit: StackFit.expand,
              children: [
                const BackdropPhotoBackground(
                  topScrimAlpha: 0.52,
                  middleScrimAlpha: 0.72,
                  bottomScrimAlpha: 0.86,
                ),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final isWide = constraints.maxWidth >= 720;
                    final isCompactHeight = constraints.maxHeight < 660;
                    final bottomInset = MediaQuery.viewPaddingOf(context).bottom;
                    final artSize = isCompactHeight
                        ? (constraints.maxHeight * 0.28).clamp(110.0, 180.0)
                        : (constraints.maxHeight * 0.34).clamp(160.0, 320.0);

                    return Center(
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(maxWidth: 520),
                        child: SingleChildScrollView(
                          padding: EdgeInsets.fromLTRB(
                            isWide ? 32 : 24,
                            12,
                            isWide ? 32 : 24,
                            28 + bottomInset,
                          ),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                                Container(
                                  width: 40,
                                  height: 3,
                                  color: pyure.subtleText.withValues(
                                    alpha: 0.45,
                                  ),
                                ),
                              const SizedBox(height: 12),
                              SizedBox(
                                width: double.infinity,
                                child: Stack(
                                  alignment: Alignment.center,
                                  children: [
                                    Align(
                                      alignment: Alignment.centerLeft,
                                      child: IconButton(
                                        tooltip: s.collapse,
                                        onPressed: () =>
                                            Navigator.of(context).pop(),
                                        icon: const Icon(
                                          Icons.keyboard_arrow_down_rounded,
                                        ),
                                      ),
                                    ),
                                    Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 96,
                                      ),
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            s.nowPlayingHeader,
                                            textAlign: TextAlign.center,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.labelSmall
                                                ?.copyWith(
                                                  color: pyure.subtleText,
                                                  letterSpacing: 1.1,
                                                ),
                                          ),
                                          Text(
                                            track.album,
                                            textAlign: TextAlign.center,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w600,
                                                ),
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                          ),
                                        ],
                                      ),
                                    ),
                                    Align(
                                      alignment: Alignment.centerRight,
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: s.equalizer,
                                            onPressed: () =>
                                                showEqualizerSheet(context),
                                            icon: Icon(
                                              Icons.equalizer_rounded,
                                              color: snap.equalizer.isActive
                                                  ? theme.colorScheme.primary
                                                  : null,
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: s.sleepTimer,
                                            onPressed: () =>
                                                showSleepTimerSheet(context),
                                            icon: Icon(
                                              snap.hasSleepTimer
                                                  ? Icons.bedtime_rounded
                                                  : Icons.bedtime_outlined,
                                              color: snap.hasSleepTimer
                                                  ? theme.colorScheme.primary
                                                  : null,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                                if (snap.hasSleepTimer ||
                                    snap.equalizer.isActive) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    alignment: WrapAlignment.center,
                                    children: [
                                      if (snap.hasSleepTimer)
                                        InkWell(
                                          onTap: () =>
                                              showSleepTimerSheet(context),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            color: theme.colorScheme.primary
                                                .withValues(alpha: 0.14),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.bedtime_rounded,
                                                  size: 13,
                                                  color: theme
                                                      .colorScheme.primary,
                                                ),
                                                const SizedBox(width: 6),
                                                SleepTimerCountdownText(
                                                  endsAt: snap.sleepEndsAt,
                                                  afterTrack:
                                                      snap.sleepAfterTrack,
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                        color: theme
                                                            .colorScheme
                                                            .primary,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      if (snap.equalizer.isActive)
                                        InkWell(
                                          onTap: () =>
                                              showEqualizerSheet(context),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 10,
                                              vertical: 4,
                                            ),
                                            color: theme.colorScheme.primary
                                                .withValues(alpha: 0.14),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  Icons.equalizer_rounded,
                                                  size: 13,
                                                  color: theme
                                                      .colorScheme.primary,
                                                ),
                                                const SizedBox(width: 6),
                                                Text(
                                                  'EQ · ${s.equalizerPresetLabel(snap.equalizer.preset)}',
                                                  style: theme
                                                      .textTheme.labelSmall
                                                      ?.copyWith(
                                                        color: theme
                                                            .colorScheme
                                                            .primary,
                                                        fontWeight:
                                                            FontWeight.w600,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              const SizedBox(height: 20),
                              Tooltip(
                                message: s.viewArtworkFullscreen,
                                child: GestureDetector(
                                  onTap:
                                      (track.artworkPath != null &&
                                          track.artworkPath!.isNotEmpty)
                                      ? () => showFullscreenArtwork(
                                          context,
                                          artworkPath: track.artworkPath!,
                                          title: track.album.isNotEmpty
                                              ? track.album
                                              : track.title,
                                        )
                                      : null,
                                  child: DecoratedBox(
                                    decoration: BoxDecoration(
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withValues(
                                            alpha: 0.65,
                                          ),
                                          blurRadius: 32,
                                          spreadRadius: 2,
                                          offset: const Offset(0, 12),
                                        ),
                                      ],
                                    ),
                                    child: ArtworkBox(
                                      artworkPath: track.artworkPath,
                                      size: artSize,
                                      borderRadius: 0,
                                      iconSize: 72,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(height: 26),
                              Text(
                                track.title,
                                style: theme.textTheme.headlineSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                              ),
                              const SizedBox(height: 6),
                              InkWell(
                                onTap:
                                    (!isRemoteHttpSource(track.sourceUri) &&
                                        track.artist.trim().isNotEmpty)
                                    ? () {
                                        final navigator = Navigator.of(context);
                                        navigator.popUntil(
                                          (route) => route.isFirst,
                                        );
                                        navigator.push<void>(
                                          MaterialPageRoute<void>(
                                            builder: (_) => ArtistDetailScreen(
                                              artistName: track.artist,
                                            ),
                                          ),
                                        );
                                      }
                                    : null,
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 8,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    track.artist,
                                    style: theme.textTheme.titleMedium
                                        ?.copyWith(
                                          color: pyure.subtleText,
                                          decoration:
                                              !isRemoteHttpSource(
                                                track.sourceUri,
                                              )
                                              ? TextDecoration.underline
                                              : null,
                                          decorationColor: pyure.subtleText
                                              .withValues(alpha: 0.45),
                                        ),
                                    textAlign: TextAlign.center,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ),
                              Builder(
                                builder: (context) {
                                  final qualityLabel =
                                      (snap.audioQuality ??
                                              const AudioQualityInfo())
                                          .formatSummary(track, snap.duration);
                                  if (qualityLabel.isEmpty) {
                                    return const SizedBox.shrink();
                                  }
                                  return Padding(
                                    padding: const EdgeInsets.only(top: 6),
                                    child: Text(
                                      qualityLabel,
                                      style: theme.textTheme.labelSmall
                                          ?.copyWith(
                                            color: pyure.subtleText.withValues(
                                              alpha: 0.85,
                                            ),
                                            letterSpacing: 0.5,
                                            fontWeight: FontWeight.w500,
                                          ),
                                      textAlign: TextAlign.center,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  );
                                },
                              ),
                              if (snap.errorMessage != null) ...[
                                const SizedBox(height: 10),
                                Text(
                                  snap.errorMessage!,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.error,
                                  ),
                                  textAlign: TextAlign.center,
                                ),
                              ],
                              const SizedBox(height: 20),
                              const _SeekSliderSection(),
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceEvenly,
                                children: [
                                    IconButton(
                                      tooltip: s.goToAlbum,
                                      onPressed: () {
                                        final libState = ref.read(
                                          libraryProvider,
                                        );
                                        final albums = libState.albums;
                                        Album? targetAlbum;
                                        for (final item in albums) {
                                          if (item.key == track.albumKey) {
                                            targetAlbum = item;
                                            break;
                                          }
                                        }
                                        if (targetAlbum == null) {
                                          final sameAlbumCount = libState.tracks
                                              .where(
                                                (t) =>
                                                    t.albumKey == track.albumKey,
                                              )
                                              .length;
                                          if (sameAlbumCount == 1) {
                                            for (final item in albums) {
                                              if (item.key ==
                                                  MetadataFallbackResolver
                                                      .singlesAlbumKey) {
                                                targetAlbum = item;
                                                break;
                                              }
                                            }
                                          }
                                        }
                                        final resolvedAlbum =
                                            targetAlbum ??
                                            Album(
                                              key: track.albumKey,
                                              title: track.album,
                                              artist: track.artist,
                                              trackCount: 1,
                                              folderUri: track.folderUri,
                                              artworkPath: track.artworkPath,
                                            );
                                        final navigator = Navigator.of(context);
                                        navigator.popUntil(
                                          (route) => route.isFirst,
                                        );
                                        navigator.push<void>(
                                          MaterialPageRoute<void>(
                                            builder: (_) => AlbumDetailScreen(
                                              album: resolvedAlbum,
                                            ),
                                          ),
                                        );
                                      },
                                      iconSize: 26,
                                      icon: const Icon(
                                        Icons.album_rounded,
                                        color: Colors.white,
                                      ),
                                    ),
                                  IconButton(
                                    tooltip: s.previousTrack,
                                    iconSize: 34,
                                    color: Colors.white,
                                    onPressed: () => ref
                                        .read(playerProvider.notifier)
                                        .previous(),
                                    icon: const Icon(
                                      Icons.skip_previous_rounded,
                                    ),
                                  ),
                                  SizedBox(
                                    width: 68,
                                    height: 68,
                                    child: IconButton(
                                      tooltip: snap.isPlaying
                                          ? s.pauseTooltip
                                          : s.playTooltip,
                                      iconSize: 44,
                                      color: Colors.white,
                                      onPressed: () => ref
                                          .read(playerProvider.notifier)
                                          .togglePlayPause(),
                                      icon: snap.isLoading
                                          ? const SizedBox(
                                              width: 28,
                                              height: 28,
                                              child: CircularProgressIndicator(
                                                strokeWidth: 2.5,
                                                color: Colors.white,
                                              ),
                                            )
                                          : Icon(
                                              snap.isPlaying
                                                  ? Icons.pause_rounded
                                                  : Icons.play_arrow_rounded,
                                              color: Colors.white,
                                            ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: s.nextTrack,
                                    iconSize: 34,
                                    color: Colors.white,
                                    onPressed: () => ref
                                        .read(playerProvider.notifier)
                                        .next(),
                                    icon: const Icon(Icons.skip_next_rounded),
                                  ),
                                  IconButton(
                                    tooltip: s.repeatModeLabel(snap.repeatMode),
                                    onPressed: () => ref
                                        .read(playerProvider.notifier)
                                        .cycleRepeatMode(),
                                    icon: Icon(
                                      snap.repeatMode == PlaybackRepeatMode.one
                                          ? Icons.repeat_one_rounded
                                          : Icons.repeat_rounded,
                                      color:
                                          snap.repeatMode !=
                                              PlaybackRepeatMode.off
                                          ? Colors.white
                                          : Colors.white.withValues(
                                              alpha: 0.72,
                                            ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 18),
                              Row(
                                children: [
                                  Icon(
                                    snap.volume == 0
                                        ? Icons.volume_off_rounded
                                        : Icons.volume_down_rounded,
                                    size: 20,
                                    color: pyure.subtleText,
                                  ),
                                  Expanded(
                                    child: SliderTheme(
                                      data: SliderTheme.of(context).copyWith(
                                        trackHeight: 3,
                                        thumbShape:
                                            const RoundSliderThumbShape(
                                              enabledThumbRadius: 6,
                                            ),
                                      ),
                                      child: Slider(
                                        value: snap.volume,
                                        onChanged: (v) => ref
                                            .read(playerProvider.notifier)
                                            .setVolume(v),
                                      ),
                                    ),
                                  ),
                                  Icon(
                                    Icons.volume_up_rounded,
                                    size: 20,
                                    color: pyure.subtleText,
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      );
  }
}

/// Открывает обложку в оригинальном качестве во весь экран с зумом (ПК и телефоны).
Future<void> showFullscreenArtwork(
  BuildContext context, {
  required String artworkPath,
  List<String> collagePaths = const [],
  required String title,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.96),
    builder: (ctx) {
      final s = AppStrings.of(ctx);
      final isAsset = isAssetArtworkPath(artworkPath);
      final isRemote = isRemoteHttpSource(artworkPath);
      final Widget fullImage = collagePaths.length >= 2
          ? ArtworkBox(
              artworkPath: artworkPath,
              collagePaths: collagePaths,
              fullResolution: true,
              borderRadius: 0,
              iconSize: 96,
            )
          : isAsset
          ? Image.asset(
              assetArtworkPath(artworkPath),
              fit: BoxFit.contain,
              filterQuality: FilterQuality.high,
              gaplessPlayback: true,
              errorBuilder: (_, _, _) => ArtworkBox(
                artworkPath: artworkPath,
                borderRadius: 0,
                iconSize: 96,
              ),
            )
          : (isRemote
                ? Image.network(
                    artworkPath,
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => ArtworkBox(
                      artworkPath: artworkPath,
                      borderRadius: 0,
                      iconSize: 96,
                    ),
                  )
                : Image.file(
                    File(artworkPath),
                    fit: BoxFit.contain,
                    filterQuality: FilterQuality.high,
                    gaplessPlayback: true,
                    errorBuilder: (_, _, _) => ArtworkBox(
                      artworkPath: artworkPath,
                      borderRadius: 0,
                      iconSize: 96,
                    ),
                  ));

      return Dialog.fullscreen(
        backgroundColor: Colors.black,
        child: CallbackShortcuts(
          bindings: <ShortcutActivator, VoidCallback>{
            const SingleActivator(LogicalKeyboardKey.escape): () =>
                Navigator.of(ctx).pop(),
          },
          child: Focus(
            autofocus: true,
            child: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            title,
                            style: Theme.of(ctx).textTheme.titleSmall?.copyWith(
                              color: Colors.white70,
                              fontWeight: FontWeight.w600,
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        IconButton(
                          tooltip: s.close,
                          color: Colors.white,
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close_rounded),
                        ),
                      ],
                    ),
                  ),
                  Expanded(
                    child: GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => Navigator.of(ctx).pop(),
                      child: InteractiveViewer(
                        minScale: 1.0,
                        maxScale: 5.0,
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: fullImage,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SeekSliderSection extends ConsumerStatefulWidget {
  const _SeekSliderSection();

  @override
  ConsumerState<_SeekSliderSection> createState() => _SeekSliderSectionState();
}

class _SeekSliderSectionState extends ConsumerState<_SeekSliderSection> {
  double? _scrubValueMs;
  String? _lastTrackUri;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final timing = ref.watch(
      playerProvider.select(
        (s) => (
          uri: s.currentTrack?.sourceUri,
          position: s.position,
          duration: s.duration,
        ),
      ),
    );
    if (_lastTrackUri != timing.uri) {
      _lastTrackUri = timing.uri;
      _scrubValueMs = null;
    }

    final durationMs = timing.duration.inMilliseconds;
    final sliderMax = durationMs > 0 ? durationMs.toDouble() : 1.0;
    final currentPosMs =
        (_scrubValueMs ?? timing.position.inMilliseconds.toDouble()).clamp(
          0.0,
          sliderMax,
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SliderTheme(
          data: SliderTheme.of(context).copyWith(
            trackHeight: 4,
            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
          ),
          child: Slider(
            min: 0,
            max: sliderMax,
            value: currentPosMs,
            onChanged: durationMs > 0
                ? (v) => setState(() => _scrubValueMs = v)
                : null,
            onChangeEnd: durationMs > 0
                ? (v) {
                    setState(() => _scrubValueMs = null);
                    ref
                        .read(playerProvider.notifier)
                        .seek(Duration(milliseconds: v.round()));
                  }
                : null,
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                formatDurationMs(currentPosMs.round()),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: pyure.subtleText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              Text(
                durationMs >= 1000 ? formatDurationMs(durationMs) : '--:--',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: pyure.subtleText,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
