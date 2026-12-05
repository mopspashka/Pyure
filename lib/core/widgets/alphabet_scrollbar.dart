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

/// Быстрая алфавитная полоска `A–Z / А–Я` у правого края списка.
class AlphabetScrollbar extends StatefulWidget {
  const AlphabetScrollbar({
    required this.entries,
    required this.onJumpToIndex,
    super.key,
  });

  final List<({String letter, int itemIndex})> entries;
  final ValueChanged<int> onJumpToIndex;

  @override
  State<AlphabetScrollbar> createState() => _AlphabetScrollbarState();
}

class _AlphabetScrollbarState extends State<AlphabetScrollbar> {
  String? _activeLetter;
  int? _lastJumpedIndex;

  void _handleLocalDy(double dy, double totalHeight) {
    if (widget.entries.isEmpty || totalHeight <= 0) return;
    final ratio = (dy / totalHeight).clamp(0.0, 0.9999);
    final idx = (ratio * widget.entries.length).floor().clamp(
      0,
      widget.entries.length - 1,
    );
    final entry = widget.entries[idx];
    if (_activeLetter != entry.letter) {
      setState(() => _activeLetter = entry.letter);
    }
    if (_lastJumpedIndex != entry.itemIndex) {
      _lastJumpedIndex = entry.itemIndex;
      widget.onJumpToIndex(entry.itemIndex);
    }
  }

  void _endDrag() {
    if (_activeLetter != null) {
      setState(() {
        _activeLetter = null;
        _lastJumpedIndex = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.entries.length < 3) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final pyure = context.pyureTheme;

    return RepaintBoundary(
      child: Stack(
        alignment: Alignment.centerRight,
        clipBehavior: Clip.none,
        children: [
          if (_activeLetter != null)
            Positioned(
              right: 34,
              child: Container(
                width: 48,
                height: 48,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  border: Border.all(color: theme.colorScheme.primary),
                ),
                child: Text(
                  _activeLetter!,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          Positioned(
            right: 2,
            top: 8,
            bottom: 8,
            child: LayoutBuilder(
              builder: (context, constraints) {
                final height = constraints.maxHeight;
                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onVerticalDragStart: (d) =>
                      _handleLocalDy(d.localPosition.dy, height),
                  onVerticalDragUpdate: (d) =>
                      _handleLocalDy(d.localPosition.dy, height),
                  onVerticalDragEnd: (_) => _endDrag(),
                  onVerticalDragCancel: _endDrag,
                  onTapDown: (d) => _handleLocalDy(d.localPosition.dy, height),
                  onTapUp: (_) => _endDrag(),
                  child: SizedBox(
                    width: 22,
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
                                      ? theme.colorScheme.primary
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
