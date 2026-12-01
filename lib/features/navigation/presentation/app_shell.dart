import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/update/app_updater_service.dart';
import '../../library/presentation/albums_tab.dart';
import '../../library/presentation/folders_tab.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/tracks_tab.dart';
import '../../online/presentation/online_tab.dart';
import '../../player/presentation/mini_player.dart';
import '../../playlists/presentation/playlists_tab.dart';
import '../../search/presentation/search_tab.dart';
import '../../settings/presentation/settings_sheet.dart';
import '../../update/presentation/update_dialog.dart';
import '../../update/presentation/update_provider.dart';
import 'navigation_provider.dart';

/// Порог ширины экрана для переключения между мобильным и десктопным каркасом.
const double kDesktopBreakpoint = 720;

/// Адаптивный каркас приложения «Пюре».
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    if (!kIsFdroidBuild) {
      Future<void>.microtask(() {
        if (mounted) {
          ref.read(updateProvider.notifier).checkForUpdates(silent: true);
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final currentTab = ref.watch(navigationProvider);
    final libSummary = ref.watch(
      libraryProvider.select(
        (s) => (
          folderName: s.selectedFolder?.displayName,
          isScanning: s.isScanning,
        ),
      ),
    );
    final updateSummary = ref.watch(
      updateProvider.select(
        (s) => (
          currentVersion: s.currentVersion,
          selfUpdateEnabled: s.selfUpdateEnabled,
          hasUpdate: s.hasUpdate,
          availableVersion: s.availableRelease?.version,
          phase: s.phase,
          progress: s.progress,
          bannerDismissed: s.bannerDismissed,
        ),
      ),
    );

    final showUpdateBanner =
        updateSummary.selfUpdateEnabled &&
        ((updateSummary.hasUpdate && !updateSummary.bannerDismissed) ||
            updateSummary.phase == AppUpdatePhase.downloading ||
            updateSummary.phase == AppUpdatePhase.awaitingInstallPermission);

    final activePage = switch (currentTab) {
      AppTab.albums => const AlbumsTab(),
      AppTab.tracks => const TracksTab(),
      AppTab.folders => const FoldersTab(),
      AppTab.playlists => const PlaylistsTab(),
      AppTab.online => const OnlineTab(),
      AppTab.search => const SearchTab(),
    };
    final folderPath = ref.watch(folderBrowserPathProvider);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isWide = constraints.maxWidth >= kDesktopBreakpoint;

        if (isWide) {
          return Scaffold(
            body: Column(
              children: [
                Expanded(
                  child: Row(
                    children: [
                      _DesktopSidebar(
                        currentTab: currentTab,
                        folderName: libSummary.folderName,
                        isScanning: libSummary.isScanning,
                        currentVersion: updateSummary.currentVersion,
                        selfUpdateEnabled: updateSummary.selfUpdateEnabled,
                        availableVersion: updateSummary.availableVersion,
                        updatePhase: updateSummary.phase,
                        updateProgress: updateSummary.progress,
                        onSelectTab: (index) => ref
                            .read(navigationProvider.notifier)
                            .selectIndex(index),
                        onPickFolder: () => ref
                            .read(libraryProvider.notifier)
                            .pickFolderAndScan(),
                        onRescan: () => ref
                            .read(libraryProvider.notifier)
                            .rescanLibrary(),
                        onOpenSettings: () => showPyureSettingsSheet(context),
                        onOpenUpdates: () => showUpdateDialog(context),
                      ),
                      const VerticalDivider(width: 1),
                      Expanded(
                        child: Column(
                          children: [
                            if (showUpdateBanner)
                              _UpdateBanner(
                                availableVersion:
                                    updateSummary.availableVersion ?? '',
                                phase: updateSummary.phase,
                                progress: updateSummary.progress,
                                onAction: () => showUpdateDialog(context),
                                onDismiss: () => ref
                                    .read(updateProvider.notifier)
                                    .dismissBanner(),
                              ),
                            Expanded(child: activePage),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 1),
                const MiniPlayerBar(isWide: true),
              ],
            ),
          );
        }

        return PopScope(
          canPop:
              currentTab == AppTab.albums &&
              !(currentTab == AppTab.folders && folderPath.isNotEmpty),
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if (currentTab == AppTab.folders && folderPath.isNotEmpty) {
              ref.read(folderBrowserPathProvider.notifier).stepUp();
            } else if (currentTab != AppTab.albums) {
              ref.read(navigationProvider.notifier).selectTab(AppTab.albums);
            }
          },
          child: Scaffold(
          appBar: AppBar(
            title: const _BrandTitle(),
            actions: [
              IconButton(
                tooltip: 'Настройки',
                onPressed: () => showPyureSettingsSheet(context),
                icon: const Icon(Icons.tune_rounded),
              ),
              if (updateSummary.selfUpdateEnabled)
                IconButton(
                  tooltip: updateSummary.hasUpdate
                      ? 'Доступно обновление ${updateSummary.availableVersion}'
                      : 'Проверить обновления',
                  onPressed: () => showUpdateDialog(context),
                  icon: Stack(
                    clipBehavior: Clip.none,
                    children: [
                      const Icon(Icons.system_update_rounded),
                      if (updateSummary.hasUpdate)
                        Positioned(
                          right: -2,
                          top: -2,
                          child: Container(
                            width: 9,
                            height: 9,
                            decoration: BoxDecoration(
                              color: Theme.of(context).colorScheme.primary,
                              shape: BoxShape.circle,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              IconButton(
                tooltip: 'Выбрать папку с музыкой',
                icon: const Icon(Icons.folder_open_rounded),
                onPressed: libSummary.isScanning
                    ? null
                    : () => ref
                          .read(libraryProvider.notifier)
                          .pickFolderAndScan(),
              ),
              IconButton(
                tooltip: 'Обновить библиотеку',
                onPressed: libSummary.isScanning
                    ? null
                    : () => ref.read(libraryProvider.notifier).rescanLibrary(),
                icon: libSummary.isScanning
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
          body: Column(
            children: [
              if (showUpdateBanner)
                _UpdateBanner(
                  availableVersion: updateSummary.availableVersion ?? '',
                  phase: updateSummary.phase,
                  progress: updateSummary.progress,
                  onAction: () => showUpdateDialog(context),
                  onDismiss: () =>
                      ref.read(updateProvider.notifier).dismissBanner(),
                ),
              Expanded(child: activePage),
              const Divider(height: 1),
              const MiniPlayerBar(isWide: false),
            ],
          ),
          bottomNavigationBar: NavigationBar(
            selectedIndex: currentTab.index,
            onDestinationSelected: (index) =>
                ref.read(navigationProvider.notifier).selectIndex(index),
            destinations: [
              for (final tab in AppTab.values)
                NavigationDestination(
                  icon: Icon(tab.icon),
                  selectedIcon: Icon(tab.selectedIcon),
                  label: tab.labelRu,
                ),
            ],
          ),
          ),
        );
      },
    );
  }
}

class _BrandTitle extends StatelessWidget {
  const _BrandTitle();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      'Pyure',
      style: theme.textTheme.titleLarge?.copyWith(
        fontWeight: FontWeight.w700,
        letterSpacing: -0.2,
      ),
    );
  }
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.currentTab,
    required this.folderName,
    required this.isScanning,
    required this.currentVersion,
    required this.selfUpdateEnabled,
    required this.availableVersion,
    required this.updatePhase,
    required this.updateProgress,
    required this.onSelectTab,
    required this.onPickFolder,
    required this.onRescan,
    required this.onOpenSettings,
    required this.onOpenUpdates,
  });

  final AppTab currentTab;
  final String? folderName;
  final bool isScanning;
  final String currentVersion;
  final bool selfUpdateEnabled;
  final String? availableVersion;
  final AppUpdatePhase updatePhase;
  final double? updateProgress;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onPickFolder;
  final VoidCallback onRescan;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenUpdates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    return Container(
      width: 232,
      color: theme.colorScheme.surfaceContainerLow,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 22, 20, 12),
            child: _BrandTitle(),
          ),
          Expanded(
            child: NavigationRail(
              extended: true,
              minExtendedWidth: 232,
              selectedIndex: currentTab.index,
              onDestinationSelected: onSelectTab,
              destinations: [
                for (final tab in AppTab.values)
                  NavigationRailDestination(
                    icon: Icon(tab.icon),
                    selectedIcon: Icon(tab.selectedIcon),
                    label: Text(tab.labelRu),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  folderName ?? 'Папка не выбрана',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: pyure.subtleText,
                  ),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 10),
                OutlinedButton.icon(
                  onPressed: isScanning ? null : onPickFolder,
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text('Выбрать папку'),
                ),
                const SizedBox(height: 8),
                FilledButton.tonalIcon(
                  onPressed: isScanning ? null : onRescan,
                  icon: isScanning
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 18),
                  label: Text(isScanning ? 'Сканирование...' : 'Обновить'),
                ),
                const SizedBox(height: 8),
                TextButton.icon(
                  onPressed: onOpenSettings,
                  icon: const Icon(Icons.tune_rounded, size: 16),
                  label: const Text('Настройки'),
                ),
                const SizedBox(height: 2),
                if (!selfUpdateEnabled)
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(
                      'Pyure $currentVersion',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: pyure.subtleText,
                      ),
                    ),
                  )
                else if (availableVersion != null)
                  FilledButton.icon(
                    onPressed: onOpenUpdates,
                    icon: const Icon(Icons.system_update_rounded, size: 18),
                    label: Text(
                      updatePhase == AppUpdatePhase.downloading &&
                              updateProgress != null
                          ? 'Загрузка ${(updateProgress! * 100).round()}%'
                          : 'Версия $availableVersion',
                    ),
                  )
                else
                  TextButton.icon(
                    onPressed: onOpenUpdates,
                    icon: updatePhase == AppUpdatePhase.checking
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.system_update_rounded, size: 16),
                    label: Text('Pyure $currentVersion'),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _UpdateBanner extends StatelessWidget {
  const _UpdateBanner({
    required this.availableVersion,
    required this.phase,
    required this.progress,
    required this.onAction,
    required this.onDismiss,
  });

  final String availableVersion;
  final AppUpdatePhase phase;
  final double? progress;
  final VoidCallback onAction;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    final String label;
    final String cta;
    if (phase == AppUpdatePhase.downloading) {
      final pct = progress != null ? ' ${(progress! * 100).round()}%' : '';
      label = 'Скачивание Pyure $availableVersion$pct...';
      cta = 'Открыть';
    } else if (phase == AppUpdatePhase.awaitingInstallPermission) {
      label = 'Разрешите установку в настройках Android и нажмите «Установить»';
      cta = 'Установить';
    } else {
      label = 'Доступно обновление Pyure $availableVersion';
      cta = 'Обновить';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        border: Border(bottom: BorderSide(color: pyure.cardBorder)),
      ),
      child: Row(
        children: [
          Icon(
            Icons.system_update_rounded,
            size: 18,
            color: pyure.accentSilver,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.tonal(
            onPressed: onAction,
            style: FilledButton.styleFrom(
              visualDensity: VisualDensity.compact,
              padding: const EdgeInsets.symmetric(horizontal: 12),
            ),
            child: Text(cta),
          ),
          if (phase != AppUpdatePhase.downloading)
            IconButton(
              tooltip: 'Скрыть',
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              onPressed: onDismiss,
              icon: const Icon(Icons.close_rounded),
            ),
        ],
      ),
    );
  }
}
