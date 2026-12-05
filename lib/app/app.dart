import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/l10n/app_strings.dart';
import '../features/navigation/presentation/app_shell.dart';
import 'theme/pyure_theme.dart';

/// Корневой виджет приложения Pyure.
class PyureApp extends ConsumerWidget {
  const PyureApp({super.key});

  static const SystemUiOverlayStyle _overlayStyle = SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    statusBarBrightness: Brightness.dark,
    systemNavigationBarColor: Colors.transparent,
    systemNavigationBarDividerColor: Colors.transparent,
    systemNavigationBarIconBrightness: Brightness.light,
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final language = ref.watch(appLanguageProvider);

    return MaterialApp(
      title: 'Pyure',
      debugShowCheckedModeBanner: false,
      locale: language.locale,
      supportedLocales: const [
        Locale('ru'),
        Locale('en'),
        Locale('nb'),
      ],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      themeMode: ThemeMode.dark,
      darkTheme: PyureTheme.dark(),
      theme: PyureTheme.dark(),
      home: const AnnotatedRegion<SystemUiOverlayStyle>(
        value: _overlayStyle,
        child: AppShell(),
      ),
    );
  }
}
