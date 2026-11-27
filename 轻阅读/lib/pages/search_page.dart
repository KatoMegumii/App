import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/book_cover.dart';
import 'book_detail_page.dart';

class SearchPage extends StatefulWidget {
  final AppState appState;

  const SearchPage({super.key, required this.appState});

  @override
  State<SearchPage> createState() => _SearchPageState();
}

class _SearchPageState extends State<SearchPage> {
  final TextEditingController _queryCtrl = TextEditingController();
  final Map<String, List<BookItem>> _grouped = {};
  List<GroupedSearchResult> _results = [];

  bool _searching = false;
  int _completedSources = 0;
  int _totalSources = 0;
  int _searchRunId = 0;

  @override
  void dispose() {
    _searchRunId++;
    _queryCtrl.dispose();
    super.dispose();
  }

  Future<void> _startSearch(String rawQuery) async {
    final query = rawQuery.trim();
    if (query.isEmpty) return;

    final p = widget.appState.activeProfile;
    if (p == null) return;

    final enabledSources =
        widget.appState.sources.where((s) => s.enabled).toList();
    if (enabledSources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('后端没有已启用的书源')),
      );
      return;
    }

    widget.appState.addSearchHistory(query);
    final runId = ++_searchRunId;

    setState(() {
      _grouped.clear();
      _results = [];
      _searching = true;
      _completedSources = 0;
      _totalSources = enabledSources.length;
    });

    const concurrency = 6;
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < enabledSources.length && runId == _searchRunId) {
        final source = enabledSources[cursor++];
        try {
          final items = await widget.appState.api.searchBook(
            baseUrl: p.baseUrl,
            accessToken: p.accessToken,
            bookSourceUrl: source.url,
            key: query,
            page: 1,
          );
          if (runId != _searchRunId || !mounted) return;
          for (final item in items) {
            final key = '${item.name.trim()}||${item.author.trim()}';
            _grouped.putIfAbsent(key, () => []).add(item);
          }
        } catch (_) {
          // Ignore individual failing sources during aggregate search.
        } finally {
          if (runId == _searchRunId && mounted) {
            _completedSources++;
            _rebuildSortedResults(query);
          }
        }
      }
    }

    await Future.wait(List.generate(concurrency, (_) => worker()));

    if (runId == _searchRunId && mounted) {
      setState(() {
        _searching = false;
      });
    }
  }

  void _rebuildSortedResults(String query) {
    final lower = query.toLowerCase();
    final list = _grouped.values.map((items) {
      return GroupedSearchResult(primary: items.first, sources: items);
    }).toList();

    list.sort((a, b) {
      final aExact = a.primary.name.toLowerCase() == lower ? 1 : 0;
      final bExact = b.primary.name.toLowerCase() == lower ? 1 : 0;
      if (aExact != bExact) return bExact - aExact;
      final aStarts = a.primary.name.toLowerCase().contains(lower) ? 1 : 0;
      final bStarts = b.primary.name.toLowerCase().contains(lower) ? 1 : 0;
      if (aStarts != bStarts) return bStarts - aStarts;
      return b.sources.length.compareTo(a.sources.length);
    });

    setState(() {
      _results = list;
    });
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final history = widget.appState.searchHistory;

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        title: Padding(
          padding: const EdgeInsets.only(right: 12),
          child: TextField(
            controller: _queryCtrl,
            autofocus: true,
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              hintText: '搜索书名或作者...',
              border: InputBorder.none,
              suffixIcon: _queryCtrl.text.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear_rounded),
                      onPressed: () {
                        _queryCtrl.clear();
                        setState(() {});
                      },
                    )
                  : null,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: _startSearch,
          ),
        ),
        actions: [
          if (_searching)
            IconButton(
              tooltip: '停止搜索',
              icon: const Icon(Icons.stop_circle_outlined),
              onPressed: () {
                _searchRunId++;
                setState(() => _searching = false);
              },
            )
          else
            IconButton(
              tooltip: '开始搜索',
              icon: const Icon(Icons.search_rounded),
              onPressed: () => _startSearch(_queryCtrl.text),
            ),
        ],
      ),
      body: Column(
        children: [
          if (_searching && _totalSources > 0)
            LinearProgressIndicator(
              value: _completedSources / _totalSources,
            ),
          if (_searching || _results.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
              child: Row(
                children: [
                  Text(
                    _searching
                        ? '正在聚合搜书 ($_completedSources/$_totalSources 源) · 已找到 ${_results.length} 本'
                        : '搜索完成 · 共找到 ${_results.length} 本',
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                  ),
                ],
              ),
            ),
          Expanded(
            child: _results.isEmpty && !_searching
                ? _buildHistoryView(history)
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: _results.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final group = _results[idx];
                      final book = group.primary;
                      final inShelf =
                          widget.appState.isInBookshelf(book.bookUrl);

                      return Card(
                        elevation: 0,
                        color: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(18),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => BookDetailPage(
                                  appState: widget.appState,
                                  book: book,
                                  alternateSources: group.sources,
                                ),
                              ),
                            );
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                BookCover(
                                  imageUrl: widget.appState
                                      .resolveCover(book.coverUrl),
                                  title: book.name,
                                  author: book.author,
                                  width: 60,
                                  height: 82,
                                  borderRadius: 10,
                                ),
                                const SizedBox(width: 12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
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
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.w700,
                                                  ),
                                            ),
                                          ),
                                          Container(
                                            padding: const EdgeInsets.symmetric(
                                              horizontal: 8,
                                              vertical: 2,
                                            ),
                                            decoration: BoxDecoration(
                                              color: inShelf
                                                  ? cs.tertiaryContainer
                                                  : cs.secondaryContainer,
                                              borderRadius:
                                                  BorderRadius.circular(10),
                                            ),
                                            child: Text(
                                              inShelf
                                                  ? '已在书架'
                                                  : '${group.sources.length} 源',
                                              style: TextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: inShelf
                                                    ? cs.onTertiaryContainer
                                                    : cs.onSecondaryContainer,
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 4),
                                      Text(
                                        '${book.author.isEmpty ? "未知作者" : book.author} · ${book.originName}',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: cs.onSurfaceVariant,
                                        ),
                                      ),
                                      if (book.latestChapterTitle
                                          .isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          '最新: ${book.latestChapterTitle}',
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(fontSize: 12),
                                        ),
                                      ],
                                      if (book.intro.isNotEmpty) ...[
                                        const SizedBox(height: 4),
                                        Text(
                                          book.intro
                                              .replaceAll(RegExp(r'\s+'), ' '),
                                          maxLines: 2,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            fontSize: 12,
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
                    },
                  ),
          ),
        ],
      ),
    );
  }

  Widget _buildHistoryView(List<String> history) {
    final cs = Theme.of(context).colorScheme;
    if (history.isEmpty) {
      return Center(
        child: Text(
          '输入书名或作者，聚合搜索 NAS 上所有书源',
          style: TextStyle(color: cs.onSurfaceVariant),
        ),
      );
    }
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            Text(
              '搜索历史',
              style: Theme.of(context).textTheme.titleSmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
            ),
            TextButton(
              onPressed: () {
                widget.appState.clearSearchHistory();
                setState(() {});
              },
              child: const Text('清空'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: history.map((term) {
            return ActionChip(
              label: Text(term),
              onPressed: () {
                _queryCtrl.text = term;
                _startSearch(term);
              },
            );
          }).toList(),
        ),
      ],
    );
  }
}
