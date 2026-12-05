import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/utils/formatters.dart';
import 'player_provider.dart';

/// Открывает компактный выбор таймера сна.
Future<void> showSleepTimerSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    useSafeArea: true,
    builder: (_) => const _SleepTimerSheet(),
  );
}

class _SleepTimerSheet extends ConsumerWidget {
  const _SleepTimerSheet();

  static const List<int> _presetMinutes = [10, 15, 30, 45, 60, 90];

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);
    final snap = ref.watch(
      playerProvider.select(
        (s) => (
          endsAt: s.sleepTimerEndsAt,
          afterTrack: s.sleepAfterCurrentTrack,
          hasTimer: s.hasSleepTimer,
        ),
      ),
    );
    final notifier = ref.read(playerProvider.notifier);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxWidth: 460),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.bedtime_rounded,
                  color: snap.hasTimer
                      ? theme.colorScheme.primary
                      : pyure.accentSilver,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        s.sleepTimer,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (snap.hasTimer)
                        SleepTimerCountdownText(
                          endsAt: snap.endsAt,
                          afterTrack: snap.afterTrack,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.primary,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                    ],
                  ),
                ),
                if (snap.hasTimer)
                  TextButton(
                    onPressed: () {
                      notifier.cancelSleepTimer();
                      Navigator.of(context).pop();
                    },
                    child: Text(s.disable),
                  ),
              ],
            ),
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final min in _presetMinutes)
                  ActionChip(
                    label: Text(s.minutesChip(min)),
                    onPressed: () {
                      notifier.setSleepTimer(Duration(minutes: min));
                      Navigator.of(context).pop();
                    },
                  ),
                FilterChip(
                  avatar: const Icon(Icons.music_off_rounded, size: 16),
                  label: Text(s.afterCurrentTrack),
                  selected: snap.afterTrack,
                  onSelected: (_) {
                    if (snap.afterTrack) {
                      notifier.cancelSleepTimer();
                    } else {
                      notifier.setSleepAfterCurrentTrack();
                    }
                    Navigator.of(context).pop();
                  },
                ),
              ],
            ),
            if (snap.endsAt != null) ...[
              const SizedBox(height: 14),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton.icon(
                    onPressed: () {
                      final rem = snap.endsAt!.difference(DateTime.now());
                      final base = rem.isNegative ? Duration.zero : rem;
                      notifier.setSleepTimer(base + const Duration(minutes: 10));
                    },
                    icon: const Icon(Icons.add_rounded, size: 18),
                    label: Text(s.plusTenMinutes),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Текст обратного отсчёта таймера сна, обновляющийся 1 раз в секунду
/// только пока активен таймер с фиксированным временем [endsAt].
class SleepTimerCountdownText extends StatefulWidget {
  const SleepTimerCountdownText({
    required this.endsAt,
    required this.afterTrack,
    this.style,
    this.compact = false,
    super.key,
  });

  final DateTime? endsAt;
  final bool afterTrack;
  final TextStyle? style;
  final bool compact;

  @override
  State<SleepTimerCountdownText> createState() =>
      _SleepTimerCountdownTextState();
}

class _SleepTimerCountdownTextState extends State<SleepTimerCountdownText> {
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    _syncTicker();
  }

  @override
  void didUpdateWidget(covariant SleepTimerCountdownText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.endsAt != widget.endsAt) {
      _syncTicker();
    }
  }

  void _syncTicker() {
    _ticker?.cancel();
    _ticker = null;
    if (widget.endsAt != null) {
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    if (widget.afterTrack) {
      return Text(
        widget.compact ? s.untilEndCompact : s.stopAfterCurrentTrack,
        style: widget.style,
      );
    }
    final ends = widget.endsAt;
    if (ends == null) return const SizedBox.shrink();
    final remaining = ends.difference(DateTime.now());
    final ms = remaining.isNegative ? 0 : remaining.inMilliseconds;
    final formatted = formatDurationMs(ms);
    return Text(
      widget.compact ? formatted : s.sleepRemaining(formatted),
      style: widget.style,
    );
  }
}
