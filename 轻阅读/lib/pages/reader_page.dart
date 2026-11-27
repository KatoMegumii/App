import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class ReaderPage extends StatefulWidget {
  final AppState appState;
  final BookItem book;
  final List<ChapterItem>? initialChapters;

  const ReaderPage({
    super.key,
    required this.appState,
    required this.book,
    this.initialChapters,
  });

  @override
  State<ReaderPage> createState() => _ReaderPageState();
}

class _ReaderPageState extends State<ReaderPage> {
  late BookItem _book;
  List<ChapterItem> _chapters = [];
  List<BookmarkItem> _bookmarks = [];
  final Map<int, String> _contentCache = {};

  int _chapterIndex = 0;
  int _pageIndex = 0;
  List<String> _pages = [];
  String _rawText = '';
  bool _loading = true;
  String? _error;

  bool _showMenu = false;
  late bool _useReplaceRule;
  late final DateTime _sessionStart;

  PageController? _pageController;
  final ScrollController _scrollController = ScrollController();

  Size _lastViewport = Size.zero;
  int _lastSettingsHash = 0;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _chapterIndex = _book.durChapterIndex;
    _useReplaceRule = _book.useReplaceRule;
    _sessionStart = DateTime.now();
    _setImmersive(true);
    _initReader();
    _loadBookmarks();
  }

  @override
  void dispose() {
    final elapsed = DateTime.now().difference(_sessionStart).inSeconds;
    widget.appState.recordReadingTime(book: _book, addedSeconds: elapsed);
    _syncProgressToNas();
    _setImmersive(false);
    _pageController?.dispose();
    _scrollController.dispose();
    super.dispose();
  }

  void _setImmersive(bool hidden) {
    if (hidden) {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    } else {
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
  }

  Future<void> _loadBookmarks() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      final list = await widget.appState.api.getBookmarks(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        bookUrl: _book.bookUrl,
      );
      if (mounted) setState(() => _bookmarks = list);
    } catch (_) {}
  }

  Future<void> _addCurrentBookmark() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      await widget.appState.api.addBookmark(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        bookUrl: _book.bookUrl,
        chapterName: _currentChapterTitle,
        chapterIndex: _chapterIndex,
        chapterPos: _currentProgressRatio,
      );
      await _loadBookmarks();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已添加云端书签：$_currentChapterTitle')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('添加书签失败: $e')),
        );
      }
    }
  }

  Future<void> _initReader() async {
    if (widget.initialChapters != null && widget.initialChapters!.isNotEmpty) {
      _chapters = widget.initialChapters!;
      await _loadChapter(_chapterIndex, initialRatio: _book.durChapterPos);
      return;
    }

    final s = widget.appState.server;
    if (!s.isValid) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final list = await widget.appState.api.getChapterList(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        bookSourceUrl: _book.origin,
        url: _book.bookUrl,
        bookName: _book.name,
        useReplaceRule: _useReplaceRule,
      );
      if (!mounted) return;
      _chapters = list;
      if (_chapterIndex >= _chapters.length && _chapters.isNotEmpty) {
        _chapterIndex = _chapters.length - 1;
      }
      if (_chapterIndex < 0) _chapterIndex = 0;
      await _loadChapter(_chapterIndex, initialRatio: _book.durChapterPos);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载目录失败: $e';
      });
    }
  }

  Future<void> _loadChapter(
    int index, {
    bool forceRefresh = false,
    bool startAtEnd = false,
    double initialRatio = 0.0,
  }) async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    if (_chapters.isNotEmpty && (index < 0 || index >= _chapters.length)) {
      return;
    }

    setState(() {
      _chapterIndex = index;
      _loading = true;
      _error = null;
    });

    try {
      String text;
      if (!forceRefresh && _contentCache.containsKey(index)) {
        text = _contentCache[index]!;
      } else {
        text = await widget.appState.api.getBookContent(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          bookSourceUrl: _book.origin,
          url: _book.bookUrl,
          index: index,
          bookName: _book.name,
          useReplaceRule: _useReplaceRule,
          forceRefresh: forceRefresh,
        );
        _contentCache[index] = text;
      }

      if (!mounted) return;
      _rawText = text;
      _lastSettingsHash = 0;
      _pages = [];

      if (_lastViewport != Size.zero) {
        _paginate(_lastViewport);
      }

      int targetPage = 0;
      if (_pages.isNotEmpty) {
        if (startAtEnd) {
          targetPage = _pages.length - 1;
        } else if (initialRatio > 0 && initialRatio <= 1.0) {
          targetPage = ((_pages.length - 1) * initialRatio).round();
        }
      }
      _pageIndex = targetPage;
      _resetPageController(targetPage);

      if (_scrollController.hasClients) {
        _scrollController.jumpTo(0);
      }

      setState(() {
        _loading = false;
      });

      _syncProgressToNas();
      _prefetchChapter(index + 1);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '加载正文失败: $e';
      });
    }
  }

  void _resetPageController(int initialPage) {
    _pageController?.dispose();
    _pageController = PageController(initialPage: initialPage);
  }

  Future<void> _prefetchChapter(int index) async {
    if (_chapters.isEmpty || index < 0 || index >= _chapters.length) return;
    if (_contentCache.containsKey(index)) return;
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      final text = await widget.appState.api.getBookContent(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        bookSourceUrl: _book.origin,
        url: _book.bookUrl,
        index: index,
        bookName: _book.name,
        useReplaceRule: _useReplaceRule,
      );
      _contentCache[index] = text;
    } catch (_) {}
  }

  String _formatContent(String raw, ReaderSettings settings) {
    final indent = '　' * settings.paragraphIndent;
    final lines = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((e) => '$indent$e')
        .toList();
    if (lines.isEmpty) return '$indent（本章内容为空）';
    final gap = settings.paragraphSpacing >= 18
        ? '\n\n\n'
        : (settings.paragraphSpacing >= 6 ? '\n\n' : '\n');
    return lines.join(gap);
  }

  TextStyle _bodyTextStyle(ReaderSettings settings, Color color) {
    return TextStyle(
      fontSize: settings.fontSize,
      fontWeight: settings.fontWeight,
      height: settings.lineHeight,
      letterSpacing: settings.letterSpacing,
      fontFamily: settings.fontFamily.isEmpty ? null : settings.fontFamily,
      color: color,
    );
  }

  String get _currentChapterTitle {
    if (_chapters.isNotEmpty &&
        _chapterIndex >= 0 &&
        _chapterIndex < _chapters.length) {
      return _chapters[_chapterIndex].title;
    }
    return _book.durChapterTitle.isNotEmpty
        ? _book.durChapterTitle
        : '第 ${_chapterIndex + 1} 章';
  }

  double get _currentProgressRatio {
    if (_pages.length <= 1) return 0.0;
    return (_pageIndex / (_pages.length - 1)).clamp(0.0, 1.0);
  }

  Future<void> _syncProgressToNas() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    final title = _currentChapterTitle;
    final ratio = _currentProgressRatio;

    widget.appState.updateLocalBookProgress(
      bookUrl: _book.bookUrl,
      chapterIndex: _chapterIndex,
      chapterTitle: title,
      pos: ratio,
    );

    try {
      await widget.appState.api.saveBookProgress(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        url: _book.bookUrl,
        index: _chapterIndex,
        title: title,
        pos: ratio,
      );
    } catch (_) {}
  }

  void _paginate(Size viewport) {
    final settings = widget.appState.readerSettings;
    final formatted = _formatContent(_rawText, settings);
    final hash = Object.hash(
      viewport.width.round(),
      viewport.height.round(),
      settings.fontSize,
      settings.fontWeightIndex,
      settings.lineHeight,
      settings.letterSpacing,
      settings.paragraphSpacing,
      settings.paragraphIndent,
      settings.horizontalPadding,
      settings.verticalPadding,
      settings.fontFamily,
      settings.showHeader,
      settings.showFooter,
      formatted.hashCode,
    );
    if (hash == _lastSettingsHash && _pages.isNotEmpty) return;

    _lastViewport = viewport;
    _lastSettingsHash = hash;

    final maxWidth =
        (viewport.width - settings.horizontalPadding * 2).clamp(120.0, 2000.0);
    final chromeHeight =
        (settings.showHeader ? 28.0 : 0.0) +
        (settings.showFooter ? 30.0 : 0.0) +
        settings.verticalPadding * 2 +
        12.0;
    final maxHeight = (viewport.height - chromeHeight).clamp(160.0, 3000.0);

    final style = _bodyTextStyle(settings, settings.preset.text);
    final fullText = '$_currentChapterTitle\n\n$formatted';
    final pages = <String>[];
    var start = 0;

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: settings.justifyText ? TextAlign.justify : TextAlign.left,
    );

    while (start < fullText.length) {
      var low = start + 1;
      var high = fullText.length;
      var best = low;

      while (low <= high) {
        final mid = (low + high) >> 1;
        painter.text = TextSpan(
          text: fullText.substring(start, mid),
          style: style,
        );
        painter.layout(maxWidth: maxWidth);
        if (painter.height <= maxHeight) {
          best = mid;
          low = mid + 1;
        } else {
          high = mid - 1;
        }
      }

      var pageText = fullText.substring(start, best).trimRight();
      if (pageText.isEmpty) {
        best = (start + 1).clamp(0, fullText.length);
        pageText = fullText.substring(start, best);
      }
      pages.add(pageText);
      start = best;
      while (start < fullText.length && fullText[start] == '\n') {
        start++;
      }
    }

    _pages = pages.isEmpty ? ['（空章节）'] : pages;
    if (_pageIndex >= _pages.length) {
      _pageIndex = _pages.length - 1;
    }
  }

  void _toggleMenu() {
    setState(() {
      _showMenu = !_showMenu;
    });
    _setImmersive(!_showMenu);
  }

  void _jumpToPage(int target) {
    final settings = widget.appState.readerSettings;
    if (settings.pageTurnMode == PageTurnMode.none) {
      _pageController?.jumpToPage(target);
    } else {
      _pageController?.animateToPage(
        target,
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    }
  }

  void _nextPage() {
    if (_showMenu) {
      _toggleMenu();
      return;
    }
    if (_pageIndex + 1 < _pages.length) {
      _jumpToPage(_pageIndex + 1);
    } else if (_chapterIndex + 1 < _chapters.length) {
      _loadChapter(_chapterIndex + 1);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已经是最后一章了')),
      );
    }
  }

  void _prevPage() {
    if (_showMenu) {
      _toggleMenu();
      return;
    }
    if (_pageIndex > 0) {
      _jumpToPage(_pageIndex - 1);
    } else if (_chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1, startAtEnd: true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已经是第一章了')),
      );
    }
  }

  void _showTocAndBookmarkSheet() {
    var reversed = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return DefaultTabController(
          length: 2,
          child: StatefulBuilder(
            builder: (ctx, setModalState) {
              final list = reversed ? _chapters.reversed.toList() : _chapters;
              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.8,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          const Expanded(
                            child: TabBar(
                              tabs: [
                                Tab(text: '目录'),
                                Tab(text: '云端书签'),
                              ],
                            ),
                          ),
                          IconButton(
                            tooltip: reversed ? '切换正序' : '切换倒序',
                            icon: Icon(
                              reversed
                                  ? Icons.arrow_upward_rounded
                                  : Icons.arrow_downward_rounded,
                            ),
                            onPressed: () {
                              setModalState(() => reversed = !reversed);
                            },
                          ),
                          IconButton(
                            tooltip: '刷新目录',
                            icon: const Icon(Icons.refresh_rounded),
                            onPressed: () async {
                              Navigator.pop(ctx);
                              final s = widget.appState.server;
                              if (!s.isValid) return;
                              setState(() => _loading = true);
                              try {
                                final fresh =
                                    await widget.appState.api.getChapterList(
                                  baseUrl: s.baseUrl,
                                  accessToken: s.accessToken,
                                  bookSourceUrl: _book.origin,
                                  url: _book.bookUrl,
                                  bookName: _book.name,
                                  useReplaceRule: _useReplaceRule,
                                  needRefresh: true,
                                );
                                if (mounted) {
                                  _chapters = fresh;
                                  _contentCache.clear();
                                  await _loadChapter(_chapterIndex);
                                }
                              } catch (e) {
                                if (mounted) {
                                  setState(() => _loading = false);
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('刷新目录失败: $e')),
                                  );
                                }
                              }
                            },
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          ListView.builder(
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final ch = list[i];
                              final isCurrent = ch.index == _chapterIndex;
                              return ListTile(
                                selected: isCurrent,
                                title: Text(
                                  ch.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontWeight: isCurrent
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                trailing: isCurrent
                                    ? const Icon(Icons.play_arrow_rounded,
                                        size: 18)
                                    : null,
                                onTap: () {
                                  Navigator.pop(ctx);
                                  _toggleMenu();
                                  _loadChapter(ch.index);
                                },
                              );
                            },
                          ),
                          _bookmarks.isEmpty
                              ? Center(
                                  child: Column(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Text('暂无云端书签'),
                                      const SizedBox(height: 12),
                                      FilledButton.tonalIcon(
                                        onPressed: () async {
                                          await _addCurrentBookmark();
                                          setModalState(() {});
                                        },
                                        icon: const Icon(
                                            Icons.bookmark_add_outlined),
                                        label: const Text('把当前页加入书签'),
                                      ),
                                    ],
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: _bookmarks.length,
                                  separatorBuilder: (_, __) =>
                                      const Divider(height: 1),
                                  itemBuilder: (_, i) {
                                    final bm = _bookmarks[i];
                                    return ListTile(
                                      leading: const Icon(
                                          Icons.bookmark_outline_rounded),
                                      title: Text(bm.chapterName),
                                      subtitle: Text(
                                        '第 ${bm.chapterIndex + 1} 章 · ${(bm.chapterPos * 100).round()}%',
                                      ),
                                      trailing: IconButton(
                                        icon: const Icon(
                                            Icons.delete_outline_rounded),
                                        onPressed: () async {
                                          await widget.appState.api
                                              .deleteBookmark(
                                            baseUrl:
                                                widget.appState.server.baseUrl,
                                            accessToken: widget
                                                .appState.server.accessToken,
                                            bookmarkId: bm.id,
                                          );
                                          await _loadBookmarks();
                                          setModalState(() {});
                                        },
                                      ),
                                      onTap: () {
                                        Navigator.pop(ctx);
                                        _toggleMenu();
                                        _loadChapter(
                                          bm.chapterIndex,
                                          initialRatio: bm.chapterPos,
                                        );
                                      },
                                    );
                                  },
                                ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Future<void> _importLocalFont() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['ttf', 'otf'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('无法读取字体文件数据')),
          );
        }
        return;
      }
      final font = await widget.appState.fontManager.importFromBytes(
        bytes: bytes,
        originalFileName: file.name,
      );
      await widget.appState.addCustomFont(font);
      await widget.appState.updateReaderSettings(
        widget.appState.readerSettings.copyWith(fontFamily: font.familyName),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导入并应用字体「${font.displayName}」')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入字体失败: $e')),
        );
      }
    }
  }

  void _showUrlFontDialog() {
    final urlCtrl = TextEditingController();
    final nameCtrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('网络链接导入字体'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              decoration: const InputDecoration(
                labelText: '字体显示名称（可选）',
                hintText: '如：思源宋体',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: urlCtrl,
              decoration: const InputDecoration(
                labelText: '字体直链 (.ttf / .otf)',
                hintText: 'https://.../font.ttf',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () async {
              final url = urlCtrl.text.trim();
              final name = nameCtrl.text.trim();
              Navigator.pop(ctx);
              if (url.isEmpty) return;
              try {
                final font = await widget.appState.fontManager.importFromUrl(
                  url,
                  customName: name,
                );
                await widget.appState.addCustomFont(font);
                await widget.appState.updateReaderSettings(
                  widget.appState.readerSettings
                      .copyWith(fontFamily: font.familyName),
                );
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('已下载并应用字体「${font.displayName}」')),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('下载字体失败: $e')),
                  );
                }
              }
            },
            child: const Text('下载并应用'),
          ),
        ],
      ),
    );
  }

  void _showCustomReaderColorsDialog() {
    final s = widget.appState.readerSettings;
    final bgCtrl = TextEditingController(
      text:
          '#${(s.customBgColor & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    );
    final txtCtrl = TextEditingController(
      text:
          '#${(s.customTextColor & 0x00FFFFFF).toRadixString(16).padLeft(6, '0').toUpperCase()}',
    );

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('自定义阅读配色'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: bgCtrl,
              decoration: const InputDecoration(
                labelText: '背景色 (HEX)',
                hintText: '#F5EFE0',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: txtCtrl,
              decoration: const InputDecoration(
                labelText: '文字色 (HEX)',
                hintText: '#2D261E',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          FilledButton(
            onPressed: () {
              final bgHex = bgCtrl.text.trim().replaceAll('#', '');
              final txtHex = txtCtrl.text.trim().replaceAll('#', '');
              final bgVal = int.tryParse('FF$bgHex', radix: 16);
              final txtVal = int.tryParse('FF$txtHex', radix: 16);
              if (bgVal != null && txtVal != null) {
                widget.appState.updateReaderSettings(
                  s.copyWith(
                    useCustomColors: true,
                    customBgColor: bgVal,
                    customTextColor: txtVal,
                  ),
                );
                Navigator.pop(ctx);
              }
            },
            child: const Text('应用'),
          ),
        ],
      ),
    );
  }

  void _showReaderSettingsSheet() {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        return DefaultTabController(
          length: 3,
          child: AnimatedBuilder(
            animation: widget.appState,
            builder: (_, __) {
              final s = widget.appState.readerSettings;
              final customFonts = widget.appState.customFonts;

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.64,
                child: Column(
                  children: [
                    const TabBar(
                      tabs: [
                        Tab(text: '排版与字体'),
                        Tab(text: '背景与主题'),
                        Tab(text: '翻页与显示'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          // Tab 1: Typography & Fonts
                          ListView(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                            children: [
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    '阅读字体',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  Row(
                                    children: [
                                      TextButton.icon(
                                        onPressed: _importLocalFont,
                                        icon: const Icon(
                                          Icons.folder_open_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('本地字体'),
                                      ),
                                      TextButton.icon(
                                        onPressed: _showUrlFontDialog,
                                        icon: const Icon(
                                          Icons.link_rounded,
                                          size: 16,
                                        ),
                                        label: const Text('网络字体'),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  _fontChip('系统默认', '', s),
                                  _fontChip('衬线体', 'serif', s),
                                  _fontChip('无衬线', 'sans-serif', s),
                                  _fontChip('等宽体', 'monospace', s),
                                  ...customFonts.map((f) {
                                    return InputChip(
                                      label: Text(f.displayName),
                                      selected: s.fontFamily == f.familyName,
                                      onSelected: (_) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(fontFamily: f.familyName),
                                        );
                                      },
                                      onDeleted: () {
                                        widget.appState.removeCustomFont(f);
                                      },
                                    );
                                  }),
                                ],
                              ),
                              const SizedBox(height: 14),
                              _sliderSetting(
                                label: '字号',
                                value: s.fontSize,
                                min: 12,
                                max: 36,
                                divisions: 24,
                                display: '${s.fontSize.round()}',
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(fontSize: v)),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const SizedBox(width: 56, child: Text('字重')),
                                  Expanded(
                                    child: SegmentedButton<int>(
                                      segments: const [
                                        ButtonSegment(value: 0, label: Text('细')),
                                        ButtonSegment(value: 1, label: Text('常规')),
                                        ButtonSegment(value: 2, label: Text('中粗')),
                                        ButtonSegment(value: 3, label: Text('加粗')),
                                      ],
                                      selected: {s.fontWeightIndex},
                                      onSelectionChanged: (val) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(fontWeightIndex: val.first),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              _sliderSetting(
                                label: '行距',
                                value: s.lineHeight,
                                min: 1.1,
                                max: 2.8,
                                divisions: 17,
                                display: s.lineHeight.toStringAsFixed(1),
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(lineHeight: v)),
                              ),
                              _sliderSetting(
                                label: '字距',
                                value: s.letterSpacing,
                                min: -0.5,
                                max: 4.0,
                                divisions: 18,
                                display: s.letterSpacing.toStringAsFixed(1),
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(letterSpacing: v)),
                              ),
                              _sliderSetting(
                                label: '段距',
                                value: s.paragraphSpacing,
                                min: 0,
                                max: 24,
                                divisions: 4,
                                display: '${s.paragraphSpacing.round()}',
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(paragraphSpacing: v)),
                              ),
                              _sliderSetting(
                                label: '左右距',
                                value: s.horizontalPadding,
                                min: 8,
                                max: 40,
                                divisions: 16,
                                display: '${s.horizontalPadding.round()}',
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(horizontalPadding: v)),
                              ),
                              _sliderSetting(
                                label: '上下距',
                                value: s.verticalPadding,
                                min: 8,
                                max: 44,
                                divisions: 18,
                                display: '${s.verticalPadding.round()}',
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(verticalPadding: v)),
                              ),
                              const SizedBox(height: 6),
                              Row(
                                children: [
                                  const SizedBox(width: 56, child: Text('缩进')),
                                  Expanded(
                                    child: SegmentedButton<int>(
                                      segments: const [
                                        ButtonSegment(value: 0, label: Text('无')),
                                        ButtonSegment(value: 2, label: Text('2字')),
                                        ButtonSegment(value: 4, label: Text('4字')),
                                      ],
                                      selected: {s.paragraphIndent},
                                      onSelectionChanged: (val) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(paragraphIndent: val.first),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('文字两端对齐'),
                                value: s.justifyText,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(justifyText: v)),
                              ),
                            ],
                          ),

                          // Tab 2: Themes & Custom Colors
                          ListView(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                            children: [
                              const Text(
                                '精选护眼与暗黑配色',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: List.generate(kReaderThemes.length,
                                    (i) {
                                  final t = kReaderThemes[i];
                                  final selected =
                                      !s.useCustomColors && s.themeIndex == i;
                                  return ChoiceChip(
                                    avatar: CircleAvatar(
                                      backgroundColor: t.background,
                                      radius: 9,
                                    ),
                                    label: Text(t.name),
                                    selected: selected,
                                    onSelected: (_) {
                                      widget.appState.updateReaderSettings(
                                        s.copyWith(
                                          themeIndex: i,
                                          useCustomColors: false,
                                        ),
                                      );
                                    },
                                  );
                                }),
                              ),
                              const SizedBox(height: 20),
                              ListTile(
                                contentPadding: EdgeInsets.zero,
                                leading: CircleAvatar(
                                  backgroundColor: Color(s.customBgColor),
                                  child: Text(
                                    'A',
                                    style: TextStyle(
                                      color: Color(s.customTextColor),
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                title: const Text('自定义背景与文字颜色'),
                                subtitle: Text(
                                  s.useCustomColors ? '当前使用自定义配色' : '点击输入 HEX 色值',
                                ),
                                trailing: FilledButton.tonal(
                                  onPressed: _showCustomReaderColorsDialog,
                                  child: const Text('设置'),
                                ),
                              ),
                            ],
                          ),

                          // Tab 3: Page turn & Display
                          ListView(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                            children: [
                              const Text(
                                '翻页模式',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 10),
                              SegmentedButton<PageTurnMode>(
                                segments: const [
                                  ButtonSegment(
                                    value: PageTurnMode.slide,
                                    label: Text('左右滑动'),
                                  ),
                                  ButtonSegment(
                                    value: PageTurnMode.none,
                                    label: Text('无动画'),
                                  ),
                                  ButtonSegment(
                                    value: PageTurnMode.scroll,
                                    label: Text('上下滚动'),
                                  ),
                                ],
                                selected: {s.pageTurnMode},
                                onSelectionChanged: (val) {
                                  widget.appState.updateReaderSettings(
                                    s.copyWith(pageTurnMode: val.first),
                                  );
                                },
                              ),
                              const SizedBox(height: 12),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('点击屏幕左右区域翻页'),
                                value: s.tapToTurn,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(tapToTurn: v)),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('左手模式（点击左侧翻下一页）'),
                                value: s.leftHandMode,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(leftHandMode: v)),
                              ),
                              const Divider(),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('显示顶部页眉（章节标题）'),
                                value: s.showHeader,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(showHeader: v)),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('显示底部页脚（进度与页码）'),
                                value: s.showFooter,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(showFooter: v)),
                              ),
                              SwitchListTile(
                                contentPadding: EdgeInsets.zero,
                                title: const Text('页脚显示当前时间'),
                                value: s.showTime,
                                onChanged: (v) => widget.appState
                                    .updateReaderSettings(
                                        s.copyWith(showTime: v)),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Widget _fontChip(String label, String family, ReaderSettings s) {
    return ChoiceChip(
      label: Text(label),
      selected: s.fontFamily == family,
      onSelected: (_) {
        widget.appState.updateReaderSettings(s.copyWith(fontFamily: family));
      },
    );
  }

  Widget _sliderSetting({
    required String label,
    required double value,
    required double min,
    required double max,
    required int divisions,
    required String display,
    required ValueChanged<double> onChanged,
  }) {
    return Row(
      children: [
        SizedBox(width: 56, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            label: display,
            onChanged: onChanged,
          ),
        ),
        SizedBox(
          width: 36,
          child: Text(display, textAlign: TextAlign.end),
        ),
      ],
    );
  }

  Future<void> _showChangeSourceSheet() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    final enabledSources =
        widget.appState.sources.where((src) => src.enabled).toList();

    final found = <BookItem>[];
    var searching = true;
    var done = 0;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            if (searching && done == 0 && enabledSources.isNotEmpty) {
              Future(() async {
                const pool = 6;
                var cursor = 0;
                Future<void> worker() async {
                  while (cursor < enabledSources.length) {
                    final src = enabledSources[cursor++];
                    try {
                      final items = await widget.appState.api.searchBook(
                        baseUrl: s.baseUrl,
                        accessToken: s.accessToken,
                        bookSourceUrl: src.url,
                        key: _book.name,
                      );
                      for (final it in items) {
                        if (it.name.trim() == _book.name.trim()) {
                          found.add(it);
                        }
                      }
                    } catch (_) {
                    } finally {
                      done++;
                      if (ctx.mounted) setModalState(() {});
                    }
                  }
                }

                await Future.wait(List.generate(pool, (_) => worker()));
                searching = false;
                if (ctx.mounted) setModalState(() {});
              });
            }

            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 10),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            searching
                                ? '换源搜索中 ($done/${enabledSources.length})'
                                : '可用书源 (${found.length})',
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (searching && enabledSources.isNotEmpty)
                    LinearProgressIndicator(value: done / enabledSources.length),
                  Expanded(
                    child: found.isEmpty
                        ? Center(
                            child: Text(
                              searching ? '正在搜索匹配书源...' : '未找到同名书源',
                            ),
                          )
                        : ListView.separated(
                            itemCount: found.length,
                            separatorBuilder: (_, __) =>
                                const Divider(height: 1),
                            itemBuilder: (_, i) {
                              final item = found[i];
                              final isCurrent = item.origin == _book.origin;
                              return ListTile(
                                title: Text(
                                  item.originName.isEmpty
                                      ? item.origin
                                      : item.originName,
                                  style: TextStyle(
                                    fontWeight: isCurrent
                                        ? FontWeight.bold
                                        : FontWeight.normal,
                                  ),
                                ),
                                subtitle: Text(
                                  item.latestChapterTitle.isEmpty
                                      ? item.bookUrl
                                      : item.latestChapterTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                trailing: isCurrent
                                    ? const Icon(Icons.check_rounded)
                                    : null,
                                onTap: () async {
                                  Navigator.pop(ctx);
                                  setState(() => _loading = true);
                                  try {
                                    final updated = await widget.appState.api
                                        .setBookSource(
                                      baseUrl: s.baseUrl,
                                      accessToken: s.accessToken,
                                      bookUrl: _book.bookUrl,
                                      newUrl: item.bookUrl,
                                      bookSourceUrl: item.origin,
                                    );
                                    if (mounted) {
                                      _book = updated ?? item;
                                      _contentCache.clear();
                                      await widget.appState.refreshAll();
                                      await _initReader();
                                    }
                                  } catch (e) {
                                    if (mounted) {
                                      setState(() => _loading = false);
                                      ScaffoldMessenger.of(context)
                                          .showSnackBar(
                                        SnackBar(content: Text('换源失败: $e')),
                                      );
                                    }
                                  }
                                },
                              );
                            },
                          ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  String _currentTimeString() {
    final now = DateTime.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (_, __) {
        final settings = widget.appState.readerSettings;
        final preset = settings.preset;

        return Scaffold(
          backgroundColor: preset.background,
          body: Stack(
            children: [
              Positioned.fill(
                child: SafeArea(
                  child: _buildReaderContent(settings, preset),
                ),
              ),
              if (_showMenu) ...[
                _buildTopOverlay(context),
                _buildBottomOverlay(context, settings),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildReaderContent(ReaderSettings settings, ReaderThemePreset preset) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(color: preset.secondaryText),
            const SizedBox(height: 12),
            Text(
              '正在加载 $_currentChapterTitle',
              style: TextStyle(color: preset.secondaryText, fontSize: 13),
            ),
          ],
        ),
      );
    }

    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: TextStyle(color: preset.text),
              ),
              const SizedBox(height: 16),
              FilledButton.tonal(
                onPressed: () => _loadChapter(_chapterIndex, forceRefresh: true),
                child: const Text('重新加载'),
              ),
            ],
          ),
        ),
      );
    }

    if (settings.isScrollMode) {
      final formatted = _formatContent(_rawText, settings);
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleMenu,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            settings.horizontalPadding,
            settings.verticalPadding + 8,
            settings.horizontalPadding,
            40,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _currentChapterTitle,
                style: _bodyTextStyle(settings, preset.text).copyWith(
                  fontSize: settings.fontSize + 4,
                  fontWeight: FontWeight.bold,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                formatted,
                textAlign:
                    settings.justifyText ? TextAlign.justify : TextAlign.left,
                style: _bodyTextStyle(settings, preset.text),
              ),
              const SizedBox(height: 32),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _chapterIndex > 0
                          ? () => _loadChapter(_chapterIndex - 1)
                          : null,
                      child: const Text('上一章'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: FilledButton.tonal(
                      onPressed: _chapterIndex + 1 < _chapters.length
                          ? () => _loadChapter(_chapterIndex + 1)
                          : null,
                      child: const Text('下一章'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        _paginate(size);
        _pageController ??= PageController(initialPage: _pageIndex);

        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) {
            if (!settings.tapToTurn) {
              _toggleMenu();
              return;
            }
            final dx = details.localPosition.dx;
            final w = constraints.maxWidth;
            if (dx < w * 0.3) {
              if (settings.leftHandMode) {
                _nextPage();
              } else {
                _prevPage();
              }
            } else if (dx > w * 0.7) {
              if (settings.leftHandMode) {
                _prevPage();
              } else {
                _nextPage();
              }
            } else {
              _toggleMenu();
            }
          },
          child: Column(
            children: [
              if (settings.showHeader)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    settings.horizontalPadding,
                    8,
                    settings.horizontalPadding,
                    4,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          _currentChapterTitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 12,
                            color: preset.secondaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: PageView.builder(
                  controller: _pageController,
                  itemCount: _pages.length,
                  onPageChanged: (idx) {
                    setState(() => _pageIndex = idx);
                  },
                  itemBuilder: (_, idx) {
                    return Padding(
                      padding: EdgeInsets.symmetric(
                        horizontal: settings.horizontalPadding,
                        vertical: settings.verticalPadding / 2,
                      ),
                      child: Text(
                        _pages[idx],
                        textAlign: settings.justifyText
                            ? TextAlign.justify
                            : TextAlign.left,
                        style: _bodyTextStyle(settings, preset.text),
                      ),
                    );
                  },
                ),
              ),
              if (settings.showFooter)
                Padding(
                  padding: EdgeInsets.fromLTRB(
                    settings.horizontalPadding,
                    4,
                    settings.horizontalPadding,
                    10,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        _chapters.isEmpty
                            ? ''
                            : '${_chapterIndex + 1}/${_chapters.length} 章 · ${(((_chapterIndex + 1) / _chapters.length) * 100).toStringAsFixed(1)}%',
                        style: TextStyle(
                          fontSize: 12,
                          color: preset.secondaryText,
                        ),
                      ),
                      Row(
                        children: [
                          if (settings.showTime) ...[
                            Text(
                              _currentTimeString(),
                              style: TextStyle(
                                fontSize: 12,
                                color: preset.secondaryText,
                              ),
                            ),
                            const SizedBox(width: 10),
                          ],
                          Text(
                            '${_pageIndex + 1}/${_pages.length}',
                            style: TextStyle(
                              fontSize: 12,
                              color: preset.secondaryText,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildTopOverlay(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Positioned(
      top: 0,
      left: 0,
      right: 0,
      child: Material(
        color: cs.surface.withValues(alpha: 0.96),
        elevation: 2,
        child: SafeArea(
          bottom: false,
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_rounded),
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _book.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 15,
                      ),
                    ),
                    Text(
                      _book.originName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 11,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '添加云端书签',
                icon: const Icon(Icons.bookmark_add_outlined),
                onPressed: _addCurrentBookmark,
              ),
              IconButton(
                tooltip: _useReplaceRule ? '净化替换：已开启' : '净化替换：已关闭',
                icon: Icon(
                  _useReplaceRule
                      ? Icons.auto_fix_high_rounded
                      : Icons.auto_fix_off_rounded,
                ),
                onPressed: () {
                  setState(() => _useReplaceRule = !_useReplaceRule);
                  _contentCache.remove(_chapterIndex);
                  _loadChapter(_chapterIndex);
                },
              ),
              IconButton(
                tooltip: '换源',
                icon: const Icon(Icons.swap_horiz_rounded),
                onPressed: _showChangeSourceSheet,
              ),
              IconButton(
                tooltip: '刷新本章',
                icon: const Icon(Icons.refresh_rounded),
                onPressed: () =>
                    _loadChapter(_chapterIndex, forceRefresh: true),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBottomOverlay(BuildContext context, ReaderSettings settings) {
    final cs = Theme.of(context).colorScheme;
    final maxChapter = (_chapters.length - 1).clamp(1, 100000);
    final isNight = settings.preset.isDark;

    return Positioned(
      bottom: 0,
      left: 0,
      right: 0,
      child: Material(
        color: cs.surface.withValues(alpha: 0.96),
        elevation: 4,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    TextButton(
                      onPressed: _chapterIndex > 0
                          ? () => _loadChapter(_chapterIndex - 1)
                          : null,
                      child: const Text('上一章'),
                    ),
                    Expanded(
                      child: Slider(
                        value: _chapterIndex
                            .toDouble()
                            .clamp(0, maxChapter.toDouble()),
                        min: 0,
                        max: maxChapter.toDouble(),
                        onChanged: _chapters.length > 1
                            ? (val) {
                                setState(() => _chapterIndex = val.round());
                              }
                            : null,
                        onChangeEnd: _chapters.length > 1
                            ? (val) => _loadChapter(val.round())
                            : null,
                      ),
                    ),
                    TextButton(
                      onPressed: _chapterIndex + 1 < _chapters.length
                          ? () => _loadChapter(_chapterIndex + 1)
                          : null,
                      child: const Text('下一章'),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    _BottomMenuButton(
                      icon: Icons.format_list_bulleted_rounded,
                      label: '目录/书签',
                      onTap: _showTocAndBookmarkSheet,
                    ),
                    _BottomMenuButton(
                      icon: isNight
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      label: isNight ? '日间' : '夜间',
                      onTap: () {
                        widget.appState.updateReaderSettings(
                          settings.copyWith(
                            themeIndex: isNight ? 0 : kReaderThemes.length - 1,
                            useCustomColors: false,
                          ),
                        );
                      },
                    ),
                    _BottomMenuButton(
                      icon: Icons.tune_rounded,
                      label: '界面与字体',
                      onTap: _showReaderSettingsSheet,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BottomMenuButton extends StatelessWidget {
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  const _BottomMenuButton({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(14),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 22),
            const SizedBox(height: 4),
            Text(label, style: const TextStyle(fontSize: 12)),
          ],
        ),
      ),
    );
  }
}
