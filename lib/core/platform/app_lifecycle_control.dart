import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Управление полным завершением приложения на мобильных платформах.
abstract final class AppLifecycleControl {
  static const MethodChannel _channel = MethodChannel(
    'com.pyure.player/app_lifecycle',
  );

  /// `true` на Android/iOS (где доступна кнопка полного закрытия приложения).
  static bool get isMobile =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  /// Полностью закрывает приложение: останавливает сервисы, убирает уведомления
  /// и удаляет задачу из списка недавних на Android.
  static Future<void> closeApp() async {
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      try {
        await _channel.invokeMethod<void>('closeApp');
        return;
      } catch (_) {}
    }
    try {
      await SystemNavigator.pop();
    } catch (_) {}
  }
}
