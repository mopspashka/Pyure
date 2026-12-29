import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../../../core/update/app_updater_service.dart';

enum AppUpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  awaitingInstallPermission,
  installing,
  error,
}

@immutable
class AppUpdateState {
  const AppUpdateState({
    this.phase = AppUpdatePhase.idle,
    this.currentVersion = kCurrentAppVersion,
    this.selfUpdateEnabled = !kIsFdroidBuild,
    this.availableRelease,
    this.targetAsset,
    this.receivedBytes = 0,
    this.totalBytes = 0,
    this.downloadedFilePath,
    this.sha256Verified = false,
    this.errorMessage,
    this.bannerDismissed = false,
  });

  final AppUpdatePhase phase;
  final String currentVersion;
  final bool selfUpdateEnabled;
  final AppReleaseInfo? availableRelease;
  final AppReleaseAsset? targetAsset;
  final int receivedBytes;
  final int totalBytes;
  final String? downloadedFilePath;
  final bool sha256Verified;
  final String? errorMessage;
  final bool bannerDismissed;

  bool get hasUpdate => availableRelease != null;

  bool get isBusy =>
      phase == AppUpdatePhase.checking ||
      phase == AppUpdatePhase.downloading ||
      phase == AppUpdatePhase.installing;

  double? get progress {
    if (totalBytes <= 0) return null;
    return (receivedBytes / totalBytes).clamp(0.0, 1.0);
  }

  AppUpdateState copyWith({
    AppUpdatePhase? phase,
    String? currentVersion,
    bool? selfUpdateEnabled,
    AppReleaseInfo? availableRelease,
    bool clearAvailableRelease = false,
    AppReleaseAsset? targetAsset,
    bool clearTargetAsset = false,
    int? receivedBytes,
    int? totalBytes,
    String? downloadedFilePath,
    bool clearDownloadedFile = false,
    bool? sha256Verified,
    String? errorMessage,
    bool clearError = false,
    bool? bannerDismissed,
  }) {
    return AppUpdateState(
      phase: phase ?? this.phase,
      currentVersion: currentVersion ?? this.currentVersion,
      selfUpdateEnabled: selfUpdateEnabled ?? this.selfUpdateEnabled,
      availableRelease: clearAvailableRelease
          ? null
          : (availableRelease ?? this.availableRelease),
      targetAsset: clearTargetAsset ? null : (targetAsset ?? this.targetAsset),
      receivedBytes: receivedBytes ?? this.receivedBytes,
      totalBytes: totalBytes ?? this.totalBytes,
      downloadedFilePath: clearDownloadedFile
          ? null
          : (downloadedFilePath ?? this.downloadedFilePath),
      sha256Verified: sha256Verified ?? this.sha256Verified,
      errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
      bannerDismissed: bannerDismissed ?? this.bannerDismissed,
    );
  }
}

final appUpdaterServiceProvider = Provider<AppUpdaterService>(
  (ref) => AppUpdaterService(),
);

final updateProvider = NotifierProvider<UpdateNotifier, AppUpdateState>(
  UpdateNotifier.new,
);

class UpdateNotifier extends Notifier<AppUpdateState> {
  UpdateDownloadHandle? _activeDownload;
  String? _androidCacheDir;
  bool _disposed = false;

  @override
  AppUpdateState build() {
    _disposed = false;
    final service = ref.read(appUpdaterServiceProvider);
    service.setAndroidInstallEventHandler(_handleAndroidInstallEventSync);
    ref.onDispose(() {
      _disposed = true;
      _activeDownload?.cancel();
      service.setAndroidInstallEventHandler(null);
    });
    return const AppUpdateState();
  }

  void _handleAndroidInstallEventSync(AndroidInstallEvent event) {
    unawaited(handleAndroidInstallEvent(event));
  }

