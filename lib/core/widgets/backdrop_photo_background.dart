import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/library/presentation/library_provider.dart';
import '../preferences/app_preferences.dart';

class BackdropStyleNotifier extends Notifier<BackdropStyle> {
  @override
  BackdropStyle build() {
    final prefs = ref.watch(appPreferencesProvider);
    return prefs.getBackdropStyle();
  }

  Future<void> setStyle(BackdropStyle style) async {
    if (state == style) return;
    state = style;
    await ref.read(appPreferencesProvider).setBackdropStyle(style);
  }
}

final backdropStyleProvider =
    NotifierProvider<BackdropStyleNotifier, BackdropStyle>(
      BackdropStyleNotifier.new,
    );

/// Фоновая фотография Севастополя в оригинальном качестве с мягким тёмным
/// градиентным затемнением для экранов альбома, исполнителя и плеера.
class BackdropPhotoBackground extends ConsumerWidget {
  const BackdropPhotoBackground({
    this.topScrimAlpha = 0.55,
    this.middleScrimAlpha = 0.78,
    this.bottomScrimAlpha = 0.90,
    super.key,
  });

  final double topScrimAlpha;
  final double middleScrimAlpha;
  final double bottomScrimAlpha;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(backdropStyleProvider);
    if (style == BackdropStyle.none) {
      return ColoredBox(color: Theme.of(context).scaffoldBackgroundColor);
    }

    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final isBay = style == BackdropStyle.sevastopolBay;
    final assetPath = isBay
        ? 'assets/images/bg_sevastopol_bay.jpg'
        : 'assets/images/bg_sevastopol_pier.jpg';
    final alignment = isBay
        ? (isWide ? Alignment.center : const Alignment(-0.08, 0.15))
        : (isWide ? Alignment.center : const Alignment(0.35, 0.25));

    final topAlpha = (topScrimAlpha * 0.65).clamp(0.0, 1.0);
    final midAlpha = (middleScrimAlpha * 0.72).clamp(0.0, 1.0);
    final botAlpha = (bottomScrimAlpha * 0.80).clamp(0.0, 1.0);

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(
          child: Image.asset(
            assetPath,
            fit: BoxFit.cover,
            alignment: alignment,
            filterQuality: FilterQuality.high,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        ),
        DecoratedBox(
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                const Color(0xFF0C0C0D).withValues(alpha: topAlpha),
                const Color(0xFF0C0C0D).withValues(alpha: midAlpha),
                const Color(0xFF0C0C0D).withValues(alpha: botAlpha),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
