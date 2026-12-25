import 'package:flutter/material.dart';
import '../services/source_warehouse_service.dart';
import '../state/app_state.dart';

export '../services/source_warehouse_service.dart' show WarehouseSourceItem;

class SourceWarehousePage extends StatefulWidget {
  final AppState appState;

  const SourceWarehousePage({super.key, required this.appState});

  @override
  State<SourceWarehousePage> createState() => _SourceWarehousePageState();
}

class _SourceWarehousePageState extends State<SourceWarehousePage> {
  final SourceWarehouseService _warehouseService = SourceWarehouseService();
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
  String _activeHost = SourceWarehouseService.defaultPrimaryMirror;
  List<String> _knownMirrors = List<String>.from(
    SourceWarehouseService.defaultMirrors,
  );

  @override
  void initState() {
    super.initState();
    _initAndLoad();
  }

  Future<void> _initAndLoad() async {
    final mirrors = await _warehouseService.loadKnownMirrors();
    final savedActive = await _warehouseService.loadActiveHost();
    if (mounted) {
      setState(() {
        _knownMirrors = mirrors;
        if (savedActive != null) {
          _activeHost = savedActive;
        } else if (mirrors.isNotEmpty) {
          _activeHost = mirrors.first;
        }
      });
    }
    await _load(reset: true);
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    _warehouseService.dispose();
    super.dispose();
  }

  Future<void> _load({bool reset = false, String? preferredHost}) async {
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
      final result = await _warehouseService.fetchPage(
        isCollection: _isCollectionMode,
        orderBy: _orderBy,
        page: _page,
        query: _searchCtrl.text,
        preferredHost: preferredHost ?? _activeHost,
      );

      if (!mounted) return;
      setState(() {
        _activeHost = result.activeHost;
        _knownMirrors = result.knownMirrors;
        final existingIds =
            _items.map((e) => '${e.isCollection}_${e.id}').toSet();
        final fresh = result.items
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
      final rawJson = await _warehouseService.fetchSourceJson(
        item: item,
        preferredHost: _activeHost,
      );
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

  Future<void> _showMirrorPicker() async {
    final customCtrl = TextEditingController(
      text: (await _warehouseService.loadCustomHost()) ?? '',
    );
    var mirrors = await _warehouseService.loadKnownMirrors();
    var refreshingMirrors = false;
    String? statusHint;

    if (!mounted) {
      customCtrl.dispose();
      return;
    }

    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return StatefulBuilder(
          builder: (ctx, setSheetState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.fromLTRB(
                  20,
                  4,
                  20,
                  20 + MediaQuery.of(ctx).viewInsets.bottom,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            '源仓库镜像地址',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        TextButton.icon(
                          onPressed: refreshingMirrors
                              ? null
                              : () async {
                                  setSheetState(() {
                                    refreshingMirrors = true;
                                    statusHint = null;
                                  });
                                  try {
                                    await _warehouseService
                                        .discoverMirrorsFromReleasePage();
                                    final updated = await _warehouseService
                                        .loadKnownMirrors();
                                    setSheetState(() {
                                      mirrors = updated;
                                      statusHint =
                                          '已从发布页同步 ${updated.length} 个可用节点';
                                    });
                                    if (mounted) {
                                      setState(() => _knownMirrors = updated);
                                    }
                                  } catch (e) {
                                    setSheetState(() {
                                      statusHint = '同步发布页失败：$e';
                                    });
                                  } finally {
                                    setSheetState(
                                      () => refreshingMirrors = false,
                                    );
                                  }
                                },
                          icon: refreshingMirrors
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                  ),
                                )
                              : const Icon(Icons.sync_rounded, size: 16),
                          label: const Text('刷新发布页'),
                        ),
                      ],
                    ),
                    Text(
                      '主站 www.yckceo.com 已失效，应用会自动在可用镜像间切换，也可手动指定节点。',
                      style: TextStyle(
                        fontSize: 12,
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    if (statusHint != null) ...[
                      const SizedBox(height: 6),
                      Text(
                        statusHint!,
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.primary,
                        ),
                      ),
                    ],
                    const SizedBox(height: 10),
                    ...mirrors.map((host) {
                      final selected = host == _activeHost;
                      return ListTile(
                        dense: true,
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        leading: Icon(
                          selected
                              ? Icons.check_circle_rounded
                              : Icons.public_rounded,
                          size: 20,
                          color: selected ? cs.primary : cs.onSurfaceVariant,
                        ),
                        title: Text(
                          host,
                          style: TextStyle(
                            fontWeight:
                                selected ? FontWeight.w700 : FontWeight.w500,
                          ),
                        ),
                        trailing: selected
                            ? Text(
                                '当前使用',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: cs.primary,
                                  fontWeight: FontWeight.w600,
                                ),
                              )
                            : null,
                        onTap: () async {
                          await _warehouseService.saveActiveHost(host);
                          if (ctx.mounted) Navigator.pop(ctx);
                          if (mounted) {
                            setState(() => _activeHost = host);
                            _load(reset: true, preferredHost: host);
                          }
                        },
                      );
                    }),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: customCtrl,
                            decoration: const InputDecoration(
                              isDense: true,
                              labelText: '自定义镜像域名',
                              hintText: '例如 www.yck2027.vip',
                              border: OutlineInputBorder(),
                            ),
                            keyboardType: TextInputType.url,
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: () async {
                            final raw = customCtrl.text.trim();
                            if (raw.isEmpty) {
                              await _warehouseService.saveCustomHost(null);
                              final updated =
                                  await _warehouseService.loadKnownMirrors();
                              if (ctx.mounted) Navigator.pop(ctx);
                              if (mounted) {
                                final fallback = updated.isNotEmpty
                                    ? updated.first
                                    : SourceWarehouseService
                                        .defaultPrimaryMirror;
                                setState(() {
                                  _knownMirrors = updated;
                                  _activeHost = fallback;
                                });
                                _load(reset: true, preferredHost: fallback);
                              }
                              return;
                            }
                            final normalized =
                                SourceWarehouseService.normalizeHost(raw);
                            if (normalized == null) {
                              setSheetState(() {
                                statusHint = '请输入有效的域名（如 www.yck2027.vip）';
                              });
                              return;
                            }
                            await _warehouseService.saveCustomHost(normalized);
                            final updated =
                                await _warehouseService.loadKnownMirrors();
                            if (ctx.mounted) Navigator.pop(ctx);
                            if (mounted) {
                              setState(() {
                                _knownMirrors = updated;
                                _activeHost = normalized;
                              });
                              _load(reset: true, preferredHost: normalized);
                            }
                          },
                          child: const Text('使用'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            );
          },
        );
      },
    );

    customCtrl.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('源仓库'),
            Text(
              _activeHost,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w400,
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '切换镜像地址 (${_knownMirrors.length} 个节点)',
            icon: const Icon(Icons.dns_outlined),
            onPressed: _showMirrorPicker,
          ),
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
              onChanged: (_) => setState(() {}),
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
                              Wrap(
                                spacing: 10,
                                runSpacing: 8,
                                alignment: WrapAlignment.center,
                                children: [
                                  FilledButton.tonal(
                                    onPressed: () => _load(reset: true),
                                    child: const Text('重试'),
                                  ),
                                  OutlinedButton(
                                    onPressed: _showMirrorPicker,
                                    child: const Text('切换镜像'),
                                  ),
                                ],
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
