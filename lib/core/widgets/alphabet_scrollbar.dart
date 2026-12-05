import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../app/theme/pyure_theme.dart';
import '../utils/formatters.dart';

/// Возвращает букву-раздел (`A`–`Z`, `А`–`Я`, `#`) для быстрого алфавитного скролла.
String resolveAlphabetBucket(String raw) {
  final trimmed = raw.trim();
  if (trimmed.isEmpty) return '#';
  final first = trimmed.runes.first;
  final upperChar = String.fromCharCode(first).toUpperCase();
  final norm = normalizeSearchText(upperChar).toUpperCase();
  if (norm.isEmpty) return '#';
  final code = norm.runes.first;
  if (code >= 0x0041 && code <= 0x005A) {
    return String.fromCharCode(code);
  }
  if (code >= 0x0410 && code <= 0x042F) {
    return String.fromCharCode(code);
  }
  return '#';
}

/// Строит упорядоченный индекс букв `A–Z / А–Я / #` → первый индекс элемента в списке.
List<({String letter, int itemIndex})> buildAlphabetIndex(List<String> keys) {
  final firstIndexByLetter = <String, int>{};
  final orderedLetters = <String>[];
  for (var i = 0; i < keys.length; i++) {
    final bucket = resolveAlphabetBucket(keys[i]);
    if (!firstIndexByLetter.containsKey(bucket)) {
      firstIndexByLetter[bucket] = i;
      orderedLetters.add(bucket);
    }
  }
  return [
    for (final letter in orderedLetters)
      (letter: letter, itemIndex: firstIndexByLetter[letter]!),
  ];
}

/// Быстрая алфавитная полоска `A–Z / А–Я`, смещённая левее системного скроллбара,
/// с крупным плавно исчезающим индикатором выбранной буквы.
class AlphabetScrollbar extends StatefulWidget {
  const AlphabetScrollbar({
    required this.entries,
    required this.onJumpToIndex,
    this.rightInset = 14.0,
    super.key,
  });

  final List<({String letter, int itemIndex})> entries;
  final ValueChanged<int> onJumpToIndex;
  final double rightInset;

  @override
  State<AlphabetScrollbar> createState() => _AlphabetScrollbarState();
}

class _AlphabetScrollbarState extends State<AlphabetScrollbar> {
  String? _activeLetter;
  String? _badgeLetter;
  bool _badgeVisible = false;
  int? _lastJumpedIndex;
  Timer? _fadeTimer;

  @override
  void dispose() {
    _fadeTimer?.cancel();
    super.dispose();
  }

  void _selectAtDy(double dy, double totalHeight) {
    if (widget.entries.isEmpty || totalHeight <= 0) return;
    _fadeTimer?.cancel();
    final ratio = (dy / totalHeight).clamp(0.0, 0.9999);
    final idx = (ratio * widget.entries.length).floor().clamp(
      0,
      widget.entries.length - 1,
    );
    final entry = widget.entries[idx];
    if (_activeLetter != entry.letter || !_badgeVisible) {
      setState(() {
        _activeLetter = entry.letter;
        _badgeLetter = entry.letter;
        _badgeVisible = true;
      });
    }
    if (_lastJumpedIndex != entry.itemIndex) {
      _lastJumpedIndex = entry.itemIndex;
      widget.onJumpToIndex(entry.itemIndex);
    }
  }

  void _release() {
    _fadeTimer?.cancel();
    setState(() {
      _activeLetter = null;
      _lastJumpedIndex = null;
    });
    _fadeTimer = Timer(const Duration(milliseconds: 140), () {
      if (!mounted) return;
      setState(() => _badgeVisible = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.length < 3) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    return RepaintBoundary(
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          IgnorePointer(
            child: Center(
              child: AnimatedOpacity(
                opacity: _badgeVisible ? 1.0 : 0.0,
                duration: const Duration(milliseconds: 260),
                curve: Curves.easeOut,
                child: _badgeLetter == null
                    ? const SizedBox.shrink()
                    : Container(
                        width: 78,
                        height: 78,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: const Color(0xE6141417),
                          border: Border.all(
                            color: theme.colorScheme.primary,
                            width: 1.5,
                          ),
                        ),
                        child: Text(
                          _badgeLetter!,
                          style: theme.textTheme.headlineMedium?.copyWith(
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                          ),
                        ),
                      ),
              ),
            ),
          ),
          Positioned(
            right: widget.rightInset,
            top: 10,
            bottom: 10,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => _selectAtDy(d.localPosition.dy, height),
                  onTapUp: (_) => _release(),
                  onTapCancel: _release,
                  onLongPressStart: (d) =>
                      _selectAtDy(d.localPosition.dy, height),
                  onLongPressMoveUpdate: (d) =>
                      _selectAtDy(d.localPosition.dy, height),
                  onLongPressEnd: (_) => _release(),
                  onVerticalDragStart: (d) =>
                      _selectAtDy(d.localPosition.dy, height),
                  onVerticalDragUpdate: (d) =>
                      _selectAtDy(d.localPosition.dy, height),
                  onVerticalDragEnd: (_) => _release(),
                  onVerticalDragCancel: _release,
                  child: SizedBox(
                    width: 24,
                    height: height,
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final entry in widget.entries)
                          Flexible(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                entry.letter,
                                style: TextStyle(
                                  fontSize: 9.5,
                                  fontWeight: _activeLetter == entry.letter
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                  color: _activeLetter == entry.letter
                                      ? Colors.white
                                      : pyure.subtleText.withValues(alpha: 0.78),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
