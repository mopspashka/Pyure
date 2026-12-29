import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../platform/portable_storage.dart';

/// Текущая встроенная версия приложения (синхронизируется с `pubspec.yaml`).
const String kCurrentAppVersion = '1.7';

/// SHA коммита сборки (передаётся из CI через `--dart-define=APP_COMMIT_SHA=...`)
/// для обнаружения мелких обновлений (хотфиксов) внутри той же версии.
const String kCurrentBuildCommit = String.fromEnvironment('APP_COMMIT_SHA');

/// True, если приложение собрано для F-Droid (без самообновления из GitHub Releases).
const bool kIsFdroidBuild = bool.fromEnvironment('FDROID');

/// Эндпоинт последнего стабильного релиза Pyure на GitHub.
const String kGitHubLatestReleaseApi =
    'https://api.github.com/repos/mopspashka/Pyure/releases/latest';

/// Страница релизов Pyure на GitHub.
const String kGitHubReleasesPageUrl =
    'https://github.com/mopspashka/Pyure/releases';

/// Минимально допустимый размер установочного файла (1 МБ), чтобы отсечь HTML-ответы ошибок.
const int _kMinValidBinaryBytes = 1024 * 1024;

class _DigestSink implements Sink<Digest> {
  Digest? value;

  @override
  void add(Digest data) => value = data;

  @override
  void close() {}
}

/// Разбирает содержимое файла `SHA256SUMS.txt` в карту `имя_файла_lower -> sha256_lower`.
Map<String, String> parseSha256Sums(String content) {
  final result = <String, String>{};
  final hexPattern = RegExp(r'^[0-9a-fA-F]{64}$');
  for (final rawLine in content.split(RegExp(r'\r?\n'))) {
    final line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    final match = RegExp(r'^([0-9a-fA-F]{64})\s+\*?(.+)$').firstMatch(line);
    if (match == null) continue;
    final hash = match.group(1)!.toLowerCase();
    final fileName = p.basename(match.group(2)!.trim()).toLowerCase();
    if (hexPattern.hasMatch(hash) && fileName.isNotEmpty) {
      result[fileName] = hash;
    }
  }
  return result;
}

/// Потоково вычисляет SHA-256 дайджест файла [file] в нижнем регистре hex.
Future<String> computeFileSha256(File file) async {
  final sink = _DigestSink();
  final input = sha256.startChunkedConversion(sink);
  await for (final chunk in file.openRead()) {
    input.add(chunk);
  }
  input.close();
  return sink.value!.toString().toLowerCase();
}

enum AppUpdateTargetPlatform { android, windows, linux, other }

enum AndroidInstallResult { started, needsPermission }

enum AndroidInstallStatus { success, aborted, failure }

@immutable
class AndroidInstallEvent {
  const AndroidInstallEvent({
    required this.status,
    this.code = 0,
    this.message = '',
  });

  final AndroidInstallStatus status;
  final int code;
  final String message;

  bool get isCorruptPackage => code == 4;
  bool get isSignatureConflict => code == 5;
  bool get isLowStorage => code == 6;
}

class UpdateCancelledException implements Exception {
  const UpdateCancelledException();
}

/// Структурированная семантическая версия (`major.minor.patch`).
@immutable
class SemVer implements Comparable<SemVer> {
  const SemVer({
    required this.major,
    required this.minor,
    required this.patch,
    this.isPreRelease = false,
  });

  final int major;
  final int minor;
  final int patch;
  final bool isPreRelease;

  static final RegExp _pattern = RegExp(
    r'^[vV]?(\d+)\.(\d+)(?:\.(\d+))?(?:-([0-9A-Za-z.-]+))?(?:\+[0-9A-Za-z.-]+)?$',
  );

  static SemVer? tryParse(String raw) {
    final trimmed = raw.trim();
    final match = _pattern.firstMatch(trimmed);
    if (match == null) return null;
    final major = int.tryParse(match.group(1)!);
    final minor = int.tryParse(match.group(2)!);
    final patch = match.group(3) != null ? int.tryParse(match.group(3)!) : 0;
    if (major == null || minor == null || patch == null) return null;
    final pre = match.group(4);
    return SemVer(
      major: major,
      minor: minor,
      patch: patch,
      isPreRelease: pre != null && pre.isNotEmpty,
    );
  }

