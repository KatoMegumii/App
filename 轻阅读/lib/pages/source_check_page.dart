import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import 'source_debug_page.dart';

enum _SourceCheckStatus { pending, ok, failed }

class _SourceCheckRecord {
  final BookSourceItem source;
  _SourceCheckStatus status;
  String message;
  int? latencyMs;

  _SourceCheckRecord({
    required this.source,
    this.status = _SourceCheckStatus.pending,
    this.message = '等待校验',
    this.latencyMs,
  });
}

class SourceCheckPage extends StatefulWidget {
  final AppState appState;
  final List<BookSourceItem> sources;

  const SourceCheckPage({
    super.key,
    required this.appState,
    required this.sources,
  });

  @override
  State<SourceCheckPage> createState() => _SourceCheckPageState();
}

class _SourceCheckPageState extends State<SourceCheckPage> {
  late final List<_SourceCheckRecord> _records;
  final Map<String, _SourceCheckRecord> _byUrl = {};
  WebSocket? _ws;
  bool _running = false;
  bool _onlyEnabled = true;
  int _filterTab = 0; // 0: 全部, 1: 失效, 2: 正常
  int _completed = 0;
  int _total = 0;
  String _statusText = '点击「开始校验」测试书源搜索、目录与正文连通性';

  @override
  void initState() {
    super.initState();
    _records = widget.sources.map((s) => _SourceCheckRecord(source: s)).toList();
    for (final r in _records) {
      _byUrl[r.source.url] = r;
    }
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  void _stop() {
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
    if (mounted && _running) {
      setState(() => _running = false);
    }
  }

  Future<void> _startCheck() async {
    final s = widget.appState.server;
    if (!s.isValid) return;

    final targets = _records
        .where((r) => !_onlyEnabled || r.source.enabled)
        .toList();
    if (targets.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('当前没有可校验的书源')),
      );
      return;
    }

    _stop();
    for (final r in targets) {
      r.status = _SourceCheckStatus.pending;
      r.message = '检测中...';
      r.latencyMs = null;
    }

    setState(() {
      _running = true;
      _completed = 0;
      _total = targets.length;
      _statusText = '正在连接 NAS 批量校验通道...';
    });

