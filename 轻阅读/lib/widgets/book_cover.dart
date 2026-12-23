import 'dart:io';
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

class BookCover extends StatefulWidget {
  final String imageUrl;
  final String title;
  final String author;
  final double width;
  final double height;
  final double borderRadius;
  final String? badgeText;
  final Color? badgeColor;
  final double? progress; // 0.0..1.0
  final bool showShadow;

  const BookCover({
    super.key,
    required this.imageUrl,
    required this.title,
    this.author = '',
    this.width = 72,
    this.height = 104,
    this.borderRadius = 9,
    this.badgeText,
    this.badgeColor,
    this.progress,
    this.showShadow = true,
  });

  @override
  State<BookCover> createState() => _BookCoverState();
}

class _BookCoverState extends State<BookCover> {
  File? _cachedFile;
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
      _failed = false;
      _resolveCover();
    }
  }

  void _resolveCover() {
    if (!_hasValidUrl) return;
    final url = widget.imageUrl.trim();
    final syncFile = CoverCacheService.instance.getCachedFileSync(url);
    if (syncFile != null) {
      _cachedFile = syncFile;
      return;
    }
    CoverCacheService.instance.getOrFetch(url).then((file) {
      if (!mounted || widget.imageUrl.trim() != url) return;
      if (file != null) {
        setState(() => _cachedFile = file);
      } else {
        setState(() => _failed = true);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = (widget.width * dpr).round().clamp(140, 640);
    final radius = BorderRadius.only(
      topLeft: Radius.circular((widget.borderRadius * 0.55).clamp(3, 6)),
      bottomLeft: Radius.circular((widget.borderRadius * 0.55).clamp(3, 6)),
      topRight: Radius.circular(widget.borderRadius),
      bottomRight: Radius.circular(widget.borderRadius),
    );

    final pct = widget.progress?.clamp(0.0, 1.0);

    return Container(
      width: widget.width,
      height: widget.height,
      decoration: BoxDecoration(
        borderRadius: radius,
        boxShadow: widget.showShadow
            ? [
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.45 : 0.16),
                  blurRadius: 16,
                  offset: const Offset(0, 8),
                  spreadRadius: -4,
                ),
                BoxShadow(
                  color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.08),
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
                width: widget.width,
                height: widget.height,
                fit: BoxFit.cover,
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

            // Subtle book spine crease & paper edge sheen
            IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.centerLeft,
                    end: Alignment.centerRight,
                    stops: const [0.0, 0.035, 0.07, 0.14],
                    colors: [
                      Colors.white.withValues(alpha: 0.26),
                      Colors.black.withValues(alpha: 0.16),
                      Colors.white.withValues(alpha: 0.08),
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

            // Refined format badge (EPUB / CBZ / TXT / 漫画 / 连载)
            if (widget.badgeText != null && widget.badgeText!.isNotEmpty)
              Positioned(
                top: 6,
                left: 8,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: (widget.badgeColor ?? const Color(0xFF1F1B18))
                        .withValues(alpha: 0.84),
                    borderRadius: BorderRadius.circular(5),
                  ),
                  child: Text(
                    widget.badgeText!,
                    style: const TextStyle(
                      color: Color(0xFFFAF7F2),
                      fontSize: 9.5,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.4,
                    ),
                  ),
                ),
              ),

            // Crisp bottom reading progress bar
            if (pct != null && pct > 0)
              Positioned(
                left: 0,
                right: 0,
                bottom: 0,
                child: Container(
                  height: 3.5,
                  color: Colors.black.withValues(alpha: 0.26),
                  alignment: Alignment.centerLeft,
                  child: FractionallySizedBox(
                    widthFactor: pct,
                    child: Container(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ),
              ),
          ],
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
