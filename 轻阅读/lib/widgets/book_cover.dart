import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../services/cover_cache_service.dart';

const List<List<Color>> _kClothPalettes = [
  [Color(0xFF4B5D52), Color(0xFF2F3E35)], // sage linen
  [Color(0xFF7A4438), Color(0xFF4E2820)], // burgundy terracotta
  [Color(0xFF3E5368), Color(0xFF263544)], // slate indigo
  [Color(0xFF8B6B43), Color(0xFF594328)], // warm ochre
  [Color(0xFF5A4A5E), Color(0xFF382D3B)], // muted plum
  [Color(0xFF4A443D), Color(0xFF2B2622)], // espresso cloth
];

/// Subtle 5.5px editorial dot placed in the metadata line below the cover
/// (solid = local file on NAS, accent solid = manga, hollow ring = online serial)
/// so local vs online books are distinguishable at a glance without covering artwork.
class BookOriginDot extends StatelessWidget {
  final bool isLocal;
  final bool isManga;
  final Color? localColor;
  final Color? mangaColor;
  final Color? onlineColor;

  const BookOriginDot({
    super.key,
    required this.isLocal,
    this.isManga = false,
    this.localColor,
    this.mangaColor,
    this.onlineColor,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fill = isManga
        ? (mangaColor ?? cs.primary)
        : (localColor ?? const Color(0xFF3B6B58));
    final ring = onlineColor ?? cs.onSurfaceVariant.withValues(alpha: 0.62);

    return Tooltip(
      message: isManga ? '漫画' : (isLocal ? '本地藏书' : '网络连载'),
      child: Container(
        width: 6,
        height: 6,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: (isLocal || isManga) ? fill : Colors.transparent,
          border: (isLocal || isManga)
              ? null
              : Border.all(color: ring, width: 1.25),
        ),
      ),
    );
  }
}

class BookCover extends StatefulWidget {
  final String imageUrl;
  final String title;
  final String author;
  final double width;
  final double height;
  final double borderRadius;
  final double? progress; // kept optional for caller compatibility
  final bool showShadow;
  final AlignmentGeometry alignment;
  final double minAspectRatio;
  final double maxAspectRatio;

  const BookCover({
    super.key,
    required this.imageUrl,
    required this.title,
    this.author = '',
    this.width = 72,
    this.height = 104,
    this.borderRadius = 9,
    this.progress,
    this.showShadow = true,
    this.alignment = Alignment.center,
    this.minAspectRatio = 0.62,
    this.maxAspectRatio = 0.80,
  });

  @override
  State<BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends State<BookCover> {
  static final Map<String, double> _aspectCache = {};

  File? _cachedFile;
  double? _aspectRatio;
  bool _failed = false;

  bool get _hasValidUrl {
    final u = widget.imageUrl.trim();
    return u.isNotEmpty &&
        (u.startsWith('http://') || u.startsWith('https://'));
  }

  @override
  void initState() {
    super.initState();
    _resolveCover();
  }

  @override
  void didUpdateWidget(covariant BookCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.imageUrl != widget.imageUrl) {
      _cachedFile = null;
      _aspectRatio = null;
      _failed = false;
      _resolveCover();
    }
  }

  Future<void> _probeAspectRatio(File file) async {
    final cached = _aspectCache[file.path];
    if (cached != null) {
      if (_aspectRatio != cached && mounted) {
        setState(() => _aspectRatio = cached);
      }
      return;
    }
    ui.ImmutableBuffer? buffer;
    ui.ImageDescriptor? descriptor;
    try {
      buffer = await ui.ImmutableBuffer.fromFilePath(file.path);
      descriptor = await ui.ImageDescriptor.encoded(buffer);
      final w = descriptor.width;
      final h = descriptor.height;
      if (w > 0 && h > 0) {
        final ratio = w / h;
        _aspectCache[file.path] = ratio;
        if (mounted && _cachedFile?.path == file.path) {
          setState(() => _aspectRatio = ratio);
        }
      }
    } catch (_) {
      // Ignore header probe errors and keep default book proportion.
    } finally {
      descriptor?.dispose();
      buffer?.dispose();
    }
  }

