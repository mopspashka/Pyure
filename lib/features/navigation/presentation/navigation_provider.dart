import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/search_by_mode.dart';
import '../../library/presentation/library_provider.dart';

/// Вкладки верхнего уровня в приложении Pyure (ПК и телефоны).
enum AppTab {
  albums(
    labelRu: 'Альбомы',
    icon: Icons.album_outlined,
    selectedIcon: Icons.album_rounded,
  ),
  tracks(
    labelRu: 'Треки',
    icon: Icons.music_note_outlined,
    selectedIcon: Icons.music_note_rounded,
  ),
  more(
    labelRu: 'Ещё',
    icon: Icons.grid_view_outlined,
    selectedIcon: Icons.grid_view_rounded,
  );

  const AppTab({
    required this.labelRu,
    required this.icon,
    required this.selectedIcon,
  });

  final String labelRu;
  final IconData icon;
  final IconData selectedIcon;
}

/// Подразделы внутри вкладки «Ещё» (их также можно закрепить в главном меню).
enum MoreSection {
  folders(
    icon: Icons.folder_outlined,
    selectedIcon: Icons.folder_rounded,
  ),
  search(
    icon: Icons.search_outlined,
    selectedIcon: Icons.search_rounded,
  );

  const MoreSection({required this.icon, required this.selectedIcon});

  final IconData icon;
  final IconData selectedIcon;
}

class PinnedSectionsNotifier extends Notifier<List<MoreSection>> {
  @override
  List<MoreSection> build() {
    final saved = ref.watch(appPreferencesProvider).getPinnedMoreSections();
    return List<MoreSection>.unmodifiable([
      for (final section in MoreSection.values)
        if (saved.contains(section.name)) section,
    ]);
  }

  Future<void> toggle(MoreSection section) async {
    final nextSet = state.toSet();
    final removed = !nextSet.add(section);
    if (removed) {
      nextSet.remove(section);
      if (ref.read(activePinnedSectionProvider) == section) {
        ref.read(activePinnedSectionProvider.notifier).clear();
      }
    }
    final ordered = List<MoreSection>.unmodifiable([
      for (final s in MoreSection.values)
        if (nextSet.contains(s)) s,
    ]);
    state = ordered;
    await ref
        .read(appPreferencesProvider)
        .setPinnedMoreSections([for (final s in ordered) s.name]);
  }
}

final pinnedSectionsProvider =
    NotifierProvider<PinnedSectionsNotifier, List<MoreSection>>(
      PinnedSectionsNotifier.new,
    );

class ActivePinnedSectionNotifier extends Notifier<MoreSection?> {
  @override
  MoreSection? build() => null;

  void select(MoreSection section) {
    state = section;
  }

  void clear() {
    state = null;
  }
}

final activePinnedSectionProvider =
    NotifierProvider<ActivePinnedSectionNotifier, MoreSection?>(
      ActivePinnedSectionNotifier.new,
    );

class MoreSectionNotifier extends Notifier<MoreSection?> {
  @override
  MoreSection? build() => null;

  void open(MoreSection? section) {
    state = section;
  }

  void close() {
    state = null;
  }
}

final moreSectionProvider =
    NotifierProvider<MoreSectionNotifier, MoreSection?>(
      MoreSectionNotifier.new,
    );

class MorePinEditorOpenNotifier extends Notifier<bool> {
  @override
  bool build() => false;

  void open() {
    state = true;
  }

  void close() {
    state = false;
  }
}

final morePinEditorOpenProvider =
    NotifierProvider<MorePinEditorOpenNotifier, bool>(
      MorePinEditorOpenNotifier.new,
    );

class NavigationNotifier extends Notifier<AppTab> {
  @override
  AppTab build() {
    final saved = ref.read(appPreferencesProvider).getLastTabName();
    for (final tab in AppTab.values) {
      if (tab.name == saved) return tab;
    }
    return AppTab.albums;
  }

  void selectTab(AppTab tab) {
    ref.read(activePinnedSectionProvider.notifier).clear();
    if (tab == AppTab.more && state == AppTab.more) {
      // Повторное нажатие на «Ещё» возвращает в корень раздела «Ещё».
      ref.read(moreSectionProvider.notifier).close();
      ref.read(morePinEditorOpenProvider.notifier).close();
      return;
    }
    state = tab;
    unawaited(ref.read(appPreferencesProvider).setLastTabName(tab.name));
  }

  void selectPinnedSection(MoreSection section) {
    ref.read(activePinnedSectionProvider.notifier).select(section);
  }

  void selectIndex(int index) {
    final pinned = ref.read(pinnedSectionsProvider);
    // Порядок в меню: [Альбомы (0), Треки (1), ...pinned, Ещё (последний)]
    if (index == 0) {
      selectTab(AppTab.albums);
    } else if (index == 1) {
      selectTab(AppTab.tracks);
    } else if (index >= 2 && index < 2 + pinned.length) {
      selectPinnedSection(pinned[index - 2]);
    } else if (index == 2 + pinned.length) {
      selectTab(AppTab.more);
    }
  }

  void openMoreSection(MoreSection section) {
    ref.read(activePinnedSectionProvider.notifier).clear();
    ref.read(morePinEditorOpenProvider.notifier).close();
    ref.read(moreSectionProvider.notifier).open(section);
    state = AppTab.more;
    unawaited(
      ref.read(appPreferencesProvider).setLastTabName(AppTab.more.name),
    );
  }
}

final navigationProvider = NotifierProvider<NavigationNotifier, AppTab>(
  NavigationNotifier.new,
);

class FolderBrowserPathNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setPath(String path) {
    state = path;
  }

  void stepUp() {
    if (state.isEmpty) return;
    final idx = state.lastIndexOf('/');
    state = idx <= 0 ? '' : state.substring(0, idx);
  }
}

final folderBrowserPathProvider =
    NotifierProvider<FolderBrowserPathNotifier, String>(
      FolderBrowserPathNotifier.new,
    );

class SearchByModeNotifier extends Notifier<SearchByMode> {
  @override
  SearchByMode build() => SearchByMode.all;

  void toggleArtist() {
    state = state == SearchByMode.artist
        ? SearchByMode.all
        : SearchByMode.artist;
  }

  void toggleTitle() {
    state = state == SearchByMode.title
        ? SearchByMode.all
        : SearchByMode.title;
  }

  void toggleAlbum() {
    state = state == SearchByMode.album
        ? SearchByMode.all
        : SearchByMode.album;
  }

  void setMode(SearchByMode mode) {
    state = mode;
  }
}

final searchByModeProvider =
    NotifierProvider<SearchByModeNotifier, SearchByMode>(
      SearchByModeNotifier.new,
    );

class SearchQueryNotifier extends Notifier<String> {
  @override
  String build() => '';

  void setQuery(String value) {
    state = value;
  }

  void clear() {
    state = '';
  }
}

final searchQueryProvider = NotifierProvider<SearchQueryNotifier, String>(
  SearchQueryNotifier.new,
);
