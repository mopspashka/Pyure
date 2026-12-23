import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Абстракция хранилища ключ-значение (позволяет переключаться между
/// системным [SharedPreferences] и локальным JSON-файлом для Portable Windows).
abstract interface class KeyValueStore {
  String? getString(String key);
  int? getInt(String key);
  double? getDouble(String key);
  bool? getBool(String key);

  Future<bool> setString(String key, String value);
  Future<bool> setInt(String key, int value);
  Future<bool> setDouble(String key, double value);
  Future<bool> setBool(String key, bool value);
  Future<bool> remove(String key);
}

/// Реализация [KeyValueStore] поверх стандартного [SharedPreferences].
class SharedPrefsKeyValueStore implements KeyValueStore {
  const SharedPrefsKeyValueStore(this._prefs);

  final SharedPreferences _prefs;

  @override
  bool? getBool(String key) => _prefs.getBool(key);

  @override
  double? getDouble(String key) => _prefs.getDouble(key);

  @override
  int? getInt(String key) => _prefs.getInt(key);

  @override
  String? getString(String key) => _prefs.getString(key);

  @override
  Future<bool> remove(String key) => _prefs.remove(key);

  @override
  Future<bool> setBool(String key, bool value) => _prefs.setBool(key, value);

  @override
  Future<bool> setDouble(String key, double value) =>
      _prefs.setDouble(key, value);

  @override
  Future<bool> setInt(String key, int value) => _prefs.setInt(key, value);

  @override
  Future<bool> setString(String key, String value) =>
      _prefs.setString(key, value);
}

/// Файловое хранилище настроек (JSON) для Portable-сборки Windows,
/// исключающее запись пользовательских настроек в `%APPDATA%`.
class JsonFileKeyValueStore implements KeyValueStore {
  JsonFileKeyValueStore._(this._file, this._values);

  final File _file;
  final Map<String, Object?> _values;
  Future<void> _writeQueue = Future<void>.value();

  static Future<JsonFileKeyValueStore> open(File file) async {
    final values = <String, Object?>{};
    try {
      if (await file.exists()) {
        final raw = await file.readAsString();
        final decoded = jsonDecode(raw);
        if (decoded is Map) {
          for (final entry in decoded.entries) {
            values[entry.key.toString()] = entry.value;
          }
        }
      }
    } catch (_) {
      // При повреждённом файле настроек начинаем с чистого состояния.
    }
    return JsonFileKeyValueStore._(file, values);
  }

  @override
  bool? getBool(String key) {
    final v = _values[key];
    return v is bool ? v : null;
  }

  @override
  double? getDouble(String key) {
    final v = _values[key];
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return null;
  }

  @override
  int? getInt(String key) {
    final v = _values[key];
    if (v is int) return v;
    if (v is num) return v.toInt();
    return null;
  }

  @override
  String? getString(String key) {
    final v = _values[key];
    return v is String ? v : null;
  }

  Future<bool> _persist() {
    final snapshot = jsonEncode(_values);
    final nextWrite = _writeQueue.then((_) async {
      await _file.parent.create(recursive: true);
      final tmp = File('${_file.path}.tmp');
      await tmp.writeAsString(snapshot, flush: true);
      if (await _file.exists()) {
        await _file.delete();
      }
      await tmp.rename(_file.path);
    });
    _writeQueue = nextWrite.catchError((Object _) {});
    return nextWrite.then((_) => true).catchError((Object _) => false);
  }

  @override
  Future<bool> remove(String key) {
    _values.remove(key);
    return _persist();
  }

  @override
  Future<bool> setBool(String key, bool value) {
    _values[key] = value;
    return _persist();
  }

  @override
  Future<bool> setDouble(String key, double value) {
    _values[key] = value;
    return _persist();
  }

  @override
  Future<bool> setInt(String key, int value) {
    _values[key] = value;
    return _persist();
  }

  @override
  Future<bool> setString(String key, String value) {
    _values[key] = value;
    return _persist();
  }
}

/// Временное хранилище настроек в памяти (фолбэк при сбое или таймауте хранилища на старте).
class InMemoryKeyValueStore implements KeyValueStore {
  final Map<String, Object> _values = <String, Object>{};

  @override
  bool? getBool(String key) => _values[key] as bool?;

  @override
  double? getDouble(String key) => _values[key] as double?;

  @override
  int? getInt(String key) => _values[key] as int?;

  @override
  String? getString(String key) => _values[key] as String?;

  @override
  Future<bool> remove(String key) async {
    _values.remove(key);
    return true;
  }

  @override
  Future<bool> setBool(String key, bool value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setDouble(String key, double value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setInt(String key, int value) async {
    _values[key] = value;
    return true;
  }

  @override
  Future<bool> setString(String key, String value) async {
    _values[key] = value;
    return true;
  }
}

/// Управляет определением Portable-режима на Windows и путями хранения данных.
abstract final class PortableStorage {
  static const List<String> markerFileNames = <String>[
    'portable',
    'portable.txt',
    'pyure.portable',
  ];

  static bool? _cachedPortable;
  static String? _cachedDataDirPath;

  /// Проверяет, содержит ли директория рядом с `pyure.exe` маркер-файл
  /// портативной версии (`portable`, `portable.txt` или `pyure.portable`).
  static bool detectPortableInDirectory(Directory dir) {
    for (final name in markerFileNames) {
      if (File(p.join(dir.path, name)).existsSync()) {
        return true;
      }
    }
    return false;
  }

  /// Возвращает `true`, если текущая Windows-сборка запущена в Portable-режиме.
  static bool isPortableWindows() {
    if (kIsWeb || !Platform.isWindows) return false;
    final cached = _cachedPortable;
    if (cached != null) return cached;
    try {
      final exeDir = File(Platform.resolvedExecutable).parent;
      final detected = detectPortableInDirectory(exeDir);
      _cachedPortable = detected;
      if (detected) {
        _cachedDataDirPath = p.join(exeDir.path, 'pyure_data');
      }
      return detected;
    } catch (_) {
      _cachedPortable = false;
      return false;
    }
  }

  /// Возвращает директорию для БД, кэша обложек и настроек:
  /// рядом с exe (`pyure_data/`) в Portable Windows или стандартную системную папку.
  static Future<Directory> resolveDataDirectory() async {
    if (isPortableWindows() && _cachedDataDirPath != null) {
      final dir = Directory(_cachedDataDirPath!);
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      return dir;
    }
    final supportDir = await getApplicationSupportDirectory();
    if (!await supportDir.exists()) {
      await supportDir.create(recursive: true);
    }
    return supportDir;
  }

  /// Создаёт [KeyValueStore] для настроек приложения.
  static Future<KeyValueStore> openPreferencesStore() async {
    if (isPortableWindows()) {
      final dataDir = await resolveDataDirectory();
      return JsonFileKeyValueStore.open(
        File(p.join(dataDir.path, 'pyure_prefs.json')),
      );
    }
    final prefs = await SharedPreferences.getInstance();
    return SharedPrefsKeyValueStore(prefs);
  }
}