  void _resolveCover() {
    if (!_hasValidUrl) return;
    final url = widget.imageUrl.trim();
    final syncFile = CoverCacheService.instance.getCachedFileSync(url);
    if (syncFile != null) {
      _cachedFile = syncFile;
      _aspectRatio = _aspectCache[syncFile.path];
      if (_aspectRatio == null) {
        _probeAspectRatio(syncFile);
      }
      return;
    }
    CoverCacheService.instance.getOrFetch(url).then((file) {
      if (!mounted || widget.imageUrl.trim() != url) return;
      if (file != null) {
        setState(() {
          _cachedFile = file;
          _aspectRatio = _aspectCache[file.path];
        });
        if (_aspectRatio == null) {
          _probeAspectRatio(file);
        }
      } else {
        setState(() => _failed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final radius = BorderRadius.only(
      topLeft: Radius.circular((widget.borderRadius * 0.55).clamp(3, 6)),
      bottomLeft: Radius.circular((widget.borderRadius * 0.55).clamp(3, 6)),
      topRight: Radius.circular(widget.borderRadius),
      bottomRight: Radius.circular(widget.borderRadius),
    );

    final maxW = widget.width;
    final maxH = widget.height;
    final rawRatio = _aspectRatio ?? 0.71;
    final clampedRatio =
        rawRatio.clamp(widget.minAspectRatio, widget.maxAspectRatio);

    double drawW = maxW;
    double drawH = maxH;
    if (maxW > 0 && maxH > 0) {
      if (maxW / maxH > clampedRatio) {
        drawH = maxH;
        drawW = maxH * clampedRatio;
      } else {
        drawW = maxW;
        drawH = maxW / clampedRatio;
      }
    }

    // Decode at generous supersampled HD resolution so covers stay crisp on high-DPI displays.
    final decodeWidth = (drawW * dpr * 1.4).round().clamp(360, 1440);

    return SizedBox(
      width: maxW,
      height: maxH,
      child: Align(
        alignment: widget.alignment,
        child: Container(
          width: drawW,
          height: drawH,
          decoration: BoxDecoration(
            borderRadius: radius,
            boxShadow: widget.showShadow
                ? [
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                      blurRadius: 16,
                      offset: const Offset(0, 8),
                      spreadRadius: -4,
                    ),
                    BoxShadow(
                      color:
                          Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
                      blurRadius: 4,
                      offset: const Offset(0, 2),
                    ),
                  ]
                : null,
          ),
          child: ClipRRect(
            borderRadius: radius,
            child: Stack(
              fit: StackFit.expand,
              children: [
                if (_cachedFile != null && !_failed)
                  Image.file(
                    _cachedFile!,
                    width: drawW,
                    height: drawH,
                    fit: BoxFit.cover,
                    alignment: Alignment.center,
                    filterQuality: FilterQuality.high,
                    isAntiAlias: true,
                    gaplessPlayback: true,
                    cacheWidth: decodeWidth,
                    errorBuilder: (_, __, ___) => _ClothFallbackCover(
                      title: widget.title,
                      author: widget.author,
                    ),
                  )
                else
                  _ClothFallbackCover(
                    title: widget.title,
                    author: widget.author,
                  ),

                // Subtle book spine crease & paper edge sheen directly on the real cover
                IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.centerLeft,
                        end: Alignment.centerRight,
                        stops: const [0.0, 0.032, 0.065, 0.13],
                        colors: [
                          Colors.white.withValues(alpha: 0.24),
                          Colors.black.withValues(alpha: 0.15),
                          Colors.white.withValues(alpha: 0.07),
                          Colors.transparent,
                        ],
                      ),
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.08),
                        width: 0.8,
                      ),
                      borderRadius: radius,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ClothFallbackCover extends StatelessWidget {
  final String title;
  final String author;

  const _ClothFallbackCover({required this.title, required this.author});

  List<Color> _paletteFor(String s) {
    var h = 0;
    for (var i = 0; i < s.length; i++) {
      h = (h * 31 + s.codeUnitAt(i)) & 0x7FFFFFFF;
    }
    return _kClothPalettes[h % _kClothPalettes.length];
  }

  @override
  Widget build(BuildContext context) {
    final colors = _paletteFor(title);
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: colors,
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 7, 7, 7),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
        decoration: BoxDecoration(
          border: Border.all(
            color: const Color(0xFFFAF7F2).withValues(alpha: 0.22),
            width: 0.8,
          ),
          borderRadius: BorderRadius.circular(3),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              title,
              maxLines: 4,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFFAF5EC),
                height: 1.35,
              ),
            ),
            Text(
              author.isNotEmpty ? author : '私人藏书',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: const Color(0xFFFAF5EC).withValues(alpha: 0.72),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