  /// Обрабатывает результат установки APK от нативного Android `PackageInstaller.Session`.
  @visibleForTesting
  Future<void> handleAndroidInstallEvent(AndroidInstallEvent event) async {
    if (_disposed) return;
    switch (event.status) {
      case AndroidInstallStatus.success:
        state = state.copyWith(
          phase: AppUpdatePhase.upToDate,
          clearAvailableRelease: true,
          clearTargetAsset: true,
          clearDownloadedFile: true,
          sha256Verified: false,
          clearError: true,
        );
      case AndroidInstallStatus.aborted:
        state = state.copyWith(
          phase: AppUpdatePhase.downloaded,
          clearError: true,
        );
      case AndroidInstallStatus.failure:
        final String msg;
        final bool deleteCached;
        if (event.isSignatureConflict) {
          msg =
              'Не удалось установить обновление: конфликт подписи приложения. '
              'Удалите текущую версию и установите APK заново.';
          deleteCached = false;
        } else if (event.isLowStorage) {
          msg =
              'Недостаточно свободного места на устройстве для установки обновления.';
          deleteCached = false;
        } else if (event.isCorruptPackage) {
          msg =
              'Файл обновления повреждён. Нажмите «Скачать и обновить», чтобы загрузить заново.';
          deleteCached = true;
        } else {
          final detail = event.message.trim();
          msg = detail.isNotEmpty
              ? 'Обновление не установлено (код ${event.code}): $detail'
              : 'Обновление не установлено (код ${event.code}).';
          deleteCached = true;
        }

        if (deleteCached) {
          final path = state.downloadedFilePath;
          if (path != null) {
            try {
              final f = File(path);
              if (await f.exists()) {
                await f.delete();
              }
            } catch (_) {}
          }
        }
        if (_disposed) return;
        state = state.copyWith(
          phase: AppUpdatePhase.error,
          errorMessage: msg,
          clearDownloadedFile: deleteCached,
          sha256Verified: deleteCached ? false : state.sha256Verified,
        );
    }
  }

