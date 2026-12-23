import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../services/display_rate_service.dart';
import '../services/win_window_service.dart';
import '../state/app_state.dart';
import '../widgets/archive_to_nas_sheet.dart';
import '../widgets/pro_manga_reader.dart';
import '../widgets/reader_image_block.dart';

class _ContentSegment {
  final String text;
  final String? imageSrc;

  const _ContentSegment.text(this.text) : imageSrc = null;
  const _ContentSegment.image(this.imageSrc) : text = '';

  bool get isImage => (imageSrc ?? '').isNotEmpty;
}

class _PageBlock {
  final String text;
  final String? imageUrl;
  final double imageHeight;
  final bool isTitle;
  final double indentWidth;
  final double bottomSpacing;
  final int charStart;
  final int charEnd;

  const _PageBlock({
    required this.text,
    this.imageUrl,
    this.imageHeight = 0.0,
    this.isTitle = false,
    this.indentWidth = 0.0,
    this.bottomSpacing = 0.0,
    this.charStart = 0,
    this.charEnd = 0,
  });
}

class _ReaderPageEntry {
  final int chapterIndex;
  final int pageInChapter;
  final int totalPagesInChapter;
  final List<_PageBlock> blocks;
  final int totalChapterChars;

  const _ReaderPageEntry({
    required this.chapterIndex,
    required this.pageInChapter,
    required this.totalPagesInChapter,
    required this.blocks,
    required this.totalChapterChars,
  });
}

class _BoundedPageScrollPhysics extends PageScrollPhysics {
  final int minPage;

  const _BoundedPageScrollPhysics({
    required this.minPage,
    super.parent,
  });

  @override
  _BoundedPageScrollPhysics applyTo(ScrollPhysics? ancestor) {
    return _BoundedPageScrollPhysics(
      minPage: minPage,
      parent: buildParent(ancestor),
    );
  }

  @override
  double applyBoundaryConditions(ScrollMetrics position, double value) {
    final minPixels = minPage * position.viewportDimension;
    if (value < minPixels && minPixels < position.pixels) {
      return value - minPixels;
    }
    if (value < position.pixels && position.pixels <= minPixels) {
      return value - position.pixels;
    }
    return super.applyBoundaryConditions(position, value);
  }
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

class _ReaderPageState extends State<ReaderPage> with WidgetsBindingObserver {
  static const int _maxMemoryCachedChapters = 24;
  static const int _kAnchorSlot = 100000;

  late BookItem _book;
  List<ChapterItem> _chapters = [];
  List<BookmarkItem> _bookmarks = [];
  final Map<int, String> _contentCache = {};

  int _chapterIndex = 0;
  int _pageIndex = 0;
  int _currentChapterPageCount = 1;
  List<List<_PageBlock>> _pages = [];
  String _rawText = '';
  int _totalBodyChars = 0;
  int _currentCharOffset = 0;
  bool _loading = true;
  String? _error;

  bool _pendingStartAtEnd = false;
  double? _pendingInitialRatio;
  int? _pendingCharOffset;
  Timer? _progressSyncTimer;

  // Text selection state (for character-level selection & gesture coordination)
  bool _hasActiveSelection = false;
  String _selectedText = '';
  DateTime _lastSelectionClearTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastImageTapTime = DateTime.fromMillisecondsSinceEpoch(0);

  // Raw pointer tracking so single-tap 9-zone works reliably alongside SelectionArea
  int? _activePointerId;
  Offset _pointerDownPos = Offset.zero;
  DateTime _pointerDownTime = DateTime.fromMillisecondsSinceEpoch(0);
  bool _pointerMoved = false;
  bool _hadSelectionOnDown = false;

  // Continuous multi-chapter page stream (zero PageView reset across chapters)
  final Map<int, _ReaderPageEntry> _pageStream = {};
  final Set<int> _streamLoadedChapters = {};
  final Set<int> _streamFetchingChapters = {};
  int _minSlot = _kAnchorSlot;
  int _maxSlot = _kAnchorSlot;
  int _minStreamChapter = 0;
  int _maxStreamChapter = 0;
  int _currentSlot = _kAnchorSlot;
  int _streamEpoch = 0;
  int _lastLayoutHash = 0;
  Timer? _streamPrefetchTimer;

  bool _showMenu = false;
  late bool _useReplaceRule;
  late final DateTime _sessionStart;

  PageController? _pageController;
  final ScrollController _scrollController = ScrollController();
  final FocusNode _keyboardFocusNode = FocusNode();
  int _chapterLoadEpoch = 0;

  Size _lastBodySize = Size.zero;
  DateTime _lastWheelTurnTime = DateTime.fromMillisecondsSinceEpoch(0);
  DateTime _lastWheelEventTime = DateTime.fromMillisecondsSinceEpoch(0);
  double _wheelDeltaAccum = 0.0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Prefer freshest book record from bookshelf (e.g. updated via WebSocket).
    final latest = widget.appState.bookshelf.where(
      (b) => b.bookUrl == widget.book.bookUrl,
    );
    _book = latest.isNotEmpty ? latest.first : widget.book;
    _chapterIndex = _book.durChapterIndex;
    _useReplaceRule = _book.useReplaceRule;
    _sessionStart = DateTime.now();
    _setImmersive(true);
    WinWindowService.setTitleBarHidden(true);
    WinWindowService.readerImmersiveMode.value = true;
    DisplayRateService.instance.setReadingScene(true);
    _initReader();
    _loadBookmarks();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _progressSyncTimer?.cancel();
      _syncProgressToNas(notifyBookshelf: true);
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _progressSyncTimer?.cancel();
    _streamPrefetchTimer?.cancel();
    final elapsed = DateTime.now().difference(_sessionStart).inSeconds;
    widget.appState.recordReadingTime(book: _book, addedSeconds: elapsed);
    _syncProgressToNas(notifyBookshelf: true);
    _setImmersive(false);
    WinWindowService.readerImmersiveMode.value = false;
    DisplayRateService.instance.setReadingScene(false);
    _pageController?.dispose();
    _scrollController.dispose();
    _keyboardFocusNode.dispose();
    super.dispose();
  }

  void _putMemoryCache(int index, String text) {
    _contentCache.remove(index);
    _contentCache[index] = text;
    while (_contentCache.length > _maxMemoryCachedChapters) {
      _contentCache.remove(_contentCache.keys.first);
    }
  }

  void _onReaderPointerSignal(PointerSignalEvent event) {
    if (event is! PointerScrollEvent) return;
    if (_loading || _showMenu || _hasActiveSelection) return;
    if (ModalRoute.of(context)?.isCurrent != true) return;
    if (widget.appState.readerSettings.isScrollMode) return;

    final dy = event.scrollDelta.dy;
    if (dy == 0) return;

    final now = DateTime.now();
    final cooldownMs =
        widget.appState.readerSettings.pageTurnMode == PageTurnMode.none
            ? 100
            : 180;
    if (now.difference(_lastWheelTurnTime).inMilliseconds < cooldownMs) {
      _wheelDeltaAccum = 0.0;
      return;
    }

    if (now.difference(_lastWheelEventTime).inMilliseconds > 300 ||
        (_wheelDeltaAccum != 0.0 && (_wheelDeltaAccum > 0) != (dy > 0))) {
      _wheelDeltaAccum = 0.0;
    }
    _lastWheelEventTime = now;
    _wheelDeltaAccum += dy;

    if (_wheelDeltaAccum.abs() < 36.0) return;
    final isNext = _wheelDeltaAccum > 0;
    _wheelDeltaAccum = 0.0;
    _lastWheelTurnTime = now;

    if (isNext) {
      _nextPage();
    } else {
      _prevPage();
    }
  }

