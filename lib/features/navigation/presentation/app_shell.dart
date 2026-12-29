import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/theme/pyure_theme.dart';
import '../../../core/l10n/app_strings.dart';
import '../../../core/platform/app_lifecycle_control.dart';
import '../../../core/platform/home_widget_bridge.dart';
import '../../../core/update/app_updater_service.dart';
import '../../library/presentation/albums_tab.dart';
import '../../library/presentation/folders_tab.dart';
import '../../library/presentation/library_provider.dart';
import '../../library/presentation/tracks_tab.dart';
import '../../player/presentation/mini_player.dart';
import '../../player/presentation/now_playing_sheet.dart';
import '../../player/presentation/player_provider.dart';
import '../../search/presentation/search_tab.dart';
import '../../settings/presentation/settings_sheet.dart';
import '../../update/presentation/update_dialog.dart';
import '../../update/presentation/update_provider.dart';
import 'more_tab.dart';
import 'navigation_provider.dart';

/// Порог ширины экрана для переключения между мобильным и десктопным каркасом.
const double kDesktopBreakpoint = 720;

/// Адаптивный каркас приложения Pyure (3 пункта: Альбомы, Треки, Ещё).
class AppShell extends ConsumerStatefulWidget {
  const AppShell({super.key});

  @override
  ConsumerState<AppShell> createState() => _AppShellState();
}

class _AppShellState extends ConsumerState<AppShell> {
  @override
  void initState() {
    super.initState();
    HomeWidgetBridge.setOpenNowPlayingHandler(_handleWidgetOpenNowPlaying);
    unawaited(_checkPendingWidgetLaunch());
    if (!kIsFdroidBuild) {
      Future<void>.microtask(() {
        if (mounted) {
          ref.read(updateProvider.notifier).checkForUpdates(silent: true);
        }
      });
    }
  }

  @override
  void dispose() {
    HomeWidgetBridge.setOpenNowPlayingHandler(null);
    super.dispose();
  }

  Future<void> _checkPendingWidgetLaunch() async {
    final shouldOpen = await HomeWidgetBridge.consumePendingOpenNowPlaying();
    if (shouldOpen && mounted) {
      await _openNowPlayingFromWidget(waitForRestore: true);
    }
  }

  void _handleWidgetOpenNowPlaying() {
    unawaited(_openNowPlayingFromWidget(waitForRestore: false));
  }

  Future<void> _openNowPlayingFromWidget({required bool waitForRestore}) async {
    if (waitForRestore) {
      for (var i = 0; i < 20; i++) {
        if (!mounted || ref.read(playerProvider).hasTrack) break;
        await Future<void>.delayed(const Duration(milliseconds: 150));
      }
    }
    if (!mounted || !ref.read(playerProvider).hasTrack) return;
    await showPyureNowPlayingSheet(context);
  }

  Future<void> _closeApp() async {
    await ref.read(playerProvider.notifier).stopForExit();
    await AppLifecycleControl.closeApp();
  }