  Future<void> checkForUpdates({bool silent = false}) async {
    if (!state.selfUpdateEnabled) {
      return;
    }
    if (state.phase == AppUpdatePhase.checking ||
        state.phase == AppUpdatePhase.downloading ||
        state.phase == AppUpdatePhase.installing) {
      return;
    }

    final service = ref.read(appUpdaterServiceProvider);
    final appInfo = await service.readInstalledAppInfo();
    if (_disposed) return;
    _androidCacheDir = appInfo.androidCacheDir;
    if (!service.isSelfUpdateSupported) {
      state = state.copyWith(
        selfUpdateEnabled: false,
        phase: AppUpdatePhase.idle,
        currentVersion: appInfo.version,
        clearAvailableRelease: true,
        clearTargetAsset: true,
        clearError: true,
      );
      return;
    }

    if (!silent) {
      state = state.copyWith(
        phase: AppUpdatePhase.checking,
        currentVersion: appInfo.version,
        clearError: true,
      );
    } else if (state.currentVersion != appInfo.version) {
      state = state.copyWith(currentVersion: appInfo.version);
    }

    try {
      final release = await service.fetchLatestRelease();
      if (_disposed) return;
      if (release == null ||
          !isReleaseUpdateAvailable(release, currentVersion: appInfo.version)) {
        state = state.copyWith(
          phase: silent ? AppUpdatePhase.idle : AppUpdatePhase.upToDate,
          currentVersion: appInfo.version,
          clearAvailableRelease: true,
          clearTargetAsset: true,
          sha256Verified: false,
          clearError: true,
        );
        return;
      }

      final linuxId = await service.detectLinuxDistroId();
      if (_disposed) return;
      final asset = selectReleaseAsset(
        release,
        service.platform,
        linuxOsId: linuxId,
        isPortableWindows: service.isPortableWindows,
      );

      final keepDownloaded =
          state.downloadedFilePath != null &&
          asset != null &&
          state.availableRelease?.buildCommit == release.buildCommit &&
          p.basename(state.downloadedFilePath!) == p.basename(asset.name) &&
          await File(state.downloadedFilePath!).exists();

      state = state.copyWith(
        phase: keepDownloaded
            ? AppUpdatePhase.downloaded
            : AppUpdatePhase.available,
        currentVersion: appInfo.version,
        availableRelease: release,
        targetAsset: asset,
        clearTargetAsset: asset == null,
        clearDownloadedFile: !keepDownloaded,
        sha256Verified: keepDownloaded ? state.sha256Verified : false,
        clearError: true,
        bannerDismissed: false,
      );
    } catch (e) {
      if (_disposed) return;
      if (silent) {
        return;
      }
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        currentVersion: appInfo.version,
        errorMessage: 'Не удалось проверить обновления: $e',
      );
    }
  }

  Future<void> startDownloadAndInstall() async {
    if (!state.selfUpdateEnabled) return;
    final release = state.availableRelease;
    final asset = state.targetAsset;
    final service = ref.read(appUpdaterServiceProvider);
    if (release == null) return;
    if (asset == null) {
      await openReleasePage();
      return;
    }

    String? expectedSha256;
    final existingPath = state.downloadedFilePath;
    if (existingPath != null &&
        p.basename(existingPath) == p.basename(asset.name)) {
      final existingFile = File(existingPath);
      if (await existingFile.exists()) {
        if (release.sha256SumsAsset != null) {
          try {
            expectedSha256 = await service.fetchExpectedAssetSha256(
              release: release,
              asset: asset,
            );
          } catch (_) {}
        }
        final size = await existingFile.length();
        var valid = size >= 1024 * 1024;
        if (valid &&
            expectedSha256 != null &&
            expectedSha256.trim().isNotEmpty) {
          try {
            final actual = await computeFileSha256(existingFile);
            valid = actual == expectedSha256.trim().toLowerCase();
          } catch (_) {
            valid = false;
          }
        }
        if (valid) {
          await installDownloaded();
          return;
        }
        try {
          await existingFile.delete();
        } catch (_) {}
      }
    }

    final handle = UpdateDownloadHandle();
    _activeDownload?.cancel();
    _activeDownload = handle;

    state = state.copyWith(
      phase: AppUpdatePhase.downloading,
      receivedBytes: 0,
      totalBytes: asset.sizeBytes,
      sha256Verified: false,
      clearError: true,
      clearDownloadedFile: true,
    );

    try {
      if (expectedSha256 == null && release.sha256SumsAsset != null) {
        expectedSha256 = await service.fetchExpectedAssetSha256(
          release: release,
          asset: asset,
        );
      }

      final updatesDir = await service.resolveUpdatesDirectory(
        androidCacheDir: _androidCacheDir,
      );
      final downloaded = await service.downloadAsset(
        asset: asset,
        targetDir: updatesDir,
        handle: handle,
        expectedSha256: expectedSha256,
        onProgress: (received, total) {
          if (_disposed || handle.isCancelled) return;
          state = state.copyWith(
            phase: AppUpdatePhase.downloading,
            receivedBytes: received,
            totalBytes: total,
          );
        },
      );
      if (_disposed) return;
      _activeDownload = null;
      state = state.copyWith(
        phase: AppUpdatePhase.downloaded,
        downloadedFilePath: downloaded.path,
        sha256Verified: expectedSha256 != null,
        clearError: true,
      );
      await installDownloaded();
    } on UpdateCancelledException {
      _activeDownload = null;
      if (_disposed) return;
      state = state.copyWith(
        phase: AppUpdatePhase.available,
        receivedBytes: 0,
        totalBytes: 0,
        sha256Verified: false,
        clearError: true,
      );
    } catch (e) {
      _activeDownload = null;
      if (_disposed) return;
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        sha256Verified: false,
        errorMessage: 'Ошибка загрузки обновления: $e',
      );
    }
  }

  Future<void> installDownloaded() async {
    if (!state.selfUpdateEnabled) return;
    final filePath = state.downloadedFilePath;
    if (filePath == null || !await File(filePath).exists()) {
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        errorMessage: 'Файл обновления не найден.',
        clearDownloadedFile: true,
      );
      return;
    }

    final service = ref.read(appUpdaterServiceProvider);
    state = state.copyWith(
      phase: AppUpdatePhase.installing,
      clearError: true,
    );

    try {
      switch (service.platform) {
        case AppUpdateTargetPlatform.android:
          final result = await service.installAndroidApk(filePath);
          if (_disposed) return;
          if (result == AndroidInstallResult.needsPermission) {
            state = state.copyWith(
              phase: AppUpdatePhase.awaitingInstallPermission,
            );
          } else {
            state = state.copyWith(phase: AppUpdatePhase.downloaded);
          }
        case AppUpdateTargetPlatform.windows:
          if (filePath.toLowerCase().endsWith('.zip')) {
            await service.openExternalTarget(p.dirname(filePath));
            if (_disposed) return;
            state = state.copyWith(phase: AppUpdatePhase.downloaded);
          } else {
            await service.launchWindowsInstallerAndExit(filePath);
          }
        case AppUpdateTargetPlatform.linux:
          await service.openExternalTarget(p.dirname(filePath));
          if (_disposed) return;
          state = state.copyWith(phase: AppUpdatePhase.downloaded);
        case AppUpdateTargetPlatform.other:
          await openReleasePage();
          if (_disposed) return;
          state = state.copyWith(phase: AppUpdatePhase.downloaded);
      }
    } catch (e) {
      if (_disposed) return;
      state = state.copyWith(
        phase: AppUpdatePhase.error,
        errorMessage: 'Не удалось запустить установку: $e',
      );
    }
  }

  Future<void> openUnknownSourcesSettings() async {
    if (!state.selfUpdateEnabled) return;
    await ref.read(appUpdaterServiceProvider).openAndroidUnknownSourcesSettings();
  }

  void cancelDownload() {
    _activeDownload?.cancel();
  }

  Future<void> openReleasePage() async {
    final url = state.availableRelease?.releaseUrl ?? kGitHubReleasesPageUrl;
    await ref.read(appUpdaterServiceProvider).openExternalTarget(url);
  }

  void dismissBanner() {
    state = state.copyWith(bannerDismissed: true);
  }
}
