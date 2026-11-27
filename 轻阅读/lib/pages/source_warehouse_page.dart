import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import '../state/app_state.dart';

class WarehouseSourceItem {
  final String id;
  final String title;
  final String updatedAt;
  final String sourceCount;
  final String version;
  final String flags;
  final String author;
  final String downloads;
  final bool isCollection;

  const WarehouseSourceItem({
    required this.id,
    required this.title,
    this.updatedAt = '',
    this.sourceCount = '',
    this.version = '',
    this.flags = '',
    this.author = '',
    this.downloads = '',
    this.isCollection = true,
  });

  String get jsonUrl => isCollection
      ? 'https://www.yckceo.com/yuedu/shuyuans/json/id/$id.json'
      : 'https://www.yckceo.com/yuedu/shuyuan/json/id/$id.json';
}

class SourceWarehousePage extends StatefulWidget {
  final AppState appState;

  const SourceWarehousePage({super.key, required this.appState});

  @override
  State<SourceWarehousePage> createState() => _SourceWarehousePageState();
}

class _SourceWarehousePageState extends State<SourceWarehousePage> {
  final TextEditingController _searchCtrl = TextEditingController();
  final List<WarehouseSourceItem> _items = [];
  final Set<String> _importingIds = {};
  final Set<String> _importedIds = {};

