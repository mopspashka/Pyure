import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/models/search_by_mode.dart';

/// Режим вкладки поиска: по локальной оффлайн-библиотеке или по онлайн-площадкам.
enum SearchScope {
  offline(labelRu: 'Оффлайн'),
  online(labelRu: 'Онлайн');

  const SearchScope({required this.labelRu});

  final String labelRu;
}

/// Вкладки верхнего уровня в приложении Pyure.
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
  folders(
    labelRu: 'Папки',
    icon: Icons.folder_outlined,
    selectedIcon: Icons.folder_rounded,
  ),
  playlists(
    labelRu: 'Плейлисты',
    icon: Icons.queue_music_outlined,
    selectedIcon: Icons.queue_music_rounded,
  ),
  online(
    labelRu: 'Онлайн',
    icon: Icons.cloud_outlined,
    selectedIcon: Icons.cloud_done_rounded,
  ),
  search(
    labelRu: 'Поиск',
    icon: Icons.search_rounded,
    selectedIcon: Icons.search_rounded,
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

class NavigationNotifier extends Notifier<AppTab> {
  @override
  AppTab build() => AppTab.albums;

  void selectTab(AppTab tab) {
    state = tab;
  }

  void selectIndex(int index) {
    if (index >= 0 && index < AppTab.values.length) {
      state = AppTab.values[index];
    }
  }

  void openOnlineSearch() {
    ref.read(searchScopeProvider.notifier).setScope(SearchScope.online);
    state = AppTab.search;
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
