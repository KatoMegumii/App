import 'dart:async';
import 'package:flutter/material.dart';
import '../models/zlib_models.dart';
import '../state/app_state.dart';
import '../state/zlib_state.dart';
import '../theme/studio_theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/zlib_sheets.dart';
import 'zlib_book_detail_page.dart';

class BookstorePage extends StatefulWidget {
  final AppState appState;
  final String? initialQuery;

  const BookstorePage({
    super.key,
    required this.appState,
    this.initialQuery,
  });

  @override
  State<BookstorePage> createState() => _BookstorePageState();
}

class _BookstorePageState extends State<BookstorePage> {
  final TextEditingController _queryCtrl = TextEditingController();
  final FocusNode _searchFocus = FocusNode();
  final ScrollController _searchScroll = ScrollController();

  ZlibRankingTab _rankingTab = ZlibRankingTab.popular;
  ZlibSearchFilter _filter = const ZlibSearchFilter();

  bool _searchMode = false;
  bool _searching = false;
  bool _loadingMore = false;
  String? _searchError;
  String _activeQuery = '';
  int _searchPage = 1;
  bool _hasNextPage = false;
  int _searchRunId = 0;
  final List<ZlibBook> _searchResults = [];

  @override
  void initState() {
    super.initState();
    _searchScroll.addListener(_onSearchScroll);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await widget.appState.zlib.ensureBookstoreReady();
      if (!mounted) return;
      final initQ = widget.initialQuery?.trim() ?? '';
      if (initQ.isNotEmpty) {
        _queryCtrl.text = initQ;
        unawaited(_runSearch(initQ, reset: true));
      }
    });
  }

  @override
  void dispose() {
    _searchRunId++;
    _searchScroll.dispose();
    _searchFocus.dispose();
    _queryCtrl.dispose();
    super.dispose();
  }

  void _onSearchScroll() {
    if (!_searchMode || _searching || _loadingMore || !_hasNextPage) return;
    if (_searchScroll.position.pixels >=
        _searchScroll.position.maxScrollExtent - 320) {
      unawaited(_runSearch(_activeQuery, reset: false));
    }
  }

  Future<void> _runSearch(String rawQuery, {required bool reset}) async {
    final q = rawQuery.trim();
    if (q.isEmpty) {
      _exitSearchMode();
      return;
    }
    final zlib = widget.appState.zlib;
    final runId = reset ? ++_searchRunId : _searchRunId;

    if (reset) {
      _searchFocus.unfocus();
      unawaited(zlib.addSearchHistory(q));
      setState(() {
        _searchMode = true;
        _activeQuery = q;
        _searching = true;
        _loadingMore = false;
        _searchError = null;
        _searchPage = 1;
        _hasNextPage = false;
        _searchResults.clear();
      });
    } else {
      if (_loadingMore || !_hasNextPage) return;
      setState(() {
        _loadingMore = true;
        _searchError = null;
      });
    }

    try {
      final targetPage = reset ? 1 : _searchPage + 1;
      final res = await zlib.runWithMirrorFailover(
        (host) => zlib.api.search(
          host: host,
          message: q,
          filter: _filter,
          page: targetPage,
          limit: 50,
          session: zlib.currentSession,
          customHosts: zlib.customHostSet,
        ),
      );
      if (!mounted || runId != _searchRunId) return;
      final existingRefs = _searchResults.map((b) => b.ref).toSet();
      final added =
          res.books.where((b) => existingRefs.add(b.ref)).toList();
      setState(() {
        _searchResults.addAll(added);
        _searchPage = res.page;
        _hasNextPage = res.hasNext && added.isNotEmpty;
        _searching = false;
        _loadingMore = false;
      });
    } catch (e) {
      if (!mounted || runId != _searchRunId) return;
      setState(() {
        _searchError = e.toString();
        _searching = false;
        _loadingMore = false;
      });
    }
  }

  void _exitSearchMode() {
    _searchRunId++;
    _queryCtrl.clear();
    _searchFocus.unfocus();
    setState(() {
      _searchMode = false;
      _activeQuery = '';
      _searching = false;
      _loadingMore = false;
      _searchError = null;
      _searchResults.clear();
    });
  }

  void _openDetail(ZlibBook book) {
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ZlibBookDetailPage(
          appState: widget.appState,
          book: book,
          onSearchKeyword: (kw) {
            _queryCtrl.text = kw;
            unawaited(_runSearch(kw, reset: true));
          },
        ),
      ),
    );
  }

  Future<void> _openFilterSheet() async {
    final updated = await showZlibFilterSheet(
      context: context,
      appState: widget.appState,
      current: _filter,
    );
    if (updated == null || !mounted) return;
    setState(() => _filter = updated);
    if (_searchMode && _activeQuery.isNotEmpty) {
      unawaited(_runSearch(_activeQuery, reset: true));
    }
  }

  void _selectRankingTab(ZlibRankingTab tab) {
    if (_rankingTab == tab) return;
    setState(() => _rankingTab = tab);
    unawaited(widget.appState.zlib.loadFeed(tab));
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final zlib = widget.appState.zlib;

    return AnimatedBuilder(
      animation: zlib,
      builder: (context, _) {
        final session = zlib.currentSession;
        final hostCheck = zlib.activeHostCheck;

        return Scaffold(
          appBar: AppBar(
            titleSpacing: widget.initialQuery != null ? 0 : 16,
            title: Row(
              children: [
                const Text(
                  '电子书城',
                  style: TextStyle(fontWeight: FontWeight.w700),
                ),
                const SizedBox(width: 10),
                Flexible(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => showZlibMirrorSheet(context, widget.appState),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: p.surface,
                        borderRadius: BorderRadius.circular(99),
                        border: Border.all(color: p.border),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (zlib.probingDomains)
                            SizedBox(
                              width: 10,
                              height: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.6,
                                color: p.accent,
                              ),
                            )
                          else
                            Container(
                              width: 7,
                              height: 7,
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: hostCheck == null
                                    ? p.ink3
                                    : (hostCheck.isHealthy
                                        ? p.sage
                                        : Colors.orange),
                              ),
                            ),
                          const SizedBox(width: 6),
                          Flexible(
                            child: Text(
                              zlib.probingDomains
                                  ? '优选镜像…'
                                  : (hostCheck?.isHealthy == true &&
                                          hostCheck?.latencyMs != null
                                      ? '${zlib.isActiveHostPersonal ? '专属 · ' : ''}${zlib.activeHost} · ${hostCheck!.latencyMs}ms'
                                      : '${zlib.isActiveHostPersonal ? '专属 · ' : ''}${zlib.activeHost}'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 11.5,
                                fontWeight: FontWeight.w500,
                                color: p.ink2,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ],
            ),
            actions: [
              IconButton(
                tooltip: '下载管理',
                onPressed: () =>
                    showZlibDownloadsSheet(context, widget.appState),
                icon: Badge(
                  isLabelVisible: zlib.activeDownloadCount > 0,
                  label: Text('${zlib.activeDownloadCount}'),
                  child: const Icon(Icons.download_for_offline_outlined),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: InkWell(
                  borderRadius: BorderRadius.circular(99),
                  onTap: () => showZlibAccountSheet(context, widget.appState),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 5,
                    ),
                    decoration: BoxDecoration(
                      color: zlib.isLoggedIn ? p.accentSoft : p.surface,
                      borderRadius: BorderRadius.circular(99),
                      border: Border.all(
                        color: zlib.isLoggedIn ? p.accent.withValues(alpha: 0.35) : p.border,
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          zlib.isLoggedIn
                              ? Icons.verified_user_outlined
                              : Icons.login_rounded,
                          size: 15,
                          color: zlib.isLoggedIn ? p.accent : p.ink2,
                        ),
                        const SizedBox(width: 5),
                        Text(
                          zlib.isLoggedIn
                              ? (session!.quotaKnown
                                  ? '余 ${session.dailyRemaining}/${session.downloadsLimit}'
                                  : session.displayName)
                              : '登录',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                            color: zlib.isLoggedIn ? p.accent : p.ink,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          body: Column(
            children: [
              _buildSearchBar(p, zlib),
              if (_searchMode)
                Expanded(child: _buildSearchResultsBody(p, zlib))
              else
                Expanded(child: _buildRankingsBody(p, zlib)),
            ],
          ),
        );
      },
    );
  }

  Widget _buildSearchBar(StudioPalette p, ZlibState zlib) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Container(
                  height: 44,
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(color: p.border),
                  ),
                  child: Row(
                    children: [
                      const SizedBox(width: 12),
                      Icon(Icons.search_rounded, size: 19, color: p.ink3),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _queryCtrl,
                          focusNode: _searchFocus,
                          textInputAction: TextInputAction.search,
                          style: TextStyle(fontSize: 14, color: p.ink),
                          decoration: InputDecoration(
                            hintText: '搜 Z-Library 书名、作者、ISBN…',
                            hintStyle: TextStyle(fontSize: 13.5, color: p.ink3),
                            border: InputBorder.none,
                            isDense: true,
                          ),
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (v) => _runSearch(v, reset: true),
                        ),
                      ),
                      if (_queryCtrl.text.isNotEmpty || _searchMode)
                        IconButton(
                          tooltip: '清空并返回榜单',
                          icon: Icon(Icons.close_rounded,
                              size: 18, color: p.ink3),
                          onPressed: _exitSearchMode,
                        ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 8),
              InkWell(
                borderRadius: BorderRadius.circular(13),
                onTap: _openFilterSheet,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: _filter.isActive ? p.accentSoft : p.surface,
                    borderRadius: BorderRadius.circular(13),
                    border: Border.all(
                      color: _filter.isActive ? p.accent : p.border,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.tune_rounded,
                        size: 18,
                        color: _filter.isActive ? p.accent : p.ink2,
                      ),
                      if (_filter.isActive) ...[
                        const SizedBox(width: 4),
                        Text(
                          '${_filter.activeCount}',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ],
          ),
          // Recent search history pills when idle or typing
          if (!_searchMode && zlib.searchHistory.isNotEmpty) ...[
            const SizedBox(height: 8),
            SizedBox(
              height: 30,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: zlib.searchHistory.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 6),
                itemBuilder: (_, idx) {
                  if (idx == zlib.searchHistory.length) {
                    return TextButton(
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: () => zlib.clearSearchHistory(),
                      child: Text(
                        '清空历史',
                        style: TextStyle(fontSize: 11.5, color: p.ink3),
                      ),
                    );
                  }
                  final term = zlib.searchHistory[idx];
                  return GestureDetector(
                    onLongPress: () => zlib.removeSearchHistory(term),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(99),
                      onTap: () {
                        _queryCtrl.text = term;
                        unawaited(_runSearch(term, reset: true));
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 5,
                        ),
                        decoration: BoxDecoration(
                          color: p.surfaceSoft,
                          borderRadius: BorderRadius.circular(99),
                          border: Border.all(color: p.border),
                        ),
                        child: Text(
                          term,
                          style: TextStyle(fontSize: 11.5, color: p.ink2),
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildRankingsBody(StudioPalette p, ZlibState zlib) {
    final slice = zlib.feeds[_rankingTab] ?? const ZlibFeedSlice();
    final width = MediaQuery.sizeOf(context).width;
    final gridCols = width >= 1100
        ? 6
        : (width >= 840 ? 5 : (width >= 600 ? 4 : 3));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Ranking Tabs Strip
        SizedBox(
          height: 38,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: ZlibRankingTab.values.length,
            separatorBuilder: (_, __) => const SizedBox(width: 8),
            itemBuilder: (_, idx) {
              final tab = ZlibRankingTab.values[idx];
              final sel = _rankingTab == tab;
              return InkWell(
                borderRadius: BorderRadius.circular(11),
                onTap: () => _selectRankingTab(tab),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 140),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                  decoration: BoxDecoration(
                    color: sel ? p.accent : p.surface,
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(color: sel ? p.accent : p.border),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        switch (tab) {
                          ZlibRankingTab.popular => Icons.local_fire_department_rounded,
                          ZlibRankingTab.recommended => Icons.auto_awesome_rounded,
                          ZlibRankingTab.chineseEpub => Icons.menu_book_rounded,
                          ZlibRankingTab.recent => Icons.fiber_new_rounded,
                        },
                        size: 15,
                        color: sel ? Colors.white : p.ink2,
                      ),
                      const SizedBox(width: 5),
                      Text(
                        tab.label,
                        style: TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: sel ? Colors.white : p.ink,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),

        // Chinese EPUB sub-category chips
        if (_rankingTab == ZlibRankingTab.chineseEpub) ...[
          const SizedBox(height: 8),
          SizedBox(
            height: 32,
            child: ListView.separated(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: kZlibChineseCategories.length,
              separatorBuilder: (_, __) => const SizedBox(width: 6),
              itemBuilder: (_, idx) {
                final chip = kZlibChineseCategories[idx];
                final sel = zlib.chineseCategoryIndex == idx;
                return ChoiceChip(
                  label: Text(chip.label, style: const TextStyle(fontSize: 12)),
                  selected: sel,
                  visualDensity: VisualDensity.compact,
                  onSelected: (_) => zlib.selectChineseCategory(idx),
                );
              },
            ),
          ),
        ],
        const SizedBox(height: 8),

        // Content area
        Expanded(
          child: _buildFeedContent(p, zlib, slice, gridCols),
        ),
      ],
    );
  }

  Widget _buildFeedContent(
    StudioPalette p,
    ZlibState zlib,
    ZlibFeedSlice slice,
    int gridCols,
  ) {
    if (slice.loading && slice.books.isEmpty) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              zlib.probingDomains
                  ? '正在测速优选最快 Z-Library 镜像…'
                  : '正在加载「${_rankingTab.label}」…',
              style: TextStyle(fontSize: 13, color: p.ink2),
            ),
          ],
        ),
      );
    }

    if (slice.books.isEmpty) {
      final needsLogin =
          _rankingTab == ZlibRankingTab.recommended && !zlib.isLoggedIn;
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                needsLogin
                    ? Icons.auto_awesome_outlined
                    : Icons.cloud_off_rounded,
                size: 42,
                color: p.ink3,
              ),
              const SizedBox(height: 12),
              Text(
                slice.error ?? '当前榜单暂无内容',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, color: p.ink2, height: 1.5),
              ),
              const SizedBox(height: 16),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                alignment: WrapAlignment.center,
                children: [
                  if (needsLogin)
                    FilledButton.icon(
                      onPressed: () =>
                          showZlibAccountSheet(context, widget.appState),
                      icon: const Icon(Icons.login_rounded, size: 17),
                      label: const Text('登录 Z-Library / 导入 Cookie'),
                    )
                  else ...[
                    FilledButton.icon(
                      onPressed: () async {
                        await zlib.probeAllMirrors(switchToFastest: true);
                        await zlib.loadFeed(_rankingTab, force: true);
                      },
                      icon: const Icon(Icons.speed_rounded, size: 17),
                      label: const Text('一键测速切镜并重试'),
                    ),
                    OutlinedButton(
                      onPressed: () => zlib.loadFeed(_rankingTab, force: true),
                      child: const Text('重试'),
                    ),
                  ],
                ],
              ),
            ],
          ),
        ),
      );
    }

    final top3 = slice.books.take(3).toList();
    final rest = slice.books.length > 3 ? slice.books.sublist(3) : <ZlibBook>[];

    return RefreshIndicator(
      onRefresh: () => zlib.loadFeed(_rankingTab, force: true),
      child: CustomScrollView(
        slivers: [
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Row(
                children: [
                  Text(
                    _rankingTab.subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: p.ink3,
                    ),
                  ),
                  const Spacer(),
                  if (slice.loading)
                    const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  else
                    Text(
                      '共 ${slice.books.length} 本',
                      style: TextStyle(fontSize: 11.5, color: p.ink3),
                    ),
                ],
              ),
            ),
          ),

          // Top 3 Ranked Spotlight Cards
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverList.separated(
              itemCount: top3.length,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (_, idx) => _RankedSpotlightCard(
                rank: idx + 1,
                book: top3[idx],
                onTap: () => _openDetail(top3[idx]),
              ),
            ),
          ),

          if (rest.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 18, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Text(
                  '更多上榜好书',
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: p.ink2,
                  ),
                ),
              ),
            ),
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: gridCols,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.56,
                ),
                itemCount: rest.length,
                itemBuilder: (_, idx) {
                  final book = rest[idx];
                  final rank = idx + 4;
                  return _RankedGridTile(
                    rank: rank,
                    book: book,
                    onTap: () => _openDetail(book),
                  );
                },
              ),
            ),
          ] else
            const SliverToBoxAdapter(child: SizedBox(height: 28)),
        ],
      ),
    );
  }

  Widget _buildSearchResultsBody(StudioPalette p, ZlibState zlib) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  _searching
                      ? '正在搜索「$_activeQuery」…'
                      : '「$_activeQuery」· 已找到 ${_searchResults.length} 本${_hasNextPage ? '+' : ''}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: p.ink2),
                ),
              ),
              if (_filter.isActive)
                TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: () {
                    setState(() => _filter = const ZlibSearchFilter());
                    unawaited(_runSearch(_activeQuery, reset: true));
                  },
                  child: const Text('清除筛选', style: TextStyle(fontSize: 12)),
                ),
              TextButton(
                style: TextButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                ),
                onPressed: _exitSearchMode,
                child: const Text('返回榜单', style: TextStyle(fontSize: 12)),
              ),
            ],
          ),
        ),
        if (_searching) const LinearProgressIndicator(minHeight: 2),
        Expanded(
          child: _searching && _searchResults.isEmpty
              ? const Center(child: CircularProgressIndicator())
              : (_searchError != null && _searchResults.isEmpty)
                  ? Center(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.search_off_rounded,
                                size: 40, color: p.ink3),
                            const SizedBox(height: 10),
                            Text(
                              _searchError!,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.ink2, height: 1.5),
                            ),
                            const SizedBox(height: 14),
                            Wrap(
                              spacing: 10,
                              children: [
                                FilledButton.tonal(
                                  onPressed: () =>
                                      _runSearch(_activeQuery, reset: true),
                                  child: const Text('重试搜索'),
                                ),
                                OutlinedButton(
                                  onPressed: () => showZlibMirrorSheet(
                                      context, widget.appState),
                                  child: const Text('切换镜像'),
                                ),
                                if (!zlib.isLoggedIn)
                                  OutlinedButton(
                                    onPressed: () => showZlibAccountSheet(
                                        context, widget.appState),
                                    child: const Text('登录账号'),
                                  ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    )
                  : _searchResults.isEmpty
                      ? Center(
                          child: Text(
                            '未找到匹配图书，可尝试换个关键词或放宽筛选条件',
                            style: TextStyle(color: p.ink3),
                          ),
                        )
                      : ListView.separated(
                          controller: _searchScroll,
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                          itemCount:
                              _searchResults.length + (_hasNextPage ? 1 : 0),
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            if (idx >= _searchResults.length) {
                              return Padding(
                                padding: const EdgeInsets.all(14),
                                child: Center(
                                  child: _loadingMore
                                      ? const CircularProgressIndicator(
                                          strokeWidth: 2,
                                        )
                                      : TextButton(
                                          onPressed: () => _runSearch(
                                              _activeQuery,
                                              reset: false),
                                          child: const Text('加载更多'),
                                        ),
                                ),
                              );
                            }
                            final book = _searchResults[idx];
                            return _SearchResultCard(
                              index: idx + 1,
                              book: book,
                              onTap: () => _openDetail(book),
                            );
                          },
                        ),
        ),
      ],
    );
  }
}

