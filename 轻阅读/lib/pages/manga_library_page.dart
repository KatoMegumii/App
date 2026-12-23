import 'dart:async';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import '../widgets/book_cover.dart';
import 'reader_page.dart';

/// 专属漫画库画廊（自动聚合书架中的漫画 + NAS 本地仓库 /vol4/1000/阅读 中的全部漫画）
class MangaLibraryPage extends StatefulWidget {
  final AppState appState;
  final VoidCallback? onOpenSearch;
  final VoidCallback? onOpenWarehouse;

  const MangaLibraryPage({
    super.key,
    required this.appState,
    this.onOpenSearch,
    this.onOpenWarehouse,
  });

  @override
  State<MangaLibraryPage> createState() => _MangaLibraryPageState();
}

class _MangaLibraryPageState extends State<MangaLibraryPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.appState.refreshNasWarehouseRecursive());
  }

  Future<void> _openBook(BookItem book) async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(appState: widget.appState, book: book),
      ),
    );
  }

  Future<void> _openNasManga(NasLibraryItem item) async {
    try {
      final book = await widget.appState.openNasWarehouseItem(
        item.path,
        addToShelf: true,
      );
      if (!mounted) return;
      await _openBook(book);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开漫画失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 1200
        ? 6
        : (width >= 900 ? 5 : (width >= 640 ? 4 : 3));

    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final shelfManga = widget.appState.bookshelf
            .where((b) => b.isManga)
            .toList()
          ..sort((a, b) => b.durChapterTime.compareTo(a.durChapterTime));
        final shelfUrls = shelfManga.map((e) => e.bookUrl).toSet();
        final nasManga = widget.appState.nasAllItems
            .where((it) => it.isManga && !shelfUrls.contains(it.bookUrl))
            .toList();

        return Scaffold(
          appBar: AppBar(
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('漫画库'),
                Text(
                  '支持条漫无缝瀑布流 · 日漫单/双页翻页',
                  style: TextStyle(fontSize: 11.5, color: p.ink3, fontWeight: FontWeight.w400),
                ),
              ],
            ),
            actions: [
              if (widget.onOpenSearch != null)
                IconButton(
                  icon: const Icon(Icons.search_rounded),
                  tooltip: '搜索漫源或本地漫画',
                  onPressed: widget.onOpenSearch,
                ),
              IconButton(
                icon: const Icon(Icons.refresh_rounded),
                tooltip: '刷新漫画库',
                onPressed: () async {
                  await Future.wait([
                    widget.appState.refreshAll(),
                    widget.appState.refreshNasWarehouseRecursive(),
                  ]);
                },
              ),
            ],
          ),
          body: RefreshIndicator(
            onRefresh: () async {
              await Future.wait([
                widget.appState.refreshAll(),
                widget.appState.refreshNasWarehouseRecursive(),
              ]);
            },
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 40),
              children: [
                Text(
                  '正在追看的漫画 (${shelfManga.length})',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                ),
                const SizedBox(height: 12),
                if (shelfManga.isEmpty)
                  Container(
                    padding: const EdgeInsets.symmetric(vertical: 32, horizontal: 20),
                    decoration: BoxDecoration(
                      color: p.surface,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.border),
                    ),
                    child: Column(
                      children: [
                        Icon(Icons.collections_bookmark_outlined, size: 36, color: p.ink3),
                        const SizedBox(height: 10),
                        Text('书架中暂无漫画', style: TextStyle(fontWeight: FontWeight.w600, color: p.ink)),
                        const SizedBox(height: 4),
                        Text(
                          '把 CBZ / ZIP / 漫画图片文件夹放进 NAS /vol4/1000/阅读，或点右上角搜索在线漫源。',
                          textAlign: TextAlign.center,
                          style: TextStyle(fontSize: 12.5, color: p.ink3),
                        ),
                      ],
                    ),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 18,
                      childAspectRatio: 0.56,
                    ),
                    itemCount: shelfManga.length,
                    itemBuilder: (_, i) {
                      final b = shelfManga[i];
                      return GestureDetector(
                        onTap: () => _openBook(b),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (_, box) => BookCover(
                                  imageUrl: widget.appState.resolveCover(b.coverUrl),
                                  title: b.name,
                                  author: b.author,
                                  width: box.maxWidth,
                                  height: box.maxHeight,
                                  badgeText: b.formatBadge,
                                  badgeColor: p.accent,
                                  progress: b.readProgressRatio,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              b.name,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink),
                            ),
                            Text(
                              b.durChapterTitle.isNotEmpty ? b.durChapterTitle : '未开始',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: p.ink3),
                            ),
                          ],
                        ),
                      );
                    },
                  ),

                const SizedBox(height: 26),
                Row(
                  children: [
                    Text(
                      'NAS 本地仓库中的漫画 (${nasManga.length})',
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: p.ink),
                    ),
                    const Spacer(),
                    if (widget.onOpenWarehouse != null)
                      TextButton(
                        onPressed: widget.onOpenWarehouse,
                        child: const Text('管理仓库'),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                if (nasManga.isEmpty)
                  Text(
                    '暂无未入架的本地漫画（支持 .cbz / .zip 与图片目录）',
                    style: TextStyle(fontSize: 12.5, color: p.ink3),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: cols,
                      crossAxisSpacing: 14,
                      mainAxisSpacing: 18,
                      childAspectRatio: 0.56,
                    ),
                    itemCount: nasManga.length,
                    itemBuilder: (_, i) {
                      final it = nasManga[i];
                      return GestureDetector(
                        onTap: () => _openNasManga(it),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: LayoutBuilder(
                                builder: (_, box) => BookCover(
                                  imageUrl: it.coverUrl.isNotEmpty
                                      ? widget.appState.resolveCover(it.coverUrl)
                                      : '',
                                  title: it.displayTitle,
                                  author: it.author,
                                  width: box.maxWidth,
                                  height: box.maxHeight,
                                  badgeText: it.formatBadge,
                                  badgeColor: p.accent,
                                ),
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              it.displayTitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink),
                            ),
                            Text(
                              it.path,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 11, color: p.ink3),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
              ],
            ),
          ),
        );
      },
    );
  }
}