  /// Возвращает `true`, если [candidate] новее [current].
  static bool isNewer(String candidate, String current) {
    final cand = tryParse(candidate);
    final curr = tryParse(current);
    if (cand == null || curr == null) return false;
    return cand.compareTo(curr) > 0;
  }

  String get normalized => '$major.$minor.$patch';

  @override
  int compareTo(SemVer other) {
    if (major != other.major) return major.compareTo(other.major);
    if (minor != other.minor) return minor.compareTo(other.minor);
    if (patch != other.patch) return patch.compareTo(other.patch);
    if (isPreRelease == other.isPreRelease) return 0;
    return isPreRelease ? -1 : 1;
  }

  @override
  bool operator ==(Object other) =>
      other is SemVer &&
      other.major == major &&
      other.minor == minor &&
      other.patch == patch &&
      other.isPreRelease == isPreRelease;

  @override
  int get hashCode => Object.hash(major, minor, patch, isPreRelease);
}

@immutable
class AppReleaseAsset {
  const AppReleaseAsset({
    required this.name,
    required this.downloadUrl,
    required this.sizeBytes,
  });

  final String name;
  final String downloadUrl;
  final int sizeBytes;
}

@immutable
class AppReleaseInfo {
  const AppReleaseInfo({
    required this.tagName,
    required this.version,
    required this.releaseUrl,
    required this.notes,
    required this.assets,
    this.buildCommit,
  });

  final String tagName;
  final String version;
  final String releaseUrl;
  final String notes;
  final List<AppReleaseAsset> assets;
  final String? buildCommit;

  static final RegExp _commitMarkerRe = RegExp(
    r'<!--\s*pyure-commit:\s*([0-9a-fA-F]{7,40})\s*-->',
  );

  /// Возвращает asset с контрольными суммами `SHA256SUMS.txt`, если он есть в релизе.
  AppReleaseAsset? get sha256SumsAsset {
    for (final a in assets) {
      if (a.name.toLowerCase() == 'sha256sums.txt') return a;
    }
    return null;
  }

  static final RegExp _filesSectionRe = RegExp(
    r'\r?\n\s*#{1,6}\s*(?:Files|Файлы)[^\n]*[\s\S]*$',
    caseSensitive: false,
  );
  static final RegExp _headingPrefixRe = RegExp(
    r'^\s*#{1,6}\s+',
    multiLine: true,
  );
  static final RegExp _extraBlankLinesRe = RegExp(r'(\r?\n){3,}');

  /// Очищает текст релиза от служебных маркеров, секции файлов и markdown-символов
  /// (`###`, `**`, `__`, `` ` ``), оставляя чистые читаемые абзацы.
  static String sanitizeReleaseNotes(String raw) {
    var text = raw.replaceAll(_commitMarkerRe, '');
    text = text.replaceAll(_filesSectionRe, '');
    text = text.replaceAll(_headingPrefixRe, '');
    text = text.replaceAll('**', '');
    text = text.replaceAll('__', '');
    text = text.replaceAll('`', '');
    text = text.replaceAll(_extraBlankLinesRe, '\n\n');
    return text.trim();
  }

  static AppReleaseInfo? fromGitHubJson(Map<String, dynamic> json) {
    if (json['draft'] == true || json['prerelease'] == true) {
      return null;
    }
    final tagName = (json['tag_name'] as String?)?.trim() ?? '';
    if (tagName.isEmpty) return null;
    final parsed = SemVer.tryParse(tagName);
    if (parsed == null) return null;

    final rawUrl = (json['html_url'] as String?)?.trim();
    final releaseUrl = (rawUrl != null && rawUrl.isNotEmpty)
        ? rawUrl
        : kGitHubReleasesPageUrl;
    final rawNotes = ((json['body'] as String?) ?? '').trim();
    final commitMatch = _commitMarkerRe.firstMatch(rawNotes);
    final buildCommit = commitMatch?.group(1)?.toLowerCase();
    final notes = sanitizeReleaseNotes(rawNotes);

    final rawAssets = json['assets'];
    final assets = <AppReleaseAsset>[];
    if (rawAssets is List) {
      for (final entry in rawAssets) {
        if (entry is! Map) continue;
        final name = (entry['name'] as String?)?.trim() ?? '';
        final url = (entry['browser_download_url'] as String?)?.trim() ?? '';
        final size = (entry['size'] as num?)?.toInt() ?? 0;
        if (name.isEmpty || url.isEmpty) continue;
        assets.add(
          AppReleaseAsset(name: name, downloadUrl: url, sizeBytes: size),
        );
      }
    }

    return AppReleaseInfo(
      tagName: tagName,
      version: parsed.normalized,
      releaseUrl: releaseUrl,
      notes: notes,
      assets: List.unmodifiable(assets),
      buildCommit: buildCommit,
    );
  }
}