    final checkId =
        'chk_${DateTime.now().millisecondsSinceEpoch}_${Random().nextInt(99999)}';
    try {
      final wsUrl = widget.appState.api.buildCheckDebugWsUrl(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        checkId: checkId,
      );
      final socket = await WebSocket.connect(wsUrl)
          .timeout(const Duration(seconds: 15));
      if (!mounted || !_running) {
        await socket.close();
        return;
      }
      _ws = socket;

      socket.listen(
        (raw) {
          if (raw is! String || !mounted) return;
          try {
            final decoded = jsonDecode(raw);
            if (decoded is! Map<String, dynamic>) return;
            final url = (decoded['url'] ?? '').toString();
            final msg = (decoded['msg'] ?? '').toString();

            if (msg == 'msg') {
              final m = RegExp(r'已检验完成:(\d+)').firstMatch(url);
              final countStr = m?.group(1);
              setState(() {
                if (countStr != null) {
                  _completed = int.tryParse(countStr) ?? _completed;
                }
                _statusText = url;
              });
              return;
            }
            if (msg == 'close') {
              if (url == '无权限') {
                setState(() {
                  _statusText = '无校验权限：请在 NAS 后端管理后台给当前账号开启「允许校验书源」';
                });
              } else {
                // 未报失败的已测书源标记为通过（兼容未开启 detail=1 的旧服务器）
                for (final r in targets) {
                  if (r.status == _SourceCheckStatus.pending) {
                    r.status = _SourceCheckStatus.ok;
                    r.message = '校验通过';
                  }
                }
                final failCount = targets
                    .where((r) => r.status == _SourceCheckStatus.failed)
                    .length;
                setState(() {
                  _completed = _total;
                  _statusText =
                      '校验完成：正常 ${_total - failCount} 个，失效 $failCount 个';
                });
              }
              _stop();
              return;
            }

            final rec = _byUrl[url];
            if (rec != null) {
              setState(() {
                if (msg.startsWith('ok:')) {
                  rec.status = _SourceCheckStatus.ok;
                  rec.latencyMs = int.tryParse(msg.substring(3));
                  rec.message =
                      rec.latencyMs != null ? '正常 (${rec.latencyMs}ms)' : '正常';
                } else {
                  rec.status = _SourceCheckStatus.failed;
                  rec.message = msg;
                }
              });
            }
          } catch (_) {}
        },
        onError: (e) {
          if (mounted) {
            setState(() => _statusText = '校验连接异常: $e');
          }
          _stop();
        },
        onDone: () {
          if (mounted && _running) {
            for (final r in targets) {
              if (r.status == _SourceCheckStatus.pending) {
                r.status = _SourceCheckStatus.ok;
                r.message = '校验通过';
              }
            }
            setState(() => _running = false);
          }
        },
        cancelOnError: true,
      );

      socket.add(jsonEncode(targets.map((e) => e.source.url).toList()));
    } catch (e) {
      if (mounted) {
        setState(() => _statusText = '启动校验失败: $e');
      }
      _stop();
    }
  }

  List<_SourceCheckRecord> get _failedRecords =>
      _records.where((r) => r.status == _SourceCheckStatus.failed).toList();

  Future<void> _disableAllFailed() async {
    final failedUrls = _failedRecords.map((e) => e.source.url).toList();
    if (failedUrls.isEmpty) return;
    final s = widget.appState.server;
    try {
      await widget.appState.api.batchToggleBookSources(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrls: failedUrls,
        enabled: false,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已一键停用 ${failedUrls.length} 个失效书源')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('停用失败: $e')),
        );
      }
    }
  }

  Future<void> _deleteAllFailed() async {
    final failedUrls = _failedRecords.map((e) => e.source.url).toList();
    if (failedUrls.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除全部失效书源'),
        content: Text('确定从 NAS 永久删除检测失效的 ${failedUrls.length} 个书源吗？'),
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
            child: const Text('全部删除'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    final s = widget.appState.server;
    try {
      await widget.appState.api.deleteBookSources(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrls: failedUrls,
      );
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        setState(() {
          _records.removeWhere((r) => failedUrls.contains(r.source.url));
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('已删除 ${failedUrls.length} 个失效书源')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('删除失败: $e')),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final okCount =
        _records.where((r) => r.status == _SourceCheckStatus.ok).length;
    final failCount = _failedRecords.length;

    final visible = _records.where((r) {
      if (_onlyEnabled && !r.source.enabled && r.status == _SourceCheckStatus.pending) {
        return false;
      }
      if (_filterTab == 1) return r.status == _SourceCheckStatus.failed;
      if (_filterTab == 2) return r.status == _SourceCheckStatus.ok;
      return true;
    }).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('书源批量测活'),
        actions: [
          if (_running)
            TextButton.icon(
              onPressed: _stop,
              icon: const Icon(Icons.stop_rounded),
              label: const Text('停止'),
            )
          else
            FilledButton.tonalIcon(
              onPressed: _startCheck,
              icon: const Icon(Icons.play_arrow_rounded),
              label: const Text('开始校验'),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: Column(
        children: [
          if (_running)
            LinearProgressIndicator(
              value: _total > 0 ? (_completed / _total).clamp(0.0, 1.0) : null,
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    _statusText,
                    style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant),
                  ),
                ),
                FilterChip(
                  visualDensity: VisualDensity.compact,
                  label: const Text('仅测已启用'),
                  selected: _onlyEnabled,
                  onSelected: _running
                      ? null
                      : (v) => setState(() => _onlyEnabled = v),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
            child: SizedBox(
              width: double.infinity,
              child: SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  ButtonSegment(value: 0, label: Text('全部 (${visible.length})')),
                  ButtonSegment(value: 1, label: Text('失效 ($failCount)')),
                  ButtonSegment(value: 2, label: Text('正常 ($okCount)')),
                ],
                selected: {_filterTab},
                onSelectionChanged: (v) => setState(() => _filterTab = v.first),
              ),
            ),
          ),
          if (!_running && failCount > 0)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 6),
              child: Row(
                children: [
                  Expanded(
                    child: FilledButton.tonalIcon(
                      onPressed: _disableAllFailed,
                      icon: const Icon(Icons.pause_circle_outline_rounded,
                          size: 18),
                      label: Text('停用失效 ($failCount)'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: cs.error,
                      ),
                      onPressed: _deleteAllFailed,
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                      label: Text('删除失效 ($failCount)'),
                    ),
                  ),
                ],
              ),
            ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
              itemCount: visible.length,
              separatorBuilder: (_, __) => const SizedBox(height: 6),
              itemBuilder: (_, idx) {
                final rec = visible[idx];
                final IconData icon;
                final Color color;
                switch (rec.status) {
                  case _SourceCheckStatus.ok:
                    icon = Icons.check_circle_rounded;
                    color = Colors.green.shade600;
                  case _SourceCheckStatus.failed:
                    icon = Icons.error_rounded;
                    color = cs.error;
                  case _SourceCheckStatus.pending:
                    icon = Icons.hourglass_empty_rounded;
                    color = cs.onSurfaceVariant;
                }
                return Card(
                  elevation: 0,
                  color: cs.surfaceContainerLow,
                  child: ListTile(
                    dense: true,
                    leading: Icon(icon, color: color, size: 22),
                    title: Text(
                      rec.source.name.isEmpty
                          ? rec.source.url
                          : rec.source.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    subtitle: Text(
                      rec.message,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 12, color: color),
                    ),
                    trailing: IconButton(
                      tooltip: '单源调试',
                      icon: const Icon(Icons.bug_report_outlined, size: 20),
                      onPressed: () {
                        Navigator.of(context).push(
                          MaterialPageRoute(
                            builder: (_) => SourceDebugPage(
                              appState: widget.appState,
                              source: rec.source,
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
  }
}