  KeyEventResult _handleKeyEvent(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }
    if (ModalRoute.of(context)?.isCurrent != true) {
      return KeyEventResult.ignored;
    }
    final key = event.logicalKey;
    if (key == LogicalKeyboardKey.escape && Platform.isWindows) {
      _toggleMenu();
      return KeyEventResult.handled;
    }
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
    int? targetCharOffset,
  }) async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    if (_chapters.isNotEmpty && (index < 0 || index >= _chapters.length)) {
      return;
    }

    final epoch = ++_chapterLoadEpoch;
    _progressSyncTimer?.cancel();

    setState(() {
      _chapterIndex = index;
      _loading = true;
      _error = null;
      _hasActiveSelection = false;
      _selectedText = '';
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
          _putMemoryCache(index, diskText);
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
        _putMemoryCache(index, text);
        await widget.appState.offlineCache
            .saveChapterContent(_book.bookUrl, index, text);
      }

      if (!mounted || epoch != _chapterLoadEpoch) return;
      _rawText = text;
      _totalBodyChars = _extractParagraphs(_rawText)
          .fold<int>(0, (sum, p) => sum + p.length);
      _lastLayoutHash = 0;
      _pages = [];
      _pageStream.clear();
      _streamLoadedChapters.clear();
      _streamFetchingChapters.clear();

      _pendingStartAtEnd = startAtEnd;
      if (startAtEnd) {
        _pendingCharOffset = null;
        _pendingInitialRatio = null;
      } else if (targetCharOffset != null) {
        _pendingCharOffset = targetCharOffset;
        _pendingInitialRatio = null;
      } else if (initialRatio > 0) {
        _pendingCharOffset = null;
        _pendingInitialRatio = initialRatio.clamp(0.0, 1.0);
      } else {
        // Explicit start of chapter (offset 0) — never carry over previous chapter's offset!
        _pendingCharOffset = 0;
        _pendingInitialRatio = null;
        _currentCharOffset = 0;
      }

      final isScroll = widget.appState.readerSettings.isScrollMode;
      var resolvedNow = false;

      if (!isScroll && _lastBodySize != Size.zero) {
        _resetStreamForCurrentChapter(_lastBodySize);
        _resetPageController(_currentSlot);
        resolvedNow = true;
      } else if (!isScroll) {
        _pageIndex = 0;
        _currentCharOffset = 0;
        _currentSlot = _kAnchorSlot;
        _resetPageController(_currentSlot);
      }

      setState(() {
        _loading = false;
      });

      if (isScroll) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted || epoch != _chapterLoadEpoch) return;
          if (_scrollController.hasClients) {
            final maxExt = _scrollController.position.maxScrollExtent;
            double targetOffset = 0.0;
            if (_pendingStartAtEnd) {
              targetOffset = maxExt;
            } else if (_pendingCharOffset != null && _totalBodyChars > 0) {
              targetOffset =
                  (_pendingCharOffset! / _totalBodyChars).clamp(0.0, 1.0) *
                      maxExt;
            } else if (_pendingInitialRatio != null) {
              targetOffset = _pendingInitialRatio!.clamp(0.0, 1.0) * maxExt;
            }
            _scrollController.jumpTo(targetOffset.clamp(0.0, maxExt));
            _currentCharOffset = maxExt > 0
                ? ((targetOffset / maxExt).clamp(0.0, 1.0) * _totalBodyChars)
                    .round()
                : 0;
          }
          _pendingStartAtEnd = false;
          _pendingCharOffset = null;
          _pendingInitialRatio = null;
          _scheduleProgressSync();
        });
      } else if (resolvedNow) {
        _scheduleProgressSync();
        _ensureChapterInStream(index + 1, isNext: true);
        _ensureChapterInStream(index - 1, isNext: false, diskOnly: false);
      }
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

  void _scheduleStreamPrefetch() {
    _streamPrefetchTimer?.cancel();
    _streamPrefetchTimer = Timer(const Duration(milliseconds: 380), () {
      if (!mounted || _loading) return;
      // If user is still mid-swipe, postpone pagination until scroll settles.
      final ctrl = _pageController;
      if (ctrl != null &&
          ctrl.hasClients &&
          ctrl.position.isScrollingNotifier.value) {
        _scheduleStreamPrefetch();
        return;
      }
      if (_maxStreamChapter <= _chapterIndex && _hasChapterAfterMax) {
        _ensureChapterInStream(_maxStreamChapter + 1, isNext: true);
      }
      if (_minStreamChapter >= _chapterIndex && _hasChapterBeforeMin) {
        _ensureChapterInStream(_minStreamChapter - 1, isNext: false);
      }
    });
  }

  Future<void> _ensureChapterInStream(
    int chapterIdx, {
    required bool isNext,
    bool diskOnly = false,
  }) async {
    if (_chapters.isEmpty ||
        chapterIdx < 0 ||
        chapterIdx >= _chapters.length ||
        widget.appState.readerSettings.isScrollMode ||
        _lastBodySize == Size.zero) {
      return;
    }
    if (_streamLoadedChapters.contains(chapterIdx) ||
        _streamFetchingChapters.contains(chapterIdx)) {
      return;
    }
    if (isNext && chapterIdx != _maxStreamChapter + 1) return;
    if (!isNext && chapterIdx != _minStreamChapter - 1) return;

    final epoch = _streamEpoch;
    _streamFetchingChapters.add(chapterIdx);
    try {
      String? text = _contentCache[chapterIdx];
      if (text == null) {
        final diskText = await widget.appState.offlineCache
            .loadChapterContent(_book.bookUrl, chapterIdx);
        if (!mounted || epoch != _streamEpoch) return;
        if (diskText != null && diskText.isNotEmpty) {
          text = diskText;
          _putMemoryCache(chapterIdx, diskText);
        }
      }
      if (text == null && !diskOnly) {
        final s = widget.appState.server;
        if (!s.isValid) return;
        text = await widget.appState.api.getBookContent(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          bookSourceUrl: _book.origin,
          url: _book.bookUrl,
          index: chapterIdx,
          bookName: _book.name,
          useReplaceRule: _useReplaceRule,
        );
        if (!mounted || epoch != _streamEpoch) return;
        _putMemoryCache(chapterIdx, text);
        await widget.appState.offlineCache
            .saveChapterContent(_book.bookUrl, chapterIdx, text);
      }

      if (!mounted ||
          epoch != _streamEpoch ||
          text == null ||
          _lastBodySize == Size.zero) {
        return;
      }
      if (_streamLoadedChapters.contains(chapterIdx)) return;
      if (isNext && chapterIdx != _maxStreamChapter + 1) return;
      if (!isNext && chapterIdx != _minStreamChapter - 1) return;

      final res = _paginateRawText(
        rawText: text,
        chapterTitle: _chapterTitleFor(chapterIdx),
        bodySize: _lastBodySize,
        settings: widget.appState.readerSettings,
      );
      final totalPages = res.pages.length;

      if (isNext) {
        final startSlot = _maxSlot + 1;
        for (var i = 0; i < totalPages; i++) {
          _pageStream[startSlot + i] = _ReaderPageEntry(
            chapterIndex: chapterIdx,
            pageInChapter: i,
            totalPagesInChapter: totalPages,
            blocks: res.pages[i],
            totalChapterChars: res.totalChars,
          );
        }
        _maxSlot = startSlot + totalPages - 1;
        _maxStreamChapter = chapterIdx;
      } else {
        final startSlot = _minSlot - totalPages;
        for (var i = 0; i < totalPages; i++) {
          _pageStream[startSlot + i] = _ReaderPageEntry(
            chapterIndex: chapterIdx,
            pageInChapter: i,
            totalPagesInChapter: totalPages,
            blocks: res.pages[i],
            totalChapterChars: res.totalChars,
          );
        }
        _minSlot = startSlot;
        _minStreamChapter = chapterIdx;
      }
      _streamLoadedChapters.add(chapterIdx);

      // If user was already resting on the loading placeholder slot, sync active metadata now.
      final curEntry = _pageStream[_currentSlot];
      if (curEntry != null && curEntry.chapterIndex == chapterIdx) {
        _syncActiveEntry(curEntry);
      }

      if (mounted) {
        setState(() {});
      }
    } catch (_) {
    } finally {
      _streamFetchingChapters.remove(chapterIdx);
    }
  }

  static final RegExp _imgTagRegex = RegExp(
    r'''<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["'][^>]*>''',
    caseSensitive: false,
  );

  List<_ContentSegment> _parseContentSegments(String raw) {
    final segments = <_ContentSegment>[];
    final lines = raw.replaceAll('\r\n', '\n').split('\n');
    for (final rawLine in lines) {
      final matches = _imgTagRegex.allMatches(rawLine).toList();
      if (matches.isEmpty) {
        final cleaned =
            rawLine.replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), '');
        if (cleaned.isNotEmpty) {
          segments.add(_ContentSegment.text(cleaned));
        }
        continue;
      }
      var cursor = 0;
      for (final m in matches) {
        final before = rawLine
            .substring(cursor, m.start)
            .replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), '');
        if (before.isNotEmpty) {
          segments.add(_ContentSegment.text(before));
        }
        final src = (m.group(1) ?? '').trim();
        if (src.isNotEmpty) {
          segments.add(_ContentSegment.image(src));
        }
        cursor = m.end;
      }
      final tail = rawLine
          .substring(cursor)
          .replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), '');
      if (tail.isNotEmpty) {
        segments.add(_ContentSegment.text(tail));
      }
    }
    if (segments.isEmpty) {
      segments.add(const _ContentSegment.text('（本章内容为空）'));
    }
    return segments;
  }

  bool _isMangaChapter(List<_ContentSegment> segments) {
    if (_book.isManga) return true;
    var imgCount = 0;
    var textChars = 0;
    for (final s in segments) {
      if (s.isImage) {
        imgCount++;
      } else {
        textChars += s.text.length;
      }
    }
    return imgCount >= 3 && textChars < 100;
  }

  List<String> _extractParagraphs(String raw) {
    final segs = _parseContentSegments(raw);
    final list = segs.where((s) => !s.isImage).map((s) => s.text).toList();
    if (list.isEmpty) {
      return segs.any((s) => s.isImage) ? const <String>[] : ['（本章内容为空）'];
    }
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

  bool get _hasChapterBeforeMin =>
      _chapters.isNotEmpty && _minStreamChapter > 0;
  bool get _hasChapterAfterMax =>
      _chapters.isNotEmpty && _maxStreamChapter + 1 < _chapters.length;
  int get _effectiveMinSlot =>
      _hasChapterBeforeMin ? (_minSlot - 1) : _minSlot;
  int get _effectiveMaxSlot =>
      _hasChapterAfterMax ? (_maxSlot + 1) : _maxSlot;

  int _charOffsetForBlocks(List<_PageBlock> blocks) {
    for (final b in blocks) {
      if (!b.isTitle) return b.charStart;
    }
    return 0;
  }

  void _syncActiveEntry(_ReaderPageEntry entry) {
    _chapterIndex = entry.chapterIndex;
    _pageIndex = entry.pageInChapter;
    _currentChapterPageCount = entry.totalPagesInChapter;
    _totalBodyChars = entry.totalChapterChars;
    _currentCharOffset = _charOffsetForBlocks(entry.blocks);
    final cached = _contentCache[entry.chapterIndex];
    if (cached != null) {
      _rawText = cached;
    }
  }

  String _chapterTitleFor(int index) {
    if (_chapters.isNotEmpty && index >= 0 && index < _chapters.length) {
      return _chapters[index].title;
    }
    if (index == _chapterIndex && _book.durChapterTitle.isNotEmpty) {
      return _book.durChapterTitle;
    }
    return '第 ${index + 1} 章';
  }

  String get _currentChapterTitle => _chapterTitleFor(_chapterIndex);

  int _charOffsetForPage(int pageIdx) {
    if (_pages.isEmpty) return 0;
    final safeIdx = pageIdx.clamp(0, _pages.length - 1);
    for (final block in _pages[safeIdx]) {
      if (!block.isTitle) {
        return block.charStart;
      }
    }
    return 0;
  }

  int _pageIndexForCharOffset(int charOffset) {
    if (_pages.isEmpty) return 0;
    if (charOffset <= 0) return 0;
    var bestPage = 0;
    for (var i = 0; i < _pages.length; i++) {
      final blocks = _pages[i];
      int? firstStart;
      int? lastEnd;
      for (final b in blocks) {
        if (!b.isTitle) {
          firstStart ??= b.charStart;
          lastEnd = b.charEnd;
        }
      }
      if (firstStart == null || lastEnd == null) continue;
      if (charOffset >= firstStart && charOffset < lastEnd) {
        return i;
      }
      if (firstStart <= charOffset) {
        bestPage = i;
      } else {
        break;
      }
    }
    return bestPage.clamp(0, _pages.length - 1);
  }

  double get _currentProgressRatio {
    if (widget.appState.readerSettings.isScrollMode) {
      if (_scrollController.hasClients &&
          _scrollController.position.maxScrollExtent > 0) {
        return (_scrollController.offset /
                _scrollController.position.maxScrollExtent)
            .clamp(0.0, 1.0);
      }
      if (_totalBodyChars > 0 && _currentCharOffset > 0) {
        return (_currentCharOffset / _totalBodyChars).clamp(0.0, 1.0);
      }
      return 0.0;
    }
    if (_currentChapterPageCount <= 1 || _totalBodyChars <= 0) return 0.0;
    return (_currentCharOffset / _totalBodyChars).clamp(0.0, 1.0);
  }

  void _scheduleProgressSync() {
    _progressSyncTimer?.cancel();
    _progressSyncTimer = Timer(const Duration(milliseconds: 1200), () {
      _syncProgressToNas(notifyBookshelf: false);
    });
  }

  Future<void> _syncProgressToNas({bool notifyBookshelf = false}) async {
    // Do not overwrite saved cloud progress while chapter is still loading
    // or before the initial target position has been restored.
    if (_loading ||
        _pendingStartAtEnd ||
        _pendingCharOffset != null ||
        _pendingInitialRatio != null) {
      return;
    }
    final s = widget.appState.server;
    if (!s.isValid) return;
    // Previewing a book not yet in bookshelf should not write shelf progress.
    if (!widget.appState.isInBookshelf(_book.bookUrl)) return;
    final title = _currentChapterTitle;
    final ratio = _currentProgressRatio;

    widget.appState.updateLocalBookProgress(
      bookUrl: _book.bookUrl,
      chapterIndex: _chapterIndex,
      chapterTitle: title,
      pos: ratio,
      notify: notifyBookshelf,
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

  ({List<List<_PageBlock>> pages, int totalChars}) _paginateRawText({
    required String rawText,
    required String chapterTitle,
    required Size bodySize,
    required ReaderSettings settings,
  }) {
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

    final pages = <List<_PageBlock>>[];
    var currentPage = <_PageBlock>[];
    var remainingHeight = maxHeight;
    var bodyCharCursor = 0;

    try {
      final singleLineHeight = _measureBlockHeight(
        painter: painter,
        text: '测',
        style: bodyStyle,
        maxWidth: maxWidth,
        indentWidth: 0,
        align: TextAlign.left,
      );

      void flushPage() {
        if (currentPage.isNotEmpty) {
          pages.add(currentPage);
          currentPage = <_PageBlock>[];
        }
        remainingHeight = maxHeight;
      }

      void layoutParagraph(
        String text, {
        required bool isTitle,
        required int baseCharOffset,
      }) {
        final style = isTitle ? titleStyle : bodyStyle;
        final align = isTitle ? TextAlign.left : bodyAlign;
        final paraSpacing = isTitle
            ? (settings.paragraphSpacing + 8.0)
            : settings.paragraphSpacing;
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
                charStart: isTitle ? 0 : baseCharOffset + cursor,
                charEnd: isTitle ? 0 : baseCharOffset + text.length,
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
              charStart: isTitle ? 0 : baseCharOffset + cursor,
              charEnd: isTitle ? 0 : baseCharOffset + cursor + best,
            ),
          );
          cursor += best;
          isFirstChunk = false;
          flushPage();
        }
      }

      layoutParagraph(chapterTitle, isTitle: true, baseCharOffset: 0);
      final segments = _parseContentSegments(rawText);
      final hasOnlyImages = segments.every((s) => s.isImage);
      for (final seg in segments) {
        if (seg.isImage) {
          final paraSpacing = settings.paragraphSpacing;
          if (currentPage.isNotEmpty && remainingHeight < maxHeight * 0.42) {
            flushPage();
          }
          final maxImgH = (currentPage.isEmpty || hasOnlyImages)
              ? (maxHeight - 8.0)
              : (maxHeight * 0.62);
          final allocH = (remainingHeight - paraSpacing)
              .clamp(140.0, maxImgH.clamp(140.0, 2600.0));
          currentPage.add(
            _PageBlock(
              text: '',
              imageUrl: seg.imageSrc,
              imageHeight: allocH,
              bottomSpacing: paraSpacing,
              charStart: bodyCharCursor,
              charEnd: bodyCharCursor,
            ),
          );
          remainingHeight -= (allocH + paraSpacing);
          if (remainingHeight < singleLineHeight) {
            flushPage();
          }
        } else {
          layoutParagraph(
            seg.text,
            isTitle: false,
            baseCharOffset: bodyCharCursor,
          );
          bodyCharCursor += seg.text.length;
        }
      }

      if (currentPage.isNotEmpty) {
        pages.add(currentPage);
      }
    } finally {
      painter.dispose();
    }

    return (
      pages: pages.isEmpty
          ? [
              [const _PageBlock(text: '（空章节）')]
            ]
          : pages,
      totalChars: bodyCharCursor,
    );
  }

  int _computeLayoutHash(Size bodySize, ReaderSettings settings) {
    return Object.hash(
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
    );
  }

  void _resetStreamForCurrentChapter(Size bodySize) {
    final settings = widget.appState.readerSettings;
    _lastBodySize = bodySize;
    _lastLayoutHash = _computeLayoutHash(bodySize, settings);

    final result = _paginateRawText(
      rawText: _rawText,
      chapterTitle: _currentChapterTitle,
      bodySize: bodySize,
      settings: settings,
    );

    _totalBodyChars = result.totalChars;
    _pages = result.pages;
    _currentChapterPageCount = _pages.length;

    final hadPendingTarget = _pendingStartAtEnd ||
        _pendingCharOffset != null ||
        _pendingInitialRatio != null;

    int targetPage;
    if (_pendingStartAtEnd) {
      targetPage = _pages.length - 1;
    } else if (_pendingCharOffset != null) {
      targetPage = _pageIndexForCharOffset(_pendingCharOffset!);
    } else if (_pendingInitialRatio != null) {
      final targetChar = (_pendingInitialRatio! * _totalBodyChars).round();
      targetPage = _pageIndexForCharOffset(targetChar);
    } else {
      targetPage = _pageIndexForCharOffset(_currentCharOffset);
    }

    _pendingStartAtEnd = false;
    _pendingCharOffset = null;
    _pendingInitialRatio = null;

    _pageIndex = targetPage.clamp(0, _pages.length - 1);
    _currentCharOffset = _charOffsetForPage(_pageIndex);

    _streamEpoch++;
    _pageStream.clear();
    _streamLoadedChapters.clear();
    _streamFetchingChapters.clear();

    for (var i = 0; i < _pages.length; i++) {
      _pageStream[_kAnchorSlot + i] = _ReaderPageEntry(
        chapterIndex: _chapterIndex,
        pageInChapter: i,
        totalPagesInChapter: _pages.length,
        blocks: _pages[i],
        totalChapterChars: _totalBodyChars,
      );
    }
    _minSlot = _kAnchorSlot;
    _maxSlot = _kAnchorSlot + _pages.length - 1;
    _minStreamChapter = _chapterIndex;
    _maxStreamChapter = _chapterIndex;
    _streamLoadedChapters.add(_chapterIndex);
    _currentSlot = _kAnchorSlot + _pageIndex;

    if (hadPendingTarget) {
      _scheduleProgressSync();
    }
  }

  void _ensureStreamLayout(Size bodySize) {
    final settings = widget.appState.readerSettings;
    final layoutHash = _computeLayoutHash(bodySize, settings);
    if (layoutHash == _lastLayoutHash && _pageStream.isNotEmpty) return;

    _resetStreamForCurrentChapter(bodySize);
    _resetPageController(_currentSlot);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _ensureChapterInStream(_chapterIndex + 1, isNext: true);
      _ensureChapterInStream(_chapterIndex - 1, isNext: false);
    });
  }

  void _toggleMenu() {
    setState(() {
      _showMenu = !_showMenu;
    });
    _setImmersive(!_showMenu);
    if (_showMenu && Platform.isWindows) {
      WinWindowService.syncWindowState();
    }
  }

  void _jumpToSlot(int targetSlot) {
    final settings = widget.appState.readerSettings;
    if (settings.pageTurnMode == PageTurnMode.none) {
      _pageController?.jumpToPage(targetSlot);
    } else {
      _pageController?.animateToPage(
        targetSlot,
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
    if (_currentSlot + 1 <= _effectiveMaxSlot) {
      _jumpToSlot(_currentSlot + 1);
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
    if (_currentSlot - 1 >= _effectiveMinSlot) {
      _jumpToSlot(_currentSlot - 1);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已经是第一章了')),
      );
    }
  }

  void _handleTapZone(Offset localPos, Size areaSize) {
    if (_hasActiveSelection ||
        DateTime.now().difference(_lastSelectionClearTime).inMilliseconds <
            260) {
      return;
    }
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
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return _TocAndBookmarkSheet(
          chapters: _chapters,
          bookmarks: _bookmarks,
          currentChapterIndex: _chapterIndex,
          onSelectChapter: (idx) {
            Navigator.pop(ctx);
            if (_showMenu) _toggleMenu();
            _loadChapter(idx);
          },
          onRefreshChapters: () async {
            Navigator.pop(ctx);
            final s = widget.appState.server;
            if (!s.isValid) return;
            setState(() => _loading = true);
            try {
              final fresh = await widget.appState.api.getChapterList(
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
          onAddBookmark: () async {
            await _addCurrentBookmark();
            return _bookmarks;
          },
          onDeleteBookmark: (bm) async {
            await widget.appState.api.deleteBookmark(
              baseUrl: widget.appState.server.baseUrl,
              accessToken: widget.appState.server.accessToken,
              bookmarkId: bm.id,
            );
            await _loadBookmarks();
            return _bookmarks;
          },
          onSelectBookmark: (bm) {
            Navigator.pop(ctx);
            if (_showMenu) _toggleMenu();
            _loadChapter(
              bm.chapterIndex,
              initialRatio: bm.chapterPos,
            );
          },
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
                    followSystemTheme: false,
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
              final platformBrightness = MediaQuery.platformBrightnessOf(ctx);
              final effectivePreset = s.resolvePreset(platformBrightness);
              final isNight = effectivePreset.isDark;
              final cs = Theme.of(ctx).colorScheme;
              final dayThemeName = kReaderThemes[
                      s.dayThemeIndex.clamp(0, kReaderThemes.length - 1)]
                  .name;
              final nightThemeName = kReaderThemes[
                      s.nightThemeIndex.clamp(0, kReaderThemes.length - 1)]
                  .name;

              return SizedBox(
                height: MediaQuery.of(ctx).size.height * 0.42,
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
                                child: Column(
                                  children: [
                                    SwitchListTile(
                                      secondary: const Icon(
                                        Icons.brightness_auto_rounded,
                                      ),
                                      title: const Text(
                                        '跟随系统自动切换日/夜间',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        s.followSystemTheme
                                            ? '已开启：日间「$dayThemeName」/ 夜间「$nightThemeName」'
                                            : '关闭后可手动切换日间或夜间主题',
                                      ),
                                      value: s.followSystemTheme,
                                      onChanged: (auto) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(
                                            followSystemTheme: auto,
                                            useCustomColors: false,
                                          ),
                                        );
                                      },
                                    ),
                                    const Divider(height: 1, indent: 16, endIndent: 16),
                                    SwitchListTile(
                                      secondary: Icon(
                                        isNight
                                            ? Icons.dark_mode_rounded
                                            : Icons.light_mode_rounded,
                                      ),
                                      title: const Text(
                                        '夜间阅读模式',
                                        style: TextStyle(
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                      subtitle: Text(
                                        s.followSystemTheme
                                            ? '当前跟随系统：${isNight ? "夜间模式" : "日间模式"}（手动切换将关闭跟随系统）'
                                            : (isNight ? '当前：夜间护眼' : '当前：日间模式'),
                                      ),
                                      value: isNight,
                                      onChanged: (night) {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(
                                            followSystemTheme: false,
                                            themeIndex: night
                                                ? s.nightThemeIndex
                                                : s.dayThemeIndex,
                                            useCustomColors: false,
                                          ),
                                        );
                                      },
                                    ),
                                  ],
                                ),
                              ),
                              const SizedBox(height: 16),
                              Text(
                                s.followSystemTheme
                                    ? '精选配色（点浅色设为日间主题，点深色设为夜间主题）'
                                    : '精选护眼与暗黑配色',
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(height: 12),
                              Wrap(
                                spacing: 10,
                                runSpacing: 10,
                                children: List.generate(kReaderThemes.length,
                                    (i) {
                                  final t = kReaderThemes[i];
                                  final selected = s.followSystemTheme
                                      ? (t.isDark
                                          ? s.nightThemeIndex == i
                                          : s.dayThemeIndex == i)
                                      : (!s.useCustomColors &&
                                          s.themeIndex == i);
                                  return ChoiceChip(
                                    avatar: CircleAvatar(
                                      backgroundColor: t.background,
                                      radius: 9,
                                    ),
                                    label: Text(t.name),
                                    selected: selected,
                                    onSelected: (_) {
                                      if (s.followSystemTheme) {
                                        widget.appState.updateReaderSettings(
                                          t.isDark
                                              ? s.copyWith(
                                                  nightThemeIndex: i,
                                                  useCustomColors: false,
                                                )
                                              : s.copyWith(
                                                  dayThemeIndex: i,
                                                  useCustomColors: false,
                                                ),
                                        );
                                      } else {
                                        widget.appState.updateReaderSettings(
                                          s.copyWith(
                                            themeIndex: i,
                                            dayThemeIndex: t.isDark
                                                ? s.dayThemeIndex
                                                : i,
                                            nightThemeIndex: t.isDark
                                                ? i
                                                : s.nightThemeIndex,
                                            useCustomColors: false,
                                          ),
                                        );
                                      }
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
                                  !s.followSystemTheme && s.useCustomColors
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
                  _putMemoryCache(idx, text);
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
                  baseUrl: widget.appState.server.baseUrl,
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

  void _showFullTextSearchSheet({String initialQuery = ''}) {
    if (_showMenu) {
      setState(() => _showMenu = false);
      _setImmersive(true);
    }
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return _FullTextSearchSheet(
          appState: widget.appState,
          book: _book,
          chapters: _chapters,
          currentChapterIndex: _chapterIndex,
          useReplaceRule: _useReplaceRule,
          memoryCache: _contentCache,
          onCacheChapter: _putMemoryCache,
          initialQuery: initialQuery,
          onJumpToMatch: (chapterIndex, charOffset) {
            Navigator.pop(ctx);
            _loadChapter(chapterIndex, targetCharOffset: charOffset);
          },
        );
      },
    );
  }

  Widget _wrapWithSelectionArea({
    required Widget child,
    required ReaderThemePreset preset,
  }) {
    final selectionColor = preset.isDark
        ? const Color(0xFF4F8CC9).withValues(alpha: 0.42)
        : const Color(0xFF3F51B5).withValues(alpha: 0.28);

    return Theme(
      data: Theme.of(context).copyWith(
        textSelectionTheme: TextSelectionThemeData(
          selectionColor: selectionColor,
          selectionHandleColor: Theme.of(context).colorScheme.primary,
        ),
      ),
      child: SelectionArea(
        onSelectionChanged: (SelectedContent? content) {
          final cleaned =
              (content?.plainText ?? '').replaceAll('\uFFFC', '').trim();
          _selectedText = cleaned;
          final active = cleaned.isNotEmpty;
          if (!active && _hasActiveSelection) {
            _lastSelectionClearTime = DateTime.now();
          }
          if (_hasActiveSelection != active && mounted) {
            setState(() => _hasActiveSelection = active);
          }
        },
        contextMenuBuilder: (ctx, selectableRegionState) {
          final text = _selectedText;
          final items = <ContextMenuButtonItem>[
            if (text.isNotEmpty)
              ContextMenuButtonItem(
                label: '复制',
                onPressed: () async {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  await Clipboard.setData(ClipboardData(text: text));
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('已复制到剪贴板')),
                    );
                  }
                },
              ),
            if (text.isNotEmpty)
              ContextMenuButtonItem(
                label: '全文搜索',
                onPressed: () {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _showFullTextSearchSheet(initialQuery: text);
                },
              ),
            if (text.isNotEmpty)
              ContextMenuButtonItem(
                label: '加入净化',
                onPressed: () {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _showQuickReplaceRuleDialog(text);
                },
              ),
            ContextMenuButtonItem(
              label: '全选',
              onPressed: () {
                selectableRegionState.selectAll(SelectionChangedCause.toolbar);
              },
            ),
            if (text.isNotEmpty)
              ContextMenuButtonItem(
                label: '书签',
                onPressed: () {
                  selectableRegionState.hideToolbar();
                  selectableRegionState.clearSelection();
                  _addCurrentBookmark();
                },
              ),
          ];
          return AdaptiveTextSelectionToolbar.buttonItems(
            anchors: selectableRegionState.contextMenuAnchors,
            buttonItems: items,
          );
        },
        child: child,
      ),
    );
  }

  Widget _buildPageBlockWidget(
    _PageBlock block,
    ReaderSettings settings,
    ReaderThemePreset preset, {
    bool isScrollMode = false,
    bool edgeToEdge = false,
  }) {
    final imgUrl = block.imageUrl;
    if (imgUrl != null && imgUrl.isNotEmpty) {
      return Padding(
        padding: EdgeInsets.only(bottom: edgeToEdge ? 0 : block.bottomSpacing),
        child: ReaderImageBlock(
          appState: widget.appState,
          bookUrl: _book.bookUrl,
          rawSrc: imgUrl,
          maxHeight: isScrollMode ? null : block.imageHeight,
          isDarkTheme: preset.isDark,
          edgeToEdge: edgeToEdge,
          onTapFallback: _toggleMenu,
          onImageTapped: () => _lastImageTapTime = DateTime.now(),
        ),
      );
    }
    final style = block.isTitle
        ? _titleTextStyle(settings, preset.text)
        : _bodyTextStyle(settings, preset.text);
    return Padding(
      padding: EdgeInsets.only(bottom: block.bottomSpacing),
      child: Text.rich(
        TextSpan(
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
        textScaler: TextScaler.noScaling,
        textAlign: block.isTitle
            ? TextAlign.left
            : (settings.justifyText ? TextAlign.justify : TextAlign.left),
      ),
    );
  }

  void _onReaderPointerDown(PointerDownEvent event) {
    if (_activePointerId != null) return;
    _activePointerId = event.pointer;
    _pointerDownPos = event.localPosition;
    _pointerDownTime = DateTime.now();
    _pointerMoved = false;
    _hadSelectionOnDown = _hasActiveSelection;
  }

  void _onReaderPointerMove(PointerMoveEvent event) {
    if (event.pointer != _activePointerId) return;
    if ((event.localPosition - _pointerDownPos).distance > 12.0) {
      _pointerMoved = true;
    }
  }

  void _onReaderPointerCancel(PointerCancelEvent event) {
    if (event.pointer == _activePointerId) {
      _activePointerId = null;
    }
  }

  void _onReaderPointerUp(PointerUpEvent event, Size areaSize,
      {required bool isScrollMode}) {
    if (event.pointer != _activePointerId) return;
    _activePointerId = null;
    if (_pointerMoved) return;
    final elapsedMs =
        DateTime.now().difference(_pointerDownTime).inMilliseconds;
    // Quick tap (< 300ms): treat as tap-zone (or dismiss selection if one was active).
    if (elapsedMs >= 300) return;
    if (_hadSelectionOnDown ||
        _hasActiveSelection ||
        DateTime.now().difference(_lastSelectionClearTime).inMilliseconds <
            260 ||
        DateTime.now().difference(_lastImageTapTime).inMilliseconds < 350) {
      return;
    }
    if (isScrollMode) {
      _toggleMenu();
    } else {
      _handleTapZone(event.localPosition, areaSize);
    }
  }

  bool _handleScrollModeNotification(ScrollNotification notification) {
    if (_loading || notification.metrics.axis != Axis.vertical) return false;
    if (notification is ScrollEndNotification) {
      final m = notification.metrics;
      if (m.maxScrollExtent > 0 && _totalBodyChars > 0) {
        final ratio = (m.pixels / m.maxScrollExtent).clamp(0.0, 1.0);
        _currentCharOffset = (ratio * _totalBodyChars).round();
      }
      _scheduleProgressSync();
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    final platformBrightness = MediaQuery.platformBrightnessOf(context);
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (_, __) {
        final settings = widget.appState.readerSettings;
        final preset = settings.resolvePreset(platformBrightness);

        return AnnotatedRegion<SystemUiOverlayStyle>(
          value: preset.isDark
              ? SystemUiOverlayStyle.light
              : SystemUiOverlayStyle.dark,
          child: Focus(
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

    final segments = _parseContentSegments(_rawText);
    final mangaMode = _isMangaChapter(segments);

    if (mangaMode) {
      final mangaUrls = segments
          .where((s) => s.isImage)
          .map((s) => widget.appState.api.resolveProxiedImageUrl(
                baseUrl: widget.appState.server.baseUrl,
                accessToken: widget.appState.server.accessToken,
                rawSrc: s.imageSrc ?? '',
                bookSourceUrl: _book.origin,
              ))
          .where((u) => u.isNotEmpty)
          .toList();
      return ProMangaReader(
        imageUrls: mangaUrls,
        chapterTitle: _currentChapterTitle,
        chapterIndex: _chapterIndex,
        totalChapters: _chapters.length,
        showHud: _showMenu,
        onToggleHud: () => setState(() => _showMenu = !_showMenu),
        onPrevChapter:
            _chapterIndex > 0 ? () => _loadChapter(_chapterIndex - 1) : null,
        onNextChapter: _chapterIndex + 1 < _chapters.length
            ? () => _loadChapter(_chapterIndex + 1)
            : null,
      );
    }

    if (settings.isScrollMode) {
      final indentWidth = settings.paragraphIndent > 0
          ? (settings.fontSize + settings.letterSpacing) *
              settings.paragraphIndent
          : 0.0;

      return NotificationListener<ScrollNotification>(
        onNotification: _handleScrollModeNotification,
        child: _wrapWithSelectionArea(
          preset: preset,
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
                Listener(
                  behavior: HitTestBehavior.translucent,
                  onPointerDown: _onReaderPointerDown,
                  onPointerMove: _onReaderPointerMove,
                  onPointerCancel: _onReaderPointerCancel,
                  onPointerUp: (e) => _onReaderPointerUp(
                    e,
                    Size.zero,
                    isScrollMode: true,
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
                        isScrollMode: true,
                      ),
                      ...segments.map(
                        (seg) => seg.isImage
                            ? _buildPageBlockWidget(
                                _PageBlock(
                                  text: '',
                                  imageUrl: seg.imageSrc,
                                  bottomSpacing: settings.paragraphSpacing,
                                ),
                                settings,
                                preset,
                                isScrollMode: true,
                                edgeToEdge: false,
                              )
                            : _buildPageBlockWidget(
                                _PageBlock(
                                  text: seg.text,
                                  indentWidth: indentWidth,
                                  bottomSpacing: settings.paragraphSpacing,
                                ),
                                settings,
                                preset,
                                isScrollMode: true,
                              ),
                      ),
                    ],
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
        ),
      );
    }

    return LayoutBuilder(
      builder: (context, outerConstraints) {
        final fullSize = Size(
          outerConstraints.maxWidth,
          outerConstraints.maxHeight,
        );
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerSignal: _onReaderPointerSignal,
          onPointerDown: _onReaderPointerDown,
          onPointerMove: _onReaderPointerMove,
          onPointerCancel: _onReaderPointerCancel,
          onPointerUp: (e) => _onReaderPointerUp(
            e,
            fullSize,
            isScrollMode: false,
          ),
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
                    _ensureStreamLayout(bodySize);
                    _pageController ??=
                        PageController(initialPage: _currentSlot);
                    final effMinSlot = _effectiveMinSlot;
                    final effMaxSlot = _effectiveMaxSlot;

                    return PageView.builder(
                      key: ValueKey('stream_$_streamEpoch'),
                      controller: _pageController,
                      physics: _hasActiveSelection
                          ? const NeverScrollableScrollPhysics()
                          : _BoundedPageScrollPhysics(minPage: effMinSlot),
                      itemCount: effMaxSlot + 1,
                      onPageChanged: (slot) {
                        _currentSlot = slot;
                        final entry = _pageStream[slot];
                        if (entry != null) {
                          setState(() {
                            _syncActiveEntry(entry);
                          });
                          _scheduleProgressSync();
                          // Defer neighbor pagination until after the slide animation finishes
                          // so the UI thread never drops frames mid-transition.
                          if (_maxStreamChapter <= _chapterIndex ||
                              _minStreamChapter >= _chapterIndex) {
                            _scheduleStreamPrefetch();
                          }
                        } else if (slot > _maxSlot && _hasChapterAfterMax) {
                          _ensureChapterInStream(
                            _maxStreamChapter + 1,
                            isNext: true,
                          );
                        } else if (slot < _minSlot && _hasChapterBeforeMin) {
                          _ensureChapterInStream(
                            _minStreamChapter - 1,
                            isNext: false,
                          );
                        }
                      },
                      itemBuilder: (_, slot) {
                        final entry = _pageStream[slot];
                        if (entry == null) {
                          String label = '正在加载章节...';
                          if (slot > _maxSlot && _hasChapterAfterMax) {
                            label =
                                '正在加载下一章\n${_chapterTitleFor(_maxStreamChapter + 1)}';
                            _ensureChapterInStream(
                              _maxStreamChapter + 1,
                              isNext: true,
                            );
                          } else if (slot < _minSlot && _hasChapterBeforeMin) {
                            label =
                                '正在加载上一章\n${_chapterTitleFor(_minStreamChapter - 1)}';
                            _ensureChapterInStream(
                              _minStreamChapter - 1,
                              isNext: false,
                            );
                          }
                          return Center(
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  CircularProgressIndicator(
                                    color: preset.secondaryText,
                                  ),
                                  const SizedBox(height: 12),
                                  Text(
                                    label,
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                      color: preset.secondaryText,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        }

                        return RepaintBoundary(
                          child: Padding(
                            padding: EdgeInsets.fromLTRB(
                              settings.paddingLeft,
                              settings.paddingTop,
                              settings.paddingRight,
                              settings.paddingBottom,
                            ),
                            child: _wrapWithSelectionArea(
                              preset: preset,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                mainAxisSize: MainAxisSize.min,
                                children: entry.blocks
                                    .map((b) => _buildPageBlockWidget(
                                        b, settings, preset))
                                    .toList(),
                              ),
                            ),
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
        return '${_pageIndex + 1}/${_currentChapterPageCount < 1 ? 1 : _currentChapterPageCount}';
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
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (Platform.isWindows) ...[
                const _WindowsReaderTitleBar(),
                Divider(
                  height: 1,
                  thickness: 0.5,
                  color: cs.outlineVariant.withValues(alpha: 0.35),
                ),
              ],
              Row(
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
                    tooltip: '全文搜索',
                    icon: const Icon(Icons.search_rounded),
                    onPressed: () => _showFullTextSearchSheet(),
                  ),
                  if (!widget.appState.isInBookshelf(_book.bookUrl))
                    IconButton(
                      tooltip: '加入书架',
                      icon: const Icon(Icons.library_add_outlined),
                      onPressed: () async {
                        try {
                          if (_book.isNasWarehouse) {
                            final relPath =
                                _book.bookUrl.substring('nas://'.length);
                            final saved = await widget.appState
                                .openNasWarehouseItem(
                              relPath,
                              addToShelf: true,
                            );
                            if (mounted) {
                              setState(() => _book = saved);
                            }
                          } else {
                            await widget.appState.addBookToShelf(_book);
                            if (mounted) setState(() {});
                          }
                          await _syncProgressToNas(notifyBookshelf: true);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(
                                content: Text('已将《${_book.name}》加入书架'),
                              ),
                            );
                          }
                        } catch (e) {
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text('加入书架失败：$e')),
                            );
                          }
                        }
                      },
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
                    onPressed: () async {
                      setState(() => _useReplaceRule = !_useReplaceRule);
                      _contentCache.remove(_chapterIndex);
                      await widget.appState.offlineCache
                          .deleteChapterContent(_book.bookUrl, _chapterIndex);
                      await _loadChapter(_chapterIndex, forceRefresh: false);
                    },
                  ),
                  if (!_book.isLocal)
                    IconButton(
                      tooltip: '归档为本地书存 NAS',
                      icon: const Icon(Icons.inventory_2_outlined),
                      onPressed: () async {
                        final archived = await showArchiveToNasSheet(
                          context: context,
                          appState: widget.appState,
                          book: _book,
                        );
                        if (archived != null && mounted) {
                          setState(() => _book = archived);
                          await _loadChapter(_chapterIndex, forceRefresh: false);
                        }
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

class _TocAndBookmarkSheet extends StatefulWidget {
  final List<ChapterItem> chapters;
  final List<BookmarkItem> bookmarks;
  final int currentChapterIndex;
  final ValueChanged<int> onSelectChapter;
  final Future<void> Function() onRefreshChapters;
  final Future<List<BookmarkItem>> Function() onAddBookmark;
  final Future<List<BookmarkItem>> Function(BookmarkItem bm) onDeleteBookmark;
  final ValueChanged<BookmarkItem> onSelectBookmark;

  const _TocAndBookmarkSheet({
    required this.chapters,
    required this.bookmarks,
    required this.currentChapterIndex,
    required this.onSelectChapter,
    required this.onRefreshChapters,
    required this.onAddBookmark,
    required this.onDeleteBookmark,
    required this.onSelectBookmark,
  });

  @override
  State<_TocAndBookmarkSheet> createState() => _TocAndBookmarkSheetState();
}

class _TocAndBookmarkSheetState extends State<_TocAndBookmarkSheet> {
  static const double _itemExtent = 52.0;
  static const double _thumbHeight = 52.0;

  late final ScrollController _tocScrollController;
  late List<BookmarkItem> _bookmarks;
  bool _reversed = false;
  double _scrollFraction = 0.0;
  bool _draggingThumb = false;

  @override
  void initState() {
    super.initState();
    _tocScrollController = ScrollController()..addListener(_onTocScrolled);
    _bookmarks = List<BookmarkItem>.from(widget.bookmarks);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _jumpToCurrentChapter(animate: false);
    });
  }

  @override
  void dispose() {
    _tocScrollController.removeListener(_onTocScrolled);
    _tocScrollController.dispose();
    super.dispose();
  }

  void _onTocScrolled() {
    if (!mounted || !_tocScrollController.hasClients) return;
    final maxExt = _tocScrollController.position.maxScrollExtent;
    final next = maxExt > 0
        ? (_tocScrollController.offset / maxExt).clamp(0.0, 1.0)
        : 0.0;
    if ((next - _scrollFraction).abs() > 0.002) {
      setState(() => _scrollFraction = next);
    }
  }

  void _scrubToLocalY(double localY, double trackHeight) {
    if (!_tocScrollController.hasClients) return;
    final maxExt = _tocScrollController.position.maxScrollExtent;
    if (maxExt <= 0) return;
    final usable = (trackHeight - _thumbHeight).clamp(1.0, double.infinity);
    final fraction = ((localY - _thumbHeight / 2) / usable).clamp(0.0, 1.0);
    _tocScrollController.jumpTo(fraction * maxExt);
    setState(() => _scrollFraction = fraction);
  }

  void _jumpToCurrentChapter({bool animate = true}) {
    if (!mounted || !_tocScrollController.hasClients || widget.chapters.isEmpty) {
      return;
    }
    final list = _reversed ? widget.chapters.reversed.toList() : widget.chapters;
    final posIdx = list.indexWhere((c) => c.index == widget.currentChapterIndex);
    if (posIdx < 0) return;
    final viewport = _tocScrollController.position.viewportDimension;
    final maxExtent = _tocScrollController.position.maxScrollExtent;
    final target =
        (posIdx * _itemExtent - viewport * 0.35).clamp(0.0, maxExtent);
    if (animate) {
      _tocScrollController.animateTo(
        target,
        duration: const Duration(milliseconds: 240),
        curve: Curves.easeOutCubic,
      );
    } else {
      _tocScrollController.jumpTo(target);
      if (maxExtent > 0) {
        setState(() => _scrollFraction = (target / maxExtent).clamp(0.0, 1.0));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _reversed ? widget.chapters.reversed.toList() : widget.chapters;
    final cs = Theme.of(context).colorScheme;

    return DefaultTabController(
      length: 2,
      child: SizedBox(
        height: MediaQuery.of(context).size.height * 0.82,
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
                    tooltip: '定位当前章',
                    icon: const Icon(Icons.my_location_rounded),
                    onPressed: () => _jumpToCurrentChapter(animate: true),
                  ),
                  IconButton(
                    tooltip: _reversed ? '切换正序' : '切换倒序',
                    icon: Icon(
                      _reversed
                          ? Icons.arrow_upward_rounded
                          : Icons.arrow_downward_rounded,
                    ),
                    onPressed: () {
                      setState(() => _reversed = !_reversed);
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        _jumpToCurrentChapter(animate: false);
                      });
                    },
                  ),
                  IconButton(
                    tooltip: '刷新目录',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: widget.onRefreshChapters,
                  ),
                ],
              ),
            ),
            Expanded(
              child: TabBarView(
                children: [
                  LayoutBuilder(
                    builder: (ctx, constraints) {
                      final trackHeight = constraints.maxHeight;
                      final showFastScroller =
                          list.length * _itemExtent > trackHeight + 20;
                      final usable = (trackHeight - _thumbHeight)
                          .clamp(1.0, double.infinity);
                      final thumbTop = _scrollFraction * usable;
                      final previewIdx = list.isEmpty
                          ? 0
                          : (_scrollFraction * (list.length - 1))
                              .round()
                              .clamp(0, list.length - 1);
                      final previewChapter =
                          list.isEmpty ? null : list[previewIdx];

                      return Stack(
                        children: [
                          ListView.builder(
                            controller: _tocScrollController,
                            itemExtent: _itemExtent,
                            padding: EdgeInsets.only(
                              right: showFastScroller ? 34 : 0,
                            ),
                            itemCount: list.length,
                            itemBuilder: (_, i) {
                              final ch = list[i];
                              final isCurrent =
                                  ch.index == widget.currentChapterIndex;
                              return ListTile(
                                selected: isCurrent,
                                selectedTileColor:
                                    cs.primaryContainer.withValues(alpha: 0.35),
                                dense: true,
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
                                    ? Icon(
                                        Icons.play_arrow_rounded,
                                        size: 18,
                                        color: cs.primary,
                                      )
                                    : null,
                                onTap: () => widget.onSelectChapter(ch.index),
                              );
                            },
                          ),
                          if (showFastScroller)
                            Positioned(
                              top: 0,
                              bottom: 0,
                              right: 0,
                              width: 44,
                              child: GestureDetector(
                                behavior: HitTestBehavior.opaque,
                                onVerticalDragStart: (d) {
                                  setState(() => _draggingThumb = true);
                                  _scrubToLocalY(
                                    d.localPosition.dy,
                                    trackHeight,
                                  );
                                },
                                onVerticalDragUpdate: (d) {
                                  _scrubToLocalY(
                                    d.localPosition.dy,
                                    trackHeight,
                                  );
                                },
                                onVerticalDragEnd: (_) {
                                  setState(() => _draggingThumb = false);
                                },
                                onVerticalDragCancel: () {
                                  setState(() => _draggingThumb = false);
                                },
                                onTapDown: (d) {
                                  _scrubToLocalY(
                                    d.localPosition.dy,
                                    trackHeight,
                                  );
                                },
                                child: Stack(
                                  clipBehavior: Clip.none,
                                  children: [
                                    // Subtle vertical track line
                                    Positioned(
                                      top: 10,
                                      bottom: 10,
                                      right: 12,
                                      child: Container(
                                        width: 4,
                                        decoration: BoxDecoration(
                                          color: cs.outlineVariant
                                              .withValues(alpha: 0.45),
                                          borderRadius:
                                              BorderRadius.circular(4),
                                        ),
                                      ),
                                    ),
                                    // Large, easy-to-grab pill handle
                                    Positioned(
                                      top: thumbTop,
                                      right: 3,
                                      child: AnimatedContainer(
                                        duration:
                                            const Duration(milliseconds: 100),
                                        width: _draggingThumb ? 26 : 22,
                                        height: _thumbHeight,
                                        decoration: BoxDecoration(
                                          color: _draggingThumb
                                              ? cs.primary
                                              : cs.primaryContainer,
                                          borderRadius:
                                              BorderRadius.circular(13),
                                          boxShadow: [
                                            BoxShadow(
                                              color: Colors.black
                                                  .withValues(alpha: 0.16),
                                              blurRadius: 6,
                                              offset: const Offset(0, 2),
                                            ),
                                          ],
                                        ),
                                        alignment: Alignment.center,
                                        child: Icon(
                                          Icons.unfold_more_rounded,
                                          size: 16,
                                          color: _draggingThumb
                                              ? cs.onPrimary
                                              : cs.onPrimaryContainer,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          if (_draggingThumb && previewChapter != null)
                            Positioned(
                              top: (thumbTop + 6).clamp(
                                8.0,
                                (trackHeight - 48).clamp(8.0, double.infinity),
                              ),
                              right: 48,
                              child: IgnorePointer(
                                child: Material(
                                  color: cs.inverseSurface,
                                  elevation: 4,
                                  borderRadius: BorderRadius.circular(12),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      maxWidth: 240,
                                    ),
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 12,
                                        vertical: 8,
                                      ),
                                      child: Text(
                                        '${previewChapter.index + 1}/${list.length} · ${previewChapter.title}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                          color: cs.onInverseSurface,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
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
                                  final updated = await widget.onAddBookmark();
                                  if (mounted) {
                                    setState(() => _bookmarks = updated);
                                  }
                                },
                                icon:
                                    const Icon(Icons.bookmark_add_outlined),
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
                                icon:
                                    const Icon(Icons.delete_outline_rounded),
                                onPressed: () async {
                                  final updated =
                                      await widget.onDeleteBookmark(bm);
                                  if (mounted) {
                                    setState(() => _bookmarks = updated);
                                  }
                                },
                              ),
                              onTap: () => widget.onSelectBookmark(bm),
                            );
                          },
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _FullTextSearchScope {
  upToCurrent,
  wholeBook,
  cachedOnly,
}

class _SearchMatchItem {
  final int chapterIndex;
  final String chapterTitle;
  final int charOffset;
  final String beforeText;
  final String matchText;
  final String afterText;

  const _SearchMatchItem({
    required this.chapterIndex,
    required this.chapterTitle,
    required this.charOffset,
    required this.beforeText,
    required this.matchText,
    required this.afterText,
  });
}

class _FullTextSearchSheet extends StatefulWidget {
  final AppState appState;
  final BookItem book;
  final List<ChapterItem> chapters;
  final int currentChapterIndex;
  final bool useReplaceRule;
  final Map<int, String> memoryCache;
  final void Function(int index, String text) onCacheChapter;
  final String initialQuery;
  final void Function(int chapterIndex, int charOffset) onJumpToMatch;

  const _FullTextSearchSheet({
    required this.appState,
    required this.book,
    required this.chapters,
    required this.currentChapterIndex,
    required this.useReplaceRule,
    required this.memoryCache,
    required this.onCacheChapter,
    required this.initialQuery,
    required this.onJumpToMatch,
  });

  @override
  State<_FullTextSearchSheet> createState() => _FullTextSearchSheetState();
}

class _FullTextSearchSheetState extends State<_FullTextSearchSheet> {
  static const int _maxMatchesPerChapter = 8;
  static const int _maxTotalMatches = 300;

  late final TextEditingController _queryCtrl;
  final ScrollController _resultScrollCtrl = ScrollController();

  _FullTextSearchScope _scope = _FullTextSearchScope.upToCurrent;
  final List<_SearchMatchItem> _results = [];
  bool _searching = false;
  bool _cancelled = false;
  int _scannedChapters = 0;
  int _totalToScan = 0;
  int _searchEpoch = 0;

  @override
  void initState() {
    super.initState();
    _queryCtrl = TextEditingController(text: widget.initialQuery);
    if (widget.initialQuery.trim().isNotEmpty) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        _startSearch();
      });
    }
  }

  @override
  void dispose() {
    _cancelled = true;
    _searchEpoch++;
    _queryCtrl.dispose();
    _resultScrollCtrl.dispose();
    super.dispose();
  }

  String _joinNormalizedBody(String raw) {
    final paras = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((e) => e.replaceAll(RegExp(r'^[\s\u3000]+|[\s\u3000]+$'), ''))
        .where((e) => e.isNotEmpty)
        .toList();
    return paras.join();
  }

  Future<String?> _getChapterText(int index, bool allowNetwork) async {
    final mem = widget.memoryCache[index];
    if (mem != null && mem.isNotEmpty) return mem;

    final disk = await widget.appState.offlineCache
        .loadChapterContent(widget.book.bookUrl, index);
    if (disk != null && disk.isNotEmpty) {
      return disk;
    }

    if (!allowNetwork) return null;
    final s = widget.appState.server;
    if (!s.isValid) return null;

    try {
      final text = await widget.appState.api.getBookContent(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        bookSourceUrl: widget.book.origin,
        url: widget.book.bookUrl,
        index: index,
        bookName: widget.book.name,
        useReplaceRule: widget.useReplaceRule,
      );
      if (text.isNotEmpty) {
        widget.onCacheChapter(index, text);
        await widget.appState.offlineCache
            .saveChapterContent(widget.book.bookUrl, index, text);
      }
      return text;
    } catch (_) {
      return null;
    }
  }

  Future<void> _startSearch() async {
    final query = _queryCtrl.text.trim();
    if (query.isEmpty || widget.chapters.isEmpty) return;

    final epoch = ++_searchEpoch;
    final endChapter = _scope == _FullTextSearchScope.upToCurrent
        ? (widget.currentChapterIndex + 1).clamp(1, widget.chapters.length)
        : widget.chapters.length;
    final allowNetwork = _scope != _FullTextSearchScope.cachedOnly;

    setState(() {
      _searching = true;
      _cancelled = false;
      _results.clear();
      _scannedChapters = 0;
      _totalToScan = endChapter;
    });

    final lowerQuery = query.toLowerCase();

    // Scan strictly from chapter 0 -> endChapter - 1 so results are naturally
    // ordered from beginning to end (first result = first appearance).
    for (var chIdx = 0; chIdx < endChapter; chIdx++) {
      if (_cancelled || !mounted || epoch != _searchEpoch) break;
      if (_results.length >= _maxTotalMatches) break;

      final raw = await _getChapterText(chIdx, allowNetwork);
      if (_cancelled || !mounted || epoch != _searchEpoch) break;

      if (raw != null && raw.isNotEmpty) {
        final body = _joinNormalizedBody(raw);
        final lowerBody = body.toLowerCase();
        var searchFrom = 0;
        var chapterMatches = 0;
        final chTitle = widget.chapters[chIdx].title;

        while (searchFrom < lowerBody.length &&
            chapterMatches < _maxMatchesPerChapter &&
            _results.length < _maxTotalMatches) {
          final foundAt = lowerBody.indexOf(lowerQuery, searchFrom);
          if (foundAt < 0) break;

          final beforeStart = (foundAt - 18).clamp(0, body.length);
          final matchEnd = (foundAt + query.length).clamp(0, body.length);
          final afterEnd = (matchEnd + 36).clamp(0, body.length);

          _results.add(
            _SearchMatchItem(
              chapterIndex: chIdx,
              chapterTitle: chTitle,
              charOffset: foundAt,
              beforeText:
                  '${beforeStart > 0 ? "…" : ""}${body.substring(beforeStart, foundAt)}',
              matchText: body.substring(foundAt, matchEnd),
              afterText:
                  '${body.substring(matchEnd, afterEnd)}${afterEnd < body.length ? "…" : ""}',
            ),
          );

          chapterMatches++;
          searchFrom = matchEnd;
        }
      }

      _scannedChapters = chIdx + 1;
      // Update UI every chapter if matches were found, or every 5 chapters for progress.
      if (mounted &&
          epoch == _searchEpoch &&
          (_scannedChapters % 5 == 0 ||
              _scannedChapters == endChapter ||
              _results.isNotEmpty)) {
        setState(() {});
      }
    }

    if (mounted && epoch == _searchEpoch) {
      setState(() => _searching = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return SizedBox(
      height: MediaQuery.of(context).size.height * 0.85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _queryCtrl,
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: '输入人物名或关键词（按从前往后排序）',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _queryCtrl.text.isNotEmpty
                          ? IconButton(
                              icon: const Icon(Icons.clear_rounded),
                              onPressed: () {
                                _queryCtrl.clear();
                                setState(() {});
                              },
                            )
                          : null,
                      isDense: true,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (_) => _startSearch(),
                  ),
                ),
                const SizedBox(width: 8),
                if (_searching)
                  FilledButton.tonal(
                    onPressed: () {
                      _cancelled = true;
                      setState(() => _searching = false);
                    },
                    child: const Text('停止'),
                  )
                else
                  FilledButton(
                    onPressed: _startSearch,
                    child: const Text('搜索'),
                  ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<_FullTextSearchScope>(
                showSelectedIcon: false,
                style: const ButtonStyle(
                  visualDensity: VisualDensity.compact,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                segments: const [
                  ButtonSegment(
                    value: _FullTextSearchScope.upToCurrent,
                    label: Text('从头到当前章', maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: _FullTextSearchScope.wholeBook,
                    label: Text('全书', maxLines: 1, softWrap: false),
                  ),
                  ButtonSegment(
                    value: _FullTextSearchScope.cachedOnly,
                    label: Text('仅已缓存', maxLines: 1, softWrap: false),
                  ),
                ],
                selected: {_scope},
                onSelectionChanged: (val) {
                  setState(() => _scope = val.first);
                  if (_queryCtrl.text.trim().isNotEmpty) {
                    _startSearch();
                  }
                },
              ),
            ),
          ),
          const SizedBox(height: 8),
          if (_searching && _totalToScan > 0)
            LinearProgressIndicator(
              value: (_scannedChapters / _totalToScan).clamp(0.0, 1.0),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  _searching
                      ? '正在搜索第 $_scannedChapters / $_totalToScan 章...'
                      : (_totalToScan > 0
                          ? '已扫描 $_scannedChapters / $_totalToScan 章'
                          : '按章节从前往后排序，首位即为初次出场'),
                  style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                ),
                Text(
                  '已找到 ${_results.length} 处',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: cs.primary,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _results.isEmpty
                ? Center(
                    child: Text(
                      _searching
                          ? '正在从第一章开始检索...'
                          : (_totalToScan > 0
                              ? '未找到匹配内容'
                              : '输入关键词后点击搜索'),
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                : Scrollbar(
                    controller: _resultScrollCtrl,
                    thumbVisibility: true,
                    interactive: true,
                    child: ListView.separated(
                      controller: _resultScrollCtrl,
                      itemCount: _results.length,
                      separatorBuilder: (_, __) => const Divider(height: 1),
                      itemBuilder: (_, i) {
                        final item = _results[i];
                        final isFirst = i == 0;
                        return ListTile(
                          title: Row(
                            children: [
                              if (isFirst) ...[
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: cs.primaryContainer,
                                    borderRadius: BorderRadius.circular(6),
                                  ),
                                  child: Text(
                                    '初次出场',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: cs.onPrimaryContainer,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 6),
                              ],
                              Expanded(
                                child: Text(
                                  item.chapterTitle,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                              Text(
                                '第 ${item.chapterIndex + 1} 章',
                                style: TextStyle(
                                  fontSize: 11,
                                  color: cs.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text.rich(
                              TextSpan(
                                style: TextStyle(
                                  fontSize: 13,
                                  color: cs.onSurface.withValues(alpha: 0.85),
                                  height: 1.4,
                                ),
                                children: [
                                  TextSpan(text: item.beforeText),
                                  TextSpan(
                                    text: item.matchText,
                                    style: TextStyle(
                                      backgroundColor: cs.primaryContainer,
                                      color: cs.onPrimaryContainer,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  TextSpan(text: item.afterText),
                                ],
                              ),
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          onTap: () => widget.onJumpToMatch(
                            item.chapterIndex,
                            item.charOffset,
                          ),
                        );
                      },
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

class _WindowsReaderTitleBar extends StatelessWidget {
  const _WindowsReaderTitleBar();

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = cs.onSurface.withValues(alpha: 0.85);

    return SizedBox(
      height: 32,
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onPanStart: (_) => WinWindowService.startDragging(),
              onDoubleTap: WinWindowService.toggleMaximize,
              child: Padding(
                padding: const EdgeInsets.only(left: 10),
                child: Row(
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: Image.asset(
                        'assets/icon/app_icon.png',
                        width: 16,
                        height: 16,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Icon(
                          Icons.auto_stories_rounded,
                          size: 16,
                          color: cs.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '轻阅读',
                      style: TextStyle(
                        fontSize: 12,
                        color: fg,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          _WinCaptionButton(
            tooltip: '最小化',
            type: _WinCaptionIconType.minimize,
            color: fg,
            onPressed: WinWindowService.minimize,
          ),
          ValueListenableBuilder<bool>(
            valueListenable: WinWindowService.isMaximized,
            builder: (_, maximized, __) {
              return _WinCaptionButton(
                tooltip: maximized ? '向下还原' : '最大化',
                type: maximized
                    ? _WinCaptionIconType.restore
                    : _WinCaptionIconType.maximize,
                color: fg,
                onPressed: WinWindowService.toggleMaximize,
              );
            },
          ),
          _WinCaptionButton(
            tooltip: '关闭',
            type: _WinCaptionIconType.close,
            color: fg,
            isClose: true,
            onPressed: WinWindowService.close,
          ),
        ],
      ),
    );
  }
}

enum _WinCaptionIconType { minimize, maximize, restore, close }

class _WinCaptionButton extends StatefulWidget {
  final String tooltip;
  final _WinCaptionIconType type;
  final Color color;
  final bool isClose;
  final VoidCallback onPressed;

  const _WinCaptionButton({
    required this.tooltip,
    required this.type,
    required this.color,
    required this.onPressed,
    this.isClose = false,
  });

  @override
  State<_WinCaptionButton> createState() => _WinCaptionButtonState();
}

class _WinCaptionButtonState extends State<_WinCaptionButton> {
  bool _hovered = false;
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Color bg = Colors.transparent;
    Color iconColor = widget.color;

    if (widget.isClose) {
      if (_pressed) {
        bg = const Color(0xFFB22417);
        iconColor = Colors.white;
      } else if (_hovered) {
        bg = const Color(0xFFC42B1C);
        iconColor = Colors.white;
      }
    } else {
      if (_pressed) {
        bg = cs.onSurface.withValues(alpha: 0.14);
      } else if (_hovered) {
        bg = cs.onSurface.withValues(alpha: 0.08);
      }
    }

    return Tooltip(
      message: widget.tooltip,
      waitDuration: const Duration(milliseconds: 500),
      child: MouseRegion(
        cursor: SystemMouseCursors.basic,
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() {
          _hovered = false;
          _pressed = false;
        }),
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => setState(() => _pressed = true),
          onTapUp: (_) => setState(() => _pressed = false),
          onTapCancel: () => setState(() => _pressed = false),
          onTap: widget.onPressed,
          child: Container(
            width: 46,
            height: 32,
            color: bg,
            alignment: Alignment.center,
            child: CustomPaint(
              size: const Size(10, 10),
              painter: _WinCaptionIconPainter(
                type: widget.type,
                color: iconColor,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _WinCaptionIconPainter extends CustomPainter {
  final _WinCaptionIconType type;
  final Color color;

  const _WinCaptionIconPainter({
    required this.type,
    required this.color,
  });

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke
      ..isAntiAlias = type == _WinCaptionIconType.close;

    switch (type) {
      case _WinCaptionIconType.minimize:
        final y = (size.height / 2).floorToDouble() + 0.5;
        canvas.drawLine(Offset(0, y), Offset(size.width, y), paint);
      case _WinCaptionIconType.maximize:
        canvas.drawRect(
          Rect.fromLTRB(0.5, 0.5, size.width - 0.5, size.height - 0.5),
          paint,
        );
      case _WinCaptionIconType.restore:
        // Front square (bottom-left)
        canvas.drawRect(
          Rect.fromLTRB(0.5, 2.5, size.width - 2.5, size.height - 0.5),
          paint,
        );
        // Back square visible L-shape (top-right)
        final path = Path()
          ..moveTo(2.5, 2.5)
          ..lineTo(2.5, 0.5)
          ..lineTo(size.width - 0.5, 0.5)
          ..lineTo(size.width - 0.5, size.height - 2.5)
          ..lineTo(size.width - 2.5, size.height - 2.5);
        canvas.drawPath(path, paint);
      case _WinCaptionIconType.close:
        canvas.drawLine(
          const Offset(0.5, 0.5),
          Offset(size.width - 0.5, size.height - 0.5),
          paint,
        );
        canvas.drawLine(
          Offset(size.width - 0.5, 0.5),
          Offset(0.5, size.height - 0.5),
          paint,
        );
    }
  }

  @override
  bool shouldRepaint(covariant _WinCaptionIconPainter oldDelegate) {
    return oldDelegate.type != type || oldDelegate.color != color;
  }
}
