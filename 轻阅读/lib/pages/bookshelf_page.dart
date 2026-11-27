import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/book_cover.dart';
import 'book_detail_page.dart';
import 'reader_page.dart';
import 'search_page.dart';

class BookshelfPage extends StatefulWidget {
  final AppState appState;

  const BookshelfPage({super.key, required this.appState});

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  String _selectedGroup = '全部';

  List<BookItem> _filteredBooks() {
    final all = widget.appState.bookshelf;
    if (_selectedGroup == '全部') return all;
    if (_selectedGroup == '未读') {
      return all.where((b) => b.unreadCount > 0 || b.durChapterIndex == 0).toList();
    }
    return all.where((b) => b.bookgroup == _selectedGroup).toList();
  }

  void _openReader(BookItem book) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ReaderPage(appState: widget.appState, book: book),
      ),
    );
  }

  void _openDetail(BookItem book) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => BookDetailPage(appState: widget.appState, book: book),
      ),
    );
  }

  void _showBookActions(BookItem book) {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: BookCover(
                  imageUrl: widget.appState.resolveCover(book.coverUrl),
                  title: book.name,
                  author: book.author,
                  width: 44,
                  height: 60,
                  borderRadius: 8,
                ),
                title: Text(
                  book.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text(
                  '${book.author.isEmpty ? "未知作者" : book.author} · ${book.originName}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.menu_book_rounded),
                title: const Text('继续阅读'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openReader(book);
                },
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('书籍详情与换源'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openDetail(book);
                },
              ),
              ListTile(
                leading: const Icon(Icons.refresh_rounded),
                title: const Text('刷新书籍目录'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final p = widget.appState.activeProfile;
                  if (p == null) return;
                  try {
                    await widget.appState.api.refreshBook(
                      baseUrl: p.baseUrl,
                      accessToken: p.accessToken,
                      bookUrl: book.bookUrl,
                    );
                    await widget.appState.refreshAll();
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已刷新《${book.name}》')),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('刷新失败: $e')),
                      );
                    }
                  }
                },
              ),
              ListTile(
                leading: Icon(
                  Icons.delete_outline_rounded,
                  color: Theme.of(context).colorScheme.error,
                ),
                title: Text(
                  '移出书架',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
                onTap: () async {
                  Navigator.pop(ctx);
                  try {
                    await widget.appState.removeBookFromShelf(book);
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('已移出《${book.name}》')),
                      );
                    }
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text('移出失败: $e')),
                      );
                    }
                  }
                },
              ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final state = widget.appState;
    final groupNames = <String>[
      '全部',
      '未读',
      ...state.groups.map((g) => g.name).where((n) => n != '全部'),
    ];
    if (!groupNames.contains(_selectedGroup)) {
      _selectedGroup = '全部';
    }
    final books = _filteredBooks();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('书架', style: TextStyle(fontWeight: FontWeight.bold)),
            if (state.activeProfile != null)
              Text(
                '${state.activeProfile!.label} · ${state.bookshelf.length} 本',
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '搜索书籍',
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SearchPage(appState: state),
                ),
              );
            },
          ),
          IconButton(
            tooltip: state.isGridView ? '切换为列表视图' : '切换为封面网格',
            icon: Icon(
              state.isGridView
                  ? Icons.view_list_rounded
                  : Icons.grid_view_rounded,
            ),
            onPressed: state.toggleGridView,
          ),
          IconButton(
            tooltip: '同步书架',
            icon: const Icon(Icons.sync_rounded),
            onPressed: state.refreshAll,
          ),
        ],
      ),
      body: Column(
        children: [
          SizedBox(
            height: 48,
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              scrollDirection: Axis.horizontal,
              itemCount: groupNames.length,
              separatorBuilder: (_, __) => const SizedBox(width: 8),
              itemBuilder: (_, index) {
                final g = groupNames[index];
                return FilterChip(
                  label: Text(g),
                  selected: _selectedGroup == g,
                  onSelected: (_) {
                    setState(() {
                      _selectedGroup = g;
                    });
                  },
                );
              },
            ),
          ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: state.refreshAll,
              child: _buildBody(books),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildBody(List<BookItem> books) {
    final cs = Theme.of(context).colorScheme;
    final state = widget.appState;

    if (state.loadingBookshelf && state.bookshelf.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }

    if (state.bookshelfError != null && state.bookshelf.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(24),
        children: [
          const SizedBox(height: 60),
          Icon(Icons.cloud_off_rounded, size: 56, color: cs.error),
          const SizedBox(height: 16),
          Text(
            '无法连接 NAS 书架',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            state.bookshelfError!,
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant, fontSize: 13),
          ),
          const SizedBox(height: 20),
          Center(
            child: FilledButton.tonalIcon(
              onPressed: state.refreshAll,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('重试连接'),
            ),
          ),
        ],
      );
    }

    if (books.isEmpty) {
      return ListView(
        padding: const EdgeInsets.all(32),
        children: [
          const SizedBox(height: 80),
          Icon(
            Icons.auto_stories_outlined,
            size: 64,
            color: cs.outline,
          ),
          const SizedBox(height: 16),
          Text(
            '当前分组还没有书',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '点击右上角搜索图标搜书，或去「发现」逛逛',
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      );
    }

    if (state.isGridView) {
      return GridView.builder(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 136,
          mainAxisSpacing: 16,
          crossAxisSpacing: 14,
          childAspectRatio: 0.56,
        ),
        itemCount: books.length,
        itemBuilder: (_, index) {
          final book = books[index];
          return _GridBookCard(
            book: book,
            coverUrl: state.resolveCover(book.coverUrl),
            onTap: () => _openReader(book),
            onLongPress: () => _showBookActions(book),
          );
        },
      );
    }

    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
      itemCount: books.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (_, index) {
        final book = books[index];
        return _ListBookCard(
          book: book,
          coverUrl: state.resolveCover(book.coverUrl),
          onTap: () => _openReader(book),
          onLongPress: () => _showBookActions(book),
        );
      },
    );
  }
}