class _RankedSpotlightCard extends StatelessWidget {
  final int rank;
  final ZlibBook book;
  final VoidCallback onTap;

  const _RankedSpotlightCard({
    required this.rank,
    required this.book,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final medalColor = switch (rank) {
      1 => const Color(0xFFD99A1E),
      2 => const Color(0xFF8C96A5),
      _ => const Color(0xFFB56E42),
    };

    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(11),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: p.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BookCover(
                imageUrl: book.coverUrl,
                title: book.title,
                author: book.authors,
                width: 62,
                height: 90,
                borderRadius: 9,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 7,
                            vertical: 2,
                          ),
                          margin: const EdgeInsets.only(right: 7, top: 1),
                          decoration: BoxDecoration(
                            color: medalColor.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(7),
                          ),
                          child: Text(
                            'TOP $rank',
                            style: TextStyle(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w800,
                              color: medalColor,
                            ),
                          ),
                        ),
                        Expanded(
                          child: Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (book.authors.isNotEmpty) ...[
                      const SizedBox(height: 4),
                      Text(
                        book.authors,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: p.ink2),
                      ),
                    ],
                    const SizedBox(height: 8),
                    _BookCapsulesRow(book: book),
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

class _RankedGridTile extends StatelessWidget {
  final int rank;
  final ZlibBook book;
  final VoidCallback onTap;

  const _RankedGridTile({
    required this.rank,
    required this.book,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (_, constraints) => BookCover(
                imageUrl: book.coverUrl,
                title: book.title,
                author: book.authors,
                width: constraints.maxWidth,
                height: constraints.maxHeight,
                borderRadius: 9,
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            book.title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              color: p.ink,
            ),
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              Text(
                '#$rank',
                style: TextStyle(
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                  color: p.accent,
                ),
              ),
              const SizedBox(width: 5),
              Expanded(
                child: Text(
                  book.extension.isNotEmpty
                      ? '${book.extension.toUpperCase()}${book.displaySize.isNotEmpty ? ' · ${book.displaySize}' : ''}'
                      : (book.authors.isNotEmpty ? book.authors : '电子书'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 10.5, color: p.ink3),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _SearchResultCard extends StatelessWidget {
  final int index;
  final ZlibBook book;
  final VoidCallback onTap;

  const _SearchResultCard({
    required this.index,
    required this.book,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Material(
      color: p.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: p.border),
          ),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              BookCover(
                imageUrl: book.coverUrl,
                title: book.title,
                author: book.authors,
                width: 64,
                height: 94,
                borderRadius: 9,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            book.title,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14.5,
                              fontWeight: FontWeight.w700,
                              color: p.ink,
                              height: 1.25,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Text(
                          '#$index',
                          style: TextStyle(
                            fontSize: 12.5,
                            fontWeight: FontWeight.w700,
                            color: p.accent,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                    if (book.publisher.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        book.publisher,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11.5, color: p.ink3),
                      ),
                    ],
                    if (book.authors.isNotEmpty) ...[
                      const SizedBox(height: 3),
                      Text(
                        book.authors,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12.5, color: p.ink2),
                      ),
                    ],
                    const SizedBox(height: 7),
                    _BookCapsulesRow(book: book),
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

class _BookCapsulesRow extends StatelessWidget {
  final ZlibBook book;

  const _BookCapsulesRow({required this.book});

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final pills = <Widget>[];

    if (!book.downloadable) {
      pills.add(_smallPill(
        text: '不可下载',
        fg: p.danger,
        bg: p.danger.withValues(alpha: 0.12),
        border: p.danger.withValues(alpha: 0.3),
      ));
    }

    if (book.interestScore != null || book.qualityScore != null) {
      final i =
          book.interestScore != null ? book.interestScore!.toStringAsFixed(1) : '—';
      final q =
          book.qualityScore != null ? book.qualityScore!.toStringAsFixed(1) : '—';
      pills.add(Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
        decoration: BoxDecoration(
          color: p.surfaceSoft,
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: p.border),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              i,
              style: const TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: Color(0xFFD99A1E),
              ),
            ),
            Text('/', style: TextStyle(fontSize: 10, color: p.ink3)),
            Text(
              q,
              style: TextStyle(
                fontSize: 10.5,
                fontWeight: FontWeight.w700,
                color: p.sage,
              ),
            ),
          ],
        ),
      ));
    }

    if (book.validYear.isNotEmpty) {
      pills.add(_smallPill(
        text: book.validYear,
        fg: p.ink2,
        bg: p.surfaceSoft,
        border: p.border,
      ));
    }

    if (book.displayLanguage.isNotEmpty) {
      pills.add(_smallPill(
        text: book.displayLanguage,
        fg: p.ink2,
        bg: p.surfaceSoft,
        border: p.border,
      ));
    }

    if (book.extension.isNotEmpty) {
      final readable = book.isNasReadableFormat;
      pills.add(_smallPill(
        text: book.extension.toUpperCase(),
        fg: readable ? p.sage : p.ink2,
        bg: readable ? p.sageSoft : p.surfaceSoft,
        border: readable ? p.sage.withValues(alpha: 0.3) : p.border,
      ));
    }

    if (book.displaySize.isNotEmpty) {
      pills.add(_smallPill(
        text: book.displaySize,
        fg: p.ink2,
        bg: p.surfaceSoft,
        border: p.border,
      ));
    }

    return Wrap(
      spacing: 5,
      runSpacing: 5,
      children: pills,
    );
  }

  Widget _smallPill({
    required String text,
    required Color fg,
    required Color bg,
    required Color border,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: border),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 10.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
      ),
    );
  }
}
