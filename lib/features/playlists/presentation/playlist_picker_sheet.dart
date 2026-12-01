import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/models/track.dart';
import '../../../core/utils/formatters.dart';
import 'name_prompt_dialog.dart';
import 'playlists_provider.dart';

/// Открывает диалог добавления одного или нескольких треков в плейлист.
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required List<Track> tracks,
}) {
  if (tracks.isEmpty) return Future<void>.value();
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _PlaylistPickerSheet(tracks: tracks),
  );
}

class _PlaylistPickerSheet extends ConsumerWidget {
  const _PlaylistPickerSheet({required this.tracks});

  final List<Track> tracks;

  Future<void> _createAndAdd(BuildContext context, WidgetRef ref) async {
    final name = await showPlaylistNameDialog(
      context,
      title: 'Новый плейлист',
      confirmLabel: 'Создать',
    );
    if (name == null || name.trim().isEmpty || !context.mounted) return;

    final created = await ref
        .read(playlistsProvider.notifier)
        .createPlaylist(name.trim(), initialTracks: tracks);
    if (!context.mounted) return;
    Navigator.of(context).pop();
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Создан плейлист «${created.name}» (${formatTrackCount(tracks.length)})',
          ),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final state = ref.watch(playlistsProvider);

    return ConstrainedBox(
      constraints: const BoxConstraints(maxHeight: 460, maxWidth: 520),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Добавить в плейлист',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        tracks.length == 1
                            ? tracks.first.title
                            : formatTrackCount(tracks.length),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pyure.subtleText,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ],
                  ),
                ),
                FilledButton.tonalIcon(
                  onPressed: () => _createAndAdd(context, ref),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Новый'),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            if (state.isLoading)
              const Padding(
                padding: EdgeInsets.all(24),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (state.playlists.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 28),
                child: Text(
                  'Пока нет плейлистов — создайте первый кнопкой «Новый».',
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: pyure.subtleText,
                  ),
                  textAlign: TextAlign.center,
                ),
              )
            else
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: state.playlists.length,
                  itemBuilder: (context, idx) {
                    final pl = state.playlists[idx];
                    return ListTile(
                      leading: const Icon(Icons.queue_music_rounded),
                      title: Text(
                        pl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      subtitle: Text(
                        formatTrackCount(pl.trackCount),
                        style: TextStyle(color: pyure.subtleText),
                      ),
                      onTap: () async {
                        await ref
                            .read(playlistsProvider.notifier)
                            .addTracksToPlaylist(pl.id, tracks);
                        if (!context.mounted) return;
                        Navigator.of(context).pop();
                        ScaffoldMessenger.of(context)
                          ..hideCurrentSnackBar()
                          ..showSnackBar(
                            SnackBar(
                              content: Text(
                                'Добавлено в «${pl.name}»: ${formatTrackCount(tracks.length)}',
                              ),
                              duration: const Duration(seconds: 2),
                            ),
                          );
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }
}
