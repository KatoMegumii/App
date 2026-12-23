import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/offline_cache_service.dart';
import '../state/app_state.dart';
import '../widgets/book_cover.dart';
import 'book_detail_page.dart';
import 'edit_book_info_page.dart';
import 'reader_page.dart';
import 'search_page.dart';

class BookshelfPage extends StatefulWidget {
  final AppState appState;

  const BookshelfPage({super.key, required this.appState});

  @override
  State<BookshelfPage> createState() => _BookshelfPageState();
}

class _BookshelfPageState extends State<BookshelfPage> {
  String? _selectedGroup;
  bool _uploadingBook = false;

  List<BookItem> _filteredBooks() {
    final all = widget.appState.sortedBooks(widget.appState.bookshelf);
    if (_selectedGroup == null || _selectedGroup!.isEmpty) return all;
    return all.where((b) => b.bookgroup == _selectedGroup).toList();
  }

  void _showBookshelfDisplaySheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: widget.appState,
          builder: (_, __) {
            final state = widget.appState;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '书架布局与排序',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 14),
                    const Text('展示方式', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<bool>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(value: true, label: Text('封面网格')),
                          ButtonSegment(value: false, label: Text('详细列表')),
                        ],
                        selected: {state.isGridView},
                        onSelectionChanged: (v) => state.setGridView(v.first),
                      ),
                    ),
                    if (state.isGridView) ...[
                      const SizedBox(height: 14),
                      const Text('网格列数', style: TextStyle(fontWeight: FontWeight.w600)),
                      const SizedBox(height: 8),
                      SizedBox(
                        width: double.infinity,
                        child: SegmentedButton<int>(
                          showSelectedIcon: false,
                          segments: const [
                            ButtonSegment(value: 2, label: Text('2 列')),
                            ButtonSegment(value: 3, label: Text('3 列')),
                            ButtonSegment(value: 4, label: Text('4 列')),
                          ],
                          selected: {state.gridColumns},
                          onSelectionChanged: (v) =>
                              state.setGridColumns(v.first),
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    const Text('排序方式', style: TextStyle(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 8),
                    SizedBox(
                      width: double.infinity,
                      child: SegmentedButton<BookshelfSortMode>(
                        showSelectedIcon: false,
                        segments: const [
                          ButtonSegment(
                            value: BookshelfSortMode.recentRead,
                            label: Text('最近阅读'),
                          ),
                          ButtonSegment(
                            value: BookshelfSortMode.recentUpdate,
                            label: Text('最近更新'),
                          ),
                          ButtonSegment(
                            value: BookshelfSortMode.bookName,
                            label: Text('书名'),
                          ),
                        ],
                        selected: {state.sortMode},
                        onSelectionChanged: (v) => state.setSortMode(v.first),
                      ),
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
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

  void _openEditInfo(BookItem book) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => EditBookInfoPage(appState: widget.appState, book: book),
      ),
    );
  }

  Future<void> _showExportBookDialog(BookItem book) async {
    final cachedCount =
        await widget.appState.offlineCache.cachedChapterCount(book.bookUrl);
    if (!mounted) return;
    if (cachedCount == 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('本书还没有本地缓存章节，请先打开阅读器点击顶部「离线缓存」下载章节'),
        ),
      );
      return;
    }

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '导出《${book.name}》（已缓存 $cachedCount 章）',
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'MOBI 可通过数据线直接拷入 Kindle Oasis 2 的 documents 文件夹即看（含封面/书名/作者/目录）；EPUB 适合 Apple Books 等阅读器',
                  style: TextStyle(
                    fontSize: 12,
                    color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: [
                    FilledButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _runExport(book, format: 'mobi');
                      },
                      icon: const Icon(Icons.tablet_android_rounded),
                      label: const Text('导出 MOBI (Kindle)'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _runExport(book, format: 'epub');
                      },
                      icon: const Icon(Icons.book_outlined),
                      label: const Text('导出 EPUB'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        Navigator.pop(ctx);
                        await _runExport(book, format: 'txt');
                      },
                      icon: const Icon(Icons.description_outlined),
                      label: const Text('导出 TXT'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _runExport(BookItem book, {required String format}) async {
    try {
      final hint = format == 'mobi'
          ? '正在打包 Kindle MOBI（含封面与可点击目录）...'
          : (format == 'epub' ? '正在打包 EPUB（含封面与目录）...' : '正在生成 TXT...');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hint)));
      final res = format == 'mobi'
          ? await widget.appState.exporter.exportMobi(
              book: book,
              resolvedCoverUrl: widget.appState.resolveCover(book.coverUrl),
            )
          : (format == 'epub'
              ? await widget.appState.exporter.exportEpub(
                  book: book,
                  resolvedCoverUrl: widget.appState.resolveCover(book.coverUrl),
                  baseUrl: widget.appState.server.baseUrl,
                )
              : await widget.appState.exporter.exportTxt(book: book));
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '保存导出的电子书',
        fileName: res.fileName,
        bytes: res.bytes,
      );
      if (savedPath != null &&
          savedPath.isNotEmpty &&
          (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
        await File(savedPath).writeAsBytes(res.bytes, flush: true);
      }
      if (!mounted) return;
      if (savedPath != null && savedPath.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('已导出 ${res.fileName}（共 ${res.exportedChapters} 章）'),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败: $e')),
        );
      }
    }
  }

  Future<void> _uploadLocalBook() async {
    final s = widget.appState.server;
    if (!s.isValid) return;

    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['txt', 'epub'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('无法读取文件内容')),
          );
        }
        return;
      }

      setState(() => _uploadingBook = true);
      final data = await widget.appState.api.uploadLocalBook(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        fileName: file.name,
        bytes: bytes,
      );
      await widget.appState.refreshAll();

      final chaptersCount =
          (data['chapters'] is List) ? (data['chapters'] as List).length : 0;
      BookItem? uploadedBook;
      if (data['books'] is Map<String, dynamic>) {
        final rawBook = BookItem.fromJson(data['books'] as Map<String, dynamic>);
        uploadedBook = widget.appState.bookshelf.firstWhere(
          (b) => b.bookUrl == rawBook.bookUrl,
          orElse: () => rawBook,
        );
      }

      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            chaptersCount > 0
                ? '上传成功！NAS 后端已自动分章（共 $chaptersCount 章）'
                : '上传成功！已添加到书架',
          ),
        ),
      );
      if (uploadedBook != null) {
        _openEditInfo(uploadedBook);
      }
    } catch (e) {
      if (mounted) {
        final msg = e.toString().contains('NOT_ALLOW') ||
                e.toString().contains('不允许')
            ? '上传失败：请在 NAS 后端管理后台给当前账号开启「允许上传本地书籍」权限'
            : '上传失败: $e';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg)),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingBook = false);
    }
  }

  void _showGroupManager() {
    final ctrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: widget.appState,
          builder: (_, __) {
            final groups = widget.appState.groups;
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text(
                      '书架分组管理',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: ctrl,
                            decoration: const InputDecoration(
                              hintText: '输入新分组名称',
                              isDense: true,
                              border: OutlineInputBorder(),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final name = ctrl.text.trim();
                            if (name.isEmpty) return;
                            try {
                              await widget.appState.api.addGroup(
                                baseUrl: widget.appState.server.baseUrl,
                                accessToken: widget.appState.server.accessToken,
                                name: name,
                              );
                              ctrl.clear();
                              await widget.appState.refreshAll();
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(content: Text('新建分组失败: $e')),
                                );
                              }
                            }
                          },
                          child: const Text('新建'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (groups.isEmpty)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text('暂无自定义分组'),
                      )
                    else
                      ...groups.map((g) {
                        return ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.folder_outlined),
                          title: Text(g.name),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: Theme.of(ctx).colorScheme.error,
                            ),
                            onPressed: () async {
                              try {
                                await widget.appState.api.deleteGroup(
                                  baseUrl: widget.appState.server.baseUrl,
                                  accessToken:
                                      widget.appState.server.accessToken,
                                  name: g.name,
                                );
                                await widget.appState.refreshAll();
                              } catch (e) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('删除分组失败: $e')),
                                  );
                                }
                              }
                            },
                          ),
                        );
                      }),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showMoveGroupDialog(BookItem book) {
    final groups = ['全部', ...widget.appState.groups.map((g) => g.name)];
    showDialog(
      context: context,
      builder: (ctx) {
        return SimpleDialog(
          title: Text('设置《${book.name}》分组'),
          children: groups.map((g) {
            final selected =
                (g == '全部' && book.bookgroup.isEmpty) || book.bookgroup == g;
            return SimpleDialogOption(
              onPressed: () async {
                Navigator.pop(ctx);
                try {
                  await widget.appState.api.setBookGroup(
                    baseUrl: widget.appState.server.baseUrl,
                    accessToken: widget.appState.server.accessToken,
                    bookUrl: book.bookUrl,
                    groupName: g,
                  );
                  await widget.appState.refreshAll();
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('移动分组失败: $e')),
                    );
                  }
                }
              },
              child: Row(
                children: [
                  Expanded(child: Text(g == '全部' ? '移出分组（默认）' : g)),
                  if (selected) const Icon(Icons.check_rounded, size: 18),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Future<void> _confirmRemoveBook(BookItem book) async {
    final localBytes =
        await widget.appState.offlineCache.getBookCacheSizeBytes(book.bookUrl);
    if (!mounted) return;
    final sizeLabel = OfflineCacheService.formatBytes(localBytes);
    final isLocalBook = book.origin == 'loc_book';

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移出书架并清理空间'),
        content: Text(
          '确定要将《${book.name}》移出书架吗？\n\n'
          '• 客户端：同步清理本书离线缓存与插图（$sizeLabel）及本地封面\n'
          '• NAS 端：同步清理书籍缓存、书签、提取的插图'
          '${isLocalBook ? "及上传的原始电子书文件" : ""}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认移出'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.appState.removeBookFromShelf(book);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已移出《${book.name}》并清理双端缓存空间')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('移出失败: $e')),
        );
      }
    }
  }

  Future<void> _refreshSingleBook(BookItem book) async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      await widget.appState.api.refreshBook(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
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
  }

  Future<void> _showDesktopBookContextMenu(
    BookItem book,
    Offset globalPosition,
  ) async {
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox?;
    if (overlay == null) {
      _showBookActions(book);
      return;
    }
    final isPinned = widget.appState.isPinned(book.bookUrl);
    final cs = Theme.of(context).colorScheme;
    final selected = await showMenu<String>(
      context: context,
      position: RelativeRect.fromRect(
        Rect.fromLTWH(globalPosition.dx, globalPosition.dy, 1, 1),
        Offset.zero & overlay.size,
      ),
      items: [
        const PopupMenuItem(
          value: 'read',
          child: Row(
            children: [
              Icon(Icons.menu_book_rounded, size: 18),
              SizedBox(width: 10),
              Text('继续阅读'),
            ],
          ),
        ),
        PopupMenuItem(
          value: 'pin',
          child: Row(
            children: [
              Icon(
                isPinned ? Icons.push_pin_rounded : Icons.push_pin_outlined,
                size: 18,
              ),
              const SizedBox(width: 10),
              Text(isPinned ? '取消置顶' : '置顶书籍'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'edit',
          child: Row(
            children: [
              Icon(Icons.edit_note_rounded, size: 18),
              SizedBox(width: 10),
              Text('编辑书名/作者与封面'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'export',
          child: Row(
            children: [
              Icon(Icons.ios_share_rounded, size: 18),
              SizedBox(width: 10),
              Text('导出本地缓存 (MOBI / EPUB / TXT)'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'detail',
          child: Row(
            children: [
              Icon(Icons.info_outline_rounded, size: 18),
              SizedBox(width: 10),
              Text('书籍详情与换源'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'group',
          child: Row(
            children: [
              Icon(Icons.drive_file_move_outlined, size: 18),
              SizedBox(width: 10),
              Text('修改书籍分组'),
            ],
          ),
        ),
        const PopupMenuItem(
          value: 'refresh',
          child: Row(
            children: [
              Icon(Icons.refresh_rounded, size: 18),
              SizedBox(width: 10),
              Text('刷新书籍目录'),
            ],
          ),
        ),
        const PopupMenuDivider(),
        PopupMenuItem(
          value: 'delete',
          child: Row(
            children: [
              Icon(Icons.delete_outline_rounded, size: 18, color: cs.error),
              const SizedBox(width: 10),
              Text(
                '移出书架（清理双端空间）',
                style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
              ),
            ],
          ),
        ),
      ],
    );
    if (!mounted || selected == null) return;
    switch (selected) {
      case 'read':
        _openReader(book);
      case 'pin':
        await widget.appState.togglePinBook(book.bookUrl);
      case 'edit':
        _openEditInfo(book);
      case 'export':
        await _showExportBookDialog(book);
      case 'detail':
        _openDetail(book);
      case 'group':
        _showMoveGroupDialog(book);
      case 'refresh':
        await _refreshSingleBook(book);
      case 'delete':
        await _confirmRemoveBook(book);
    }
  }

  void _showBookActions(BookItem book) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return SafeArea(
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(ctx).size.height * 0.82,
            ),
            child: SingleChildScrollView(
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
                    trailing: FilledButton.tonalIcon(
                      style: FilledButton.styleFrom(
                        backgroundColor: cs.errorContainer,
                        foregroundColor: cs.onErrorContainer,
                        visualDensity: VisualDensity.compact,
                      ),
                      onPressed: () {
                        Navigator.pop(ctx);
                        _confirmRemoveBook(book);
                      },
                      icon: const Icon(Icons.delete_outline_rounded, size: 16),
                      label: const Text('移出书架'),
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
                    leading: Icon(
                      widget.appState.isPinned(book.bookUrl)
                          ? Icons.push_pin_rounded
                          : Icons.push_pin_outlined,
                    ),
                    title: Text(
                      widget.appState.isPinned(book.bookUrl) ? '取消置顶' : '置顶书籍',
                    ),
                    onTap: () async {
                      Navigator.pop(ctx);
                      await widget.appState.togglePinBook(book.bookUrl);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.edit_note_rounded),
                    title: const Text('编辑书名/作者与封面'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _openEditInfo(book);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.ios_share_rounded),
                    title: const Text('导出本地缓存 (MOBI / EPUB / TXT)'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showExportBookDialog(book);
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
                    leading: const Icon(Icons.drive_file_move_outlined),
                    title: const Text('修改书籍分组'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _showMoveGroupDialog(book);
                    },
                  ),
                  ListTile(
                    leading: const Icon(Icons.refresh_rounded),
                    title: const Text('刷新书籍目录'),
                    onTap: () {
                      Navigator.pop(ctx);
                      _refreshSingleBook(book);
                    },
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: Icon(
                      Icons.delete_outline_rounded,
                      color: cs.error,
                    ),
                    title: Text(
                      '移出书架（清理双端缓存与文件）',
                      style: TextStyle(
                        color: cs.error,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _confirmRemoveBook(book);
                    },
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final state = widget.appState;
    final customGroups =
        state.groups.map((g) => g.name).where((n) => n != '全部' && n != '未读').toList();
    if (_selectedGroup != null && !customGroups.contains(_selectedGroup)) {
      _selectedGroup = null;
    }
    final books = _filteredBooks();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('书架', style: TextStyle(fontWeight: FontWeight.bold)),
            Text(
              '共 ${state.bookshelf.length} 本',
              style: Theme.of(context).textTheme.labelSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '上传本地书籍 (.txt / .epub)',
            icon: _uploadingBook
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_rounded),
            onPressed: _uploadingBook ? null : _uploadLocalBook,
          ),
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
            tooltip: '书架布局与排序',
            icon: const Icon(Icons.tune_rounded),
            onPressed: _showBookshelfDisplaySheet,
          ),
          IconButton(
            tooltip: '分组管理',
            icon: const Icon(Icons.create_new_folder_outlined),
            onPressed: _showGroupManager,
          ),
        ],
      ),
      body: Column(
        children: [
          if (_uploadingBook) const LinearProgressIndicator(),
          if (customGroups.isNotEmpty)
            SizedBox(
              height: 48,
              child: ListView.separated(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                scrollDirection: Axis.horizontal,
                itemCount: customGroups.length,
                separatorBuilder: (_, __) => const SizedBox(width: 8),
                itemBuilder: (_, index) {
                  final g = customGroups[index];
                  final selected = _selectedGroup == g;
                  return FilterChip(
                    label: Text(g),
                    selected: selected,
                    onSelected: (_) {
                      setState(() {
                        _selectedGroup = selected ? null : g;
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
            _selectedGroup == null ? '书架还是空的' : '该分组还没有书',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const SizedBox(height: 8),
          Text(
            '点击右上角搜书或上传本地 TXT/EPUB',
            textAlign: TextAlign.center,
            style: TextStyle(color: cs.onSurfaceVariant),
          ),
        ],
      );
    }

    if (state.isGridView) {
      return LayoutBuilder(
        builder: (context, constraints) {
          final width = constraints.maxWidth;
          final int effectiveCols;
          if (width >= 600) {
            final targetCardWidth = state.gridColumns == 2
                ? 165.0
                : (state.gridColumns == 4 ? 120.0 : 140.0);
            effectiveCols = ((width - 32) / targetCardWidth)
                .floor()
                .clamp(state.gridColumns, 10);
          } else {
            effectiveCols = state.gridColumns;
          }
          return GridView.builder(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 24),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: effectiveCols,
              mainAxisSpacing: 14,
              crossAxisSpacing: 14,
              childAspectRatio: effectiveCols >= 4 ? 0.56 : 0.58,
            ),
            itemCount: books.length,
            itemBuilder: (_, index) {
              final book = books[index];
              return _GridBookCard(
                book: book,
                isPinned: state.isPinned(book.bookUrl),
                coverUrl: state.resolveCover(book.coverUrl),
                onTap: () => _openReader(book),
                onLongPress: Platform.isWindows
                    ? null
                    : () => _showBookActions(book),
                onSecondaryTapDown: Platform.isWindows
                    ? (d) => _showDesktopBookContextMenu(book, d.globalPosition)
                    : null,
              );
            },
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
          isPinned: state.isPinned(book.bookUrl),
          coverUrl: state.resolveCover(book.coverUrl),
          onTap: () => _openReader(book),
          onLongPress:
              Platform.isWindows ? null : () => _showBookActions(book),
          onSecondaryTapDown: Platform.isWindows
              ? (d) => _showDesktopBookContextMenu(book, d.globalPosition)
              : null,
        );
      },
    );
  }
}

class _GridBookCard extends StatelessWidget {
  final BookItem book;
  final bool isPinned;
  final String coverUrl;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  const _GridBookCard({
    required this.book,
    required this.isPinned,
    required this.coverUrl,
    required this.onTap,
    required this.onLongPress,
    this.onSecondaryTapDown,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unread = book.unreadCount;

    return GestureDetector(
      onSecondaryTapDown: onSecondaryTapDown,
      child: InkWell(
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
                  if (isPinned)
                    Positioned(
                      top: 6,
                      left: 6,
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          color: cs.tertiaryContainer.withValues(alpha: 0.92),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Icon(
                          Icons.push_pin_rounded,
                          size: 12,
                          color: cs.onTertiaryContainer,
                        ),
                      ),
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
      ),
    );
  }
}

class _ListBookCard extends StatelessWidget {
  final BookItem book;
  final bool isPinned;
  final String coverUrl;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  final GestureTapDownCallback? onSecondaryTapDown;

  const _ListBookCard({
    required this.book,
    required this.isPinned,
    required this.coverUrl,
    required this.onTap,
    required this.onLongPress,
    this.onSecondaryTapDown,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final unread = book.unreadCount;

    return GestureDetector(
      onSecondaryTapDown: onSecondaryTapDown,
      child: Card(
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
                          if (isPinned) ...[
                            Icon(
                              Icons.push_pin_rounded,
                              size: 14,
                              color: cs.primary,
                            ),
                            const SizedBox(width: 4),
                          ],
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
                        book.author.isEmpty
                            ? book.originName
                            : '${book.author} · ${book.originName}',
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
                          style: Theme.of(context)
                              .textTheme
                              .labelSmall
                              ?.copyWith(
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
      ),
    );
  }
}
