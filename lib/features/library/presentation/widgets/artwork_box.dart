import 'dart:async';
import 'dart:collection';
import 'dart:io';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../../app/theme/pyure_theme.dart';
import '../../../../core/utils/audio_formats.dart';

/// Ограничивает число одновременных декодирований новых обложек при быстрой
/// прокрутке длинных списков, чтобы не перегружать пул декодеров и GPU-текстуры
/// (и пропускать плитки, которые уже ушли за пределы экрана).
abstract final class _ArtworkDecodeQueue {
  static const int maxConcurrent = 8;
  static int _active = 0;
  static bool _pumping = false;
  static final Queue<VoidCallback> _waiters = Queue<VoidCallback>();

  static bool get canStartImmediately => _active < maxConcurrent;

  static void enqueue(VoidCallback onReady) {
    _waiters.addLast(onReady);
  }

  static void cancel(VoidCallback onReady) {
    _waiters.remove(onReady);
  }

  static void acquireImmediate() {
    _active++;
  }

  static void releaseAndPump() {
    if (_active > 0) {
      _active--;
    }
    if (_pumping) return;
    _pumping = true;
    try {
      while (_active < maxConcurrent && _waiters.isNotEmpty) {
        final next = _waiters.removeFirst();
        next();
      }
    } finally {
      _pumping = false;
    }
  }
}

/// Квадратная скруглённая обложка альбома/трека с надёжным декодированием,
/// ограничением очереди при быстром скролле и автовосстановлением при сбоях кэша.
class ArtworkBox extends StatelessWidget {
  const ArtworkBox({
    this.artworkPath,
    this.collagePaths = const [],
    this.fullResolution = false,
    this.size,
    this.borderRadius = 12,
    this.iconSize = 28,
    super.key,
  });

  final String? artworkPath;
  final List<String> collagePaths;
  final bool fullResolution;
  final double? size;
  final double borderRadius;
  final double iconSize;

  /// Возвращает сторону симметричной квадратной сетки (`N × N`) для коллажа обложек:
  /// `1 → 1`, `2–4 → 2`, `5–9 → 3`, `10–16 → 4`, `44 → 7`, `100 → 10` и т. д.
  static int computeCollageGridSize(int count) {
    if (count <= 1) return 1;
    return math.sqrt(count).ceil();
  }

  /// Целевой размер декодирования одной ячейки коллажа с учётом размера сетки,
  /// чтобы коллажи на 44–100+ обложек оставались резкими без переполнения кэша памяти.
  static int resolveCollageCellCacheWidth(
    int gridN, {
    required bool fullResolution,
  }) {
    if (fullResolution) {
      return gridN <= 4 ? 0 : (2400 ~/ gridN).clamp(160, 480);
    }
    if (gridN <= 3) return 0;
    if (gridN == 4) return 320;
    if (gridN <= 6) return 220;
    return (1024 ~/ gridN).clamp(96, 180);
  }

  /// Целевой размер декодирования в физических пикселях.
  ///
  /// Сетка альбомов (`size == null`) использует `512`, а крупная обложка
  /// внутри альбома/плеера (`size > 64`) — `640..1024`, чтобы обложки
  /// оставались максимально резкими на HiDPI/3x-экранах.
  static int resolveCacheWidth(double? size) {
    if (size != null && size.isFinite) {
      if (size <= 64) return 256;
      return (size * 3).round().clamp(640, 1024);
    }
    return 512;
  }

  @override
  Widget build(BuildContext context) {
    final pyure = context.pyureTheme;

    final Widget content;
    final path = artworkPath;
    final useBlackBg =
        collagePaths.length >= 2 || path == null || path.isEmpty;
    if (collagePaths.length >= 2) {
      final gridN = computeCollageGridSize(collagePaths.length);
      final cellCachePx = resolveCollageCellCacheWidth(
        gridN,
        fullResolution: fullResolution,
      );
      content = ColoredBox(
        color: const Color(0xFF000000),
        child: Column(
          children: [
            for (var row = 0; row < gridN; row++)
              Expanded(
                child: Row(
                  children: [
                    for (var col = 0; col < gridN; col++)
                      Expanded(
                        child: _buildCollageCell(
                          row * gridN + col,
                          gridN,
                          cellCachePx,
                        ),
                      ),
                  ],
                ),
              ),
          ],
        ),
      );
    } else if (path != null && path.isNotEmpty) {
      final isAsset = isAssetArtworkPath(path);
      final cachePx = (isAsset || fullResolution) ? 0 : resolveCacheWidth(size);
      content = _DirectFileArtwork(
        key: ValueKey<String>('$path@$cachePx'),
        path: path,
        cacheWidth: cachePx,
        iconSize: iconSize,
      );
    } else {
      content = _FallbackArtwork(iconSize: iconSize);
    }

    final box = DecoratedBox(
      position: DecorationPosition.foreground,
      decoration: BoxDecoration(
        border: Border.all(color: pyure.cardBorder),
      ),
      child: ClipRect(
        child: ColoredBox(
          color: useBlackBg
              ? const Color(0xFF000000)
              : Theme.of(context).colorScheme.surfaceContainerHigh,
          child: SizedBox.expand(child: content),
        ),
      ),
    );

    if (size != null) {
      return SizedBox(width: size, height: size, child: box);
    }
    return AspectRatio(aspectRatio: 1, child: box);
  }

