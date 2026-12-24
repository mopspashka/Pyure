import 'dart:math' as math;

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

/// Фоновая фотография с мягким тёмным градиентным затемнением для экранов
/// альбома, исполнителя, плейлиста и полноэкранного плеера.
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

  // Лёгкое приглушение яркости (~92%) и насыщенности (~80%) для снежной горы,
  // чтобы белый текст сверху оставался контрастным.
  static const ColorFilter _mooseToneFilter = ColorFilter.matrix(<double>[
    0.779, 0.132, 0.013, 0, 0,
    0.039, 0.871, 0.013, 0, 0,
    0.039, 0.132, 0.752, 0, 0,
    0, 0, 0, 1, 0,
  ]);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final style = ref.watch(backdropStyleProvider);
    if (style == BackdropStyle.none) {
      return ColoredBox(color: Theme.of(context).scaffoldBackgroundColor);
    }

    final isWide = MediaQuery.sizeOf(context).width >= 720;
    final isMoose = style == BackdropStyle.alaskaMoose;
    final assetPath = isMoose
        ? 'assets/images/bg_alaska_moose.jpg'
        : 'assets/images/bg_alaska_bear.jpg';
    final alignment = isMoose
        ? (isWide ? const Alignment(0, 0.35) : const Alignment(0, 0.20))
        : (isWide ? const Alignment(0, 0.30) : const Alignment(0, 0.15));

    final topAlpha = isMoose
        ? math.max(topScrimAlpha, 0.68)
        : topScrimAlpha;
    final midAlpha = isMoose
        ? math.max(middleScrimAlpha, 0.78)
        : (middleScrimAlpha * 0.95).clamp(0.0, 1.0);
    final botAlpha = isMoose
        ? (bottomScrimAlpha * 0.88).clamp(0.0, 1.0)
        : (bottomScrimAlpha * 0.86).clamp(0.0, 1.0);

    Widget image = Image.asset(
      assetPath,
      fit: BoxFit.cover,
      alignment: alignment,
      cacheWidth: 1600,
      filterQuality: FilterQuality.high,
      errorBuilder: (_, _, _) => const SizedBox.shrink(),
    );
    if (isMoose) {
      image = ColorFiltered(
        colorFilter: _mooseToneFilter,
        child: image,
      );
    }

    return Stack(
      fit: StackFit.expand,
      children: [
        RepaintBoundary(child: image),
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