/// Проверяет, новее ли релиз [release] установленной сборки:
/// учитывает как рост SemVer, так и свежий коммит-хотфикс внутри той же версии.
bool isReleaseUpdateAvailable(
  AppReleaseInfo release, {
  required String currentVersion,
  String currentBuildCommit = kCurrentBuildCommit,
}) {
  if (SemVer.isNewer(release.version, currentVersion)) {
    return true;
  }
  final remoteVer = SemVer.tryParse(release.version);
  final localVer = SemVer.tryParse(currentVersion);
  if (remoteVer == null || localVer == null) return false;
  if (remoteVer.compareTo(localVer) == 0) {
    final remoteCommit = release.buildCommit?.trim().toLowerCase() ?? '';
    final localCommit = currentBuildCommit.trim().toLowerCase();
    if (remoteCommit.isNotEmpty &&
        localCommit.isNotEmpty &&
        !remoteCommit.startsWith(localCommit) &&
        !localCommit.startsWith(remoteCommit)) {
      return true;
    }
  }
  return false;
}

/// Подбирает наиболее подходящий файл релиза для целевой платформы.
AppReleaseAsset? selectReleaseAsset(
  AppReleaseInfo release,
  AppUpdateTargetPlatform platform, {
  String? linuxOsId,
  bool isPortableWindows = false,
}) {
  final assets = release.assets;
  if (assets.isEmpty) return null;

  AppReleaseAsset? findSuffix(String suffix) {
    final lower = suffix.toLowerCase();
    for (final a in assets) {
      if (a.name.toLowerCase().endsWith(lower)) return a;
    }
    return null;
  }

  switch (platform) {
    case AppUpdateTargetPlatform.android:
      final exact = findSuffix('-android.apk');
      if (exact != null) return exact;
      for (final a in assets) {
        final lower = a.name.toLowerCase();
        if (lower.endsWith('.apk') && !lower.contains('fdroid')) {
          return a;
        }
      }
      return null;
    case AppUpdateTargetPlatform.windows:
      if (isPortableWindows) {
        return findSuffix('-windows-x64-portable.zip') ??
            findSuffix('-portable.zip') ??
            findSuffix('-windows-x64-setup.exe') ??
            findSuffix('.exe');
      }
      return findSuffix('-windows-x64-setup.exe') ?? findSuffix('.exe');
    case AppUpdateTargetPlatform.linux:
      final os = (linuxOsId ?? '').toLowerCase();
      if (os.contains('debian') ||
          os.contains('ubuntu') ||
          os.contains('mint') ||
          os.contains('pop')) {
        return findSuffix('.deb') ?? findSuffix('.tar.gz');
      }
      if (os.contains('fedora') ||
          os.contains('rhel') ||
          os.contains('centos')) {
        return findSuffix('.rpm') ?? findSuffix('.tar.gz');
      }
      if (os.contains('arch') ||
          os.contains('manjaro') ||
          os.contains('endeavouros') ||
          os.contains('cachyos')) {
        return findSuffix('.pkg.tar.zst') ?? findSuffix('.tar.gz');
      }
      return findSuffix('.tar.gz') ??
          findSuffix('.deb') ??
          findSuffix('.rpm') ??
          findSuffix('.pkg.tar.zst');
    case AppUpdateTargetPlatform.other:
      return null;
  }
}

class UpdateDownloadHandle {
  bool _cancelled = false;
  HttpClient? _client;

  bool get isCancelled => _cancelled;

  void attachClient(HttpClient client) {
    _client = client;
    if (_cancelled) {
      client.close(force: true);
    }
  }

  void cancel() {
    _cancelled = true;
    _client?.close(force: true);
  }
}