  Widget _buildCollageCell(int idx, int gridN, int cellCachePx) {
    if (idx >= collagePaths.length) {
      return const ColoredBox(color: Color(0xFF000000));
    }
    final cellPath = collagePaths[idx];
    final isAsset = isAssetArtworkPath(cellPath);
    final effectiveCachePx = isAsset ? 0 : cellCachePx;
    return _DirectFileArtwork(
      key: ValueKey<String>('collage:$cellPath@$effectiveCachePx'),
      path: cellPath,
      cacheWidth: effectiveCachePx,
      iconSize: (iconSize / gridN).clamp(10.0, 28.0),
    );
  }
}

/// Загружает локальный файл обложки напрямую через [ImageProvider.resolve]
/// минуя [ScrollAwareImageProvider], контролируя конкурентные декодирования
/// и восстанавливаясь при зависании или сбое записи в [ImageCache].
class _DirectFileArtwork extends StatefulWidget {
  const _DirectFileArtwork({
    required this.path,
    required this.cacheWidth,
    required this.iconSize,
    super.key,
  });

  final String path;
  final int cacheWidth;
  final double iconSize;

  @override
  State<_DirectFileArtwork> createState() => _DirectFileArtworkState();
}

class _DirectFileArtworkState extends State<_DirectFileArtwork> {
  ImageStream? _imageStream;
  ImageInfo? _imageInfo;
  ImageStreamListener? _listener;
  Timer? _watchdogTimer;
  VoidCallback? _queuedCallback;

  bool _failed = false;
  bool _useFullResolutionFallback = false;
  bool _isResolvingSync = false;
  bool _builtWithoutImage = false;
  bool _holdsDecodeSlot = false;
  int _stallRetries = 0;

  @override
  void initState() {
    super.initState();
    _listener = ImageStreamListener(
      _onImageFrame,
      onError: _onImageError,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_imageStream == null &&
        _queuedCallback == null &&
        _imageInfo == null &&
        !_failed) {
      _scheduleOrResolve(inBuildPhase: true);
    }
  }

