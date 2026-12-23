import 'dart:convert';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'source_check_page.dart';
import 'source_debug_page.dart';
import 'source_warehouse_page.dart';

class SourceManagementPage extends StatefulWidget {
  final AppState appState;
  final bool embedded;

  const SourceManagementPage({
    super.key,
    required this.appState,
    this.embedded = false,
  });

  @override
  State<SourceManagementPage> createState() => _SourceManagementPageState();
}

class _SourceManagementPageState extends State<SourceManagementPage> {
  String _query = '';
  String? _selectedGroup;
  bool _onlyEnabled = false;
  bool _multiSelect = false;
  final Set<String> _selectedUrls = {};
  bool _busy = false;

  static const String _kUngroupedSentinel = '__UNGROUPED__';

  List<String> _extractAllGroups(List<BookSourceItem> all) {
    final set = <String>{};
    for (final s in all) {
      for (final part in s.group.split(RegExp(r'[,，]'))) {
        final g = part.trim();
        if (g.isNotEmpty) set.add(g);
      }
    }
    final list = set.toList()..sort();
    return list;
  }

  bool _matchesGroup(BookSourceItem s, String groupFilter) {
    if (groupFilter == _kUngroupedSentinel) {
      return s.group.trim().isEmpty;
    }
    final parts = s.group
        .split(RegExp(r'[,，]'))
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty);
    return parts.contains(groupFilter);
  }

  Future<void> _reload() async {
    setState(() => _busy = true);
    try {
      await widget.appState.refreshSourcesOnly();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('刷新书源失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _importRawJson(String raw) async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    setState(() => _busy = true);
    try {
      final msg = await widget.appState.api.saveBookSourcesJson(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        rawJson: raw,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(msg.isEmpty ? '书源导入成功' : msg)),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导入失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _showImportMenu() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ListTile(
                title: Text(
                  '新增服务器端书源',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                subtitle: Text('支持 Legado 3.0 书源 JSON，导入后直接同步到 NAS'),
              ),
              const Divider(height: 1),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('网络导入（粘贴书源订阅 URL）'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showUrlImportDialog();
                },
              ),
              ListTile(
                leading: const Icon(Icons.folder_open_rounded),
                title: const Text('本地导入（选择 .json / .txt 书源文件）'),
                onTap: () {
                  Navigator.pop(ctx);
                  _importFromFile();
                },
              ),
              ListTile(
                leading: const Icon(Icons.paste_rounded),
                title: const Text('粘贴书源 JSON 文本'),
                onTap: () {
                  Navigator.pop(ctx);
                  _showPasteJsonDialog();
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _importFromFile() async {
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.custom,
        allowedExtensions: ['json', 'txt'],
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes;
      if (bytes == null) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('未能读取文件内容')),
          );
        }
        return;
      }
      final content = utf8.decode(bytes);
      await _importRawJson(content);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('选择文件失败: $e')),
        );
      }
    }
  }

  void _showUrlImportDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('网络导入书源'),
          content: TextField(
            controller: ctrl,
            decoration: const InputDecoration(
              labelText: '书源 JSON 链接',
              hintText: 'https://example.com/sources.json',
              border: OutlineInputBorder(),
            ),
            autofocus: true,
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('取消'),
            ),
            FilledButton(
              onPressed: () async {
                final url = ctrl.text.trim();
                Navigator.pop(ctx);
                if (url.isEmpty) return;
                setState(() => _busy = true);
                try {
                  final raw =
                      await widget.appState.api.fetchRawTextFromUrl(url);
                  await _importRawJson(raw);
                } catch (e) {
                  if (mounted) {
                    setState(() => _busy = false);
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text('拉取失败: $e')),
                    );
                  }
                }
              },
              child: const Text('导入'),
            ),
          ],
        );
      },
    );
  }

  void _showPasteJsonDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) {
        return AlertDialog(
          title: const Text('粘贴书源 JSON'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: ctrl,
                  maxLines: 8,
                  decoration: const InputDecoration(
                    hintText: '粘贴单个书源对象 {...} 或书源数组 [...] ',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton.icon(
                    onPressed: () async {
                      final data = await Clipboard.getData('text/plain');
                      if (data?.text != null) {
                        ctrl.text = data!.text!;
                      }
                    },
                    icon: const Icon(Icons.content_paste_rounded, size: 16),
                    label: const Text('从剪贴板粘贴'),
                  ),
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
              onPressed: () {
                final raw = ctrl.text.trim();
                Navigator.pop(ctx);
                if (raw.isNotEmpty) {
                  _importRawJson(raw);
                }
              },
              child: const Text('上传到服务器'),
            ),
          ],
        );
      },
    );
  }

  Future<void> _toggleSource(BookSourceItem src, bool enabled) async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      await widget.appState.api.toggleBookSource(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrl: src.url,
        enabled: enabled,
      );
      await widget.appState.refreshSourcesOnly();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('切换状态失败: $e')),
        );
      }
    }
  }

  Future<void> _deleteSingle(BookSourceItem src) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除书源'),
        content: Text('确定要从 NAS 服务器删除书源「${src.name}」吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final s = widget.appState.server;
    setState(() => _busy = true);
    try {
      await widget.appState.api.deleteBookSource(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrl: src.url,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除「${src.name}」')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _deleteSelected() async {
    if (_selectedUrls.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('批量删除书源'),
        content: Text('确定要从 NAS 服务器永久删除选中的 ${_selectedUrls.length} 个书源吗？'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('取消'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(ctx).colorScheme.error,
              foregroundColor: Theme.of(ctx).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('批量删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final s = widget.appState.server;
    setState(() => _busy = true);
    try {
      await widget.appState.api.deleteBookSources(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrls: _selectedUrls.toList(),
      );
      _selectedUrls.clear();
      _multiSelect = false;
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已批量删除选中书源')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('批量删除失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batchToggleSelected(bool enabled) async {
    if (_selectedUrls.isEmpty) return;
    final s = widget.appState.server;
    if (!s.isValid) return;
    final count = _selectedUrls.length;
    setState(() => _busy = true);
    try {
      await widget.appState.api.batchToggleBookSources(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrls: _selectedUrls.toList(),
        enabled: enabled,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已批量${enabled ? "启用" : "停用"} $count 个书源')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('批量${enabled ? "启用" : "停用"}失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _batchMoveSelected({required bool toTop}) async {
    if (_selectedUrls.isEmpty) return;
    final s = widget.appState.server;
    if (!s.isValid) return;
    final count = _selectedUrls.length;
    setState(() => _busy = true);
    try {
      if (toTop) {
        await widget.appState.api.batchTopBookSources(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          sourceUrls: _selectedUrls.toList(),
        );
      } else {
        await widget.appState.api.batchBottomBookSources(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          sourceUrls: _selectedUrls.toList(),
        );
      }
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已批量${toTop ? "置顶" : "置底"} $count 个书源')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('操作失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _showGroupEditDialog(List<String> targetUrls) async {
    if (targetUrls.isEmpty) return;
    final existingGroups = _extractAllGroups(widget.appState.sources);
    final ctrl = TextEditingController();

    Future<void> submit(BuildContext dlgCtx, {required bool add}) async {
      final groupName = ctrl.text.trim();
      if (groupName.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先输入或选择一个分组名称')),
        );
        return;
      }
      Navigator.pop(dlgCtx);
      final s = widget.appState.server;
      if (!s.isValid) return;
      setState(() => _busy = true);
      try {
        await widget.appState.api.batchEditBookSourcesGroup(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          sourceUrls: targetUrls,
          groupName: groupName,
          add: add,
        );
        await widget.appState.refreshSourcesOnly();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                '已将 ${targetUrls.length} 个书源${add ? "加入" : "移出"}分组「$groupName」',
              ),
            ),
          );
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('分组修改失败: $e')),
          );
        }
      } finally {
        if (mounted) setState(() => _busy = false);
      }
    }

    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('书源分组管理（已选 ${targetUrls.length} 个）'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  controller: ctrl,
                  decoration: const InputDecoration(
                    labelText: '分组名称',
                    hintText: '输入新分组或点选下方已有分组',
                    border: OutlineInputBorder(),
                    isDense: true,
                  ),
                ),
                if (existingGroups.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(
                    '已有分组（点击填入）',
                    style: Theme.of(ctx).textTheme.labelMedium,
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: existingGroups
                        .map(
                          (g) => ActionChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(g),
                            onPressed: () => ctrl.text = g,
                          ),
                        )
                        .toList(),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('取消'),
          ),
          OutlinedButton(
            onPressed: () => submit(ctx, add: false),
            child: const Text('移出该分组'),
          ),
          FilledButton(
            onPressed: () => submit(ctx, add: true),
            child: const Text('加入该分组'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportSourcesJson(
    List<String> targetUrls, {
    required bool saveToFile,
  }) async {
    if (targetUrls.isEmpty) return;
    final s = widget.appState.server;
    if (!s.isValid) return;
    setState(() => _busy = true);
    try {
      final raw = await widget.appState.api.exportBookSourcesJson(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrls: targetUrls,
      );
      String pretty = raw;
      try {
        pretty = const JsonEncoder.withIndent('  ').convert(jsonDecode(raw));
      } catch (_) {}

      if (saveToFile) {
        final bytes = Uint8List.fromList(utf8.encode(pretty));
        final fileName =
            'qingread_sources_${targetUrls.length}_${DateTime.now().millisecondsSinceEpoch}.json';
        final savedPath = await FilePicker.platform.saveFile(
          dialogTitle: '导出书源 JSON',
          fileName: fileName,
          bytes: bytes,
        );
        if (savedPath != null &&
            savedPath.isNotEmpty &&
            (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
          await File(savedPath).writeAsBytes(bytes, flush: true);
        }
        if (mounted && savedPath != null && savedPath.isNotEmpty) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已导出 ${targetUrls.length} 个书源到文件')),
          );
        }
      } else {
        await Clipboard.setData(ClipboardData(text: pretty));
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已复制 ${targetUrls.length} 个书源 JSON 到剪贴板')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('导出失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _checkSelectedSources() {
    if (_selectedUrls.isEmpty) return;
    final picked = widget.appState.sources
        .where((s) => _selectedUrls.contains(s.url))
        .toList();
    if (picked.isEmpty) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => SourceCheckPage(
          appState: widget.appState,
          sources: picked,
        ),
      ),
    );
  }

  Widget _buildMultiSelectBottomBar(ColorScheme cs) {
    final hasSelection = _selectedUrls.isNotEmpty && !_busy;
    return BottomAppBar(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      height: 64,
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceAround,
        children: [
          _BatchActionBtn(
            icon: Icons.check_circle_outline_rounded,
            label: '启用',
            enabled: hasSelection,
            onTap: () => _batchToggleSelected(true),
          ),
          _BatchActionBtn(
            icon: Icons.pause_circle_outline_rounded,
            label: '停用',
            enabled: hasSelection,
            onTap: () => _batchToggleSelected(false),
          ),
          _BatchActionBtn(
            icon: Icons.folder_outlined,
            label: '分组',
            enabled: hasSelection,
            onTap: () => _showGroupEditDialog(_selectedUrls.toList()),
          ),
          _BatchActionBtn(
            icon: Icons.fact_check_outlined,
            label: '测活',
            enabled: hasSelection,
            onTap: _checkSelectedSources,
          ),
          PopupMenuButton<String>(
            enabled: hasSelection,
            tooltip: '更多批量操作',
            onSelected: (act) {
              if (act == 'top') {
                _batchMoveSelected(toTop: true);
              } else if (act == 'bottom') {
                _batchMoveSelected(toTop: false);
              } else if (act == 'copy') {
                _exportSourcesJson(_selectedUrls.toList(), saveToFile: false);
              } else if (act == 'save') {
                _exportSourcesJson(_selectedUrls.toList(), saveToFile: true);
              }
            },
            itemBuilder: (_) => const [
              PopupMenuItem(value: 'top', child: Text('批量置顶')),
              PopupMenuItem(value: 'bottom', child: Text('批量置底')),
              PopupMenuDivider(),
              PopupMenuItem(value: 'copy', child: Text('复制导出 JSON')),
              PopupMenuItem(value: 'save', child: Text('保存为 .json 文件')),
            ],
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.more_horiz_rounded,
                    size: 21,
                    color: hasSelection ? cs.onSurface : cs.outline,
                  ),
                  const SizedBox(height: 2),
                  Text(
                    '更多',
                    style: TextStyle(
                      fontSize: 11,
                      color: hasSelection ? cs.onSurface : cs.outline,
                    ),
                  ),
                ],
              ),
            ),
          ),
          _BatchActionBtn(
            icon: Icons.delete_outline_rounded,
            label: '删除',
            color: cs.error,
            enabled: hasSelection,
            onTap: _deleteSelected,
          ),
        ],
      ),
    );
  }

  List<Widget> _buildActions(ColorScheme cs, List<BookSourceItem> filtered) {
    if (_multiSelect) {
      final filteredUrls = filtered.map((e) => e.url).toSet();
      final allFilteredSelected = filteredUrls.isNotEmpty &&
          filteredUrls.every(_selectedUrls.contains);
      return [
        TextButton(
          onPressed: () {
            setState(() {
              if (allFilteredSelected) {
                _selectedUrls.removeAll(filteredUrls);
              } else {
                _selectedUrls.addAll(filteredUrls);
              }
            });
          },
          child: Text(allFilteredSelected ? '取消全选' : '全选'),
        ),
        TextButton(
          onPressed: () {
            setState(() {
              for (final u in filteredUrls) {
                if (_selectedUrls.contains(u)) {
                  _selectedUrls.remove(u);
                } else {
                  _selectedUrls.add(u);
                }
              }
            });
          },
          child: const Text('反选'),
        ),
        IconButton(
          tooltip: '退出多选',
          icon: const Icon(Icons.close_rounded),
          onPressed: () {
            setState(() {
              _multiSelect = false;
              _selectedUrls.clear();
            });
          },
        ),
      ];
    }
    return [
      TextButton.icon(
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SourceWarehousePage(appState: widget.appState),
            ),
          );
        },
        icon: const Icon(Icons.storefront_outlined, size: 18),
        label: const Text('源仓库'),
      ),
      IconButton(
        tooltip: '批量测活/校验',
        icon: const Icon(Icons.fact_check_outlined),
        onPressed: () {
          Navigator.of(context).push(
            MaterialPageRoute(
              builder: (_) => SourceCheckPage(
                appState: widget.appState,
                sources: widget.appState.sources,
              ),
            ),
          );
        },
      ),
      IconButton(
        tooltip: '批量管理',
        icon: const Icon(Icons.checklist_rounded),
        onPressed: () => setState(() => _multiSelect = true),
      ),
      IconButton(
        tooltip: '刷新书源',
        icon: const Icon(Icons.refresh_rounded),
        onPressed: _reload,
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: widget.appState,
      builder: (context, _) {
        final cs = Theme.of(context).colorScheme;
        final all = widget.appState.sources;
        final allGroups = _extractAllGroups(all);
        if (_selectedGroup != null &&
            _selectedGroup != _kUngroupedSentinel &&
            !allGroups.contains(_selectedGroup)) {
          _selectedGroup = null;
        }
        final selGroup = _selectedGroup;
        final filtered = all.where((s) {
          if (_onlyEnabled && !s.enabled) return false;
          if (selGroup != null && !_matchesGroup(s, selGroup)) {
            return false;
          }
          if (_query.isEmpty) return true;
          final q = _query.toLowerCase();
          return s.name.toLowerCase().contains(q) ||
              s.group.toLowerCase().contains(q) ||
              s.url.toLowerCase().contains(q);
        }).toList();

        return Scaffold(
          appBar: widget.embedded
              ? null
              : AppBar(
                  title: Text(
                    _multiSelect
                        ? '已选 ${_selectedUrls.length} / ${filtered.length}'
                        : '书源管理 (${all.length})',
                  ),
                  actions: _buildActions(cs, filtered),
                ),
          bottomNavigationBar:
              _multiSelect ? _buildMultiSelectBottomBar(cs) : null,
          floatingActionButton: _multiSelect
              ? null
              : FloatingActionButton.small(
                  shape: const CircleBorder(),
                  tooltip: '新增书源',
                  onPressed: _showImportMenu,
                  child: const Icon(Icons.add_rounded),
                ),
          body: Column(
            children: [
              if (widget.embedded)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 8, 0),
                  child: Row(
                    children: [
                      Text(
                        _multiSelect
                            ? '已选 ${_selectedUrls.length} 个'
                            : '共 ${all.length} 个服务器书源',
                        style: Theme.of(context).textTheme.labelLarge?.copyWith(
                              color: cs.onSurfaceVariant,
                            ),
                      ),
                      const Spacer(),
                      ..._buildActions(cs, filtered),
                    ],
                  ),
                ),
              if (_busy) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: SearchBar(
                        elevation: const WidgetStatePropertyAll(0),
                        backgroundColor: WidgetStatePropertyAll(
                          cs.surfaceContainerHighest,
                        ),
                        hintText: '搜索书源名称、分组或网址...',
                        leading: const Icon(Icons.search_rounded),
                        onChanged: (v) => setState(() => _query = v.trim()),
                      ),
                    ),
                    const SizedBox(width: 8),
                    FilterChip(
                      label: const Text('仅启用'),
                      selected: _onlyEnabled,
                      onSelected: (v) => setState(() => _onlyEnabled = v),
                    ),
                  ],
                ),
              ),
              if (allGroups.isNotEmpty)
                SizedBox(
                  height: 40,
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
                    scrollDirection: Axis.horizontal,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(right: 6),
                        child: FilterChip(
                          visualDensity: VisualDensity.compact,
                          label: const Text('全部分组'),
                          selected: _selectedGroup == null,
                          onSelected: (_) =>
                              setState(() => _selectedGroup = null),
                        ),
                      ),
                      ...allGroups.map(
                        (g) => Padding(
                          padding: const EdgeInsets.only(right: 6),
                          child: FilterChip(
                            visualDensity: VisualDensity.compact,
                            label: Text(g),
                            selected: _selectedGroup == g,
                            onSelected: (sel) => setState(
                              () => _selectedGroup = sel ? g : null,
                            ),
                          ),
                        ),
                      ),
                      FilterChip(
                        visualDensity: VisualDensity.compact,
                        label: const Text('未分组'),
                        selected: _selectedGroup == _kUngroupedSentinel,
                        onSelected: (sel) => setState(
                          () => _selectedGroup =
                              sel ? _kUngroupedSentinel : null,
                        ),
                      ),
                    ],
                  ),
                ),
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Text(
                          '没有匹配的书源',
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                        itemCount: filtered.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 8),
                        itemBuilder: (_, idx) {
                          final src = filtered[idx];
                          final checked = _selectedUrls.contains(src.url);

                          return GestureDetector(
                            onSecondaryTapDown: Platform.isWindows && !_multiSelect
                                ? (d) async {
                                    final overlay = Overlay.of(context)
                                        .context
                                        .findRenderObject() as RenderBox?;
                                    if (overlay == null) return;
                                    final action = await showMenu<String>(
                                      context: context,
                                      position: RelativeRect.fromRect(
                                        Rect.fromLTWH(
                                          d.globalPosition.dx,
                                          d.globalPosition.dy,
                                          1,
                                          1,
                                        ),
                                        Offset.zero & overlay.size,
                                      ),
                                      items: [
                                        const PopupMenuItem(
                                          value: 'debug',
                                          child: Text('调试与编辑书源'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'group',
                                          child: Text('修改分组'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'top',
                                          child: Text('置顶书源'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'bottom',
                                          child: Text('置底书源'),
                                        ),
                                        const PopupMenuItem(
                                          value: 'export',
                                          child: Text('复制书源 JSON'),
                                        ),
                                        PopupMenuItem(
                                          value: 'toggle',
                                          child: Text(src.enabled ? '停用书源' : '启用书源'),
                                        ),
                                        PopupMenuItem(
                                          value: 'delete',
                                          child: Text(
                                            '删除书源',
                                            style: TextStyle(color: cs.error),
                                          ),
                                        ),
                                      ],
                                    );
                                    if (!mounted || action == null) return;
                                    if (action == 'debug') {
                                      Navigator.of(context).push(
                                        MaterialPageRoute(
                                          builder: (_) => SourceDebugPage(
                                            appState: widget.appState,
                                            source: src,
                                          ),
                                        ),
                                      );
                                    } else if (action == 'group') {
                                      await _showGroupEditDialog([src.url]);
                                    } else if (action == 'top') {
                                      await widget.appState.api.topBookSource(
                                        baseUrl: widget.appState.server.baseUrl,
                                        accessToken:
                                            widget.appState.server.accessToken,
                                        sourceUrl: src.url,
                                      );
                                      await _reload();
                                    } else if (action == 'bottom') {
                                      await widget.appState.api
                                          .bottomBookSource(
                                        baseUrl: widget.appState.server.baseUrl,
                                        accessToken:
                                            widget.appState.server.accessToken,
                                        sourceUrl: src.url,
                                      );
                                      await _reload();
                                    } else if (action == 'export') {
                                      await _exportSourcesJson(
                                        [src.url],
                                        saveToFile: false,
                                      );
                                    } else if (action == 'toggle') {
                                      await _toggleSource(src, !src.enabled);
                                    } else if (action == 'delete') {
                                      await _deleteSingle(src);
                                    }
                                  }
                                : null,
                            child: Card(
                              elevation: 0,
                              color: cs.surfaceContainerLow,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(16),
                              ),
                              child: ListTile(
                                leading: _multiSelect
                                    ? Checkbox(
                                        value: checked,
                                        onChanged: (_) {
                                          setState(() {
                                            if (checked) {
                                              _selectedUrls.remove(src.url);
                                            } else {
                                              _selectedUrls.add(src.url);
                                            }
                                          });
                                        },
                                      )
                                    : Switch(
                                        value: src.enabled,
                                        onChanged: (val) =>
                                            _toggleSource(src, val),
                                      ),
                                title: Text(
                                  src.name.isEmpty ? src.url : src.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                subtitle: Text(
                                  [
                                    if (src.group.isNotEmpty) src.group,
                                    src.url,
                                  ].join(' · '),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    color: cs.onSurfaceVariant,
                                  ),
                                ),
                                trailing: _multiSelect
                                    ? null
                                    : Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: '调试书源',
                                            icon: const Icon(
                                              Icons.bug_report_outlined,
                                              size: 20,
                                            ),
                                            onPressed: () {
                                              Navigator.of(context).push(
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      SourceDebugPage(
                                                    appState: widget.appState,
                                                    source: src,
                                                  ),
                                                ),
                                              );
                                            },
                                          ),
                                          PopupMenuButton<String>(
                                            onSelected: (action) async {
                                              if (action == 'debug') {
                                                Navigator.of(context).push(
                                                  MaterialPageRoute(
                                                    builder: (_) =>
                                                        SourceDebugPage(
                                                      appState: widget.appState,
                                                      source: src,
                                                    ),
                                                  ),
                                                );
                                              } else if (action == 'group') {
                                                await _showGroupEditDialog(
                                                  [src.url],
                                                );
                                              } else if (action == 'top') {
                                                await widget.appState.api
                                                    .topBookSource(
                                                  baseUrl: widget
                                                      .appState.server.baseUrl,
                                                  accessToken: widget.appState
                                                      .server.accessToken,
                                                  sourceUrl: src.url,
                                                );
                                                await _reload();
                                              } else if (action == 'bottom') {
                                                await widget.appState.api
                                                    .bottomBookSource(
                                                  baseUrl: widget
                                                      .appState.server.baseUrl,
                                                  accessToken: widget.appState
                                                      .server.accessToken,
                                                  sourceUrl: src.url,
                                                );
                                                await _reload();
                                              } else if (action == 'export') {
                                                await _exportSourcesJson(
                                                  [src.url],
                                                  saveToFile: false,
                                                );
                                              } else if (action == 'delete') {
                                                await _deleteSingle(src);
                                              }
                                            },
                                            itemBuilder: (_) => const [
                                              PopupMenuItem(
                                                value: 'debug',
                                                child: Text('调试与编辑 JSON'),
                                              ),
                                              PopupMenuItem(
                                                value: 'group',
                                                child: Text('修改分组'),
                                              ),
                                              PopupMenuItem(
                                                value: 'top',
                                                child: Text('置顶书源'),
                                              ),
                                              PopupMenuItem(
                                                value: 'bottom',
                                                child: Text('置底书源'),
                                              ),
                                              PopupMenuItem(
                                                value: 'export',
                                                child: Text('复制书源 JSON'),
                                              ),
                                              PopupMenuItem(
                                                value: 'delete',
                                                child: Text('删除书源'),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ),
                                onTap: _multiSelect
                                    ? () {
                                        setState(() {
                                          if (checked) {
                                            _selectedUrls.remove(src.url);
                                          } else {
                                            _selectedUrls.add(src.url);
                                          }
                                        });
                                      }
                                    : () {
                                        Navigator.of(context).push(
                                          MaterialPageRoute(
                                            builder: (_) => SourceDebugPage(
                                              appState: widget.appState,
                                              source: src,
                                            ),
                                          ),
                                        );
                                      },
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _BatchActionBtn extends StatelessWidget {
  final IconData icon;
  final String label;
  final bool enabled;
  final Color? color;
  final VoidCallback onTap;

  const _BatchActionBtn({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
    this.color,
  });

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = enabled ? (color ?? cs.onSurface) : cs.outline;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: enabled ? onTap : null,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 21, color: fg),
            const SizedBox(height: 2),
            Text(label, style: TextStyle(fontSize: 11, color: fg)),
          ],
        ),
      ),
    );
  }
}
