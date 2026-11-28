import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class _PageBlock {
  final String text;
  final bool isTitle;
  final double indentWidth;
  final double bottomSpacing;

  const _PageBlock({
    required this.text,
    this.isTitle = false,
    this.indentWidth = 0.0,
    this.bottomSpacing = 0.0,
  });
}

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
  List<List<_PageBlock>> _pages = [];
  String _rawText = '';
  bool _loading = true;
  String? _error;

  bool _showMenu = false;
  late bool _useReplaceRule;
  late final DateTime _sessionStart;

  PageController? _pageController;
  final ScrollController _scrollController = ScrollController();
  final FocusNode _keyboardFocusNode = FocusNode();
  int _chapterLoadEpoch = 0;

  Size _lastBodySize = Size.zero;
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
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    final isNext = key == LogicalKeyboardKey.arrowRight ||
        key == LogicalKeyboardKey.arrowDown ||
        key == LogicalKeyboardKey.pageDown ||
        key == LogicalKeyboardKey.space;
    final isPrev = key == LogicalKeyboardKey.arrowLeft ||
        key == LogicalKeyboardKey.arrowUp ||
        key == LogicalKeyboardKey.pageUp;
    if (!isNext && !isPrev) return KeyEventResult.ignored;

    if (widget.appState.readerSettings.isScrollMode) {
      if (_scrollController.hasClients) {
        final pos = _scrollController.position;
        final delta = (pos.viewportDimension * 0.82).clamp(120.0, 2000.0);
        final target = (pos.pixels + (isNext ? delta : -delta))
            .clamp(pos.minScrollExtent, pos.maxScrollExtent);
        _scrollController.animateTo(
          target,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
        );
      }
    } else {
      if (isNext) {
        _nextPage();
      } else {
        _prevPage();
      }
    }
    return KeyEventResult.handled;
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

  Future<void> _initReader({bool forceReloadChapters = false}) async {
    if (!forceReloadChapters &&
        widget.initialChapters != null &&
        widget.initialChapters!.isNotEmpty) {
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
      if (list.isNotEmpty) {
        await widget.appState.offlineCache.saveChapters(_book.bookUrl, list);
      }
      if (!mounted) return;
      _chapters = list;
      if (_chapterIndex >= _chapters.length && _chapters.isNotEmpty) {
        _chapterIndex = _chapters.length - 1;
      }
      if (_chapterIndex < 0) _chapterIndex = 0;
      await _loadChapter(_chapterIndex, initialRatio: _book.durChapterPos);
    } catch (e) {
      // Offline fallback: load cached chapter list from local disk.
      final cachedChapters =
          await widget.appState.offlineCache.loadChapters(_book.bookUrl);
      if (!mounted) return;
      if (cachedChapters.isNotEmpty) {
        _chapters = cachedChapters;
        if (_chapterIndex >= _chapters.length) {
          _chapterIndex = _chapters.length - 1;
        }
        if (_chapterIndex < 0) _chapterIndex = 0;
        await _loadChapter(_chapterIndex, initialRatio: _book.durChapterPos);
        return;
      }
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

    final epoch = ++_chapterLoadEpoch;

    setState(() {
      _chapterIndex = index;
      _loading = true;
      _error = null;
    });

    try {
      String? text;
      if (!forceRefresh && _contentCache.containsKey(index)) {
        text = _contentCache[index];
      }
      if (text == null && !forceRefresh) {
        final diskText = await widget.appState.offlineCache
            .loadChapterContent(_book.bookUrl, index);
        if (!mounted || epoch != _chapterLoadEpoch) return;
        if (diskText != null && diskText.isNotEmpty) {
          text = diskText;
          _contentCache[index] = diskText;
        }
      }
      if (text == null) {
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
        if (!mounted || epoch != _chapterLoadEpoch) return;
        _contentCache[index] = text;
        await widget.appState.offlineCache
            .saveChapterContent(_book.bookUrl, index, text);
      }

      if (!mounted || epoch != _chapterLoadEpoch) return;
      _rawText = text;
      _lastSettingsHash = 0;
      _pages = [];

      if (_lastBodySize != Size.zero) {
        _paginate(_lastBodySize);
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
      if (!mounted || epoch != _chapterLoadEpoch) return;
      setState(() {
        _loading = false;
        _error = '加载正文失败: $e';
      });
    }
  }

  void _resetPageController(int initialPage) {
    final old = _pageController;
    _pageController = PageController(initialPage: initialPage);
    if (old != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        old.dispose();
      });
    }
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
      await widget.appState.offlineCache
          .saveChapterContent(_book.bookUrl, index, text);
    } catch (_) {}
  }

  List<String> _extractParagraphs(String raw) {
    final list = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((e) => e.replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), ''))
        .where((e) => e.isNotEmpty)
        .toList();
    if (list.isEmpty) return ['（本章内容为空）'];
    return list;
  }

  TextStyle _bodyTextStyle(ReaderSettings settings, Color color) {
    final isCustomFont = settings.fontFamily.startsWith('custom_font_');
    Color effectiveColor = color;
    List<Shadow>? fauxBoldShadows;

    if (isCustomFont) {
      if (settings.fontWeightIndex == 0) {
        effectiveColor = color.withValues(alpha: 0.78);
      } else if (settings.fontWeightIndex == 2) {
        fauxBoldShadows = [
          Shadow(color: color, offset: const Offset(0.4, 0)),
          Shadow(color: color, offset: const Offset(0, 0.2)),
        ];
      } else if (settings.fontWeightIndex == 3) {
        fauxBoldShadows = [
          Shadow(color: color, offset: const Offset(0.7, 0)),
          Shadow(color: color, offset: const Offset(-0.25, 0)),
          Shadow(color: color, offset: const Offset(0, 0.35)),
        ];
      }
    }

    String? resolvedFamily;
    if (settings.fontFamily.isEmpty) {
      resolvedFamily = Platform.isWindows ? 'Microsoft YaHei UI' : null;
    } else if (Platform.isWindows) {
      switch (settings.fontFamily) {
        case 'serif':
          resolvedFamily = 'SimSun';
          break;
        case 'sans-serif':
          resolvedFamily = 'Microsoft YaHei UI';
          break;
        case 'monospace':
          resolvedFamily = 'NSimSun';
          break;
        default:
          resolvedFamily = settings.fontFamily;
      }
    } else {
      resolvedFamily = settings.fontFamily;
    }

    return TextStyle(
      fontSize: settings.fontSize,
      fontWeight: settings.fontWeight,
      height: settings.lineHeight,
      letterSpacing: settings.letterSpacing,
      fontFamily: resolvedFamily,
      fontFamilyFallback: Platform.isWindows
          ? const ['Microsoft YaHei UI', 'Microsoft YaHei', 'SimSun']
          : null,
      locale: const Locale('zh', 'CN'),
      color: effectiveColor,
      shadows: fauxBoldShadows,
    );
  }

  TextStyle _titleTextStyle(ReaderSettings settings, Color color) {
    return _bodyTextStyle(settings, color).copyWith(
      fontSize: settings.fontSize + 4,
      fontWeight: FontWeight.bold,
      height: 1.4,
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

  double _measureBlockHeight({
    required TextPainter painter,
    required String text,
    required TextStyle style,
    required double maxWidth,
    required double indentWidth,
    required TextAlign align,
  }) {
    painter.textAlign = align;
    if (indentWidth > 0) {
      painter.text = TextSpan(
        style: style,
        children: [
          WidgetSpan(
            alignment: PlaceholderAlignment.baseline,
            baseline: TextBaseline.alphabetic,
            child: SizedBox(width: indentWidth, height: 1),
          ),
          TextSpan(text: text),
        ],
      );
      painter.setPlaceholderDimensions([
        PlaceholderDimensions(
          size: Size(indentWidth, 1),
          alignment: PlaceholderAlignment.baseline,
          baseline: TextBaseline.alphabetic,
        ),
      ]);
    } else {
      painter.text = TextSpan(text: text, style: style);
      painter.setPlaceholderDimensions(const []);
    }
    painter.layout(maxWidth: maxWidth);
    return painter.height;
  }

  void _paginate(Size bodySize) {
    final settings = widget.appState.readerSettings;
    final hash = Object.hash(
      bodySize.width.round(),
      bodySize.height.round(),
      settings.fontSize,
      settings.fontWeightIndex,
      settings.lineHeight,
      settings.letterSpacing,
      settings.paragraphSpacing,
      settings.paragraphIndent,
      settings.paddingLeft,
      settings.paddingRight,
      settings.paddingTop,
      settings.paddingBottom,
      settings.justifyText,
      settings.fontFamily,
      _rawText.hashCode,
      _currentChapterTitle.hashCode,
    );
    if (hash == _lastSettingsHash && _pages.isNotEmpty) return;

    _lastBodySize = bodySize;
    _lastSettingsHash = hash;

    final maxWidth =
        (bodySize.width - settings.paddingLeft - settings.paddingRight)
            .clamp(120.0, 2000.0);
    final maxHeight =
        (bodySize.height - settings.paddingTop - settings.paddingBottom - 4.0)
            .clamp(120.0, 3000.0);

    final bodyStyle = _bodyTextStyle(settings, settings.preset.text);
    final titleStyle = _titleTextStyle(settings, settings.preset.text);
    final bodyAlign =
        settings.justifyText ? TextAlign.justify : TextAlign.left;
    final indentWidth = settings.paragraphIndent > 0
        ? (settings.fontSize + settings.letterSpacing) *
            settings.paragraphIndent
        : 0.0;

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    );

    final singleLineHeight = _measureBlockHeight(
      painter: painter,
      text: '测',
      style: bodyStyle,
      maxWidth: maxWidth,
      indentWidth: 0,
      align: TextAlign.left,
    );

    final pages = <List<_PageBlock>>[];
    var currentPage = <_PageBlock>[];
    var remainingHeight = maxHeight;

    void flushPage() {
      if (currentPage.isNotEmpty) {
        pages.add(currentPage);
        currentPage = <_PageBlock>[];
      }
      remainingHeight = maxHeight;
    }

    void layoutParagraph(String text, {required bool isTitle}) {
      final style = isTitle ? titleStyle : bodyStyle;
      final align = isTitle ? TextAlign.left : bodyAlign;
      final paraSpacing =
          isTitle ? (settings.paragraphSpacing + 8.0) : settings.paragraphSpacing;
      var cursor = 0;
      var isFirstChunk = true;

      while (cursor < text.length) {
        final chunkIndent = (!isTitle && isFirstChunk) ? indentWidth : 0.0;
        final rest = text.substring(cursor);
        final fullH = _measureBlockHeight(
          painter: painter,
          text: rest,
          style: style,
          maxWidth: maxWidth,
          indentWidth: chunkIndent,
          align: align,
        );

        if (fullH <= remainingHeight) {
          currentPage.add(
            _PageBlock(
              text: rest,
              isTitle: isTitle,
              indentWidth: chunkIndent,
              bottomSpacing: paraSpacing,
            ),
          );
          remainingHeight -= (fullH + paraSpacing);
          if (remainingHeight < singleLineHeight) {
            flushPage();
          }
          return;
        }

        final minH = isTitle
            ? _measureBlockHeight(
                painter: painter,
                text: rest.substring(0, 1),
                style: style,
                maxWidth: maxWidth,
                indentWidth: chunkIndent,
                align: align,
              )
            : singleLineHeight;

        if (remainingHeight < minH && currentPage.isNotEmpty) {
          flushPage();
          continue;
        }

        // Binary search the longest prefix that fits completely in remainingHeight.
        var low = 1;
        var high = rest.length;
        var best = 0;

        while (low <= high) {
          final mid = (low + high) >> 1;
          final h = _measureBlockHeight(
            painter: painter,
            text: rest.substring(0, mid),
            style: style,
            maxWidth: maxWidth,
            indentWidth: chunkIndent,
            align: align,
          );
          if (h <= remainingHeight) {
            best = mid;
            low = mid + 1;
          } else {
            high = mid - 1;
          }
        }

        if (best <= 0) {
          if (currentPage.isNotEmpty) {
            flushPage();
            continue;
          }
          best = 1;
        }

        final chunk = rest.substring(0, best);
        currentPage.add(
          _PageBlock(
            text: chunk,
            isTitle: isTitle,
            indentWidth: chunkIndent,
            bottomSpacing: 0,
          ),
        );
        cursor += best;
        isFirstChunk = false;
        flushPage();
      }
    }

    layoutParagraph(_currentChapterTitle, isTitle: true);
    for (final para in _extractParagraphs(_rawText)) {
      layoutParagraph(para, isTitle: false);
    }

    if (currentPage.isNotEmpty) {
      pages.add(currentPage);
    }

    _pages = pages.isEmpty
        ? [
            [const _PageBlock(text: '（空章节）')]
          ]
        : pages;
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
    if (_loading) return;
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
    if (_loading) return;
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

  void _handleTapZone(Offset localPos, Size areaSize) {
    if (_showMenu) {
      _toggleMenu();
      return;
    }
    final col = (localPos.dx / areaSize.width * 3).floor().clamp(0, 2);
    final row = (localPos.dy / areaSize.height * 3).floor().clamp(0, 2);
    final zoneIndex = row * 3 + col;
    final action = widget.appState.readerSettings.actionForZone(zoneIndex);

    switch (action) {
      case TapZoneAction.prevPage:
        _prevPage();
      case TapZoneAction.nextPage:
        _nextPage();
      case TapZoneAction.menu:
        _toggleMenu();
      case TapZoneAction.prevChapter:
        if (_chapterIndex > 0) _loadChapter(_chapterIndex - 1);
      case TapZoneAction.nextChapter:
        if (_chapterIndex + 1 < _chapters.length) {
          _loadChapter(_chapterIndex + 1);
        }
      case TapZoneAction.none:
        break;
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

  void _pickTapZoneAction(int zoneIndex) {
    const zoneNames = [
      '左上', '中上', '右上',
      '左中', '正中', '右中',
      '左下', '中下', '右下',
    ];
    final current = widget.appState.readerSettings.actionForZone(zoneIndex);

    showDialog(
      context: context,
      builder: (ctx) {
        return SimpleDialog(
          title: Text('设置「${zoneNames[zoneIndex]}」点击动作'),
          children: TapZoneAction.values.map((act) {
            final selected = act == current;
            return SimpleDialogOption(
              onPressed: () {
                final nextZones =
                    List<int>.from(widget.appState.readerSettings.tapZoneActions);
                while (nextZones.length < 9) {
                  nextZones.add(kDefaultTapZoneActions[nextZones.length]);
                }
                nextZones[zoneIndex] = act.index;
                widget.appState.updateReaderSettings(
                  widget.appState.readerSettings
                      .copyWith(tapZoneActions: nextZones),
                );
                Navigator.pop(ctx);
              },
              child: Row(
                children: [
                  Expanded(child: Text(act.label)),
                  if (selected) const Icon(Icons.check_rounded, size: 18),
                ],
              ),
            );
          }).toList(),
        );
      },
    );
  }

  Widget _headerFooterSlotRow({
    required String label,
    required HeaderFooterItem value,
    required ValueChanged<HeaderFooterItem> onChanged,
  }) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        children: [
          SizedBox(
            width: 72,
            child: Text(
              label,
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
            ),
          ),
          Expanded(
            child: DropdownButtonFormField<HeaderFooterItem>(
              value: value,
              isDense: true,
              decoration: InputDecoration(
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              items: HeaderFooterItem.values
                  .map(
                    (item) => DropdownMenuItem<HeaderFooterItem>(
                      value: item,
                      child: Text(
                        item.label,
                        style: const TextStyle(fontSize: 13),
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (v) {
                if (v != null) onChanged(v);
              },
            ),
          ),
        ],
      ),
    );
  }

  void _showTypographyFloatingWindow() {
    if (_showMenu) {
      setState(() => _showMenu = false);
      _setImmersive(true);
    }
    showDialog(
      context: context,
      barrierColor: Colors.transparent,
      barrierDismissible: true,
      builder: (ctx) {
        return Dialog(
          backgroundColor: Colors.transparent,
          elevation: 0,
          insetPadding:
              const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: DefaultTabController(
            length: 3,
            child: AnimatedBuilder(
              animation: widget.appState,
              builder: (_, __) {
                final s = widget.appState.readerSettings;
                final customFonts = widget.appState.customFonts;
                final cs = Theme.of(ctx).colorScheme;
                final maxH =
                    (MediaQuery.of(ctx).size.height * 0.44).clamp(280.0, 440.0);

                return ConstrainedBox(
                  constraints: BoxConstraints(
                    maxWidth: 460,
                    maxHeight: maxH,
                  ),
                  child: Material(
                    color: cs.surface.withValues(alpha: 0.94),
                    elevation: 10,
                    shadowColor: Colors.black.withValues(alpha: 0.25),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: cs.outlineVariant.withValues(alpha: 0.6),
                      ),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Row(
                          children: [
                            const Expanded(
                              child: TabBar(
                                isScrollable: false,
                                labelStyle: TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                ),
                                tabs: [
                                  Tab(text: '字体排版'),
                                  Tab(text: '边距设置'),
                                  Tab(text: '页眉页脚'),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '关闭',
                              visualDensity: VisualDensity.compact,
                              icon: const Icon(Icons.close_rounded, size: 20),
                              onPressed: () => Navigator.pop(ctx),
                            ),
                            const SizedBox(width: 4),
                          ],
                        ),
                        Expanded(
                          child: TabBarView(
                            children: [
                              // Sub-tab 0: Fonts & Typography
                              ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 16, 16),
                                children: [
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        '阅读字体',
                                        style: TextStyle(
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      Row(
                                        children: [
                                          TextButton.icon(
                                            onPressed: _importLocalFont,
                                            icon: const Icon(
                                              Icons.folder_open_rounded,
                                              size: 15,
                                            ),
                                            label: const Text(
                                              '本地',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          TextButton.icon(
                                            onPressed: _showUrlFontDialog,
                                            icon: const Icon(
                                              Icons.link_rounded,
                                              size: 15,
                                            ),
                                            label: const Text(
                                              '网络',
                                              style: TextStyle(fontSize: 12),
                                            ),
                                          ),
                                          TextButton.icon(
                                            onPressed: widget.appState.syncingFonts
                                                ? null
                                                : () async {
                                                    final msg = await widget
                                                        .appState
                                                        .syncFontsWithCloud(
                                                      applyRemoteActiveFont:
                                                          true,
                                                    );
                                                    if (mounted &&
                                                        msg != null) {
                                                      ScaffoldMessenger.of(
                                                              context)
                                                          .showSnackBar(
                                                        SnackBar(
                                                          content: Text(msg),
                                                        ),
                                                      );
                                                    }
                                                  },
                                            icon: const Icon(
                                              Icons.cloud_sync_rounded,
                                              size: 15,
                                            ),
                                            label: Text(
                                              widget.appState.syncingFonts
                                                  ? '同步中'
                                                  : '云同步',
                                              style:
                                                  const TextStyle(fontSize: 12),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                  Wrap(
                                    spacing: 8,
                                    runSpacing: 6,
                                    children: [
                                      _fontChip('系统默认', '', s),
                                      _fontChip('衬线体', 'serif', s),
                                      _fontChip('无衬线', 'sans-serif', s),
                                      _fontChip('等宽体', 'monospace', s),
                                      ...customFonts.map((f) {
                                        return InputChip(
                                          label: Text(f.displayName),
                                          selected:
                                              s.fontFamily == f.familyName,
                                          onSelected: (_) {
                                            widget.appState
                                                .updateReaderSettings(
                                              s.copyWith(
                                                fontFamily: f.familyName,
                                              ),
                                            );
                                          },
                                          onDeleted: () {
                                            widget.appState
                                                .removeCustomFont(f);
                                          },
                                        );
                                      }),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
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
                                  const Text(
                                    '字重 / 加粗',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<int>(
                                      showSelectedIcon: false,
                                      style: const ButtonStyle(
                                        visualDensity: VisualDensity.compact,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      segments: const [
                                        ButtonSegment(
                                          value: 0,
                                          label: Text('偏细',
                                              maxLines: 1, softWrap: false),
                                        ),
                                        ButtonSegment(
                                          value: 1,
                                          label: Text('常规',
                                              maxLines: 1, softWrap: false),
                                        ),
                                        ButtonSegment(
                                          value: 2,
                                          label: Text('中粗',
                                              maxLines: 1, softWrap: false),
                                        ),
                                        ButtonSegment(
                                          value: 3,
                                          label: Text('加粗',
                                              maxLines: 1, softWrap: false),
                                        ),
                                      ],
                                      selected: {s.fontWeightIndex},
                                      onSelectionChanged: (val) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(
                                              fontWeightIndex: val.first),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 10),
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
                                    max: 40,
                                    divisions: 40,
                                    display: '${s.paragraphSpacing.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(paragraphSpacing: v)),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    '段首缩进',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  const SizedBox(height: 6),
                                  SizedBox(
                                    width: double.infinity,
                                    child: SegmentedButton<int>(
                                      showSelectedIcon: false,
                                      style: const ButtonStyle(
                                        visualDensity: VisualDensity.compact,
                                        tapTargetSize:
                                            MaterialTapTargetSize.shrinkWrap,
                                      ),
                                      segments: const [
                                        ButtonSegment(
                                          value: 0,
                                          label: Text('无缩进',
                                              maxLines: 1, softWrap: false),
                                        ),
                                        ButtonSegment(
                                          value: 2,
                                          label: Text('缩进 2 字',
                                              maxLines: 1, softWrap: false),
                                        ),
                                        ButtonSegment(
                                          value: 4,
                                          label: Text('缩进 4 字',
                                              maxLines: 1, softWrap: false),
                                        ),
                                      ],
                                      selected: {s.paragraphIndent},
                                      onSelectionChanged: (val) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(
                                              paragraphIndent: val.first),
                                        );
                                      },
                                    ),
                                  ),
                                  const SizedBox(height: 4),
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('文字两端对齐'),
                                    value: s.justifyText,
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(justifyText: v)),
                                  ),
                                ],
                              ),

                              // Sub-tab 1: Independent Top/Bottom/Left/Right Margins
                              ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 10, 16, 16),
                                children: [
                                  const Text(
                                    '正文边距',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  _sliderSetting(
                                    label: '上边距',
                                    value: s.paddingTop.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.paddingTop.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(paddingTop: v)),
                                  ),
                                  _sliderSetting(
                                    label: '下边距',
                                    value: s.paddingBottom.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.paddingBottom.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(paddingBottom: v)),
                                  ),
                                  _sliderSetting(
                                    label: '左边距',
                                    value: s.paddingLeft.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.paddingLeft.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(paddingLeft: v)),
                                  ),
                                  _sliderSetting(
                                    label: '右边距',
                                    value: s.paddingRight.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.paddingRight.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(paddingRight: v)),
                                  ),
                                  const Divider(height: 18),
                                  Row(
                                    mainAxisAlignment:
                                        MainAxisAlignment.spaceBetween,
                                    children: [
                                      const Text(
                                        '页眉边距',
                                        style: TextStyle(
                                            fontWeight: FontWeight.bold),
                                      ),
                                      TextButton(
                                        onPressed: () {
                                          widget.appState.updateReaderSettings(
                                            s.copyWith(
                                              headerPaddingLeft: s.paddingLeft,
                                              headerPaddingRight:
                                                  s.paddingRight,
                                              footerPaddingLeft: s.paddingLeft,
                                              footerPaddingRight:
                                                  s.paddingRight,
                                            ),
                                          );
                                        },
                                        child: const Text(
                                          '左右对齐正文',
                                          style: TextStyle(fontSize: 12),
                                        ),
                                      ),
                                    ],
                                  ),
                                  _sliderSetting(
                                    label: '上边距',
                                    value:
                                        s.headerPaddingTop.clamp(0.0, 48.0),
                                    min: 0,
                                    max: 48,
                                    divisions: 48,
                                    display: '${s.headerPaddingTop.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(headerPaddingTop: v)),
                                  ),
                                  _sliderSetting(
                                    label: '下边距',
                                    value:
                                        s.headerPaddingBottom.clamp(0.0, 32.0),
                                    min: 0,
                                    max: 32,
                                    divisions: 32,
                                    display:
                                        '${s.headerPaddingBottom.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(s.copyWith(
                                            headerPaddingBottom: v)),
                                  ),
                                  _sliderSetting(
                                    label: '左边距',
                                    value:
                                        s.headerPaddingLeft.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.headerPaddingLeft.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(headerPaddingLeft: v)),
                                  ),
                                  _sliderSetting(
                                    label: '右边距',
                                    value:
                                        s.headerPaddingRight.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.headerPaddingRight.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(headerPaddingRight: v)),
                                  ),
                                  const Divider(height: 18),
                                  const Text(
                                    '页脚边距',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  _sliderSetting(
                                    label: '上边距',
                                    value:
                                        s.footerPaddingTop.clamp(0.0, 32.0),
                                    min: 0,
                                    max: 32,
                                    divisions: 32,
                                    display: '${s.footerPaddingTop.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(footerPaddingTop: v)),
                                  ),
                                  _sliderSetting(
                                    label: '下边距',
                                    value:
                                        s.footerPaddingBottom.clamp(0.0, 48.0),
                                    min: 0,
                                    max: 48,
                                    divisions: 48,
                                    display:
                                        '${s.footerPaddingBottom.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(s.copyWith(
                                            footerPaddingBottom: v)),
                                  ),
                                  _sliderSetting(
                                    label: '左边距',
                                    value:
                                        s.footerPaddingLeft.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.footerPaddingLeft.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(footerPaddingLeft: v)),
                                  ),
                                  _sliderSetting(
                                    label: '右边距',
                                    value:
                                        s.footerPaddingRight.clamp(0.0, 60.0),
                                    min: 0,
                                    max: 60,
                                    divisions: 60,
                                    display: '${s.footerPaddingRight.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(footerPaddingRight: v)),
                                  ),
                                ],
                              ),

                              // Sub-tab 2: Header & Footer Display Options
                              ListView(
                                padding:
                                    const EdgeInsets.fromLTRB(16, 8, 16, 16),
                                children: [
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      '显示顶部页眉',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    value: s.showHeader,
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(showHeader: v)),
                                  ),
                                  if (s.showHeader) ...[
                                    _headerFooterSlotRow(
                                      label: '页眉左侧',
                                      value: s.headerLeft,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(headerLeft: v)),
                                    ),
                                    _headerFooterSlotRow(
                                      label: '页眉居中',
                                      value: s.headerCenter,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(headerCenter: v)),
                                    ),
                                    _headerFooterSlotRow(
                                      label: '页眉右侧',
                                      value: s.headerRight,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(headerRight: v)),
                                    ),
                                  ],
                                  const Divider(height: 18),
                                  SwitchListTile(
                                    dense: true,
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text(
                                      '显示底部页脚',
                                      style: TextStyle(
                                          fontWeight: FontWeight.w600),
                                    ),
                                    value: s.showFooter,
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(
                                            s.copyWith(showFooter: v)),
                                  ),
                                  if (s.showFooter) ...[
                                    _headerFooterSlotRow(
                                      label: '页脚左侧',
                                      value: s.footerLeft,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(footerLeft: v)),
                                    ),
                                    _headerFooterSlotRow(
                                      label: '页脚居中',
                                      value: s.footerCenter,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(footerCenter: v)),
                                    ),
                                    _headerFooterSlotRow(
                                      label: '页脚右侧',
                                      value: s.footerRight,
                                      onChanged: (v) => widget.appState
                                          .updateReaderSettings(
                                              s.copyWith(footerRight: v)),
                                    ),
                                  ],
                                  const Divider(height: 18),
                                  _sliderSetting(
                                    label: '字号',
                                    value: s.headerFooterFontSize
                                        .clamp(9.0, 18.0),
                                    min: 9,
                                    max: 18,
                                    divisions: 9,
                                    display:
                                        '${s.headerFooterFontSize.round()}',
                                    onChanged: (v) => widget.appState
                                        .updateReaderSettings(s.copyWith(
                                            headerFooterFontSize: v)),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        );
      },
    );
  }

  void _showReaderSettingsSheet({int initialTab = 0}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      barrierColor: Colors.transparent,
      elevation: 8,
      showDragHandle: true,
      builder: (ctx) {
        return DefaultTabController(
          length: 2,
          initialIndex: initialTab.clamp(0, 1),
          child: AnimatedBuilder(
            animation: widget.appState,
            builder: (_, __) {
              final s = widget.appState.readerSettings;
              final isNight = s.preset.isDark;
              final cs = Theme.of(ctx).colorScheme;

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.38,
                child: Column(
                  children: [
                    const TabBar(
                      tabs: [
                        Tab(text: '背景与主题'),
                        Tab(text: '翻页与点击'),
                      ],
                    ),
                    Expanded(
                      child: TabBarView(
                        children: [
                          // Tab 0: Background, Theme & Day/Night Toggle
                          ListView(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                            children: [
                              Card(
                                elevation: 0,
                                color: cs.surfaceContainerHighest
                                    .withValues(alpha: 0.6),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(16),
                                ),
                                child: SwitchListTile(
                                  secondary: Icon(
                                    isNight
                                        ? Icons.dark_mode_rounded
                                        : Icons.light_mode_rounded,
                                  ),
                                  title: const Text(
                                    '夜间阅读模式',
                                    style:
                                        TextStyle(fontWeight: FontWeight.w600),
                                  ),
                                  subtitle: Text(isNight ? '当前：夜间护眼' : '当前：日间模式'),
                                  value: isNight,
                                  onChanged: (night) {
                                    widget.appState.updateReaderSettings(
                                      s.copyWith(
                                        themeIndex: night
                                            ? kReaderThemes.length - 1
                                            : 0,
                                        useCustomColors: false,
                                      ),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 16),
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
                                  s.useCustomColors
                                      ? '当前使用自定义配色'
                                      : '点击输入 HEX 色值',
                                ),
                                trailing: FilledButton.tonal(
                                  onPressed: _showCustomReaderColorsDialog,
                                  child: const Text('设置'),
                                ),
                              ),
                            ],
                          ),

                          // Tab 1: Page turn & 3x3 Tap Zone Grid
                          ListView(
                            padding: const EdgeInsets.fromLTRB(20, 14, 20, 24),
                            children: [
                              const Text(
                                '翻页模式',
                                style: TextStyle(fontWeight: FontWeight.bold),
                              ),
                              const SizedBox(height: 10),
                              SizedBox(
                                width: double.infinity,
                                child: SegmentedButton<PageTurnMode>(
                                  showSelectedIcon: false,
                                  style: const ButtonStyle(
                                    visualDensity: VisualDensity.compact,
                                    tapTargetSize:
                                        MaterialTapTargetSize.shrinkWrap,
                                  ),
                                  segments: const [
                                    ButtonSegment(
                                      value: PageTurnMode.slide,
                                      label: Text('左右滑动',
                                          maxLines: 1, softWrap: false),
                                    ),
                                    ButtonSegment(
                                      value: PageTurnMode.none,
                                      label: Text('无动画',
                                          maxLines: 1, softWrap: false),
                                    ),
                                    ButtonSegment(
                                      value: PageTurnMode.scroll,
                                      label: Text('上下滚动',
                                          maxLines: 1, softWrap: false),
                                    ),
                                  ],
                                  selected: {s.pageTurnMode},
                                  onSelectionChanged: (val) {
                                    widget.appState.updateReaderSettings(
                                      s.copyWith(pageTurnMode: val.first),
                                    );
                                  },
                                ),
                              ),
                              const SizedBox(height: 18),
                              Row(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  const Text(
                                    '九宫格点击区域自定义',
                                    style:
                                        TextStyle(fontWeight: FontWeight.bold),
                                  ),
                                  TextButton(
                                    onPressed: () {
                                      widget.appState.updateReaderSettings(
                                        s.copyWith(
                                          tapZoneActions:
                                              List<int>.from(
                                                  kDefaultTapZoneActions),
                                        ),
                                      );
                                    },
                                    child: const Text('恢复默认'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              GridView.builder(
                                shrinkWrap: true,
                                physics: const NeverScrollableScrollPhysics(),
                                itemCount: 9,
                                gridDelegate:
                                    const SliverGridDelegateWithFixedCrossAxisCount(
                                  crossAxisCount: 3,
                                  mainAxisSpacing: 8,
                                  crossAxisSpacing: 8,
                                  childAspectRatio: 1.8,
                                ),
                                itemBuilder: (_, idx) {
                                  const zoneLabels = [
                                    '左上', '中上', '右上',
                                    '左中', '正中', '右中',
                                    '左下', '中下', '右下',
                                  ];
                                  final act = s.actionForZone(idx);
                                  final isMenu = act == TapZoneAction.menu;
                                  return InkWell(
                                    borderRadius: BorderRadius.circular(14),
                                    onTap: () => _pickTapZoneAction(idx),
                                    child: Container(
                                      decoration: BoxDecoration(
                                        color: isMenu
                                            ? cs.primaryContainer
                                            : cs.surfaceContainerHighest,
                                        borderRadius: BorderRadius.circular(14),
                                        border: Border.all(
                                          color: isMenu
                                              ? cs.primary
                                              : cs.outlineVariant,
                                        ),
                                      ),
                                      alignment: Alignment.center,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          Text(
                                            act.label,
                                            style: TextStyle(
                                              fontSize: 13,
                                              fontWeight: FontWeight.bold,
                                              color: isMenu
                                                  ? cs.onPrimaryContainer
                                                  : cs.onSurface,
                                            ),
                                          ),
                                          Text(
                                            zoneLabels[idx],
                                            style: TextStyle(
                                              fontSize: 10,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  );
                                },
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
                                      final oldBookUrl = _book.bookUrl;
                                      _book = updated ?? item;
                                      _chapters = [];
                                      _contentCache.clear();
                                      await widget.appState.offlineCache
                                          .clearBookCache(oldBookUrl);
                                      await widget.appState.refreshAll();
                                      await _initReader(
                                        forceReloadChapters: true,
                                      );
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

  void _showParagraphActions(String paragraphText) {
    final trimmed = paragraphText.trim();
    if (trimmed.isEmpty) return;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  trimmed,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: Theme.of(ctx).textTheme.bodySmall?.copyWith(
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                ),
                const SizedBox(height: 12),
                const Divider(height: 1),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.auto_fix_high_rounded),
                  title: const Text('一键去广告（新建净化替换规则）'),
                  subtitle: const Text('同步到 NAS，自动隐藏该广告文本'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showQuickReplaceRuleDialog(trimmed);
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.copy_rounded),
                  title: const Text('复制本段文字'),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await Clipboard.setData(ClipboardData(text: trimmed));
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('已复制到剪贴板')),
                      );
                    }
                  },
                ),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.bookmark_add_outlined),
                  title: const Text('在此添加云端书签'),
                  onTap: () {
                    Navigator.pop(ctx);
                    _addCurrentBookmark();
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  void _showQuickReplaceRuleDialog(String initialPattern) {
    final nameCtrl = TextEditingController(
      text: '去广告-${_book.name}-${DateTime.now().millisecondsSinceEpoch % 10000}',
    );
    final patternCtrl = TextEditingController(text: initialPattern);
    final replaceCtrl = TextEditingController();
    var onlyThisBook = true;
    var isRegex = false;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: const Text('一键去广告 / 净化替换'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: '规则名称',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: patternCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '要隐藏的广告内容（可手动精简）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: replaceCtrl,
                      decoration: const InputDecoration(
                        labelText: '替换为（留空即删除）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text('仅作用于《${_book.name}》'),
                      value: onlyThisBook,
                      onChanged: (v) =>
                          setDlgState(() => onlyThisBook = v == true),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('使用正则表达式'),
                      value: isRegex,
                      onChanged: (v) => setDlgState(() => isRegex = v == true),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('取消'),
                ),
                FilledButton(
                  onPressed: () async {
                    final pattern = patternCtrl.text;
                    final name = nameCtrl.text.trim();
                    if (name.isEmpty || pattern.isEmpty) return;
                    Navigator.pop(ctx);
                    final s = widget.appState.server;
                    try {
                      await widget.appState.api.addOrUpdateReplaceRule(
                        baseUrl: s.baseUrl,
                        accessToken: s.accessToken,
                        rule: ReplaceRuleItem(
                          name: name,
                          pattern: pattern,
                          replacement: replaceCtrl.text,
                          scope: onlyThisBook ? _book.name : '',
                          scopeContent: true,
                          isRegex: isRegex,
                          isEnabled: true,
                        ),
                      );
                      _useReplaceRule = true;
                      _contentCache.remove(_chapterIndex);
                      await widget.appState.offlineCache
                          .clearBookCache(_book.bookUrl);
                      await _loadChapter(_chapterIndex, forceRefresh: false);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('已添加净化规则并刷新本章')),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('添加失败: $e')),
                        );
                      }
                    }
                  },
                  child: const Text('保存并净化'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _showOfflineCacheSheet() async {
    final total = _chapters.length;
    var cached = await widget.appState.offlineCache
        .cachedChapterCount(_book.bookUrl);
    if (!mounted) return;

    var running = false;
    var cancelled = false;
    var done = 0;
    var targetCount = 0;

    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            Future<void> startCache(int count) async {
              if (running || total == 0) return;
              final s = widget.appState.server;
              if (!s.isValid) return;

              final end = (_chapterIndex + count).clamp(0, total);
              final indices = <int>[];
              for (var i = _chapterIndex; i < end; i++) {
                final has = await widget.appState.offlineCache
                    .hasChapterContent(_book.bookUrl, i);
                if (!has) indices.add(i);
              }
              if (indices.isEmpty) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('所选范围的章节已全部缓存过')),
                  );
                }
                return;
              }

              setModalState(() {
                running = true;
                cancelled = false;
                done = 0;
                targetCount = indices.length;
              });

              await widget.appState.offlineCache
                  .saveChapters(_book.bookUrl, _chapters);

              for (final idx in indices) {
                if (cancelled) break;
                try {
                  final text = await widget.appState.api.getBookContent(
                    baseUrl: s.baseUrl,
                    accessToken: s.accessToken,
                    bookSourceUrl: _book.origin,
                    url: _book.bookUrl,
                    index: idx,
                    bookName: _book.name,
                    useReplaceRule: _useReplaceRule,
                  );
                  await widget.appState.offlineCache
                      .saveChapterContent(_book.bookUrl, idx, text);
                  _contentCache[idx] = text;
                } catch (_) {}
                done++;
                if (ctx.mounted) setModalState(() {});
              }

              cached = await widget.appState.offlineCache
                  .cachedChapterCount(_book.bookUrl);
              if (ctx.mounted) {
                setModalState(() => running = false);
              }
            }

            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '离线章节缓存（已缓存 $cached / $total 章）',
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '缓存到手机本地后，坐地铁/断网也能流畅阅读本书',
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(ctx).colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 14),
                    if (running) ...[
                      LinearProgressIndicator(
                        value: targetCount > 0 ? done / targetCount : null,
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text('正在缓存 $done / $targetCount 章...'),
                          TextButton(
                            onPressed: () => cancelled = true,
                            child: const Text('停止'),
                          ),
                        ],
                      ),
                    ] else
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.tonalIcon(
                            onPressed: () => startCache(50),
                            icon: const Icon(Icons.download_rounded),
                            label: const Text('缓存后续 50 章'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => startCache(total),
                            icon: const Icon(Icons.download_for_offline_outlined),
                            label: const Text('缓存剩余全部'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              await widget.appState.offlineCache
                                  .clearBookCache(_book.bookUrl);
                              _contentCache.clear();
                              cached = 0;
                              if (ctx.mounted) setModalState(() {});
                            },
                            icon: const Icon(Icons.delete_outline_rounded),
                            label: const Text('清除本书缓存'),
                          ),
                        ],
                      ),
                    if (!running && cached > 0) ...[
                      const SizedBox(height: 16),
                      const Divider(height: 1),
                      const SizedBox(height: 12),
                      const Text(
                        '导出本地缓存为电子书（含书名、作者、简介与封面）',
                        style: TextStyle(
                          fontWeight: FontWeight.w600,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 10,
                        runSpacing: 10,
                        children: [
                          FilledButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _exportCachedBook(format: 'mobi');
                            },
                            icon: const Icon(Icons.tablet_android_rounded),
                            label: const Text('导出 MOBI (Kindle)'),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _exportCachedBook(format: 'epub');
                            },
                            icon: const Icon(Icons.book_outlined),
                            label: const Text('导出 EPUB'),
                          ),
                          OutlinedButton.icon(
                            onPressed: () async {
                              Navigator.pop(ctx);
                              await _exportCachedBook(format: 'txt');
                            },
                            icon: const Icon(Icons.description_outlined),
                            label: const Text('导出 TXT'),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _exportCachedBook({required String format}) async {
    try {
      final hint = format == 'mobi'
          ? '正在打包 Kindle MOBI（含封面与可点击目录）...'
          : (format == 'epub' ? '正在打包 EPUB（含封面与目录）...' : '正在生成 TXT...');
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(hint)));
      final res = format == 'mobi'
          ? await widget.appState.exporter.exportMobi(
              book: _book,
              resolvedCoverUrl: widget.appState.resolveCover(_book.coverUrl),
              fallbackChapters: _chapters,
            )
          : (format == 'epub'
              ? await widget.appState.exporter.exportEpub(
                  book: _book,
                  resolvedCoverUrl: widget.appState.resolveCover(_book.coverUrl),
                  fallbackChapters: _chapters,
                )
              : await widget.appState.exporter.exportTxt(
                  book: _book,
                  fallbackChapters: _chapters,
                ));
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
            content: Text(
              '已导出 ${res.fileName}（共 ${res.exportedChapters} 章）',
            ),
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

  Widget _buildPageBlockWidget(
    _PageBlock block,
    ReaderSettings settings,
    ReaderThemePreset preset,
  ) {
    final style = block.isTitle
        ? _titleTextStyle(settings, preset.text)
        : _bodyTextStyle(settings, preset.text);
    return GestureDetector(
      onLongPress: block.isTitle ? null : () => _showParagraphActions(block.text),
      child: Padding(
        padding: EdgeInsets.only(bottom: block.bottomSpacing),
        child: RichText(
          textScaler: TextScaler.noScaling,
          textAlign: block.isTitle
              ? TextAlign.left
              : (settings.justifyText ? TextAlign.justify : TextAlign.left),
          text: TextSpan(
            style: style,
            children: [
              if (block.indentWidth > 0)
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: SizedBox(width: block.indentWidth, height: 1),
                ),
              TextSpan(text: block.text),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (_, __) {
        final settings = widget.appState.readerSettings;
        final preset = settings.preset;

        return Focus(
          focusNode: _keyboardFocusNode,
          autofocus: true,
          onKeyEvent: _handleKeyEvent,
          child: Scaffold(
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
                  _buildBottomOverlay(context),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildReaderContent(ReaderSettings settings, ReaderThemePreset preset) {
    if (_loading) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleMenu,
        child: Center(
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
        ),
      );
    }

    if (_error != null) {
      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _toggleMenu,
        child: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.error_outline_rounded,
                  size: 42,
                  color: preset.secondaryText,
                ),
                const SizedBox(height: 12),
                Text(
                  _error!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: preset.text, fontSize: 15),
                ),
                const SizedBox(height: 6),
                Text(
                  '点击屏幕空白处可呼出菜单，或直接换源',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: preset.secondaryText, fontSize: 12),
                ),
                const SizedBox(height: 20),
                Wrap(
                  spacing: 10,
                  runSpacing: 10,
                  alignment: WrapAlignment.center,
                  children: [
                    FilledButton.icon(
                      onPressed: _showChangeSourceSheet,
                      icon: const Icon(Icons.swap_horiz_rounded),
                      label: const Text('一键换源'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: () {
                        if (_chapters.isEmpty) {
                          _initReader(forceReloadChapters: true);
                        } else {
                          _loadChapter(_chapterIndex, forceRefresh: true);
                        }
                      },
                      icon: const Icon(Icons.refresh_rounded),
                      label: const Text('重新加载'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.arrow_back_rounded),
                      label: const Text('返回书架'),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      );
    }

    if (settings.isScrollMode) {
      final paragraphs = _extractParagraphs(_rawText);
      final indentWidth = settings.paragraphIndent > 0
          ? (settings.fontSize + settings.letterSpacing) *
              settings.paragraphIndent
          : 0.0;

      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleMenu,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            settings.paddingLeft,
            settings.paddingTop + 8,
            settings.paddingRight,
            settings.paddingBottom + 28,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildPageBlockWidget(
                _PageBlock(
                  text: _currentChapterTitle,
                  isTitle: true,
                  bottomSpacing: settings.paragraphSpacing + 8,
                ),
                settings,
                preset,
              ),
              ...paragraphs.map(
                (p) => _buildPageBlockWidget(
                  _PageBlock(
                    text: p,
                    indentWidth: indentWidth,
                    bottomSpacing: settings.paragraphSpacing,
                  ),
                  settings,
                  preset,
                ),
              ),
              const SizedBox(height: 24),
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
      builder: (context, outerConstraints) {
        final fullSize = Size(
          outerConstraints.maxWidth,
          outerConstraints.maxHeight,
        );
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTapUp: (details) => _handleTapZone(details.localPosition, fullSize),
          child: Column(
            children: [
              if (settings.showHeader)
                _buildHeaderFooterBar(
                  left: settings.headerLeft,
                  center: settings.headerCenter,
                  right: settings.headerRight,
                  padding: EdgeInsets.fromLTRB(
                    settings.headerPaddingLeft,
                    settings.headerPaddingTop,
                    settings.headerPaddingRight,
                    settings.headerPaddingBottom,
                  ),
                  settings: settings,
                  preset: preset,
                ),
              Expanded(
                child: LayoutBuilder(
                  builder: (_, bodyConstraints) {
                    final bodySize = Size(
                      bodyConstraints.maxWidth,
                      bodyConstraints.maxHeight,
                    );
                    _paginate(bodySize);
                    _pageController ??= PageController(initialPage: _pageIndex);

                    return PageView.builder(
                      key: ValueKey('chapter_${_chapterIndex}_$_chapterLoadEpoch'),
                      controller: _pageController,
                      itemCount: _pages.length,
                      onPageChanged: (idx) {
                        setState(() => _pageIndex = idx);
                      },
                      itemBuilder: (_, idx) {
                        final blocks = _pages[idx];
                        return Padding(
                          padding: EdgeInsets.fromLTRB(
                            settings.paddingLeft,
                            settings.paddingTop,
                            settings.paddingRight,
                            settings.paddingBottom,
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            mainAxisSize: MainAxisSize.min,
                            children: blocks
                                .map((b) =>
                                    _buildPageBlockWidget(b, settings, preset))
                                .toList(),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
              if (settings.showFooter)
                _buildHeaderFooterBar(
                  left: settings.footerLeft,
                  center: settings.footerCenter,
                  right: settings.footerRight,
                  padding: EdgeInsets.fromLTRB(
                    settings.footerPaddingLeft,
                    settings.footerPaddingTop,
                    settings.footerPaddingRight,
                    settings.footerPaddingBottom,
                  ),
                  settings: settings,
                  preset: preset,
                ),
            ],
          ),
        );
      },
    );
  }

  String _headerFooterText(HeaderFooterItem item) {
    switch (item) {
      case HeaderFooterItem.none:
        return '';
      case HeaderFooterItem.bookTitle:
        return _book.name;
      case HeaderFooterItem.chapterTitle:
        return _currentChapterTitle;
      case HeaderFooterItem.chapterProgress:
        return _chapters.isEmpty
            ? ''
            : '${_chapterIndex + 1}/${_chapters.length} 章';
      case HeaderFooterItem.bookPercent:
        return _chapters.isEmpty
            ? ''
            : '${(((_chapterIndex + 1) / _chapters.length) * 100).toStringAsFixed(1)}%';
      case HeaderFooterItem.pageNumber:
        return '${_pageIndex + 1}/${_pages.isEmpty ? 1 : _pages.length}';
      case HeaderFooterItem.time:
        return _currentTimeString();
      case HeaderFooterItem.chapterAndPercent:
        return _chapters.isEmpty
            ? ''
            : '${_chapterIndex + 1}/${_chapters.length} 章 · ${(((_chapterIndex + 1) / _chapters.length) * 100).toStringAsFixed(1)}%';
    }
  }

  Widget _buildHeaderFooterBar({
    required HeaderFooterItem left,
    required HeaderFooterItem center,
    required HeaderFooterItem right,
    required EdgeInsets padding,
    required ReaderSettings settings,
    required ReaderThemePreset preset,
  }) {
    final leftText = _headerFooterText(left);
    final centerText = _headerFooterText(center);
    final rightText = _headerFooterText(right);
    if (leftText.isEmpty && centerText.isEmpty && rightText.isEmpty) {
      return const SizedBox.shrink();
    }
    final style = TextStyle(
      fontSize: settings.headerFooterFontSize,
      color: preset.secondaryText,
      fontFamily: Platform.isWindows ? 'Microsoft YaHei UI' : null,
      fontFamilyFallback: Platform.isWindows
          ? const ['Microsoft YaHei UI', 'Microsoft YaHei', 'SimSun']
          : null,
      locale: const Locale('zh', 'CN'),
    );
    return Padding(
      padding: padding,
      child: Row(
        children: [
          if (leftText.isNotEmpty || centerText.isNotEmpty)
            Expanded(
              child: Text(
                leftText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
          if (centerText.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 8),
              child: Text(
                centerText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
          if (rightText.isNotEmpty || centerText.isNotEmpty)
            Expanded(
              child: Text(
                rightText,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.right,
                textScaler: TextScaler.noScaling,
                style: style,
              ),
            ),
        ],
      ),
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
                tooltip: '离线缓存章节',
                icon: const Icon(Icons.download_for_offline_outlined),
                onPressed: _showOfflineCacheSheet,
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

  Widget _buildBottomOverlay(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final maxChapter = (_chapters.length - 1).clamp(1, 100000);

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
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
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
                      icon: Icons.palette_outlined,
                      label: '背景/主题',
                      onTap: () => _showReaderSettingsSheet(initialTab: 0),
                    ),
                    _BottomMenuButton(
                      icon: Icons.text_fields_rounded,
                      label: '排版/字体',
                      onTap: _showTypographyFloatingWindow,
                    ),
                    _BottomMenuButton(
                      icon: Icons.touch_app_outlined,
                      label: '翻页/点击',
                      onTap: () => _showReaderSettingsSheet(initialTab: 1),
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
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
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