class _GridBookCard extends StatelessWidget {
  final BookItem book;
  final String coverUrl;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _GridBookCard({
    required this.book,
    required this.coverUrl,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unread = book.unreadCount;

    return InkWell(
      onTap: onTap,
      onLongPress: onLongPress,
      borderRadius: BorderRadius.circular(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Stack(
              fit: StackFit.expand,
              children: [
                LayoutBuilder(
                  builder: (_, constraints) {
                    return BookCover(
                      imageUrl: coverUrl,
                      title: book.name,
                      author: book.author,
                      width: constraints.maxWidth,
                      height: constraints.maxHeight,
                      borderRadius: 14,
                    );
                  },
                ),
                if (unread > 0)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 7,
                        vertical: 2,
                      ),
                      decoration: BoxDecoration(
                        color: cs.primary,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Text(
                        unread > 99 ? '99+' : '$unread',
                        style: TextStyle(
                          color: cs.onPrimary,
                          fontSize: 10,
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 8),
          Text(
            book.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                  height: 1.2,
                ),
          ),
          const SizedBox(height: 2),
          Text(
            book.durChapterTitle.isNotEmpty
                ? book.durChapterTitle
                : (book.author.isNotEmpty ? book.author : '未开始阅读'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
          ),
        ],
      ),
    );
  }
}

class _ListBookCard extends StatelessWidget {
  final BookItem book;
  final String coverUrl;
  final VoidCallback onTap;
  final VoidCallback onLongPress;

  const _ListBookCard({
    required this.book,
    required this.coverUrl,
    required this.onTap,
    required this.onLongPress,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unread = book.unreadCount;

    return Card(
      elevation: 0,
      color: cs.surfaceContainerLow,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        borderRadius: BorderRadius.circular(18),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              BookCover(
                imageUrl: coverUrl,
                title: book.name,
                author: book.author,
                width: 64,
                height: 88,
                borderRadius: 12,
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            book.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        if (unread > 0)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: cs.primaryContainer,
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text(
                              unread > 99 ? '99+' : '$unread',
                              style: TextStyle(
                                color: cs.onPrimaryContainer,
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      book.author.isEmpty ? book.originName : '${book.author} · ${book.originName}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '读至: ${book.durChapterTitle.isEmpty ? "尚未开始" : book.durChapterTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                    if (book.latestChapterTitle.isNotEmpty) ...[
                      const SizedBox(height: 2),
                      Text(
                        '最新: ${book.latestChapterTitle}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
