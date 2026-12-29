import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Мост к квадратному 2×2 виджету на рабочем столе Android.
abstract final class HomeWidgetBridge {
  static const MethodChannel _channel = MethodChannel(
    'com.pyure.player/home_widget',
  );

  static VoidCallback? _onOpenNowPlaying;
  static bool _handlerBound = false;

  static bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  /// Переводит текущую позицию и длительность трека в шкалу 0..1000 для `ProgressBar`.
  static int computeProgressPermille(Duration position, Duration duration) {
    final totalMs = duration.inMilliseconds;
    if (totalMs <= 0) return 0;
    final clampedMs = position.inMilliseconds.clamp(0, totalMs);
    return ((clampedMs * 1000) ~/ totalMs).clamp(0, 1000);
  }

  /// Регистрирует обработчик нажатия на виджет (открытие текущего трека).
  static void setOpenNowPlayingHandler(VoidCallback? handler) {
    _onOpenNowPlaying = handler;
    if (!_isAndroid || _handlerBound) return;
    _handlerBound = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openNowPlaying') {
        _onOpenNowPlaying?.call();
      }
    });
  }

  /// Проверяет, было ли приложение запущено нажатием на виджет.
  static Future<bool> consumePendingOpenNowPlaying() async {
    if (!_isAndroid) return false;
    try {
      final result = await _channel.invokeMethod<bool>(
        'consumePendingOpenNowPlaying',
      );
      return result == true;
    } catch (_) {
      return false;
    }
  }

  /// Полностью обновляет обложку и полоску прогресса на виджете.
  static Future<void> updateTrack({
    required String? artworkPath,
    required Duration position,
    required Duration duration,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updateTrack', <String, Object?>{
        'artworkPath': artworkPath,
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
      });
    } catch (_) {}
  }

  /// Лёгкое обновление только полоски прогресса без перерисовки обложки.
  static Future<void> updateProgress({
    required Duration position,
    required Duration duration,
  }) async {
    if (!_isAndroid) return;
    try {
      await _channel.invokeMethod<void>('updateProgress', <String, Object?>{
        'positionMs': position.inMilliseconds,
        'durationMs': duration.inMilliseconds,
      });
    } catch (_) {}
  }
}
