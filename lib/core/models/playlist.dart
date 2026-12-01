import 'package:flutter/foundation.dart';

/// Локальный плейлист пользователя, хранящийся в SQLite.
@immutable
class UserPlaylist {
  const UserPlaylist({
    required this.id,
    required this.name,
    required this.trackCount,
    required this.createdAtEpochMs,
    required this.updatedAtEpochMs,
    this.artworkPath,
  });

  final int id;
  final String name;
  final int trackCount;
  final int createdAtEpochMs;
  final int updatedAtEpochMs;
  final String? artworkPath;

  UserPlaylist copyWith({
    int? id,
    String? name,
    int? trackCount,
    int? createdAtEpochMs,
    int? updatedAtEpochMs,
    String? artworkPath,
  }) {
    return UserPlaylist(
      id: id ?? this.id,
      name: name ?? this.name,
      trackCount: trackCount ?? this.trackCount,
      createdAtEpochMs: createdAtEpochMs ?? this.createdAtEpochMs,
      updatedAtEpochMs: updatedAtEpochMs ?? this.updatedAtEpochMs,
      artworkPath: artworkPath ?? this.artworkPath,
    );
  }

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is UserPlaylist &&
          runtimeType == other.runtimeType &&
          id == other.id &&
          name == other.name &&
          trackCount == other.trackCount &&
          createdAtEpochMs == other.createdAtEpochMs &&
          updatedAtEpochMs == other.updatedAtEpochMs &&
          artworkPath == other.artworkPath;

  @override
  int get hashCode => Object.hash(
    id,
    name,
    trackCount,
    createdAtEpochMs,
    updatedAtEpochMs,
    artworkPath,
  );
}
