import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../widgets/book_cover.dart';
import 'book_detail_page.dart';
import 'search_page.dart';

class ExplorePage extends StatefulWidget {
  final AppState appState;

  const ExplorePage({super.key, required this.appState});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final Map<String, List<ExploreKindItem>> _kindsCache = {};
  final Set<String> _loadingUrls = {};
  String _filter = '';

  Future<void> _loadKinds(BookSourceItem source) async {
    if (_kindsCache.containsKey(source.url) || _loadingUrls.contains(source.url)) {
      return;
    }
    final p = widget.appState.activeProfile;
    if (p == null) return;
    setState(() => _loadingUrls.add(source.url));
    try {
      final kinds = await widget.appState.api.getExploreKinds(
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
        bookSourceUrl: source.url,
      );
      if (mounted) {
        setState(() {
          _kindsCache[source.url] = kinds;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _kindsCache[source.url] = [];
        });
      }
    } finally {
      if (mounted) {
        setState(() => _loadingUrls.remove(source.url));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final exploreSources = widget.appState.sources
        .where((s) => s.enabled && s.enabledExplore)
        .where((s) =>
            _filter.isEmpty ||
            s.name.toLowerCase().contains(_filter.toLowerCase()) ||
            s.group.toLowerCase().contains(_filter.toLowerCase()))
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('发现', style: TextStyle(fontWeight: FontWeight.bold)),
        actions: [
          IconButton(
            tooltip: '全书源搜索',
            icon: const Icon(Icons.search_rounded),
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute(
                  builder: (_) => SearchPage(appState: widget.appState),
                ),
              );
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 10),
            child: SearchBar(
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor:
                  WidgetStatePropertyAll(cs.surfaceContainerHighest),
              hintText: '筛选发现书源...',
              leading: const Icon(Icons.filter_list_rounded),
              onChanged: (v) => setState(() => _filter = v.trim()),
            ),
          ),
          Expanded(
            child: exploreSources.isEmpty
                ? Center(
                    child: Text(
                      '暂无可用的发现书源',
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                    itemCount: exploreSources.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 10),
                    itemBuilder: (_, idx) {
                      final source = exploreSources[idx];
                      final kinds = _kindsCache[source.url];
                      final isLoading = _loadingUrls.contains(source.url);

                      return Card(
                        elevation: 0,
                        color: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(18),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ExpansionTile(
                          shape: const Border(),
                          collapsedShape: const Border(),
                          title: Text(
                            source.name,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: source.group.isNotEmpty
                              ? Text(
                                  source.group,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                )
                              : null,
                          onExpansionChanged: (expanded) {
                            if (expanded) _loadKinds(source);
                          },
                          children: [
                            if (isLoading)
                              const Padding(
                                padding: EdgeInsets.all(16),
                                child: CircularProgressIndicator(),
                              )
                            else if (kinds == null || kinds.isEmpty)
                              Padding(
                                padding: const EdgeInsets.all(16),
                                child: Text(
                                  '该书源暂无发现分类',
                                  style: TextStyle(color: cs.onSurfaceVariant),
                                ),
                              )
                            else
                              Padding(
                                padding:
                                    const EdgeInsets.fromLTRB(14, 0, 14, 14),
                                child: Align(
                                  alignment: Alignment.centerLeft,
                                  child: Wrap(
                                    spacing: 8,
                                    runSpacing: 8,
                                    children: kinds
                                        .where((k) => k.url.isNotEmpty)
                                        .map((kind) {
                                      return ActionChip(
                                        label: Text(kind.title),
                                        onPressed: () {
                                          Navigator.of(context).push(
                                            MaterialPageRoute(
                                              builder: (_) => ExploreBooksPage(
                                                appState: widget.appState,
                                                source: source,
                                                kind: kind,
                                              ),
                                            ),
                                          );
                                        },
                                      );
                                    }).toList(),
                                  ),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class ExploreBooksPage extends StatefulWidget {
  final AppState appState;
  final BookSourceItem source;
  final ExploreKindItem kind;

  const ExploreBooksPage({
    super.key,
    required this.appState,
    required this.source,
    required this.kind,
  });

  @override
  State<ExploreBooksPage> createState() => _ExploreBooksPageState();
}

class _ExploreBooksPageState extends State<ExploreBooksPage> {
  final List<BookItem> _books = [];
  int _page = 1;
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadNext(reset: true);
  }

  Future<void> _loadNext({bool reset = false}) async {
    final p = widget.appState.activeProfile;
    if (p == null) return;
    if (reset) {
      _page = 1;
      _books.clear();
      _hasMore = true;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final list = await widget.appState.api.exploreBook(
        baseUrl: p.baseUrl,
        accessToken: p.accessToken,
        bookSourceUrl: widget.source.url,
        ruleFindUrl: widget.kind.url,
        page: _page,
      );
      if (!mounted) return;
      setState(() {
        _books.addAll(list);
        _page++;
        if (list.isEmpty) _hasMore = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _hasMore = false;
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text('${widget.source.name} · ${widget.kind.title}'),
      ),
      body: _books.isEmpty && _loading
          ? const Center(child: CircularProgressIndicator())
          : _books.isEmpty
              ? Center(
                  child: Text(
                    _error ?? '暂无内容',
                    style: TextStyle(color: cs.onSurfaceVariant),
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _books.length + (_hasMore ? 1 : 0),
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (_, idx) {
                    if (idx == _books.length) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: _loading
                              ? const CircularProgressIndicator()
                              : FilledButton.tonal(
                                  onPressed: _loadNext,
                                  child: const Text('加载下一页'),
                                ),
                        ),
                      );
                    }
                    final book = _books[idx];
                    return Card(
                      elevation: 0,
                      color: cs.surfaceContainerLow,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(10),
                        leading: BookCover(
                          imageUrl: widget.appState.resolveCover(book.coverUrl),
                          title: book.name,
                          author: book.author,
                          width: 54,
                          height: 74,
                          borderRadius: 10,
                        ),
                        title: Text(
                          book.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const SizedBox(height: 2),
                            Text(
                              book.author.isEmpty ? '未知作者' : book.author,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                            if (book.intro.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Text(
                                book.intro.replaceAll(RegExp(r'\s+'), ' '),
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
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => BookDetailPage(
                                appState: widget.appState,
                                book: book,
                              ),
                            ),
                          );
                        },
                      ),
                    );
                  },
                ),
    );
  }
}
