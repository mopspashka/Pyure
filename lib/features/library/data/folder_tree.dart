import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../../../core/models/track.dart';
import '../../../core/platform/music_source.dart';
import '../../../core/utils/audio_formats.dart';
import '../../../core/utils/formatters.dart';
import '../../../core/utils/m3u_codec.dart';

/// Узел дерева папок локальной библиотеки.
@immutable
class LibraryFolderNode {
  const LibraryFolderNode({
    required this.name,
    required this.relativePath,
    required this.subfolders,
    required this.directTracks,
    required this.totalTrackCount,
    this.artworkPath,
  });

  final String name;
  final String relativePath;
  final List<LibraryFolderNode> subfolders;
  final List<Track> directTracks;
  final int totalTrackCount;
  final String? artworkPath;

  /// Рекурсивно собирает все треки в этой папке и всех вложенных подпапках.
  List<Track> collectAllTracksRecursive() {
    if (subfolders.isEmpty) return directTracks;
    final all = <Track>[...directTracks];
    for (final child in subfolders) {
      all.addAll(child.collectAllTracksRecursive());
    }
    return List<Track>.unmodifiable(all);
  }
}

class _MutableFolderNode {
  _MutableFolderNode({required this.name, required this.relativePath});

  final String name;
  final String relativePath;
  final Map<String, _MutableFolderNode> children = {};
  final List<Track> directTracks = [];

  LibraryFolderNode buildImmutable() {
    final childNodes = children.values
        .map((c) => c.buildImmutable())
        .toList(growable: false)
      ..sort((a, b) => compareLatinThenCyrillic(a.name, b.name));

    final sortedTracks = List<Track>.from(directTracks)
      ..sort((a, b) {
        final numA = a.trackNumber ?? 999999;
        final numB = b.trackNumber ?? 999999;
        if (numA != numB) return numA.compareTo(numB);
        final titleCmp = compareLatinThenCyrillic(a.title, b.title);
        if (titleCmp != 0) return titleCmp;
        return (a.cueStartMs ?? -1).compareTo(b.cueStartMs ?? -1);
      });

    var count = sortedTracks.length;
    String? art;
    for (final t in sortedTracks) {
      if (t.artworkPath != null && t.artworkPath!.isNotEmpty) {
        art = t.artworkPath;
        break;
      }
    }
    for (final child in childNodes) {
      count += child.totalTrackCount;
      art ??= child.artworkPath;
    }

    return LibraryFolderNode(
      name: name,
      relativePath: relativePath,
      subfolders: List<LibraryFolderNode>.unmodifiable(childNodes),
      directTracks: List<Track>.unmodifiable(sortedTracks),
      totalTrackCount: count,
      artworkPath: art,
    );
  }
}

/// Строит иерархическое дерево папок из списка треков библиотеки.
abstract final class LibraryFolderTreeBuilder {
  static LibraryFolderNode build({
    required List<Track> tracks,
    required String rootName,
    List<MusicFolderRef> rootFolders = const [],
  }) {
    final root = _MutableFolderNode(
      name: rootName.trim().isEmpty ? 'Library' : rootName.trim(),
      relativePath: '',
    );

    final useMultiRoot = rootFolders.length > 1;
    final rootLabelByUri = <String, String>{};
    if (useMultiRoot) {
      final usedLower = <String, int>{};
      for (final folder in rootFolders) {
        final rawBase = folder.displayName.trim().replaceAll('/', ' ').trim();
        final base = rawBase.isEmpty ? 'Music' : rawBase;
        final lower = base.toLowerCase();
        final count = (usedLower[lower] ?? 0) + 1;
        usedLower[lower] = count;
        rootLabelByUri[folder.uri] = count == 1 ? base : '$base ($count)';
      }
    }

    for (final track in tracks) {
      final relPath = resolveTrackRelativeFolderPath(track);
      final rootPrefix = useMultiRoot ? rootLabelByUri[track.folderUri] : null;
      final fullRelPath = rootPrefix == null
          ? relPath
          : (relPath.isEmpty ? rootPrefix : '$rootPrefix/$relPath');

      if (fullRelPath.isEmpty) {
        root.directTracks.add(track);
        continue;
      }
      final segments = fullRelPath.split('/').where((s) => s.isNotEmpty);
      var cursor = root;
      var currentPath = '';
      for (final seg in segments) {
        currentPath = currentPath.isEmpty ? seg : '$currentPath/$seg';
        final segKey = seg.toLowerCase();
        cursor = cursor.children.putIfAbsent(
          segKey,
          () => _MutableFolderNode(name: seg, relativePath: currentPath),
        );
      }
      cursor.directTracks.add(track);
    }

    return root.buildImmutable();
  }

  /// Находит узел по относительному пути (или возвращает [root], если путь не найден).
  static LibraryFolderNode resolveNode(
    LibraryFolderNode root,
    String relativePath,
  ) {
    final clean = normalizeRelativeFolderPath(relativePath);
    if (clean.isEmpty) return root;
    var current = root;
    for (final seg in clean.split('/')) {
      final segLower = seg.toLowerCase();
      LibraryFolderNode? matched;
      for (final child in current.subfolders) {
        if (child.name.toLowerCase() == segLower) {
          matched = child;
          break;
        }
      }
      if (matched == null) return root;
      current = matched;
    }
    return current;
  }

  /// Возвращает относительный путь папки для трека (с fallback для старых записей БД).
  static String resolveTrackRelativeFolderPath(Track track) {
    final direct = normalizeRelativeFolderPath(track.relativeFolderPath);
    if (direct.isNotEmpty) return direct;

    final mediaUri = track.mediaSourceUri;
    if (!isRemoteHttpSource(mediaUri) &&
        !mediaUri.startsWith('content://') &&
        track.folderUri.isNotEmpty &&
        !track.folderUri.startsWith('content://')) {
      try {
        final dir = p.normalize(p.dirname(mediaUri));
        final root = p.normalize(track.folderUri);
        if (p.isWithin(root, dir)) {
          final rel = normalizeRelativeFolderPath(p.relative(dir, from: root));
          if (rel.isNotEmpty && !rel.startsWith('..')) {
            return rel;
          }
        }
      } catch (_) {}
    }

    return normalizeRelativeFolderPath(track.parentFolderName);
  }
}
