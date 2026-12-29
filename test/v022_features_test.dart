import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pyure/core/l10n/app_strings.dart';
import 'package:pyure/core/models/track.dart';
import 'package:pyure/core/platform/music_source.dart';
import 'package:pyure/core/platform/portable_storage.dart';
import 'package:pyure/core/preferences/app_preferences.dart';
import 'package:pyure/core/update/app_updater_service.dart';
import 'package:pyure/core/widgets/alphabet_scrollbar.dart';
import 'package:pyure/features/library/data/folder_tree.dart';
import 'package:pyure/features/navigation/presentation/navigation_provider.dart';

class _InMemoryStore implements KeyValueStore {
  final Map<String, Object> _data = {};

  @override
  bool? getBool(String key) => _data[key] as bool?;

  @override
  double? getDouble(String key) => _data[key] as double?;

  @override
  int? getInt(String key) => _data[key] as int?;

  @override
  String? getString(String key) => _data[key] as String?;

  @override
  Future<bool> remove(String key) async {
    _data.remove(key);
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _data[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _data[key] = value;
    return true;
  }

  @override
  Future<bool> setInt(String key, int value) async {
    _data[key] = value;
    return true;
  }

  @override
  Future<bool> setString(String key, String value) async {
    _data[key] = value;
    return true;
  }
}

Track _track({
  required int id,
  required String title,
  required String folderUri,
  required String relativeFolderPath,
}) {
  return Track(
    id: id,
    title: title,
    artist: 'Artist',
    album: 'Album',
    albumKey: 'album:album',
    sourceUri: '$folderUri/$relativeFolderPath/$title.flac',
    folderUri: folderUri,
    parentFolderName: relativeFolderPath.isEmpty
        ? 'Root'
        : relativeFolderPath.split('/').last,
    relativeFolderPath: relativeFolderPath,
    durationMs: 180000,
    addedAtEpochMs: id * 1000,
    fileSizeBytes: 1024,
    lastModifiedMs: 1000,
  );
}

void main() {
  group('v0.2.2 Multi-folder preferences', () {
    test('migrates legacy single folder keys cleanly', () async {
      final store = _InMemoryStore();
      await store.setString('selected_folder_uri', 'C:/Music');
      await store.setString('selected_folder_name', 'Music');
      await store.setBool('selected_folder_is_saf', false);

      final prefs = AppPreferences.fromStore(store);
      final folders = prefs.getSelectedFolders();

      expect(folders.length, 1);
      expect(folders.first.uri, 'C:/Music');
      expect(folders.first.displayName, 'Music');
      expect(prefs.getSelectedFolder()?.uri, 'C:/Music');
    });

    test('adds, deduplicates, and removes multiple root folders', () async {
      final prefs = AppPreferences.fromStore(_InMemoryStore());

      const f1 = MusicFolderRef(
        uri: 'C:/Music',
        displayName: 'Music',
        isSafTree: false,
      );
      const f2 = MusicFolderRef(
        uri: 'D:/Lossless',
        displayName: 'Lossless',
        isSafTree: false,
      );

      await prefs.addSelectedFolder(f1);
      await prefs.addSelectedFolder(f2);
      await prefs.addSelectedFolder(f1); // duplicate ignored

      expect(prefs.getSelectedFolders().map((f) => f.uri).toList(), [
        'C:/Music',
        'D:/Lossless',
      ]);

      await prefs.removeSelectedFolder('C:/Music');
      expect(prefs.getSelectedFolders().map((f) => f.uri).toList(), [
        'D:/Lossless',
      ]);
      expect(prefs.getSelectedFolder()?.uri, 'D:/Lossless');

      await prefs.removeSelectedFolder('D:/Lossless');
      expect(prefs.getSelectedFolders(), isEmpty);
      expect(prefs.getSelectedFolder(), isNull);
    });
  });

  group('v0.2.2 Multi-folder tree builder', () {
    test('groups tracks under each root folder when multiple roots exist', () {
      const root1 = MusicFolderRef(
        uri: 'C:/Music',
        displayName: 'Music',
        isSafTree: false,
      );
      const root2 = MusicFolderRef(
        uri: 'D:/Music',
        displayName: 'Music',
        isSafTree: false,
      );

      final tracks = [
        _track(
          id: 1,
          title: 'Song A',
          folderUri: root1.uri,
          relativeFolderPath: 'Rock/Album1',
        ),
        _track(
          id: 2,
          title: 'Song B',
          folderUri: root2.uri,
          relativeFolderPath: 'Jazz',
        ),
      ];

      final tree = LibraryFolderTreeBuilder.build(
        tracks: tracks,
        rootName: 'Library',
        rootFolders: const [root1, root2],
      );

      expect(tree.subfolders.map((n) => n.name).toList(), [
        'Music',
        'Music (2)',
      ]);
      expect(tree.subfolders[0].totalTrackCount, 1);
      expect(tree.subfolders[1].totalTrackCount, 1);

      final resolved = LibraryFolderTreeBuilder.resolveNode(
        tree,
        'Music/Rock/Album1',
      );
      expect(resolved.directTracks.map((t) => t.title).toList(), ['Song A']);
    });
  });

  group('v0.2.2 Localization (RU / EN / Norsk Bokmål)', () {
    test('resolves system locales and persists language preference', () async {
      expect(AppLanguage.resolveSystem(const Locale('ru')), AppLanguage.ru);
      expect(AppLanguage.resolveSystem(const Locale('nb')), AppLanguage.nb);
      expect(AppLanguage.resolveSystem(const Locale('no')), AppLanguage.nb);
      expect(AppLanguage.resolveSystem(const Locale('nn')), AppLanguage.nb);
      expect(AppLanguage.resolveSystem(const Locale('en')), AppLanguage.en);
      expect(AppLanguage.resolveSystem(const Locale('de')), AppLanguage.de);
      expect(AppLanguage.resolveSystem(const Locale('ko')), AppLanguage.en);

      final prefs = AppPreferences.fromStore(_InMemoryStore());
      expect(prefs.getAppLanguageCode(), isNull);
      await prefs.setAppLanguageCode(AppLanguage.nb.code);
      expect(AppLanguage.fromCode(prefs.getAppLanguageCode()), AppLanguage.nb);
    });

    test('provides distinct labels and pluralization for RU, EN, NB', () {
      const ru = AppStrings(AppLanguage.ru);
      const en = AppStrings(AppLanguage.en);
      const nb = AppStrings(AppLanguage.nb);

      expect(ru.tabLabel(AppTab.more), 'Ещё');
      expect(en.tabLabel(AppTab.more), 'More');
      expect(nb.tabLabel(AppTab.more), 'Mer');

      expect(ru.trackCount(1), '1 трек');
      expect(ru.trackCount(3), '3 трека');
      expect(ru.trackCount(5), '5 треков');
      expect(en.trackCount(1), '1 track');
      expect(en.trackCount(5), '5 tracks');
      expect(nb.trackCount(1), '1 spor');
      expect(nb.trackCount(5), '5 spor');

      expect(nb.settings, 'Innstillinger');
      expect(nb.musicFoldersSection, 'Musikkmapper');
    });
  });

  group('v2.3 Alphabet scrollbar, state persistence & SemVer', () {
    test('builds A-Z / А-Я / # index buckets correctly', () {
      final entries = buildAlphabetIndex([
        '1914',
        'Bathory',
        'Burzum',
        'Darkthrone',
        'Ария',
        'Ёжик',
        'Кино',
      ]);
      expect(entries.map((e) => e.letter).toList(), ['#', 'B', 'D', 'А', 'Е', 'К']);
      expect(entries[1].itemIndex, 1);
      expect(entries[2].itemIndex, 3);
      expect(entries[3].itemIndex, 4);
    });

    test('persists last tab and scroll offsets in AppPreferences', () async {
      final prefs = AppPreferences.fromStore(_InMemoryStore());
      expect(prefs.getLastTabName(), isNull);
      expect(prefs.getScrollOffset('albums'), 0.0);

      await prefs.setLastTabName('tracks');
      await prefs.setScrollOffset('albums', 420.5);
      await prefs.setPinnedMoreSections(['search', 'folders']);

      expect(prefs.getLastTabName(), 'tracks');
      expect(prefs.getScrollOffset('albums'), 420.5);
      expect(prefs.getPinnedMoreSections(), ['search', 'folders']);
    });

    test('SemVer treats 1.7 as newer than 1.6 and detects same-version hotfixes', () {
      expect(SemVer.tryParse(kCurrentAppVersion)?.normalized, '1.7.0');
      expect(SemVer.isNewer('v1.7', '1.6'), isTrue);
      expect(SemVer.isNewer('v3.9', '3.8'), isTrue);
      expect(SemVer.isNewer('v3.8', '3.7'), isTrue);
      expect(SemVer.isNewer('v3.7', '3.6'), isTrue);
      expect(SemVer.isNewer('v3.6', '3.5'), isTrue);
      expect(SemVer.isNewer('v3.5', '3.4'), isTrue);
      expect(SemVer.isNewer('v3.4', '3.3'), isTrue);
      expect(SemVer.isNewer('v3.3', '3.2'), isTrue);
      expect(SemVer.isNewer('v3.2', '3.1'), isTrue);
      expect(SemVer.isNewer('v3.1', '3.0'), isTrue);
      expect(SemVer.isNewer('v3.0', '2.9'), isTrue);
      expect(SemVer.isNewer('v2.9', '2.8'), isTrue);
      expect(SemVer.isNewer('v2.8', '2.7'), isTrue);
      expect(SemVer.isNewer('v2.7', '2.6'), isTrue);
      expect(SemVer.isNewer('v2.6', '2.5'), isTrue);
      expect(SemVer.isNewer('v2.5', '2.4'), isTrue);
      expect(SemVer.isNewer('v2.4', '2.3'), isTrue);
      expect(SemVer.isNewer('v2.3', '0.2.2'), isTrue);

      final hotfixRelease = AppReleaseInfo.fromGitHubJson({
        'tag_name': 'v2.3',
        'html_url': 'https://github.com/mopspashka/Pyure/releases/tag/v2.3',
        'body': 'Notes\n\n<!-- pyure-commit: abcdef1234567890 -->',
        'assets': const <Object>[],
      })!;
      expect(hotfixRelease.buildCommit, 'abcdef1234567890');
      expect(hotfixRelease.notes, 'Notes');
      expect(
        isReleaseUpdateAvailable(
          hotfixRelease,
          currentVersion: '2.3',
          currentBuildCommit: '1111111111111111',
        ),
        isTrue,
      );
      expect(
        isReleaseUpdateAvailable(
          hotfixRelease,
          currentVersion: '2.3',
          currentBuildCommit: 'abcdef1234567890',
        ),
        isFalse,
      );
    });
  });
}
