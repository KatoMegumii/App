import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class ReplaceRulePage extends StatefulWidget {
  final AppState appState;

  const ReplaceRulePage({super.key, required this.appState});

  @override
  State<ReplaceRulePage> createState() => _ReplaceRulePageState();
}

class _ReplaceRulePageState extends State<ReplaceRulePage> {
  List<ReplaceRuleItem> _rules = [];
  bool _loading = true;
  String _query = '';

  @override
  void initState() {
    super.initState();
    _loadRules();
  }

  Future<void> _loadRules() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    setState(() => _loading = true);
    try {
      final list = await widget.appState.api.getReplaceRules(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
      );
      if (mounted) setState(() => _rules = list);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('加载净化规则失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  void _showEditDialog({ReplaceRuleItem? editing}) {
    final nameCtrl = TextEditingController(text: editing?.name ?? '');
    final patternCtrl = TextEditingController(text: editing?.pattern ?? '');
    final replaceCtrl = TextEditingController(text: editing?.replacement ?? '');
    final scopeCtrl = TextEditingController(text: editing?.scope ?? '');
    var isRegex = editing?.isRegex ?? false;
    var scopeTitle = editing?.scopeTitle ?? false;
    var scopeContent = editing?.scopeContent ?? true;

    showDialog(
      context: context,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (ctx, setDlgState) {
            return AlertDialog(
              title: Text(editing == null ? '新建净化替换规则' : '编辑净化规则'),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: nameCtrl,
                      decoration: const InputDecoration(
                        labelText: '规则名称',
                        hintText: '如：去除求月票广告',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: patternCtrl,
                      maxLines: 3,
                      decoration: const InputDecoration(
                        labelText: '要去除/匹配的文本或正则',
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
                    const SizedBox(height: 10),
                    TextField(
                      controller: scopeCtrl,
                      decoration: const InputDecoration(
                        labelText: '作用书名/书源（留空则全局生效）',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 6),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('使用正则表达式'),
                      value: isRegex,
                      onChanged: (v) => setDlgState(() => isRegex = v == true),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('作用于正文'),
                      value: scopeContent,
                      onChanged: (v) =>
                          setDlgState(() => scopeContent = v == true),
                    ),
                    CheckboxListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: const Text('作用于章节标题'),
                      value: scopeTitle,
                      onChanged: (v) =>
                          setDlgState(() => scopeTitle = v == true),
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
                    final name = nameCtrl.text.trim();
                    final pattern = patternCtrl.text;
                    if (name.isEmpty || pattern.isEmpty) return;
                    Navigator.pop(ctx);
                    final s = widget.appState.server;
                    try {
                      await widget.appState.api.addOrUpdateReplaceRule(
                        baseUrl: s.baseUrl,
                        accessToken: s.accessToken,
                        rule: ReplaceRuleItem(
                          id: editing?.id ?? '',
                          name: name,
                          pattern: pattern,
                          replacement: replaceCtrl.text,
                          scope: scopeCtrl.text.trim(),
                          scopeContent: scopeContent,
                          scopeTitle: scopeTitle,
                          isRegex: isRegex,
                          isEnabled: editing?.isEnabled ?? true,
                        ),
                      );
                      await widget.appState.offlineCache
                          .clearAllChapterTextCaches();
                      await _loadRules();
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                              content: Text('净化规则已同步到 NAS，已清理本地旧正文缓存')),
                        );
                      }
                    } catch (e) {
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text('保存失败: $e')),
                        );
                      }
                    }
                  },
                  child: const Text('保存'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  void _showImportJsonDialog() {
    final ctrl = TextEditingController();
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('导入净化规则 JSON'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: ctrl,
              maxLines: 7,
              decoration: const InputDecoration(
                hintText: '粘贴 Legado 净化规则 JSON 数组或对象',
                border: OutlineInputBorder(),
              ),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton.icon(
                onPressed: () async {
                  final d = await Clipboard.getData('text/plain');
                  if (d?.text != null) ctrl.text = d!.text!;
                },
                icon: const Icon(Icons.content_paste_rounded, size: 16),
                label: const Text('从剪贴板粘贴'),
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
              final raw = ctrl.text.trim();
              Navigator.pop(ctx);
              if (raw.isEmpty) return;
              final s = widget.appState.server;
              try {
                final msg = await widget.appState.api.importReplaceRulesJson(
                  baseUrl: s.baseUrl,
                  accessToken: s.accessToken,
                  rawJson: raw,
                );
                await widget.appState.offlineCache.clearAllChapterTextCaches();
                await _loadRules();
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text(msg)),
                  );
                }
              } catch (e) {
                if (mounted) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(content: Text('导入失败: $e')),
                  );
                }
              }
            },
            child: const Text('导入'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final filtered = _rules.where((r) {
      if (_query.isEmpty) return true;
      final q = _query.toLowerCase();
      return r.name.toLowerCase().contains(q) ||
          r.pattern.toLowerCase().contains(q) ||
          r.scope.toLowerCase().contains(q);
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: Text('净化替换规则 (${_rules.length})'),
        actions: [
          IconButton(
            tooltip: '粘贴 JSON 导入',
            icon: const Icon(Icons.file_upload_outlined),
            onPressed: _showImportJsonDialog,
          ),
          IconButton(
            tooltip: '刷新',
            icon: const Icon(Icons.refresh_rounded),
            onPressed: _loadRules,
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _showEditDialog(),
        icon: const Icon(Icons.add_rounded),
        label: const Text('新建规则'),
      ),
      body: Column(
        children: [
          if (_loading) const LinearProgressIndicator(),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 8),
            child: SearchBar(
              elevation: const WidgetStatePropertyAll(0),
              backgroundColor:
                  WidgetStatePropertyAll(cs.surfaceContainerHighest),
              hintText: '搜索规则名称、关键字或作用书名...',
              leading: const Icon(Icons.search_rounded),
              onChanged: (v) => setState(() => _query = v.trim()),
            ),
          ),
          Expanded(
            child: filtered.isEmpty && !_loading
                ? Center(
                    child: Text(
                      '暂无净化替换规则\n看书时长按任意广告段落也可一键添加',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: cs.onSurfaceVariant),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 90),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (_, idx) {
                      final rule = filtered[idx];
                      return Card(
                        elevation: 0,
                        color: cs.surfaceContainerLow,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: ListTile(
                          leading: Switch(
                            value: rule.isEnabled,
                            onChanged: (val) async {
                              final s = widget.appState.server;
                              try {
                                await widget.appState.api.toggleReplaceRule(
                                  baseUrl: s.baseUrl,
                                  accessToken: s.accessToken,
                                  id: rule.id,
                                  enabled: val,
                                );
                                await widget.appState.offlineCache
                                    .clearAllChapterTextCaches();
                                await _loadRules();
                              } catch (_) {}
                            },
                          ),
                          title: Text(
                            rule.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(
                            '${rule.pattern}${rule.scope.isNotEmpty ? " · 范围:${rule.scope}" : ""}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              color: cs.onSurfaceVariant,
                            ),
                          ),
                          trailing: IconButton(
                            icon: Icon(
                              Icons.delete_outline_rounded,
                              color: cs.error,
                            ),
                            onPressed: () async {
                              final s = widget.appState.server;
                              try {
                                await widget.appState.api.deleteReplaceRule(
                                  baseUrl: s.baseUrl,
                                  accessToken: s.accessToken,
                                  id: rule.id,
                                );
                                await widget.appState.offlineCache
                                    .clearAllChapterTextCaches();
                                await _loadRules();
                              } catch (e) {
                                if (mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text('删除失败: $e')),
                                  );
                                }
                              }
                            },
                          ),
                          onTap: () => _showEditDialog(editing: rule),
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
