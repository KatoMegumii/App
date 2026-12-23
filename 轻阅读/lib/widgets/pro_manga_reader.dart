import 'dart:async';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../services/display_rate_service.dart';

enum MangaLayoutMode { strip, single, doubleSpread }

/// 专业漫画阅读器（支持条漫无缝瀑布流、日漫单页 / 双页跨页翻页、RTL/LTR、双指缩放、后台预加载与可变刷新率联动）
class ProMangaReader extends StatefulWidget {
  final List<String> imageUrls;
  final String chapterTitle;
  final int chapterIndex;
  final int totalChapters;
  final bool showHud;
  final VoidCallback onToggleHud;
  final VoidCallback? onPrevChapter;
  final VoidCallback? onNextChapter;

  const ProMangaReader({
    super.key,
    required this.imageUrls,
    required this.chapterTitle,
    required this.chapterIndex,
    required this.totalChapters,
    required this.showHud,
    required this.onToggleHud,
    this.onPrevChapter,
    this.onNextChapter,
  });

  @override
  State<ProMangaReader> createState() => _ProMangaReaderState();
}

class _ProMangaReaderState extends State<ProMangaReader> {
  static const _kLayoutKey = 'pro_manga_layout_v1';
  static const _kRtlKey = 'pro_manga_rtl_v1';
  static const _kCoverOffsetKey = 'pro_manga_cover_offset_v1';

