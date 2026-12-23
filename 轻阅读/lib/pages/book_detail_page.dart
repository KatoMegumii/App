import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/cover_cache_service.dart';
import '../state/app_state.dart';
import '../widgets/archive_to_nas_sheet.dart';
import '../widgets/book_cover.dart';
import 'reader_page.dart';

class BookDetailPage extends StatefulWidget {
  final AppState appState;
  final BookItem book;
  final List<BookItem>? alternateSources;

  const BookDetailPage({
    super.key,
    required this.appState,
    required this.book,
    this.alternateSources,
  });

  @override
  State<BookDetailPage> createState() => _BookDetailPageState();
}

class _BookDetailPageState extends State<BookDetailPage> {
  late BookItem _book;
  List<ChapterItem> _chapters = [];
  bool _loadingInfo = false;
  bool _loadingChapters = false;
  bool _shelfBusy = false;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _loadDetails();
  }

  Future<void> _loadDetails() async {
    final p = widget.appState.server;
    if (!p.isValid) return;

    setState(() {
      _loadingInfo = true;
      _loadingChapters = true;
    });

    final coverPool = <String>[
      if (_book.coverUrl.trim().isNotEmpty) _book.coverUrl.trim(),
      ...?widget.alternateSources
          ?.map((e) => e.coverUrl.trim())
          .where((u) => u.isNotEmpty),
    ];

    try {
      if (!widget.appState.isInBookshelf(_book.bookUrl)) {
        final detail = await widget.appState.api.getBookInfo(
          baseUrl: p.baseUrl,
          accessToken: p.accessToken,
          book: _book,
        );
        if (detail.coverUrl.trim().isNotEmpty) {
          coverPool.add(detail.coverUrl.trim());
        }
        if (mounted) {
          // Keep current cover if detail returned empty; HD picker below will upgrade to sharpest.
          final mergedCover = detail.coverUrl.trim().isNotEmpty
              ? detail.coverUrl
              : _book.coverUrl;
          setState(() => _book = detail.copyWith(coverUrl: mergedCover));
        }
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingInfo = false);
    }

    // Automatically select the highest-resolution cover across all available sources.
    if (coverPool.length > 1) {
      CoverCacheService.instance
          .pickClearestCover(
        coverPool,
        resolveUrl: widget.appState.resolveCover,
        maxCandidates: 10,
      )
          .then((best) {
        if (!mounted || best == null) return;
        if (best.rawUrl.isNotEmpty && best.rawUrl != _book.coverUrl) {
          setState(() => _book = _book.copyWith(coverUrl: best.rawUrl));
        }
      });
    } else if (_book.coverUrl.trim().isNotEmpty) {
      final upgraded = CoverCacheService.upgradeToHdUrl(_book.coverUrl);
      if (upgraded != _book.coverUrl && mounted) {
        setState(() => _book = _book.copyWith(coverUrl: upgraded));
      }
    }

    try {
      final list = await widget.appState.api.getChapterList(
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
        bookSourceUrl: _book.origin,
        url: _book.bookUrl,
        bookName: _book.name,
        useReplaceRule: _book.useReplaceRule,
      );
      if (mounted) {
        setState(() => _chapters = list);
      }
    } catch (_) {
    } finally {
      if (mounted) setState(() => _loadingChapters = false);
    }
  }

  Future<void> _toggleBookshelf() async {
    setState(() => _shelfBusy = true);
    try {
      final inShelf = widget.appState.isInBookshelf(_book.bookUrl);
      if (inShelf) {
        await widget.appState.removeBookFromShelf(_book);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已移出书架')),
          );
        }
      } else {
        await widget.appState.addBookToShelf(_book);
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('已加入 NAS 书架')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _shelfBusy = false);
    }
  }

  void _showAlternateSources() {
    final candidates = widget.alternateSources ?? [];
    if (candidates.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('可在阅读界面中点击右上角进行全源换源')),
      );
      return;
    }
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
          itemCount: candidates.length,
          separatorBuilder: (_, __) => const Divider(height: 1),
          itemBuilder: (_, idx) {
            final item = candidates[idx];
            final selected = item.bookUrl == _book.bookUrl;
            return ListTile(
              title: Text(
                item.originName.isEmpty ? item.origin : item.originName,
                style: TextStyle(
                  fontWeight: selected ? FontWeight.bold : FontWeight.normal,
                ),
              ),
              subtitle: Text(
                item.latestChapterTitle.isEmpty
                    ? item.bookUrl
                    : item.latestChapterTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
              trailing: selected ? const Icon(Icons.check_rounded) : null,
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _book = item;
                  _chapters = [];
                });
                _loadDetails();
              },
            );
          },
        );
      },
    );
  }

  void _openReader({int? chapterIndex}) {
    final targetBook = chapterIndex != null
        ? _book.copyWith(durChapterIndex: chapterIndex, durChapterPos: 0.0)
        : _book;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(
          appState: widget.appState,
          book: targetBook,
          initialChapters: _chapters.isNotEmpty ? _chapters : null,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final inShelf = widget.appState.isInBookshelf(_book.bookUrl);

    return Scaffold(
      appBar: AppBar(
        title: const Text('书籍详情'),
        actions: [
          if ((widget.alternateSources?.length ?? 0) > 1)
            TextButton.icon(
              onPressed: _showAlternateSources,
              icon: const Icon(Icons.swap_horiz_rounded, size: 18),
              label: Text('换源(${widget.alternateSources!.length})'),
            ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
        children: [
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(22),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookCover(
                    imageUrl: widget.appState.resolveCover(_book.coverUrl),
                    title: _book.name,
                    author: _book.author,
                    width: 96,
                    height: 132,
                    borderRadius: 14,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _book.name,
                          style: Theme.of(context)
                              .textTheme
                              .titleLarge
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          _book.author.isEmpty ? '未知作者' : _book.author,
                          style: TextStyle(color: cs.primary),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_book.originName.isNotEmpty)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  _book.originName,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            if (_book.kind.isNotEmpty)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  _book.kind,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                            if (_book.wordCount.isNotEmpty)
                              Chip(
                                visualDensity: VisualDensity.compact,
                                label: Text(
                                  _book.wordCount,
                                  style: const TextStyle(fontSize: 11),
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Text(
                        '简介',
                        style: TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      if (_loadingInfo) ...[
                        const SizedBox(width: 10),
                        const SizedBox(
                          width: 14,
                          height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                      ],
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    _book.intro.trim().isEmpty
                        ? '暂无简介'
                        : _book.intro.trim(),
                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                          height: 1.55,
                        ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        '目录 (${_chapters.length} 章)',
                        style: const TextStyle(
                          fontWeight: FontWeight.bold,
                          fontSize: 15,
                        ),
                      ),
                      if (_loadingChapters)
                        const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  if (_chapters.isEmpty && !_loadingChapters)
                    Text(
                      '暂无目录信息',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    )
                  else
                    ..._chapters.take(20).map((ch) {
                      return ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          ch.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        onTap: () => _openReader(chapterIndex: ch.index),
                      );
                    }),
                  if (_chapters.length > 20)
                    Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        '共 ${_chapters.length} 章，进入阅读界面可查看完整目录',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Row(
            children: [
              Expanded(
                child: FilledButton.tonalIcon(
                  onPressed: _shelfBusy ? null : _toggleBookshelf,
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: Icon(
                    inShelf
                        ? Icons.bookmark_remove_outlined
                        : Icons.bookmark_add_outlined,
                  ),
                  label: Text(inShelf ? '移出书架' : '加入书架'),
                ),
              ),
              if (inShelf && !_book.isLocal) ...[
                const SizedBox(width: 10),
                OutlinedButton.icon(
                  onPressed: () async {
                    final archived = await showArchiveToNasSheet(
                      context: context,
                      appState: widget.appState,
                      book: _book,
                    );
                    if (archived != null && mounted) {
                      setState(() => _book = archived);
                      _openReader();
                    }
                  },
                  style: OutlinedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 14,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.inventory_2_outlined, size: 18),
                  label: const Text('归档存NAS'),
                ),
              ],
              const SizedBox(width: 10),
              Expanded(
                flex: 2,
                child: FilledButton.icon(
                  onPressed: () => _openReader(),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                  icon: const Icon(Icons.menu_book_rounded),
                  label: Text(
                    _book.durChapterIndex > 0 ? '继续阅读' : '开始阅读',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