  bool _isCollectionMode = true; // Default to 书源合集 (shuyuans)
  String _orderBy = 'time'; // 'time' or 'down'
  int _page = 1;
  bool _loading = true;
  bool _hasMore = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  String _stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  List<WarehouseSourceItem> _parseHtml(String html, bool isCollection) {
    final results = <WarehouseSourceItem>[];
    final cardRegex = RegExp(
      r'<div class="ylist"[^>]*>(.*?)</div>\s*</div>',
      dotAll: true,
    );
    final pathSegment = isCollection ? 'shuyuans' : 'shuyuan';

    for (final m in cardRegex.allMatches(html)) {
      final block = m.group(1) ?? '';
      final linkMatch = RegExp(
        'href="/yuedu/$pathSegment/content/id/(\\d+)\\.html"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final id = linkMatch.group(1) ?? '';
      final title = _stripHtml(linkMatch.group(2) ?? '');
      if (id.isEmpty || title.isEmpty) continue;

      final timeMatch = RegExp(
        r'<p class="m-right"[^>]*>(.*?)</p>',
        dotAll: true,
      ).firstMatch(block);
      final updatedAt = _stripHtml(timeMatch?.group(1) ?? '');

      final badges = RegExp(
        r'<span class="layui-badge-rim[^"]*"[^>]*>(.*?)</span>',
        dotAll: true,
      ).allMatches(block).map((b) => _stripHtml(b.group(1) ?? '')).toList();

      var sourceCount = '';
      var version = '';
      var flags = '';
      var author = '';
      var downloads = '';

      for (final b in badges) {
        if (b.startsWith('源数量:')) {
          sourceCount = b;
        } else if (b.contains('.X')) {
          version = b;
        } else if (b.startsWith('用户:')) {
          author = b;
        } else if (b.startsWith('下载:')) {
          downloads = b;
        } else if (b.isNotEmpty) {
          flags = b;
        }
      }

      results.add(
        WarehouseSourceItem(
          id: id,
          title: title,
          updatedAt: updatedAt,
          sourceCount: sourceCount,
          version: version,
          flags: flags,
          author: author,
          downloads: downloads,
          isCollection: isCollection,
        ),
      );
    }
    return results;
  }

  Future<void> _load({bool reset = false}) async {
    if (reset) {
      _page = 1;
      _items.clear();
      _hasMore = true;
    }
    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final params = <String, String>{
        'order1': _orderBy,
        'order2': '1',
        'page': _page.toString(),
      };
      if (!_isCollectionMode) {
        params['ver'] = '3';
      }
      final q = _searchCtrl.text.trim();
      if (q.isNotEmpty) {
        params['keys'] = q;
      }

      final path = _isCollectionMode
          ? '/yuedu/shuyuans/index.html'
          : '/yuedu/shuyuan/index.html';
      final uri = Uri.https('www.yckceo.com', path, params);
      final res = await http
          .get(
            uri,
            headers: const {
              'User-Agent':
                  'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
            },
          )
          .timeout(const Duration(seconds: 18));

      if (res.statusCode < 200 || res.statusCode >= 300) {
        throw Exception('源仓库返回错误 (HTTP ${res.statusCode})');
      }

      final html = utf8.decode(res.bodyBytes);
      final parsed = _parseHtml(html, _isCollectionMode);

      if (!mounted) return;
      setState(() {
        final existingIds = _items.map((e) => '${e.isCollection}_${e.id}').toSet();
        final fresh = parsed
            .where((e) => !existingIds.contains('${e.isCollection}_${e.id}'))
            .toList();
        _items.addAll(fresh);
        if (fresh.isEmpty) {
          _hasMore = false;
        } else {
          _page++;
        }
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
      });
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _importItem(WarehouseSourceItem item) async {
    final s = widget.appState.server;
    if (!s.isValid) return;

    final key = '${item.isCollection}_${item.id}';
    setState(() => _importingIds.add(key));
    try {
      final rawJson =
          await widget.appState.api.fetchRawTextFromUrl(item.jsonUrl);
      final msg = await widget.appState.api.saveBookSourcesJson(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        rawJson: rawJson,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        setState(() => _importedIds.add(key));
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已导入「${item.title}」：$msg')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _importingIds.remove(key));
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: const Text('源仓库'),
        actions: [
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: () => _load(reset: true),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<bool>(
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(
                    value: true,
                    icon: Icon(Icons.collections_bookmark_outlined, size: 18),
                    label: Text('书源合集'),
                  ),
                  ButtonSegment(
                    value: false,
                    icon: Icon(Icons.extension_outlined, size: 18),
                    label: Text('单个书源'),
                  ),
                ],
                selected: {_isCollectionMode},
                onSelectionChanged: (val) {
                  setState(() => _isCollectionMode = val.first);
                  _load(reset: true);
                },
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: SearchBar(
              controller: _searchCtrl,
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor:
                  WidgetStatePropertyAll(cs.surfaceContainerHighest),
              hintText: _isCollectionMode ? '搜索书源合集关键词...' : '搜索单个书源关键词...',
              leading: const Icon(Icons.search_rounded),
              trailing: [
                if (_searchCtrl.text.isNotEmpty)
                  IconButton(
                    icon: const Icon(Icons.clear_rounded),
                    onPressed: () {
                      _searchCtrl.clear();
                      _load(reset: true);
                    },
                  ),
                IconButton(
                  icon: const Icon(Icons.arrow_forward_rounded),
                  onPressed: () => _load(reset: true),
                ),
              ],
              onSubmitted: (_) => _load(reset: true),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Row(
              children: [
                ChoiceChip(
                  label: const Text('最新更新'),
                  selected: _orderBy == 'time',
                  onSelected: (_) {
                    if (_orderBy != 'time') {
                      setState(() => _orderBy = 'time');
                      _load(reset: true);
                    }
                  },
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('下载最多'),
                  selected: _orderBy == 'down',
                  onSelected: (_) {
                    if (_orderBy != 'down') {
                      setState(() => _orderBy = 'down');
                      _load(reset: true);
                    }
                  },
                ),
              ],
            ),
          ),
          Expanded(
            child: _items.isEmpty && _loading
                ? const Center(child: CircularProgressIndicator())
                : _items.isEmpty
                    ? Center(
                        child: Padding(
                          padding: const EdgeInsets.all(24),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _error ?? '没有找到匹配的书源',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: cs.onSurfaceVariant),
                              ),
                              const SizedBox(height: 12),
                              FilledButton.tonal(
                                onPressed: () => _load(reset: true),
                                child: const Text('重试'),
                              ),
                            ],
                          ),
                        ),
                      )
                    : RefreshIndicator(
                        onRefresh: () => _load(reset: true),
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 4, 16, 28),
                          itemCount: _items.length + (_hasMore ? 1 : 0),
                          separatorBuilder: (_, __) =>
                              const SizedBox(height: 10),
                          itemBuilder: (_, idx) {
                            if (idx == _items.length) {
                              return Center(
                                child: Padding(
                                  padding:
                                      const EdgeInsets.symmetric(vertical: 12),
                                  child: _loading
                                      ? const CircularProgressIndicator()
                                      : FilledButton.tonal(
                                          onPressed: () => _load(reset: false),
                                          child: const Text('加载下一页'),
                                        ),
                                ),
                              );
                            }

                            final item = _items[idx];
                            final key = '${item.isCollection}_${item.id}';
                            final importing = _importingIds.contains(key);
                            final imported = _importedIds.contains(key);

                            return Card(
                              elevation: 0,
                              color: cs.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                              ),
                              child: Padding(
                                padding: const EdgeInsets.all(14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            item.title,
                                            maxLines: 2,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                              fontWeight: FontWeight.w700,
                                              fontSize: 15,
                                            ),
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        if (item.updatedAt.isNotEmpty)
                                          Text(
                                            item.updatedAt,
                                            style: TextStyle(
                                              fontSize: 11,
                                              color: cs.onSurfaceVariant,
                                            ),
                                          ),
                                      ],
                                    ),
                                    const SizedBox(height: 10),
                                    Row(
                                      children: [
                                        Expanded(
                                          child: Wrap(
                                            spacing: 6,
                                            runSpacing: 6,
                                            children: [
                                              if (item.sourceCount.isNotEmpty)
                                                _MiniTag(
                                                  item.sourceCount,
                                                  cs.primaryContainer,
                                                  cs.onPrimaryContainer,
                                                ),
                                              if (item.version.isNotEmpty)
                                                _MiniTag(
                                                  item.version,
                                                  cs.primaryContainer,
                                                  cs.onPrimaryContainer,
                                                ),
                                              if (item.flags.isNotEmpty)
                                                _MiniTag(
                                                  item.flags,
                                                  cs.secondaryContainer,
                                                  cs.onSecondaryContainer,
                                                ),
                                              if (item.downloads.isNotEmpty)
                                                _MiniTag(
                                                  item.downloads,
                                                  cs.surfaceContainerHighest,
                                                  cs.onSurfaceVariant,
                                                ),
                                              if (item.author.isNotEmpty)
                                                _MiniTag(
                                                  item.author,
                                                  cs.surfaceContainerHighest,
                                                  cs.onSurfaceVariant,
                                                ),
                                            ],
                                          ),
                                        ),
                                        const SizedBox(width: 8),
                                        FilledButton.tonalIcon(
                                          onPressed: importing
                                              ? null
                                              : () => _importItem(item),
                                          style: FilledButton.styleFrom(
                                            visualDensity:
                                                VisualDensity.compact,
                                          ),
                                          icon: importing
                                              ? const SizedBox(
                                                  width: 14,
                                                  height: 14,
                                                  child:
                                                      CircularProgressIndicator(
                                                    strokeWidth: 2,
                                                  ),
                                                )
                                              : Icon(
                                                  imported
                                                      ? Icons.check_rounded
                                                      : Icons.download_rounded,
                                                  size: 16,
                                                ),
                                          label: Text(
                                            imported ? '已导入' : '一键导入',
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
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

class _MiniTag extends StatelessWidget {
  final String text;
  final Color bg;
  final Color fg;

  const _MiniTag(this.text, this.bg, this.fg);

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        text,
        style: TextStyle(fontSize: 11, color: fg, fontWeight: FontWeight.w500),
      ),
    );
  }
}
