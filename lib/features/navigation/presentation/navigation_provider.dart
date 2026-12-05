import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/search_by_mode.dart';
import '../../library/presentation/library_provider.dart';

/// Режим вкладки поиска: по локальной оффлайн-библиотеке или по онлайн-площадкам.
enum SearchScope {
  offline(labelRu: 'Оффлайн'),
  online(labelRu: 'Онлайн');

  const SearchScope({required this.labelRu});

  final String labelRu;
}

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

/// Подразделы внутри вкладки «Ещё».
enum MoreSection {
  folders(icon: Icons.folder_outlined),
  playlists(icon: Icons.queue_music_outlined),
  online(icon: Icons.cloud_outlined),
  search(icon: Icons.search_rounded);

  const MoreSection({required this.icon});

  final IconData icon;
}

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
    if (tab == AppTab.more && state == AppTab.more) {
      // Повторное нажатие на «Ещё» возвращает в корень раздела «Ещё».
      ref.read(moreSectionProvider.notifier).close();
      return;
    }
    state = tab;
    unawaited(ref.read(appPreferencesProvider).setLastTabName(tab.name));
  }

  void selectIndex(int index) {
    if (index >= 0 && index < AppTab.values.length) {
      selectTab(AppTab.values[index]);
    }
  }

  void openMoreSection(MoreSection section) {
    ref.read(moreSectionProvider.notifier).open(section);
    state = AppTab.more;
    unawaited(
      ref.read(appPreferencesProvider).setLastTabName(AppTab.more.name),
    );
  }

  void openOnlineSearch() {
    ref.read(searchScopeProvider.notifier).setScope(SearchScope.online);
    openMoreSection(MoreSection.search);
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

class SearchScopeNotifier extends Notifier<SearchScope> {
  @override
  SearchScope build() => SearchScope.offline;

  void setScope(SearchScope scope) {
    state = scope;
  }
}

final searchScopeProvider = NotifierProvider<SearchScopeNotifier, SearchScope>(
  SearchScopeNotifier.new,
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
