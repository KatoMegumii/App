import 'dart:io';
import 'package:flutter/material.dart';
import '../services/cover_cache_service.dart';

class BookCover extends StatefulWidget {
  final String imageUrl;
  final String title;
  final String author;
  final double width;
  final double height;
  final double borderRadius;

  const BookCover({
    super.key,
    required this.imageUrl,
    required this.title,
    this.author = '',
    this.width = 72,
    this.height = 98,
    this.borderRadius = 12,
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
    final colorScheme = Theme.of(context).colorScheme;
    final dpr = MediaQuery.devicePixelRatioOf(context);
    final decodeWidth = (widget.width * dpr).round().clamp(120, 600);

    return ClipRRect(
      borderRadius: BorderRadius.circular(widget.borderRadius),
      child: Container(
        width: widget.width,
        height: widget.height,
        decoration: BoxDecoration(
          color: colorScheme.surfaceContainerHighest,
          borderRadius: BorderRadius.circular(widget.borderRadius),
        ),
        child: (_cachedFile != null && !_failed)
            ? Image.file(
                _cachedFile!,
                width: widget.width,
                height: widget.height,
                fit: BoxFit.cover,
                gaplessPlayback: true,
                cacheWidth: decodeWidth,
                errorBuilder: (_, __, ___) => _FallbackCover(
                  title: widget.title,
                  author: widget.author,
                ),
              )
            : _FallbackCover(
                title: widget.title,
                author: widget.author,
              ),
      ),
    );
  }
}

class _FallbackCover extends StatelessWidget {
  final String title;
  final String author;

  const _FallbackCover({required this.title, required this.author});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          colors: [
            cs.primaryContainer,
            cs.secondaryContainer,
          ],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
      ),
      padding: const EdgeInsets.all(8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title,
            maxLines: 3,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w700,
              color: cs.onPrimaryContainer,
              height: 1.25,
            ),
          ),
          if (author.isNotEmpty)
            Text(
              author,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 10,
                color: cs.onSecondaryContainer.withValues(alpha: 0.8),
              ),
            ),
        ],
      ),
    );
  }
}
