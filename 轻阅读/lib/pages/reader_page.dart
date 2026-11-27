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
  final Map<int, String> _contentCache = {};

  int _chapterIndex = 0;
  int _pageIndex = 0;
  List<String> _pages = [];
  String _rawContent = '';
  bool _loading = true;
  String? _error;

  bool _showMenu = false;
  late bool _useReplaceRule;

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
    _setImmersive(true);
    _initReader();
  }

  @override
  void dispose() {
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

  Future<void> _initReader() async {
    if (widget.initialChapters != null && widget.initialChapters!.isNotEmpty) {
      _chapters = widget.initialChapters!;
      await _loadChapter(_chapterIndex, initialRatio: _book.durChapterPos);
      return;
    }

    final p = widget.appState.activeProfile;
    if (p == null) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final list = await widget.appState.api.getChapterList(
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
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
    final p = widget.appState.activeProfile;
    if (p == null) return;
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
          baseUrl: p.baseUrl,
          accessToken: p.accessToken,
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
      _rawContent = _formatContent(text);
      _lastSettingsHash = 0; // force repagination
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
    final p = widget.appState.activeProfile;
    if (p == null) return;
    try {
      final text = await widget.appState.api.getBookContent(
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
        bookSourceUrl: _book.origin,
        url: _book.bookUrl,
        index: index,
        bookName: _book.name,
        useReplaceRule: _useReplaceRule,
      );
      _contentCache[index] = text;
    } catch (_) {}
  }

  String _formatContent(String raw) {
    final lines = raw
        .replaceAll('\r\n', '\n')
        .split('\n')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .map((e) => '　　$e')
        .toList();
    if (lines.isEmpty) return '　　（本章内容为空）';
    return lines.join('\n\n');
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
    final p = widget.appState.activeProfile;
    if (p == null) return;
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
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
        url: _book.bookUrl,
        index: _chapterIndex,
        title: title,
        pos: ratio,
      );
    } catch (_) {}
  }

  void _paginate(Size viewport) {
    final settings = widget.appState.readerSettings;
    final hash = Object.hash(
      viewport.width.round(),
      viewport.height.round(),
      settings.fontSize,
      settings.lineHeight,
      settings.horizontalPadding,
      _rawContent.hashCode,
    );
    if (hash == _lastSettingsHash && _pages.isNotEmpty) return;

    _lastViewport = viewport;
    _lastSettingsHash = hash;

    final maxWidth =
        (viewport.width - settings.horizontalPadding * 2).clamp(120.0, 2000.0);
    final maxHeight = (viewport.height - 96).clamp(160.0, 3000.0);

    final style = TextStyle(
      fontSize: settings.fontSize,
      height: settings.lineHeight,
    );

    final fullText = '$_currentChapterTitle\n\n$_rawContent';
    final pages = <String>[];
    var start = 0;

    final painter = TextPainter(
      textDirection: TextDirection.ltr,
      textAlign: TextAlign.justify,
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

  void _nextPage() {
    if (_showMenu) {
      _toggleMenu();
      return;
    }
    if (_pageIndex + 1 < _pages.length) {
      _pageController?.nextPage(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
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
      _pageController?.previousPage(
        duration: const Duration(milliseconds: 220),
        curve: Curves.easeOutCubic,
      );
    } else if (_chapterIndex > 0) {
      _loadChapter(_chapterIndex - 1, startAtEnd: true);
    } else {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已经是第一章了')),
      );
    }
  }

  void _showTocSheet() {
    var reversed = false;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setModalState) {
            final list = reversed ? _chapters.reversed.toList() : _chapters;
            return SizedBox(
              height: MediaQuery.of(ctx).size.height * 0.78,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 12, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            '目录 (${_chapters.length} 章)',
                            style: Theme.of(ctx)
                                .textTheme
                                .titleMedium
                                ?.copyWith(fontWeight: FontWeight.bold),
                          ),
                        ),
                        IconButton(
                          tooltip: reversed ? '切换为正序' : '切换为倒序',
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
                          tooltip: '强制刷新目录',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () async {
                            Navigator.pop(ctx);
                            final p = widget.appState.activeProfile;
                            if (p == null) return;
                            setState(() => _loading = true);
                            try {
                              final fresh =
                                  await widget.appState.api.getChapterList(
                                baseUrl: p.baseUrl,
                                accessToken: p.accessToken,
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
                  const Divider(height: 1),
                  Expanded(
                    child: ListView.builder(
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
                              ? const Icon(Icons.play_arrow_rounded, size: 18)
                              : null,
                          onTap: () {
                            Navigator.pop(ctx);
                            _toggleMenu();
                            _loadChapter(ch.index);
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

  void _showTypographySheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return AnimatedBuilder(
          animation: widget.appState,
          builder: (_, __) {
            final s = widget.appState.readerSettings;
            return SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        const Text(
                          '阅读排版与主题',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                          ),
                        ),
                        SegmentedButton<bool>(
                          segments: const [
                            ButtonSegment(value: false, label: Text('左右翻页')),
                            ButtonSegment(value: true, label: Text('上下滚动')),
                          ],
                          selected: {s.isScrollMode},
                          onSelectionChanged: (val) {
                            widget.appState.updateReaderSettings(
                              s.copyWith(isScrollMode: val.first),
                            );
                          },
                        ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Row(
                      children: [
                        const SizedBox(width: 52, child: Text('字号')),
                        Expanded(
                          child: Slider(
                            value: s.fontSize,
                            min: 14,
                            max: 30,
                            divisions: 16,
                            label: s.fontSize.round().toString(),
                            onChanged: (v) {
                              widget.appState.updateReaderSettings(
                                s.copyWith(fontSize: v),
                              );
                            },
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text('${s.fontSize.round()}'),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 52, child: Text('行距')),
                        Expanded(
                          child: Slider(
                            value: s.lineHeight,
                            min: 1.2,
                            max: 2.4,
                            divisions: 12,
                            label: s.lineHeight.toStringAsFixed(1),
                            onChanged: (v) {
                              widget.appState.updateReaderSettings(
                                s.copyWith(lineHeight: v),
                              );
                            },
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text(s.lineHeight.toStringAsFixed(1)),
                        ),
                      ],
                    ),
                    Row(
                      children: [
                        const SizedBox(width: 52, child: Text('边距')),
                        Expanded(
                          child: Slider(
                            value: s.horizontalPadding,
                            min: 10,
                            max: 36,
                            divisions: 13,
                            label: s.horizontalPadding.round().toString(),
                            onChanged: (v) {
                              widget.appState.updateReaderSettings(
                                s.copyWith(horizontalPadding: v),
                              );
                            },
                          ),
                        ),
                        SizedBox(
                          width: 32,
                          child: Text('${s.horizontalPadding.round()}'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    const Text(
                      '背景配色',
                      style: TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 10,
                      runSpacing: 8,
                      children: List.generate(kReaderThemes.length, (i) {
                        final theme = kReaderThemes[i];
                        final selected = s.themeIndex == i;
                        return ChoiceChip(
                          avatar: CircleAvatar(
                            backgroundColor: theme.background,
                            radius: 9,
                          ),
                          label: Text(theme.name),
                          selected: selected,
                          onSelected: (_) {
                            widget.appState.updateReaderSettings(
                              s.copyWith(themeIndex: i),
                            );
                          },
                        );
                      }),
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

  Future<void> _showChangeSourceSheet() async {
    final p = widget.appState.activeProfile;
    if (p == null) return;
    final enabledSources =
        widget.appState.sources.where((s) => s.enabled).toList();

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
                        baseUrl: p.baseUrl,
                        accessToken: p.accessToken,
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
                      if (ctx.mounted) {
                        setModalState(() {});
                      }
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
                                      baseUrl: p.baseUrl,
                                      accessToken: p.accessToken,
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
      return GestureDetector(
        behavior: HitTestBehavior.translucent,
        onTap: _toggleMenu,
        child: SingleChildScrollView(
          controller: _scrollController,
          padding: EdgeInsets.fromLTRB(
            settings.horizontalPadding,
            24,
            settings.horizontalPadding,
            40,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _currentChapterTitle,
                style: TextStyle(
                  fontSize: settings.fontSize + 4,
                  fontWeight: FontWeight.bold,
                  color: preset.text,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 20),
              Text(
                _rawContent,
                textAlign: TextAlign.justify,
                style: TextStyle(
                  fontSize: settings.fontSize,
                  height: settings.lineHeight,
                  color: preset.text,
                ),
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
            final dx = details.localPosition.dx;
            final w = constraints.maxWidth;
            if (dx < w * 0.3) {
              _prevPage();
            } else if (dx > w * 0.7) {
              _nextPage();
            } else {
              _toggleMenu();
            }
          },
          child: Column(
            children: [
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
                        vertical: 6,
                      ),
                      child: Text(
                        _pages[idx],
                        textAlign: TextAlign.justify,
                        style: TextStyle(
                          fontSize: settings.fontSize,
                          height: settings.lineHeight,
                          color: preset.text,
                        ),
                      ),
                    );
                  },
                ),
              ),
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
                          : '${_chapterIndex + 1}/${_chapters.length} 章',
                      style: TextStyle(
                        fontSize: 12,
                        color: preset.secondaryText,
                      ),
                    ),
                    Text(
                      '${_pageIndex + 1}/${_pages.length}',
                      style: TextStyle(
                        fontSize: 12,
                        color: preset.secondaryText,
                      ),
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
                        value: _chapterIndex.toDouble().clamp(0, maxChapter.toDouble()),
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
                      label: '目录',
                      onTap: _showTocSheet,
                    ),
                    _BottomMenuButton(
                      icon: isNight
                          ? Icons.light_mode_rounded
                          : Icons.dark_mode_rounded,
                      label: isNight ? '日间' : '夜间',
                      onTap: () {
                        widget.appState.updateReaderSettings(
                          settings.copyWith(themeIndex: isNight ? 0 : 4),
                        );
                      },
                    ),
                    _BottomMenuButton(
                      icon: Icons.text_fields_rounded,
                      label: '界面排版',
                      onTap: _showTypographySheet,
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
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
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
