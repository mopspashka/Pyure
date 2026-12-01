import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

import 'app/app.dart';
import 'core/database/app_database.dart';
import 'core/platform/portable_storage.dart';
import 'core/preferences/app_preferences.dart';
import 'features/library/presentation/library_provider.dart';
import 'features/player/data/system_media_bridge.dart';
import 'features/player/presentation/player_provider.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  if (!kIsWeb && (Platform.isAndroid || Platform.isIOS)) {
    await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        statusBarBrightness: Brightness.dark,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarDividerColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
      ),
    );
  }
  final isDesktop =
      !kIsWeb && (Platform.isWindows || Platform.isLinux || Platform.isMacOS);
  PaintingBinding.instance.imageCache
    ..maximumSize = isDesktop ? 2500 : 1200
    ..maximumSizeBytes = (isDesktop ? 384 : 192) << 20;
  MediaKit.ensureInitialized();
  initDesktopDatabaseIfNeeded();

  final store = await PortableStorage.openPreferencesStore();
  final mediaBridge = await AudioServiceMediaBridge.initialize();

  runApp(
    ProviderScope(
      overrides: [
        appPreferencesProvider.overrideWithValue(AppPreferences.fromStore(store)),
        systemMediaBridgeProvider.overrideWithValue(mediaBridge),
      ],
      child: const PyureApp(),
    ),
  );
}