/// Сервис проверки, скачивания, верификации SHA-256 и запуска обновлений Pyure.
class AppUpdaterService {
  AppUpdaterService({
    MethodChannel? channel,
    HttpClient Function()? httpClientFactory,
  }) : _channel =
           channel ?? const MethodChannel('com.pyure.player/app_updater'),
       _httpClientFactory = httpClientFactory ?? _defaultHttpClient;

  final MethodChannel _channel;
  final HttpClient Function() _httpClientFactory;
  bool _platformSelfUpdateSupported = !kIsFdroidBuild;
  void Function(AndroidInstallEvent event)? _androidInstallEventHandler;
  bool _channelHandlerBound = false;

  /// Подписывает UI на результаты установки из нативного `PackageInstaller.Session`.
  void setAndroidInstallEventHandler(
    void Function(AndroidInstallEvent event)? handler,
  ) {
    _androidInstallEventHandler = handler;
    if (kIsWeb || !Platform.isAndroid || _channelHandlerBound) return;
    _channelHandlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method != 'installResult') return;
      final args = call.arguments;
      if (args is! Map) return;
      final rawStatus = (args['status'] as String?) ?? 'failure';
      final code = (args['code'] as num?)?.toInt() ?? 0;
      final message = (args['message'] as String?) ?? '';
      final status = switch (rawStatus) {
        'success' => AndroidInstallStatus.success,
        'aborted' => AndroidInstallStatus.aborted,
        _ => AndroidInstallStatus.failure,
      };
      _androidInstallEventHandler?.call(
        AndroidInstallEvent(status: status, code: code, message: message),
      );
    });
  }

  static HttpClient _defaultHttpClient() =>
      HttpClient()..connectionTimeout = const Duration(seconds: 15);

  bool get isPortableWindows => PortableStorage.isPortableWindows();

  /// Разрешено ли встроенное самообновление для текущей сборки.
  bool get isSelfUpdateSupported =>
      !kIsFdroidBuild && _platformSelfUpdateSupported;

  AppUpdateTargetPlatform get platform {
    if (kIsWeb) return AppUpdateTargetPlatform.other;
    if (Platform.isAndroid) return AppUpdateTargetPlatform.android;
    if (Platform.isWindows) return AppUpdateTargetPlatform.windows;
    if (Platform.isLinux) return AppUpdateTargetPlatform.linux;
    return AppUpdateTargetPlatform.other;
  }

  Future<({String version, String? androidCacheDir})> readInstalledAppInfo() async {
    if (!kIsWeb && Platform.isAndroid) {
      try {
        final info = await _channel.invokeMapMethod<String, dynamic>('getAppInfo');
        final ver = (info?['versionName'] as String?)?.trim() ?? '';
        final cacheDir = (info?['cacheDir'] as String?)?.trim();
        final platformSupportsUpdate =
            info?['selfUpdateSupported'] as bool? ?? true;
        _platformSelfUpdateSupported =
            !kIsFdroidBuild && platformSupportsUpdate;
        return (
          version: ver.isNotEmpty ? ver : kCurrentAppVersion,
          androidCacheDir: cacheDir,
        );
      } catch (_) {
        _platformSelfUpdateSupported = !kIsFdroidBuild;
        return (version: kCurrentAppVersion, androidCacheDir: null);
      }
    }
    _platformSelfUpdateSupported = !kIsFdroidBuild;
    return (version: kCurrentAppVersion, androidCacheDir: null);
  }

  Future<String?> detectLinuxDistroId() async {
    if (kIsWeb || !Platform.isLinux) return null;
    try {
      final file = File('/etc/os-release');
      if (!await file.exists()) return null;
      final lines = await file.readAsLines();
      String? id;
      String? idLike;
      for (final line in lines) {
        if (line.startsWith('ID=')) {
          id = line.substring(3).replaceAll('"', '').trim();
        } else if (line.startsWith('ID_LIKE=')) {
          idLike = line.substring(8).replaceAll('"', '').trim();
        }
      }
      return [id, idLike].whereType<String>().join(' ').trim();
    } catch (_) {
      return null;
    }
  }

  Future<AppReleaseInfo?> fetchLatestRelease({
    String apiUrl = kGitHubLatestReleaseApi,
  }) async {
    final client = _httpClientFactory();
    try {
      final request = await client
          .getUrl(Uri.parse(apiUrl))
          .timeout(const Duration(seconds: 15));
      request.followRedirects = true;
      request.maxRedirects = 5;
      request.headers.set(HttpHeaders.acceptHeader, 'application/vnd.github+json');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Pyure/$kCurrentAppVersion',
      );
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode != HttpStatus.ok) {
        await response.drain<void>();
        throw HttpException(
          'GitHub API ответил со статусом ${response.statusCode}',
          uri: Uri.parse(apiUrl),
        );
      }
      final body = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 15));
      final decoded = jsonDecode(body);
      if (decoded is! Map<String, dynamic>) {
        return null;
      }
      return AppReleaseInfo.fromGitHubJson(decoded);
    } finally {
      client.close(force: true);
    }
  }

  /// Загружает `SHA256SUMS.txt` из релиза (если опубликован) и возвращает ожидаемый SHA-256 для [asset].
  Future<String?> fetchExpectedAssetSha256({
    required AppReleaseInfo release,
    required AppReleaseAsset asset,
  }) async {
    final sumsAsset = release.sha256SumsAsset;
    if (sumsAsset == null) return null;

    final client = _httpClientFactory();
    try {
      final request = await client
          .getUrl(Uri.parse(sumsAsset.downloadUrl))
          .timeout(const Duration(seconds: 15));
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Pyure/$kCurrentAppVersion',
      );
      final response = await request.close().timeout(const Duration(seconds: 15));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException(
          'Не удалось загрузить SHA256SUMS.txt (${response.statusCode})',
          uri: Uri.parse(sumsAsset.downloadUrl),
        );
      }
      final text = await utf8.decoder
          .bind(response)
          .join()
          .timeout(const Duration(seconds: 15));
      final sums = parseSha256Sums(text);
      return sums[p.basename(asset.name).toLowerCase()];
    } finally {
      client.close(force: true);
    }
  }

  Future<Directory> resolveUpdatesDirectory({String? androidCacheDir}) async {
    if (!kIsWeb && Platform.isAndroid) {
      if (androidCacheDir != null && androidCacheDir.isNotEmpty) {
        return Directory(p.join(androidCacheDir, 'updates'));
      }
      final cache = await getTemporaryDirectory();
      return Directory(p.join(cache.path, 'updates'));
    }
    if (!kIsWeb && Platform.isWindows && isPortableWindows) {
      final exeDir = File(Platform.resolvedExecutable).parent;
      return Directory(p.join(exeDir.path, 'pyure_data', 'updates'));
    }
    if (!kIsWeb && Platform.isLinux) {
      final home = Platform.environment['HOME'];
      if (home != null && home.isNotEmpty) {
        final downloads = Directory(p.join(home, 'Downloads'));
        if (await downloads.exists()) {
          return downloads;
        }
      }
    }
    final temp = await getTemporaryDirectory();
    return Directory(p.join(temp.path, 'pyure-updates'));
  }

  Future<void> _cleanupStaleUpdateFiles(
    Directory dir,
    String keepFileName,
  ) async {
    if (!await dir.exists()) return;
    if (Platform.isLinux && p.basename(dir.path) == 'Downloads') return;
    try {
      await for (final entity in dir.list(followLinks: false)) {
        if (entity is! File) continue;
        final name = p.basename(entity.path);
        if (name == keepFileName) continue;
        if (name.startsWith('Pyure-') || name.endsWith('.part')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<File> downloadAsset({
    required AppReleaseAsset asset,
    required Directory targetDir,
    required void Function(int receivedBytes, int totalBytes) onProgress,
    required UpdateDownloadHandle handle,
    String? expectedSha256,
  }) async {
    await targetDir.create(recursive: true);
    final safeName = p.basename(asset.name);
    await _cleanupStaleUpdateFiles(targetDir, safeName);

    final destPath = p.join(targetDir.path, safeName);
    final destFile = File(destPath);
    final partFile = File('$destPath.part');
    if (await partFile.exists()) {
      await partFile.delete();
    }

    final client = _httpClientFactory();
    handle.attachClient(client);
    IOSink? sink;
    try {
      final request = await client
          .getUrl(Uri.parse(asset.downloadUrl))
          .timeout(const Duration(seconds: 20));
      request.followRedirects = true;
      request.maxRedirects = 8;
      request.headers.set(HttpHeaders.acceptHeader, 'application/octet-stream');
      request.headers.set(
        HttpHeaders.userAgentHeader,
        'Pyure/$kCurrentAppVersion',
      );
      final response = await request.close().timeout(const Duration(seconds: 25));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        await response.drain<void>();
        throw HttpException(
          'Ошибка загрузки (${response.statusCode})',
          uri: Uri.parse(asset.downloadUrl),
        );
      }

      final headerTotal = response.contentLength;
      final totalBytes = headerTotal > 0 ? headerTotal : asset.sizeBytes;
      var receivedBytes = 0;
      var lastReportedBytes = 0;
      onProgress(0, totalBytes);

      sink = partFile.openWrite();
      await for (final chunk in response.timeout(
        const Duration(seconds: 30),
      )) {
        if (handle.isCancelled) {
          throw const UpdateCancelledException();
        }
        sink.add(chunk);
        receivedBytes += chunk.length;
        if (receivedBytes - lastReportedBytes >= 65536 ||
            (totalBytes > 0 && receivedBytes >= totalBytes)) {
          lastReportedBytes = receivedBytes;
          onProgress(receivedBytes, totalBytes);
        }
      }
      await sink.flush();
      await sink.close();
      sink = null;

      if (handle.isCancelled) {
        throw const UpdateCancelledException();
      }
      final finalSize = await partFile.length();
      if (finalSize < _kMinValidBinaryBytes) {
        throw const FormatException(
          'Скачанный файл повреждён или имеет неполный размер.',
        );
      }

      if (expectedSha256 != null && expectedSha256.trim().isNotEmpty) {
        final actualSha256 = await computeFileSha256(partFile);
        if (actualSha256 != expectedSha256.trim().toLowerCase()) {
          throw const FormatException(
            'Контрольная сумма SHA-256 скачанного обновления не совпадает.',
          );
        }
      }

      if (await destFile.exists()) {
        await destFile.delete();
      }
      await partFile.rename(destPath);
      onProgress(finalSize, totalBytes > 0 ? totalBytes : finalSize);
      return destFile;
    } catch (_) {
      try {
        await sink?.close();
      } catch (_) {}
      if (await partFile.exists()) {
        try {
          await partFile.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      client.close(force: true);
    }
  }

  Future<AndroidInstallResult> installAndroidApk(String apkPath) async {
    final res = await _channel.invokeMethod<String>(
      'installApk',
      <String, dynamic>{'path': apkPath},
    );
    if (res == 'needs_permission') {
      return AndroidInstallResult.needsPermission;
    }
    return AndroidInstallResult.started;
  }

  Future<bool> canRequestAndroidPackageInstalls() async {
    final res = await _channel.invokeMethod<bool>('canRequestPackageInstalls');
    return res ?? true;
  }

  Future<void> openAndroidUnknownSourcesSettings() async {
    await _channel.invokeMethod<bool>('openUnknownSourcesSettings');
  }

  Future<void> launchWindowsInstallerAndExit(
    String setupExePath, {
    void Function(int code)? exitProcess,
  }) async {
    await Process.start(
      setupExePath,
      const <String>[
        '/SILENT',
        '/CLOSEAPPLICATIONS',
        '/NORESTART',
        '/LAUNCH=1',
      ],
      mode: ProcessStartMode.detached,
    );
    await Future<void>.delayed(const Duration(milliseconds: 250));
    (exitProcess ?? exit)(0);
  }

  Future<void> openExternalTarget(String target) async {
    if (kIsWeb) return;
    if (Platform.isWindows) {
      final isHttp =
          target.startsWith('http://') || target.startsWith('https://');
      if (isHttp) {
        await Process.start(
          'rundll32.exe',
          <String>['url.dll,FileProtocolHandler', target],
          mode: ProcessStartMode.detached,
        );
      } else {
        await Process.start(
          'explorer.exe',
          <String>[target],
          mode: ProcessStartMode.detached,
        );
      }
    } else if (Platform.isLinux) {
      await Process.start(
        'xdg-open',
        <String>[target],
        mode: ProcessStartMode.detached,
      );
    }
  }
}
