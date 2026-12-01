import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../app/theme/pyure_theme.dart';
import '../../../core/database/app_database.dart';
import '../../../core/models/playlist.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/widgets/artwork_box.dart';
import '../../player/presentation/player_provider.dart';
import 'name_prompt_dialog.dart';
import 'playlist_detail_screen.dart';
import 'playlists_provider.dart';

/// Вкладка «Плейлисты»: локальные списки воспроизведения и импорт/экспорт M3U/M3U8.
class PlaylistsTab extends ConsumerWidget {
  const PlaylistsTab({super.key});

  Future<void> _createPlaylist(BuildContext context, WidgetRef ref) async {
    final name = await showPlaylistNameDialog(
      context,
      title: 'Новый плейлист',
      confirmLabel: 'Создать',
    );
    if (name != null && name.trim().isNotEmpty) {
      await ref.read(playlistsProvider.notifier).createPlaylist(name.trim());
    }
  }

  Future<void> _importM3u(BuildContext context, WidgetRef ref) async {
    final picked = await FilePicker.pickFile(
      dialogTitle: 'Импорт плейлиста M3U / M3U8',
      type: (!kIsWeb && Platform.isAndroid) ? FileType.any : FileType.custom,
      allowedExtensions: (!kIsWeb && Platform.isAndroid)
          ? null
          : const ['m3u', 'm3u8'],
    );
    if (picked == null) return;

    final Uint8List bytes = await picked.readAsBytes();
    final baseDirPath = picked.path != null ? p.dirname(picked.path!) : null;
    final res = await ref
        .read(playlistsProvider.notifier)
        .importM3uBytes(
          bytes: bytes,
          fileName: picked.name,
          baseDirPath: baseDirPath,
        );
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            'Импортирован «${res.playlist.name}»: ${res.matchedCount} из ${res.totalEntries} треков',
          ),
          duration: const Duration(seconds: 3),
        ),
      );
  }

  Future<void> _exportM3u8(
    BuildContext context,
    WidgetRef ref,
    UserPlaylist playlist,
  ) async {
    final content = await ref
        .read(playlistsProvider.notifier)
        .exportM3u8Content(playlist);
    final safeName = playlist.name
        .replaceAll(RegExp(r'[\\/:*?"<>|]+'), '_')
        .trim();
    final fileName = '${safeName.isEmpty ? 'playlist' : safeName}.m3u8';
    final saved = await FilePicker.saveFile(
      dialogTitle: 'Экспорт плейлиста M3U8',
      fileName: fileName,
      bytes: Uint8List.fromList(utf8.encode(content)),
      mimeType: 'audio/x-mpegurl',
    );
    if (saved == null || !context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Экспортировано: ${p.basename(saved.path)}'),
          duration: const Duration(seconds: 2),
        ),
      );
  }

  Future<void> _playPlaylist(
    BuildContext context,
    WidgetRef ref,
    UserPlaylist playlist,
  ) async {
    final AppDatabase db = ref.read(appDatabaseProvider);
    final tracks = await db.getPlaylistTracks(playlist.id);
    if (tracks.isEmpty) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('В этом плейлисте пока нет треков')),
      );
      return;
    }
    await ref.read(playerProvider.notifier).playQueue(tracks, initialIndex: 0);
  }

  Future<void> _renamePlaylist(
    BuildContext context,
    WidgetRef ref,
    UserPlaylist playlist,
  ) async {
    final newName = await showPlaylistNameDialog(
      context,
      title: 'Переименовать плейлист',
      confirmLabel: 'Сохранить',
      initialValue: playlist.name,
    );
    if (newName != null && newName.trim().isNotEmpty) {
      await ref
          .read(playlistsProvider.notifier)
          .renamePlaylist(playlist.id, newName.trim());
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final state = ref.watch(playlistsProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final hPad = isWide ? 28.0 : 16.0;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, isWide ? 24 : 16, hPad, 12),
              child: Wrap(
                spacing: 8,
                runSpacing: 10,
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Плейлисты',
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        state.playlists.isEmpty
                            ? 'Локальные плейлисты и M3U/M3U8'
                            : 'Плейлистов: ${state.playlists.length}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: pyure.subtleText,
                        ),
                      ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: () => _importM3u(context, ref),
                        icon: const Icon(Icons.file_open_outlined, size: 18),
                        label: const Text('Импорт M3U'),
                      ),
                      FilledButton.icon(
                        onPressed: () => _createPlaylist(context, ref),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: const Text('Создать'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: state.isLoading
                  ? const Center(child: CircularProgressIndicator())
                  : state.playlists.isEmpty
                  ? Center(
                      child: Padding(
                        padding: EdgeInsets.symmetric(horizontal: hPad),
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 420),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                Icons.queue_music_rounded,
                                size: 52,
                                color: pyure.subtleText,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Нет сохранённых плейлистов',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Создавайте плейлисты локально или импортируйте готовые файлы .m3u / .m3u8.',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  color: pyure.subtleText,
                                ),
                                textAlign: TextAlign.center,
                              ),
                              const SizedBox(height: 18),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.icon(
                                    onPressed: () =>
                                        _createPlaylist(context, ref),
                                    icon: const Icon(Icons.add_rounded),
                                    label: const Text('Создать плейлист'),
                                  ),
                                  OutlinedButton.icon(
                                    onPressed: () => _importM3u(context, ref),
                                    icon: const Icon(Icons.file_open_outlined),
                                    label: const Text('Импорт M3U / M3U8'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ),
                    )
                  : SmoothScrollArea(
                      thumbVisibility: isWide,
                      builder: (context, controller) {
                        return ListView.builder(
                          key: const PageStorageKey<String>('playlists_scroll'),
                          controller: controller,
                          padding: EdgeInsets.fromLTRB(
                            hPad - 4,
                            8,
                            hPad - 4,
                            24,
                          ),
                          itemCount: state.playlists.length,
                          itemBuilder: (context, idx) {
                            final pl = state.playlists[idx];
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Card(
                                clipBehavior: Clip.antiAlias,
                                child: ListTile(
                                  contentPadding: const EdgeInsets.symmetric(
                                    horizontal: 14,
                                    vertical: 6,
                                  ),
                                  leading: ArtworkBox(
                                    artworkPath: pl.artworkPath,
                                    size: 48,
                                    borderRadius: 10,
                                    iconSize: 22,
                                  ),
                                  title: Text(
                                    pl.name,
                                    style: theme.textTheme.bodyLarge?.copyWith(
                                      fontWeight: FontWeight.w600,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  subtitle: Text(
                                    formatTrackCount(pl.trackCount),
                                    style: TextStyle(color: pyure.subtleText),
                                  ),
                                  onTap: () => Navigator.of(context).push<void>(
                                    MaterialPageRoute<void>(
                                      builder: (_) =>
                                          PlaylistDetailScreen(playlist: pl),
                                    ),
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        tooltip: 'Слушать',
                                        icon: const Icon(
                                          Icons.play_arrow_rounded,
                                        ),
                                        onPressed: pl.trackCount == 0
                                            ? null
                                            : () => _playPlaylist(
                                                context,
                                                ref,
                                                pl,
                                              ),
                                      ),
                                      PopupMenuButton<String>(
                                        tooltip: 'Действия',
                                        onSelected: (action) {
                                          switch (action) {
                                            case 'rename':
                                              _renamePlaylist(context, ref, pl);
                                            case 'export':
                                              _exportM3u8(context, ref, pl);
                                            case 'delete':
                                              ref
                                                  .read(
                                                    playlistsProvider.notifier,
                                                  )
                                                  .deletePlaylist(pl.id);
                                          }
                                        },
                                        itemBuilder: (ctx) => const [
                                          PopupMenuItem(
                                            value: 'rename',
                                            child: Text('Переименовать'),
                                          ),
                                          PopupMenuItem(
                                            value: 'export',
                                            child: Text('Экспорт M3U8'),
                                          ),
                                          PopupMenuItem(
                                            value: 'delete',
                                            child: Text('Удалить'),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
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