  @override
  void didUpdateWidget(_DirectFileArtwork oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.cacheWidth != widget.cacheWidth) {
      _cancelPendingWork();
      if (_listener != null) {
        _imageStream?.removeListener(_listener!);
      }
      _imageStream = null;
      _failed = false;
      _useFullResolutionFallback = false;
      _stallRetries = 0;
      _scheduleOrResolve(inBuildPhase: true);
    }
  }

  ImageProvider _buildProvider() {
    final isAsset = isAssetArtworkPath(widget.path);
    final ImageProvider base;
    if (isAsset) {
      base = AssetImage(assetArtworkPath(widget.path));
    } else if (isRemoteHttpSource(widget.path)) {
      base = NetworkImage(widget.path);
    } else {
      base = FileImage(File(widget.path));
    }
    if (_useFullResolutionFallback || isAsset || widget.cacheWidth <= 0) {
      return base;
    }
    return ResizeImage(base, width: widget.cacheWidth);
  }

  ImageCacheStatus? _peekSyncCacheStatus(ImageProvider provider) {
    ImageCacheStatus? status;
    final config = createLocalImageConfiguration(context);
    provider.obtainKey(config).then<void>((Object key) {
      status = PaintingBinding.instance.imageCache.statusForKey(key);
    });
    return status;
  }

  void _scheduleOrResolve({required bool inBuildPhase}) {
    if (!mounted) return;
    final provider = _buildProvider();
    final status = _peekSyncCacheStatus(provider);
    final isAlreadyTracked = status != null && status.tracked;

    if (isAlreadyTracked) {
      _resolve(provider, inBuildPhase: inBuildPhase);
      return;
    }

    if (_holdsDecodeSlot || _ArtworkDecodeQueue.canStartImmediately) {
      if (!_holdsDecodeSlot) {
        _ArtworkDecodeQueue.acquireImmediate();
        _holdsDecodeSlot = true;
      }
      _resolve(provider, inBuildPhase: inBuildPhase);
      return;
    }

    if (_queuedCallback != null) return;
    late final VoidCallback onReady;
    onReady = () {
      _queuedCallback = null;
      if (!mounted) {
        return;
      }
      final nextProvider = _buildProvider();
      final nextStatus = _peekSyncCacheStatus(nextProvider);
      if (nextStatus == null || !nextStatus.tracked) {
        _ArtworkDecodeQueue.acquireImmediate();
        _holdsDecodeSlot = true;
      }
      _resolve(nextProvider, inBuildPhase: false);
    };
    _queuedCallback = onReady;
    _ArtworkDecodeQueue.enqueue(onReady);
  }

  void _resolve(ImageProvider provider, {required bool inBuildPhase}) {
    try {
      final newStream = provider.resolve(createLocalImageConfiguration(context));
      if (_imageStream?.key == newStream.key) {
        if (_imageInfo != null || _failed) {
          _releaseDecodeSlot();
        }
        return;
      }
      if (_listener != null) {
        _imageStream?.removeListener(_listener!);
      }
      _imageStream = newStream;
      _startWatchdog(provider);
      _isResolvingSync = inBuildPhase;
      try {
        if (_listener != null) {
          _imageStream!.addListener(_listener!);
        }
      } finally {
        _isResolvingSync = false;
      }
    } catch (_) {
      _releaseDecodeSlot();
      if (mounted) {
        if (inBuildPhase) {
          _failed = true;
        } else {
          setState(() {
            _failed = true;
          });
        }
      }
    }
  }

  void _evictProviderSync(ImageProvider provider) {
    provider.obtainKey(createLocalImageConfiguration(context)).then<void>((
      Object key,
    ) {
      PaintingBinding.instance.imageCache.evict(key);
    });
  }

  void _startWatchdog(ImageProvider provider) {
    _watchdogTimer?.cancel();
    if (_imageInfo != null || _failed) return;
    final timeout = isRemoteHttpSource(widget.path)
        ? const Duration(seconds: 6)
        : const Duration(milliseconds: 4500);
    _watchdogTimer = Timer(timeout, () {
      if (!mounted || _imageInfo != null || _failed) return;
      if (_listener != null) {
        _imageStream?.removeListener(_listener!);
      }
      _imageStream = null;
      _releaseDecodeSlot();
      _evictProviderSync(provider);
      if (_stallRetries == 0) {
        _stallRetries = 1;
        _scheduleOrResolve(inBuildPhase: false);
      } else if (_stallRetries == 1 && !isRemoteHttpSource(widget.path)) {
        _stallRetries = 2;
        setState(() {
          _useFullResolutionFallback = true;
        });
        _scheduleOrResolve(inBuildPhase: false);
      } else {
        setState(() {
          _failed = true;
        });
      }
    });
  }

  void _onImageFrame(ImageInfo info, bool synchronousCall) {
    _watchdogTimer?.cancel();
    _releaseDecodeSlot();
    if (!mounted) {
      info.dispose();
      return;
    }
    final oldInfo = _imageInfo;
    _imageInfo = info;
    _failed = false;
    if (!_builtWithoutImage && _isResolvingSync && oldInfo == null) {
      // Синхронное попадание в ImageCache до первой отрисовки — не нужен лишний setState.
      return;
    }
    setState(() {});
    if (oldInfo != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => oldInfo.dispose());
    }
  }

  void _onImageError(Object error, StackTrace? stackTrace) {
    _watchdogTimer?.cancel();
    _releaseDecodeSlot();
    if (!mounted) return;
    if (_listener != null) {
      _imageStream?.removeListener(_listener!);
    }
    _imageStream = null;
    _evictProviderSync(_buildProvider());
    final canRetryFullResolution =
        !_useFullResolutionFallback &&
        !isRemoteHttpSource(widget.path) &&
        error is! FileSystemException;
    if (canRetryFullResolution) {
      // Если ResizeImage не смог декодировать существующий файл,
      // пробуем декодировать исходный файл без ресайза.
      if (_isResolvingSync) {
        _useFullResolutionFallback = true;
      } else {
        setState(() {
          _useFullResolutionFallback = true;
        });
      }
      _scheduleOrResolve(inBuildPhase: _isResolvingSync);
      return;
    }
    if (_isResolvingSync) {
      _failed = true;
    } else {
      setState(() {
        _failed = true;
      });
    }
  }

  void _releaseDecodeSlot() {
    if (_holdsDecodeSlot) {
      _holdsDecodeSlot = false;
      _ArtworkDecodeQueue.releaseAndPump();
    }
  }

  void _cancelPendingWork() {
    _watchdogTimer?.cancel();
    _watchdogTimer = null;
    final queued = _queuedCallback;
    if (queued != null) {
      _queuedCallback = null;
      _ArtworkDecodeQueue.cancel(queued);
    }
    _releaseDecodeSlot();
  }

  @override
  void dispose() {
    _cancelPendingWork();
    if (_listener != null) {
      _imageStream?.removeListener(_listener!);
    }
    _imageInfo?.dispose();
    _imageInfo = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_failed) {
      _builtWithoutImage = false;
      return _FallbackArtwork(iconSize: widget.iconSize);
    }
    final info = _imageInfo;
    if (info == null) {
      _builtWithoutImage = true;
      return const SizedBox.expand();
    }
    _builtWithoutImage = false;
    return RawImage(
      image: info.image,
      scale: info.scale,
      fit: BoxFit.cover,
      filterQuality: (isAssetArtworkPath(widget.path) ||
              widget.cacheWidth >= 512 ||
              widget.cacheWidth <= 0)
          ? FilterQuality.high
          : FilterQuality.medium,
    );
  }
}

class _FallbackArtwork extends StatelessWidget {
  const _FallbackArtwork({required this.iconSize});

  final double iconSize;

  @override
  Widget build(BuildContext context) {
    return const ColoredBox(
      key: ValueKey<String>('artwork_black_fallback'),
      color: Color(0xFF000000),
    );
  }
}