  MangaLayoutMode _layout = MangaLayoutMode.strip;
  bool _rtl = true; // 日漫默认右开（左翻下一页）
  bool _coverOffset = true;
  int _pageIdx = 0;
  PageController? _pageCtrl;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final lIdx = prefs.getInt(_kLayoutKey) ?? 0;
      final rtl = prefs.getBool(_kRtlKey) ?? true;
      final off = prefs.getBool(_kCoverOffsetKey) ?? true;
      if (!mounted) return;
      setState(() {
        _layout = MangaLayoutMode
            .values[lIdx.clamp(0, MangaLayoutMode.values.length - 1)];
        _rtl = rtl;
        _coverOffset = off;
        _rebuildController();
      });
    } catch (_) {}
  }

  Future<void> _savePrefs() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt(_kLayoutKey, _layout.index);
      await prefs.setBool(_kRtlKey, _rtl);
      await prefs.setBool(_kCoverOffsetKey, _coverOffset);
    } catch (_) {}
  }

  void _rebuildController() {
    _pageCtrl?.dispose();
    _pageCtrl = PageController(initialPage: _pageIdx);
  }

  @override
  void didUpdateWidget(covariant ProMangaReader oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.chapterIndex != widget.chapterIndex ||
        oldWidget.imageUrls.length != widget.imageUrls.length) {
      _pageIdx = 0;
      _rebuildController();
      _precacheAhead(0);
    }
  }

  @override
  void dispose() {
    _pageCtrl?.dispose();
    super.dispose();
  }

  List<List<String>> _buildSpreads() {
    final urls = widget.imageUrls;
    if (urls.isEmpty) return const [];
    if (_layout != MangaLayoutMode.doubleSpread) {
      return urls.map((u) => [u]).toList();
    }
    final spreads = <List<String>>[];
    var i = 0;
    if (_coverOffset && urls.isNotEmpty) {
      spreads.add([urls[0]]);
      i = 1;
    }
    while (i < urls.length) {
      if (i + 1 < urls.length) {
        spreads.add([urls[i], urls[i + 1]]);
        i += 2;
      } else {
        spreads.add([urls[i]]);
        i += 1;
      }
    }
    return spreads;
  }

  void _precacheAhead(int spreadIdx) {
    if (!mounted) return;
    final spreads = _buildSpreads();
    final end = (spreadIdx + 4).clamp(0, spreads.length);
    for (var i = spreadIdx; i < end; i++) {
      for (final url in spreads[i]) {
        unawaited(
          precacheImage(NetworkImage(url), context).catchError((_) {}),
        );
      }
    }
  }

  void _goPage(int target, int totalSpreads) {
    DisplayRateService.instance.notifyUserInteraction();
    if (target < 0) {
      widget.onPrevChapter?.call();
      return;
    }
    if (target >= totalSpreads) {
      widget.onNextChapter?.call();
      return;
    }
    _pageCtrl?.animateToPage(
      target,
      duration: const Duration(milliseconds: 200),
      curve: Curves.easeOutCubic,
    );
  }

  Widget _buildNetworkMangaImage(String url, {BoxFit fit = BoxFit.contain}) {
    return Image.network(
      url,
      fit: fit,
      gaplessPlayback: true,
      loadingBuilder: (ctx, child, progress) {
        if (progress == null) return child;
        final pct = progress.expectedTotalBytes != null &&
                progress.expectedTotalBytes! > 0
            ? progress.cumulativeBytesLoaded / progress.expectedTotalBytes!
            : null;
        return Container(
          height: 360,
          color: const Color(0xFF141416),
          alignment: Alignment.center,
          child: SizedBox(
            width: 28,
            height: 28,
            child: CircularProgressIndicator(
              strokeWidth: 2.2,
              value: pct,
              color: const Color(0xFFD68A65),
            ),
          ),
        );
      },
      errorBuilder: (ctx, err, _) => Container(
        height: 220,
        color: const Color(0xFF1A1817),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(16),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.broken_image_outlined, color: Colors.white54, size: 32),
            SizedBox(height: 6),
            Text(
              '漫画图片加载失败',
              style: TextStyle(color: Colors.white54, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final urls = widget.imageUrls;
    if (urls.isEmpty) {
      return GestureDetector(
        onTap: widget.onToggleHud,
        child: Container(
          color: const Color(0xFF0E0E0F),
          alignment: Alignment.center,
          child: const Text(
            '本话暂无漫画图片',
            style: TextStyle(color: Colors.white60),
          ),
        ),
      );
    }

    final spreads = _buildSpreads();
    final safeIdx = _pageIdx.clamp(0, spreads.length - 1);

    return Container(
      color: const Color(0xFF0E0E0F),
      child: Stack(
        fit: StackFit.expand,
        children: [
          if (_layout == MangaLayoutMode.strip)
            _buildStripView(urls)
          else
            _buildPagedView(spreads, safeIdx),

          // Compact manga toolbar pill when HUD is visible
          if (widget.showHud)
            Positioned(
              left: 12,
              right: 12,
              bottom: 108,
              child: Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                  decoration: BoxDecoration(
                    color: const Color(0xE61B1917),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.14),
                    ),
                  ),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      _modeChip('条漫', MangaLayoutMode.strip),
                      _modeChip('单页', MangaLayoutMode.single),
                      _modeChip('双页', MangaLayoutMode.doubleSpread),
                      if (_layout != MangaLayoutMode.strip) ...[
                        Container(
                          width: 1,
                          height: 16,
                          color: Colors.white24,
                        ),
                        InkWell(
                          borderRadius: BorderRadius.circular(99),
                          onTap: () {
                            setState(() => _rtl = !_rtl);
                            _savePrefs();
                          },
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            child: Text(
                              _rtl ? '日漫右开' : '左开翻页',
                              style: const TextStyle(
                                color: Color(0xFFD68A65),
                                fontSize: 12,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ),
                        ),
                        if (_layout == MangaLayoutMode.doubleSpread)
                          InkWell(
                            borderRadius: BorderRadius.circular(99),
                            onTap: () {
                              setState(() {
                                _coverOffset = !_coverOffset;
                                _pageIdx = 0;
                                _rebuildController();
                              });
                              _savePrefs();
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 4,
                              ),
                              child: Text(
                                _coverOffset ? '封面单页:开' : '封面单页:关',
                                style: const TextStyle(
                                  color: Colors.white70,
                                  fontSize: 12,
                                ),
                              ),
                            ),
                          ),
                        Text(
                          '${safeIdx + 1}/${spreads.length}',
                          style: const TextStyle(
                            color: Colors.white70,
                            fontSize: 11.5,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _modeChip(String label, MangaLayoutMode mode) {
    final active = _layout == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(99),
      onTap: () {
        setState(() {
          _layout = mode;
          _pageIdx = 0;
          _rebuildController();
        });
        _savePrefs();
        _precacheAhead(0);
      },
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(
          color: active ? const Color(0xFFD68A65) : Colors.transparent,
          borderRadius: BorderRadius.circular(99),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 12,
            fontWeight: active ? FontWeight.w700 : FontWeight.w500,
            color: active ? const Color(0xFF1A1410) : Colors.white70,
          ),
        ),
      ),
    );
  }

  Widget _buildStripView(List<String> urls) {
    final width = MediaQuery.sizeOf(context).width;
    final maxW = width >= 900 ? 880.0 : width;

    return GestureDetector(
      onTap: widget.onToggleHud,
      child: ListView.builder(
        cacheExtent: 2600,
        padding: EdgeInsets.only(
          top: MediaQuery.paddingOf(context).top + 6,
          bottom: 48,
        ),
        itemCount: urls.length + 1,
        itemBuilder: (ctx, idx) {
          if (idx == urls.length) {
            return Center(
              child: ConstrainedBox(
                constraints: BoxConstraints(maxWidth: maxW),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 28, 16, 36),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      OutlinedButton(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.white,
                          side: const BorderSide(color: Colors.white24),
                        ),
                        onPressed: widget.onPrevChapter,
                        child: const Text('← 上一话'),
                      ),
                      Text(
                        '${widget.chapterIndex + 1} / ${widget.totalChapters}',
                        style: const TextStyle(color: Colors.white54, fontSize: 12.5),
                      ),
                      FilledButton(
                        onPressed: widget.onNextChapter,
                        child: const Text('下一话 →'),
                      ),
                    ],
                  ),
                ),
              ),
            );
          }
          return Center(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxWidth: maxW),
              child: _buildNetworkMangaImage(urls[idx], fit: BoxFit.fitWidth),
            ),
          );
        },
      ),
    );
  }

  Widget _buildPagedView(List<List<String>> spreads, int safeIdx) {
    _pageCtrl ??= PageController(initialPage: safeIdx);
    return Stack(
      fit: StackFit.expand,
      children: [
        PageView.builder(
          controller: _pageCtrl,
          reverse: _rtl,
          itemCount: spreads.length,
          onPageChanged: (i) {
            setState(() => _pageIdx = i);
            _precacheAhead(i);
            DisplayRateService.instance.notifyUserInteraction();
          },
          itemBuilder: (ctx, i) {
            final slice = spreads[i];
            final ordered = _rtl && slice.length > 1
                ? slice.reversed.toList()
                : slice;
            return InteractiveViewer(
              minScale: 1.0,
              maxScale: 3.5,
              child: Center(
                child: ordered.length == 1
                    ? _buildNetworkMangaImage(ordered[0], fit: BoxFit.contain)
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: ordered
                            .map((u) => Expanded(
                                  child: _buildNetworkMangaImage(
                                    u,
                                    fit: BoxFit.contain,
                                  ),
                                ))
                            .toList(),
                      ),
              ),
            );
          },
        ),
        // Left / center / right tap zones
        Positioned.fill(
          child: Row(
            children: [
              Expanded(
                flex: 3,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _goPage(
                    _rtl ? safeIdx + 1 : safeIdx - 1,
                    spreads.length,
                  ),
                ),
              ),
              Expanded(
                flex: 4,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: widget.onToggleHud,
                ),
              ),
              Expanded(
                flex: 3,
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: () => _goPage(
                    _rtl ? safeIdx - 1 : safeIdx + 1,
                    spreads.length,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}