  @override
  Widget build(BuildContext context) {
    final s = AppStrings.of(context);
    final currentTab = ref.watch(navigationProvider);
    final pinnedSections = ref.watch(pinnedSectionsProvider);
    final activePinned = ref.watch(activePinnedSectionProvider);
    final moreSection = ref.watch(moreSectionProvider);
    final isPinEditorOpen = ref.watch(morePinEditorOpenProvider);
    final isScanning = ref.watch(libraryProvider.select((st) => st.isScanning));
    final updateSummary = ref.watch(
      updateProvider.select(
        (st) => (
          currentVersion: st.currentVersion,
          selfUpdateEnabled: st.selfUpdateEnabled,
          hasUpdate: st.hasUpdate,
          availableVersion: st.availableRelease?.version,
          phase: st.phase,
          progress: st.progress,
          bannerDismissed: st.bannerDismissed,
        ),
      ),
    );

    final showUpdateBanner =
        updateSummary.selfUpdateEnabled &&
        ((updateSummary.hasUpdate && !updateSummary.bannerDismissed) ||
            updateSummary.phase == AppUpdatePhase.downloading ||
            updateSummary.phase == AppUpdatePhase.awaitingInstallPermission);

    final Widget activePage;
    if (activePinned != null) {
      activePage = switch (activePinned) {
        MoreSection.folders => const FoldersTab(),
        MoreSection.search => const SearchTab(),
      };
    } else {
      activePage = switch (currentTab) {
        AppTab.albums => const AlbumsTab(),
        AppTab.tracks => const TracksTab(),
        AppTab.more => const MoreTab(),
      };
    }

    // Индекс в общем меню: [Альбомы (0), Треки (1), ...pinnedSections, Ещё (последний)]
    final int selectedNavIndex;
    if (activePinned != null) {
      final idx = pinnedSections.indexOf(activePinned);
      selectedNavIndex = idx >= 0 ? 2 + idx : 0;
    } else {
      selectedNavIndex = switch (currentTab) {
        AppTab.albums => 0,
        AppTab.tracks => 1,
        AppTab.more => 2 + pinnedSections.length,
      };
    }

    String pinnedLabel(MoreSection section) {
      return switch (section) {
        MoreSection.folders => s.foldersTitle,
        MoreSection.search => s.searchTitle,
      };
    }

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
                        selectedIndex: selectedNavIndex,
                        pinnedSections: pinnedSections,
                        pinnedLabel: pinnedLabel,
                        isScanning: isScanning,
                        currentVersion: updateSummary.currentVersion,
                        selfUpdateEnabled: updateSummary.selfUpdateEnabled,
                        availableVersion: updateSummary.availableVersion,
                        updatePhase: updateSummary.phase,
                        updateProgress: updateSummary.progress,
                        onSelectTab: (index) => ref
                            .read(navigationProvider.notifier)
                            .selectIndex(index),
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

        final canPop = activePinned == null && currentTab == AppTab.albums;
        return PopScope(
          canPop: canPop,
          onPopInvokedWithResult: (didPop, _) {
            if (didPop) return;
            if ((activePinned == MoreSection.folders ||
                    (currentTab == AppTab.more &&
                        moreSection == MoreSection.folders)) &&
                folderPath.isNotEmpty) {
              ref.read(folderBrowserPathProvider.notifier).stepUp();
            } else if (activePinned != null) {
              ref.read(navigationProvider.notifier).selectTab(AppTab.albums);
            } else if (currentTab == AppTab.more && moreSection != null) {
              ref.read(moreSectionProvider.notifier).close();
            } else if (currentTab == AppTab.more && isPinEditorOpen) {
              ref.read(morePinEditorOpenProvider.notifier).close();
            } else if (currentTab != AppTab.albums) {
              ref.read(navigationProvider.notifier).selectTab(AppTab.albums);
            }
          },
          child: Scaffold(
            appBar: AppBar(
              title: const _BrandTitle(),
              actions: [
                if (!kIsWeb &&
                    (defaultTargetPlatform == TargetPlatform.android ||
                        defaultTargetPlatform == TargetPlatform.iOS))
                  IconButton(
                    tooltip: s.closeApp,
                    onPressed: _closeApp,
                    icon: const Icon(Icons.power_settings_new_rounded),
                  ),
                IconButton(
                  tooltip: s.settings,
                  onPressed: () => showPyureSettingsSheet(context),
                  icon: const Icon(Icons.tune_rounded),
                ),
                if (updateSummary.selfUpdateEnabled)
                  IconButton(
                    tooltip: updateSummary.hasUpdate
                        ? s.updateAvailableTooltip(
                            updateSummary.availableVersion ?? '',
                          )
                        : s.checkUpdates,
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
                              width: 8,
                              height: 8,
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                      ],
                    ),
                  ),
                IconButton(
                  tooltip: s.refreshLibrary,
                  onPressed: isScanning
                      ? null
                      : () =>
                            ref.read(libraryProvider.notifier).rescanLibrary(),
                  icon: isScanning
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
                const Divider(height: 1),
              ],
            ),
            bottomNavigationBar: NavigationBar(
              selectedIndex: selectedNavIndex,
              onDestinationSelected: (index) =>
                  ref.read(navigationProvider.notifier).selectIndex(index),
              destinations: [
                NavigationDestination(
                  icon: Icon(AppTab.albums.icon),
                  selectedIcon: Icon(AppTab.albums.selectedIcon),
                  label: s.tabLabel(AppTab.albums),
                ),
                NavigationDestination(
                  icon: Icon(AppTab.tracks.icon),
                  selectedIcon: Icon(AppTab.tracks.selectedIcon),
                  label: s.tabLabel(AppTab.tracks),
                ),
                for (final section in pinnedSections)
                  NavigationDestination(
                    icon: Icon(section.icon),
                    selectedIcon: Icon(section.selectedIcon),
                    label: pinnedLabel(section),
                  ),
                NavigationDestination(
                  icon: Icon(AppTab.more.icon),
                  selectedIcon: Icon(AppTab.more.selectedIcon),
                  label: s.tabLabel(AppTab.more),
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
    required this.selectedIndex,
    required this.pinnedSections,
    required this.pinnedLabel,
    required this.isScanning,
    required this.currentVersion,
    required this.selfUpdateEnabled,
    required this.availableVersion,
    required this.updatePhase,
    required this.updateProgress,
    required this.onSelectTab,
    required this.onRescan,
    required this.onOpenSettings,
    required this.onOpenUpdates,
  });

  final int selectedIndex;
  final List<MoreSection> pinnedSections;
  final String Function(MoreSection) pinnedLabel;
  final bool isScanning;
  final String currentVersion;
  final bool selfUpdateEnabled;
  final String? availableVersion;
  final AppUpdatePhase updatePhase;
  final double? updateProgress;
  final ValueChanged<int> onSelectTab;
  final VoidCallback onRescan;
  final VoidCallback onOpenSettings;
  final VoidCallback onOpenUpdates;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;
    final s = AppStrings.of(context);

    return Container(
      width: 224,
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
              minExtendedWidth: 224,
              selectedIndex: selectedIndex,
              onDestinationSelected: onSelectTab,
              destinations: [
                NavigationRailDestination(
                  icon: Icon(AppTab.albums.icon),
                  selectedIcon: Icon(AppTab.albums.selectedIcon),
                  label: Text(s.tabLabel(AppTab.albums)),
                ),
                NavigationRailDestination(
                  icon: Icon(AppTab.tracks.icon),
                  selectedIcon: Icon(AppTab.tracks.selectedIcon),
                  label: Text(s.tabLabel(AppTab.tracks)),
                ),
                for (final section in pinnedSections)
                  NavigationRailDestination(
                    icon: Icon(section.icon),
                    selectedIcon: Icon(section.selectedIcon),
                    label: Text(pinnedLabel(section)),
                  ),
                NavigationRailDestination(
                  icon: Icon(AppTab.more.icon),
                  selectedIcon: Icon(AppTab.more.selectedIcon),
                  label: Text(s.tabLabel(AppTab.more)),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
            child: OutlinedButton.icon(
              onPressed: onOpenSettings,
              icon: const Icon(Icons.tune_rounded, size: 17),
              label: Text(s.settings),
            ),
          ),
          Container(
            margin: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: theme.colorScheme.surfaceContainer,
              border: Border.all(color: pyure.cardBorder),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                FilledButton.tonalIcon(
                  onPressed: isScanning ? null : onRescan,
                  icon: isScanning
                      ? const SizedBox(
                          width: 15,
                          height: 15,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.refresh_rounded, size: 17),
                  label: Text(isScanning ? s.scanning : s.refreshShort),
                ),
                const SizedBox(height: 6),
                if (!selfUpdateEnabled)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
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
                    icon: const Icon(Icons.system_update_rounded, size: 17),
                    label: Text(
                      updatePhase == AppUpdatePhase.downloading &&
                              updateProgress != null
                          ? s.downloadingPercent((updateProgress! * 100).round())
                          : s.versionLabel(availableVersion!),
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
                        : const Icon(Icons.system_update_rounded, size: 15),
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
    final s = AppStrings.of(context);

    final String label;
    final String cta;
    if (phase == AppUpdatePhase.downloading) {
      final pct = progress != null ? ' ${(progress! * 100).round()}%' : '';
      label = s.bannerDownloading(availableVersion, pct);
      cta = s.open;
    } else if (phase == AppUpdatePhase.awaitingInstallPermission) {
      label = s.bannerInstallPermission;
      cta = s.install;
    } else {
      label = s.bannerUpdateAvailable(availableVersion);
      cta = s.updateAction;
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
              tooltip: s.dismiss,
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
