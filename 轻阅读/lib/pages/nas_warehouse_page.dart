import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import '../widgets/book_cover.dart';
import 'reader_page.dart';

/// NAS 本地电子书与漫画仓库浏览器（直连 /vol4/1000/阅读，支持多级子文件夹与一键展平）
class NasWarehousePage extends StatefulWidget {
  final AppState appState;
  final VoidCallback? onOpenSearch;

  const NasWarehousePage({
    super.key,
    required this.appState,
    this.onOpenSearch,
  });

  @override
  State<NasWarehousePage> createState() => _NasWarehousePageState();
}

class _NasWarehousePageState extends State<NasWarehousePage> {
  String _currentPath = '';
  bool _recursive = false;
  String _kindFilter = 'all'; // all | book | manga
  bool _loading = true;
  bool _uploading = false;
  String? _error;
  bool _bridgeOk = false;
  NasLibraryListing _listing = const NasLibraryListing();

  @override
  void initState() {
    super.initState();
    _loadPath('');
  }

  Future<void> _loadPath(String path) async {
    setState(() {
      _currentPath = path;
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait<dynamic>([
        widget.appState.api
            .getLibraryStatus(
              baseUrl: widget.appState.server.baseUrl,
              accessToken: widget.appState.server.accessToken,
            )
            .catchError((_) => <String, dynamic>{'ok': false}),
        widget.appState.api.listNasLibrary(
          baseUrl: widget.appState.server.baseUrl,
          accessToken: widget.appState.server.accessToken,
          path: path,
          recursive: _recursive,
        ),
      ]);
      if (!mounted) return;
      final st = results[0] as Map<String, dynamic>;
      setState(() {
        _bridgeOk = st['ok'] == true;
        _listing = results[1] as NasLibraryListing;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  bool _isItemInShelf(NasLibraryItem item) {
    return item.inShelf || widget.appState.isInBookshelf(item.bookUrl);
  }

  Future<void> _openItem(
    NasLibraryItem item, {
    bool addToShelf = false,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    messenger.showSnackBar(
      SnackBar(
        content: Text(
          addToShelf
              ? '正在加入书架并打开《${item.displayTitle}》…'
              : '正在打开《${item.displayTitle}》…',
        ),
        duration: const Duration(milliseconds: 1200),
      ),
    );
    try {
      final book = await widget.appState.openNasWarehouseItem(
        item.path,
        addToShelf: addToShelf,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderPage(appState: widget.appState, book: book),
        ),
      );
      unawaited(_loadPath(_currentPath));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('打开失败：$e')));
    }
  }

  Future<void> _addToShelfOnly(NasLibraryItem item) async {
    final messenger = ScaffoldMessenger.of(context);
    try {
      await widget.appState.openNasWarehouseItem(
        item.path,
        addToShelf: true,
      );
      if (!mounted) return;
      messenger.showSnackBar(
        SnackBar(content: Text('已将《${item.displayTitle}》加入我的书架')),
      );
      unawaited(_loadPath(_currentPath));
    } catch (e) {
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(content: Text('加入书架失败：$e')));
    }
  }

  void _showBookPreviewSheet(NasLibraryItem item) {
    final coverUrl = item.coverUrl.isNotEmpty
        ? widget.appState.resolveCover(item.coverUrl)
        : '';
    final inShelf = _isItemInShelf(item);
    final sizeLabel = _formatSize(item.size);
    final metaParts = <String>[
      item.formatBadge,
      if (item.isDir)
        item.subMangaChapters > 0
            ? '${item.subMangaChapters} 话'
            : '${item.directImageCount} 页'
      else if (sizeLabel.isNotEmpty)
        sizeLabel,
      if (inShelf && item.totalChapterNum > 0)
        '已读 ${item.durChapterIndex + 1}/${item.totalChapterNum} 章',
    ];

    Widget buildContent(BuildContext ctx) {
      final p = StudioPalette.of(ctx);
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                BookCover(
                  imageUrl: coverUrl,
                  title: item.displayTitle,
                  author: item.author.isNotEmpty ? item.author : sizeLabel,
                  width: 92,
                  height: 128,
                  borderRadius: 10,
                ),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        item.displayTitle,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                          height: 1.25,
                        ),
                      ),
                      const SizedBox(height: 6),
                      if (item.author.isNotEmpty)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(
                            item.author,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 13.5, color: p.ink2),
                          ),
                        ),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 3,
                            ),
                            decoration: BoxDecoration(
                              color: inShelf ? p.sageSoft : p.surfaceSoft,
                              borderRadius: BorderRadius.circular(99),
                              border: Border.all(
                                color: inShelf
                                    ? p.sage.withValues(alpha: 0.35)
                                    : p.border,
                              ),
                            ),
                            child: Text(
                              inShelf ? '已在书架' : '未加入书架',
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w600,
                                color: inShelf ? p.sage : p.ink3,
                              ),
                            ),
                          ),
                          for (final part in metaParts)
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 3,
                              ),
                              decoration: BoxDecoration(
                                color: p.surfaceSoft,
                                borderRadius: BorderRadius.circular(99),
                              ),
                              child: Text(
                                part,
                                style: TextStyle(fontSize: 11.5, color: p.ink2),
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'NAS 路径：${item.path}',
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.ink3),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                item.intro.trim().isNotEmpty
                    ? item.intro.trim()
                    : (inShelf
                        ? '本书已在你的书架中，点下方即可继续上次进度阅读。'
                        : '点「仅试读」可先翻看内容而不加入书架；确认想收进书架时点「加入书架」即可。'),
                maxLines: 5,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: p.ink2, height: 1.45),
              ),
            ),
            const SizedBox(height: 16),
            if (inShelf) ...[
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openItem(item, addToShelf: false);
                },
                icon: const Icon(Icons.auto_stories_rounded, size: 18),
                label: const Text('继续阅读'),
              ),
              if (item.isDir) ...[
                const SizedBox(height: 8),
                OutlinedButton.icon(
                  onPressed: () {
                    Navigator.pop(ctx);
                    _loadPath(item.path);
                  },
                  icon: const Icon(Icons.folder_open_rounded, size: 18),
                  label: const Text('进入目录查看子文件'),
                ),
              ],
            ] else ...[
              FilledButton.icon(
                onPressed: () {
                  Navigator.pop(ctx);
                  _openItem(item, addToShelf: true);
                },
                icon: const Icon(Icons.library_add_rounded, size: 18),
                label: const Text('加入书架并阅读'),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _addToShelfOnly(item);
                      },
                      icon: const Icon(Icons.bookmark_add_outlined, size: 17),
                      label: const Text('仅加入书架'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () {
                        Navigator.pop(ctx);
                        _openItem(item, addToShelf: false);
                      },
                      icon: const Icon(Icons.visibility_outlined, size: 17),
                      label: const Text('仅试读'),
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      );
    }

    if (MediaQuery.sizeOf(context).width >= 720) {
      showDialog(
        context: context,
        builder: (ctx) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: buildContent(ctx),
          ),
        ),
      );
    } else {
      showModalBottomSheet(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (ctx) => SafeArea(child: buildContent(ctx)),
      );
    }
  }

  Future<void> _uploadFiles() async {
    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: const ['epub', 'txt', 'cbz', 'zip'],
    );
    if (picked == null || picked.files.isEmpty) return;
    setState(() => _uploading = true);
    var okCount = 0;
    for (final f in picked.files) {
      final p = f.path;
      if (p == null || p.isEmpty) continue;
      try {
        await widget.appState.api.uploadToNasLibrary(
          baseUrl: widget.appState.server.baseUrl,
          accessToken: widget.appState.server.accessToken,
          targetDir: _currentPath,
          filePath: p,
          fileName: f.name,
          addToShelf: false,
        );
        okCount++;
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('上传 ${f.name} 失败：$e')),
          );
        }
      }
    }
    if (!mounted) return;
    setState(() => _uploading = false);
    if (okCount > 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('已上传 $okCount 个文件到 NAS 仓库')),
      );
      unawaited(widget.appState.refreshAll());
      unawaited(widget.appState.refreshNasWarehouseRecursive());
      await _loadPath(_currentPath);
    }
  }

  Future<void> _createFolder() async {
    final ctrl = TextEditingController();
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建子文件夹'),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          decoration: const InputDecoration(hintText: '输入文件夹名称（如：轻小说、日漫）'),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, ctrl.text.trim()),
            child: const Text('创建'),
          ),
        ],
      ),
    );
    if (name == null || name.isEmpty) return;
    final target = _currentPath.isEmpty ? name : '$_currentPath/$name';
    try {
      await widget.appState.api.mkdirNasLibrary(
        baseUrl: widget.appState.server.baseUrl,
        accessToken: widget.appState.server.accessToken,
        path: target,
      );
      await _loadPath(_currentPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('创建失败：$e')));
      }
    }
  }

  Future<void> _deleteItem(NasLibraryItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('从 NAS 仓库永久删除'),
        content: Text('确定删除 "${item.path}" 吗？此操作将直接删除 NAS 磁盘上的原文件，不可恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Theme.of(ctx).colorScheme.error),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('确认删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await widget.appState.api.deleteNasLibraryEntry(
        baseUrl: widget.appState.server.baseUrl,
        accessToken: widget.appState.server.accessToken,
        path: item.path,
      );
      unawaited(widget.appState.refreshAll());
      unawaited(widget.appState.refreshNasWarehouseRecursive());
      await _loadPath(_currentPath);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('删除失败：$e')));
      }
    }
  }

  String _formatSize(int bytes) {
    if (bytes <= 0) return '';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final cols = width >= 1200
        ? 6
        : (width >= 900 ? 5 : (width >= 640 ? 4 : 3));

    final dirs = _kindFilter == 'all'
        ? _listing.items.where((i) => i.isDir && !i.isManga).toList()
        : <NasLibraryItem>[];
    final allReadable = _listing.items.where((i) => !i.isDir || i.isManga);
    final readable = _kindFilter == 'manga'
        ? allReadable.where((i) => i.isManga).toList()
        : (_kindFilter == 'book'
            ? allReadable.where((i) => !i.isManga).toList()
            : allReadable.toList());
    final parts = _currentPath.isEmpty
        ? <String>[]
        : _currentPath.split('/').where((e) => e.isNotEmpty).toList();

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('NAS 书库'),
            Text(
              '${_listing.warehouseRoot}${_currentPath.isEmpty ? "" : "/$_currentPath"} · 电子书与漫画',
              style: TextStyle(fontSize: 11.5, color: p.ink3, fontWeight: FontWeight.w400),
            ),
          ],
        ),
        actions: [
          if (widget.onOpenSearch != null)
            IconButton(
              icon: const Icon(Icons.search_rounded),
              tooltip: '全局搜索',
              onPressed: widget.onOpenSearch,
            ),
          IconButton(
            icon: Icon(_recursive ? Icons.folder_open_rounded : Icons.account_tree_outlined),
            tooltip: _recursive ? '当前：已展开全部子目录' : '当前：按目录浏览',
            onPressed: () {
              setState(() => _recursive = !_recursive);
              _loadPath(_currentPath);
            },
          ),
          IconButton(
            icon: const Icon(Icons.create_new_folder_outlined),
            tooltip: '新建文件夹',
            onPressed: _createFolder,
          ),
          IconButton(
            icon: _uploading
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.upload_file_rounded),
            tooltip: '上传电子书/漫画到当前目录',
            onPressed: _uploading ? null : _uploadFiles,
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: () => _loadPath(_currentPath),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 40),
          children: [
            // Status + Breadcrumbs bar
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: p.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _bridgeOk ? p.sage : p.danger,
                    ),
                  ),
                  InkWell(
                    onTap: () => _loadPath(''),
                    borderRadius: BorderRadius.circular(6),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        '仓库根目录',
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: parts.isEmpty ? FontWeight.w700 : FontWeight.w500,
                          color: parts.isEmpty ? p.ink : p.ink2,
                        ),
                      ),
                    ),
                  ),
                  for (var i = 0; i < parts.length; i++) ...[
                    Text('/', style: TextStyle(color: p.ink3)),
                    InkWell(
                      onTap: () => _loadPath(parts.sublist(0, i + 1).join('/')),
                      borderRadius: BorderRadius.circular(6),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                        child: Text(
                          parts[i],
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight: i == parts.length - 1 ? FontWeight.w700 : FontWeight.w500,
                            color: i == parts.length - 1 ? p.ink : p.ink2,
                          ),
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 4),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('全部'),
                    selected: _kindFilter == 'all',
                    onSelected: (_) {
                      setState(() => _kindFilter = 'all');
                    },
                  ),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('电子书'),
                    selected: _kindFilter == 'book',
                    onSelected: (_) {
                      final needRec = !_recursive;
                      setState(() {
                        _kindFilter = 'book';
                        if (needRec) _recursive = true;
                      });
                      if (needRec) _loadPath(_currentPath);
                    },
                  ),
                  ChoiceChip(
                    visualDensity: VisualDensity.compact,
                    label: const Text('漫画'),
                    selected: _kindFilter == 'manga',
                    onSelected: (_) {
                      final needRec = !_recursive;
                      setState(() {
                        _kindFilter = 'manga';
                        if (needRec) _recursive = true;
                      });
                      if (needRec) _loadPath(_currentPath);
                    },
                  ),
                  FilterChip(
                    visualDensity: VisualDensity.compact,
                    label: Text(_recursive ? '已展开子目录' : '展开子目录'),
                    selected: _recursive,
                    onSelected: (v) {
                      setState(() => _recursive = v);
                      _loadPath(_currentPath);
                    },
                  ),
                  if (_listing.selfIsManga && _currentPath.isNotEmpty)
                    FilledButton.tonalIcon(
                      onPressed: () => _showBookPreviewSheet(NasLibraryItem(
                        name: parts.last,
                        path: _currentPath,
                        bookUrl: 'nas://$_currentPath',
                        isDir: true,
                        isManga: true,
                        format: 'manga_dir',
                        title: parts.last,
                      )),
                      icon: const Icon(Icons.auto_stories_rounded, size: 16),
                      label: const Text('把当前目录当漫画看'),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 16),

            if (_loading)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 64),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (_error != null)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  children: [
                    Text('加载 NAS 仓库失败', style: TextStyle(fontWeight: FontWeight.w700, color: p.danger)),
                    const SizedBox(height: 6),
                    Text(_error!, style: TextStyle(fontSize: 12.5, color: p.ink2)),
                    const SizedBox(height: 12),
                    FilledButton(onPressed: () => _loadPath(_currentPath), child: const Text('重试')),
                  ],
                ),
              )
            else ...[
              if (dirs.isNotEmpty) ...[
                Text(
                  '子文件夹 (${dirs.length})',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.ink3),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  children: dirs.map((d) {
                    return InkWell(
                      onTap: () => _loadPath(d.path),
                      borderRadius: BorderRadius.circular(14),
                      child: Container(
                        width: width >= 640 ? 210 : (width - 42) / 2,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: p.surface,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.border),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 38,
                              height: 38,
                              decoration: BoxDecoration(
                                color: p.accentSoft,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Icon(Icons.folder_rounded, color: p.accent, size: 22),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    d.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, color: p.ink),
                                  ),
                                  Text(
                                    '${d.childCount} 项内容',
                                    style: TextStyle(fontSize: 11.5, color: p.ink3),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 20),
              ],

              if (readable.isNotEmpty) ...[
                Text(
                  '书籍与漫画 (${readable.length})',
                  style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: p.ink3),
                ),
                const SizedBox(height: 12),
                LayoutBuilder(
                  builder: (ctx, constraints) {
                    const crossSpacing = 14.0;
                    const coverAspect = 0.72;
                    final textScale = MediaQuery.textScalerOf(ctx)
                        .scale(1.0)
                        .clamp(1.0, 1.35);
                    final titleBoxHeight = 36.0 * textScale;
                    final metaHeight = 18.0 * textScale;
                    final cardWidth = ((constraints.maxWidth -
                                crossSpacing * (cols - 1)) /
                            cols)
                        .clamp(60.0, 400.0);
                    final coverHeight = cardWidth / coverAspect;
                    final cellExtent =
                        coverHeight + 8 + titleBoxHeight + 4 + metaHeight;

                    return GridView.builder(
                      shrinkWrap: true,
                      physics: const NeverScrollableScrollPhysics(),
                      gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: cols,
                        crossAxisSpacing: crossSpacing,
                        mainAxisSpacing: 18,
                        mainAxisExtent: cellExtent,
                      ),
                      itemCount: readable.length,
                      itemBuilder: (ctx, i) {
                        final item = readable[i];
                        final coverUrl = item.coverUrl.isNotEmpty
                            ? widget.appState.resolveCover(item.coverUrl)
                            : '';
                        return _NasGridCard(
                          item: item,
                          inShelf: _isItemInShelf(item),
                          coverUrl: coverUrl,
                          sizeLabel: _formatSize(item.size),
                          titleBoxHeight: titleBoxHeight,
                          onTap: () => _showBookPreviewSheet(item),
                          onActions: () => _showItemActions(item),
                        );
                      },
                    );
                  },
                ),
              ] else if (dirs.isEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    children: [
                      Icon(Icons.folder_special_outlined, size: 42, color: p.ink3),
                      const SizedBox(height: 12),
                      Text('当前目录暂无书籍或漫画', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700, color: p.ink)),
                      const SizedBox(height: 6),
                      Text(
                        '把 EPUB / TXT / CBZ / ZIP 或漫画图片文件夹放进 NAS 的 /vol4/1000/阅读，或点右上角直接上传入库。',
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 13, color: p.ink3),
                      ),
                      const SizedBox(height: 16),
                      FilledButton.icon(
                        onPressed: _uploadFiles,
                        icon: const Icon(Icons.upload_file_rounded),
                        label: const Text('上传书籍或漫画到 NAS'),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  void _showItemActions(NasLibraryItem item) {
    final inShelf = _isItemInShelf(item);
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('查看简介与操作'),
              onTap: () {
                Navigator.pop(ctx);
                _showBookPreviewSheet(item);
              },
            ),
            if (!inShelf) ...[
              ListTile(
                leading: const Icon(Icons.library_add_rounded),
                title: const Text('加入我的书架'),
                onTap: () {
                  Navigator.pop(ctx);
                  _addToShelfOnly(item);
                },
              ),
              ListTile(
                leading: const Icon(Icons.visibility_outlined),
                title: const Text('仅试读（不加入书架）'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openItem(item, addToShelf: false);
                },
              ),
            ] else
              ListTile(
                leading: const Icon(Icons.auto_stories_rounded),
                title: const Text('继续阅读（已在书架）'),
                onTap: () {
                  Navigator.pop(ctx);
                  _openItem(item, addToShelf: false);
                },
              ),
            if (item.isDir)
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: const Text('进入该目录查看子文件'),
                onTap: () {
                  Navigator.pop(ctx);
                  _loadPath(item.path);
                },
              ),
            ListTile(
              leading: Icon(Icons.delete_outline_rounded, color: Theme.of(ctx).colorScheme.error),
              title: Text(
                '从 NAS 仓库永久删除',
                style: TextStyle(color: Theme.of(ctx).colorScheme.error),
              ),
              onTap: () {
                Navigator.pop(ctx);
                _deleteItem(item);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _NasGridCard extends StatefulWidget {
  final NasLibraryItem item;
  final bool inShelf;
  final String coverUrl;
  final String sizeLabel;
  final double titleBoxHeight;
  final VoidCallback onTap;
  final VoidCallback onActions;

  const _NasGridCard({
    required this.item,
    required this.inShelf,
    required this.coverUrl,
    required this.sizeLabel,
    required this.titleBoxHeight,
    required this.onTap,
    required this.onActions,
  });

  @override
  State<_NasGridCard> createState() => _NasGridCardState();
}

class _NasGridCardState extends State<_NasGridCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final item = widget.item;
    final inShelf = widget.inShelf;
    return MouseRegion(
      cursor: SystemMouseCursors.click,
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: GestureDetector(
        onTap: widget.onTap,
        onLongPress: widget.onActions,
        onSecondaryTap: widget.onActions,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AspectRatio(
              aspectRatio: 0.72,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                curve: Curves.easeOutCubic,
                transform: Matrix4.translationValues(0, _hovered ? -4 : 0, 0),
                child: Stack(
                  fit: StackFit.expand,
                  children: [
                    LayoutBuilder(
                      builder: (_, box) => BookCover(
                        imageUrl: widget.coverUrl,
                        title: item.displayTitle,
                        author: item.author.isNotEmpty
                            ? item.author
                            : widget.sizeLabel,
                        width: box.maxWidth,
                        height: box.maxHeight,
                        progress: inShelf && item.totalChapterNum > 0
                            ? ((item.durChapterIndex + 1) /
                                item.totalChapterNum)
                            : null,
                      ),
                    ),
                    if (Platform.isWindows)
                      Positioned(
                        top: 6,
                        right: 6,
                        child: AnimatedOpacity(
                          duration: const Duration(milliseconds: 140),
                          opacity: _hovered ? 1.0 : 0.0,
                          child: IgnorePointer(
                            ignoring: !_hovered,
                            child: GestureDetector(
                              onTap: widget.onActions,
                              child: Container(
                                width: 26,
                                height: 26,
                                decoration: BoxDecoration(
                                  color: Colors.black.withValues(alpha: 0.65),
                                  borderRadius: BorderRadius.circular(7),
                                ),
                                child: const Icon(
                                  Icons.more_horiz_rounded,
                                  size: 16,
                                  color: Colors.white,
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: widget.titleBoxHeight,
              child: Text(
                item.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                  color: _hovered ? p.accent : p.ink,
                  height: 1.25,
                ),
              ),
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                BookOriginDot(
                  isLocal: true,
                  isManga: item.isManga,
                  localColor: p.sage,
                  mangaColor: p.accent,
                  onlineColor: p.ink3,
                ),
                const SizedBox(width: 5),
                Expanded(
                  child: Text(
                    '${item.formatBadge} · ${inShelf ? "已在书架" : (item.isDir ? (item.subMangaChapters > 0 ? "${item.subMangaChapters} 话" : "${item.directImageCount} 页") : widget.sizeLabel)}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11,
                      color: inShelf ? p.sage : p.ink3,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
