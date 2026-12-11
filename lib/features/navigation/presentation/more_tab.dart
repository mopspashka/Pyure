import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/widgets/smooth_scroll.dart';
import '../../library/presentation/folders_tab.dart';
import '../../library/presentation/library_provider.dart';
import '../../playlists/presentation/playlists_tab.dart';
import '../../search/presentation/search_tab.dart';
import 'navigation_provider.dart';

/// Вкладка «Ещё»: дополнительные разделы (Папки, Плейлисты, Поиск),
/// настройка закреплённых вкладок («Добавить») и управление папками с музыкой.
class MoreTab extends ConsumerStatefulWidget {
  const MoreTab({super.key});

  @override
  ConsumerState<MoreTab> createState() => _MoreTabState();
}

class _MoreTabState extends ConsumerState<MoreTab> {
  bool _showPinEditor = false;

  String _sectionTitle(AppStrings s, MoreSection section) {
    return switch (section) {
      MoreSection.folders => s.foldersTitle,
      MoreSection.playlists => s.playlistsTitle,
      MoreSection.search => s.searchTitle,
    };
  }

  @override
  Widget build(BuildContext context) {
    final activeSection = ref.watch(moreSectionProvider);
    final pinnedSections = ref.watch(pinnedSectionsProvider);
    final s = AppStrings.of(context);
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    if (activeSection != null) {
      final Widget body = switch (activeSection) {
        MoreSection.folders => const FoldersTab(),
        MoreSection.playlists => const PlaylistsTab(),
        MoreSection.search => const SearchTab(),
      };
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: pyure.cardBorder)),
            ),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: () =>
                      ref.read(moreSectionProvider.notifier).close(),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(s.moreTitle),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: pyure.subtleText,
                ),
                const SizedBox(width: 8),
                Text(
                  _sectionTitle(s, activeSection),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Expanded(child: body),
        ],
      );
    }

    if (_showPinEditor) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainerLow,
              border: Border(bottom: BorderSide(color: pyure.cardBorder)),
            ),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: () => setState(() => _showPinEditor = false),
                  icon: const Icon(Icons.arrow_back_rounded, size: 18),
                  label: Text(s.moreTitle),
                ),
                const SizedBox(width: 8),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 16,
                  color: pyure.subtleText,
                ),
                const SizedBox(width: 8),
                Text(
                  s.addToMenuTitle,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final isWide = constraints.maxWidth >= 600;
                final hPad = isWide ? 28.0 : 16.0;
                return ListView(
                  padding: EdgeInsets.fromLTRB(
                    hPad,
                    isWide ? 24 : 16,
                    hPad,
                    28,
                  ),
                  children: [
                    Text(
                      s.addToMenuTitle,
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      s.addToMenuSubtitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: pyure.subtleText,
                      ),
                    ),
                    const SizedBox(height: 16),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (var i = 0; i < MoreSection.values.length; i++) ...[
                            if (i > 0) const Divider(height: 1),
                            CheckboxListTile(
                              secondary: Icon(
                                MoreSection.values[i].icon,
                                color: pyure.accentSilver,
                              ),
                              title: Text(
                                _sectionTitle(s, MoreSection.values[i]),
                                style: theme.textTheme.bodyLarge?.copyWith(
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                              value: pinnedSections.contains(
                                MoreSection.values[i],
                              ),
                              onChanged: (_) => ref
                                  .read(pinnedSectionsProvider.notifier)
                                  .toggle(MoreSection.values[i]),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      );
    }

    final lib = ref.watch(
      libraryProvider.select(
        (st) => (
          folders: st.selectedFolders,
          isScanning: st.isScanning,
        ),
      ),
    );
    final libraryNotifier = ref.read(libraryProvider.notifier);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= 600;
        final hPad = isWide ? 28.0 : 16.0;

        return SmoothScrollArea(
          thumbVisibility: isWide,
          builder: (context, controller) {
            return ListView(
              controller: controller,
              padding: EdgeInsets.fromLTRB(hPad, isWide ? 24 : 16, hPad, 28),
              children: [
                Text(
                  s.moreTitle,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  s.moreSectionsHeader.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: pyure.subtleText,
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < MoreSection.values.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          leading: Icon(
                            MoreSection.values[i].icon,
                            color: pyure.accentSilver,
                          ),
                          title: Text(
                            _sectionTitle(s, MoreSection.values[i]),
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          trailing: Icon(
                            Icons.chevron_right_rounded,
                            color: pyure.subtleText,
                          ),
                          onTap: () => ref
                              .read(moreSectionProvider.notifier)
                              .open(MoreSection.values[i]),
                        ),
                      ],
                      const Divider(height: 1),
                      ListTile(
                        leading: Icon(
                          Icons.add_box_outlined,
                          color: pyure.accentSilver,
                        ),
                        title: Text(
                          s.addToMenuTitle,
                          style: theme.textTheme.bodyLarge?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        trailing: Icon(
                          Icons.chevron_right_rounded,
                          color: pyure.subtleText,
                        ),
                        onTap: () => setState(() => _showPinEditor = true),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 24),
                Text(
                  s.musicFoldersSection.toUpperCase(),
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: pyure.subtleText,
                    letterSpacing: 1.0,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surfaceContainer,
                    border: Border.all(color: pyure.cardBorder),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (lib.folders.isEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 12),
                          child: Text(
                            s.noFolderSelected,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: pyure.subtleText,
                            ),
                          ),
                        )
                      else ...[
                        for (final folder in lib.folders)
                          Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.surfaceContainerHigh,
                              border: Border.all(color: pyure.cardBorder),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.folder_rounded,
                                  size: 20,
                                  color: pyure.accentSilver,
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Text(
                                        folder.displayName,
                                        style: theme.textTheme.bodyMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w600,
                                            ),
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                      ),
                                      if (!folder.isSafTree)
                                        Text(
                                          folder.uri,
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: pyure.subtleText,
                                              ),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                    ],
                                  ),
                                ),
                                IconButton(
                                  tooltip: s.removeFolderTooltip,
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.close_rounded,
                                    size: 18,
                                  ),
                                  onPressed: lib.isScanning
                                      ? null
                                      : () => libraryNotifier.removeFolder(
                                          folder.uri,
                                        ),
                                ),
                              ],
                            ),
                          ),
                        const SizedBox(height: 4),
                      ],
                      Align(
                        alignment: Alignment.centerLeft,
                        child: FilledButton.tonalIcon(
                          onPressed: lib.isScanning
                              ? null
                              : () => libraryNotifier.addFolderAndScan(),
                          icon: const Icon(
                            Icons.create_new_folder_outlined,
                            size: 18,
                          ),
                          label: Text(s.addFolderShort),
                        ),
                      ),
                    ],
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
