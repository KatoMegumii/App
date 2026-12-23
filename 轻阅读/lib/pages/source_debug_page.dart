import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../models/models.dart';
import '../state/app_state.dart';

class SourceDebugPage extends StatefulWidget {
  final AppState appState;
  final BookSourceItem source;

  const SourceDebugPage({
    super.key,
    required this.appState,
    required this.source,
  });

  @override
  State<SourceDebugPage> createState() => _SourceDebugPageState();
}

class _DebugLogEntry {
  final DateTime time;
  final String text;
  final _LogLevel level;

  const _DebugLogEntry({
    required this.time,
    required this.text,
    required this.level,
  });
}

enum _LogLevel { info, success, stage, warn, error }

class _SourceDebugPageState extends State<SourceDebugPage>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final TextEditingController _keyCtrl = TextEditingController(text: '我的');
  final TextEditingController _jsonCtrl = TextEditingController();
  final ScrollController _logScrollCtrl = ScrollController();

  final List<_DebugLogEntry> _logs = [];
  WebSocket? _ws;
  bool _running = false;
  bool _loadingJson = false;
  bool _savingJson = false;
  bool _jsonDirty = false;
  bool? _cdpAvailable;
  String _currentSourceUrl = '';
  DateTime? _startTime;
  int _elapsedMs = 0;
  Timer? _ticker;

  static const List<String> _quickKeywords = ['我的', '斗破', '系统', '诡秘'];

  @override
  void initState() {
    super.initState();
    _currentSourceUrl = widget.source.url;
    _tabController = TabController(length: 2, vsync: this);
    _loadSourceJson();
    _checkCdpStatus();
  }

  @override
  void dispose() {
    _stopDebug();
    _ticker?.cancel();
    _tabController.dispose();
    _keyCtrl.dispose();
    _jsonCtrl.dispose();
    _logScrollCtrl.dispose();
    super.dispose();
  }

  Future<void> _checkCdpStatus() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      final res = await widget.appState.api.getCdpStatus(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
      );
      if (mounted) {
        setState(() => _cdpAvailable = res['available'] == true);
      }
    } catch (_) {}
  }

  Future<void> _loadSourceJson() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    setState(() => _loadingJson = true);
    try {
      final raw = await widget.appState.api.getBookSourceRawJson(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        sourceUrl: _currentSourceUrl,
      );
      String formatted = raw;
      try {
        final decoded = jsonDecode(raw);
        formatted = const JsonEncoder.withIndent('  ').convert(decoded);
      } catch (_) {}
      if (mounted) {
        _jsonCtrl.text = formatted;
        setState(() => _jsonDirty = false);
      }
    } catch (e) {
      if (mounted) {
        _appendLog('加载书源 JSON 失败: $e', level: _LogLevel.warn);
      }
    } finally {
      if (mounted) setState(() => _loadingJson = false);
    }
  }

  _LogLevel _classifyLog(String text) {
    final lower = text.toLowerCase();
    if (text.contains('×') ||
        text.contains('失败') ||
        text.contains('错误') ||
        text.contains('异常') ||
        lower.contains('exception') ||
        lower.contains('error')) {
      return _LogLevel.error;
    }
    if (text.contains('⇒') ||
        text.contains('开始') ||
        text.contains('搜索') ||
        text.contains('详情') ||
        text.contains('目录') ||
        text.contains('正文')) {
      return _LogLevel.stage;
    }
    if (text.contains('✓') || text.contains('成功') || text.contains('完成')) {
      return _LogLevel.success;
    }
    if (text.contains('为空') || text.contains('警告') || text.contains('超时')) {
      return _LogLevel.warn;
    }
    return _LogLevel.info;
  }

  void _appendLog(String text, {_LogLevel? level}) {
    if (!mounted) return;
    setState(() {
      _logs.add(
        _DebugLogEntry(
          time: DateTime.now(),
          text: text,
          level: level ?? _classifyLog(text),
        ),
      );
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_logScrollCtrl.hasClients) {
        _logScrollCtrl.animateTo(
          _logScrollCtrl.position.maxScrollExtent,
          duration: const Duration(milliseconds: 120),
          curve: Curves.easeOut,
        );
      }
    });
  }

  void _stopDebug() {
    _ticker?.cancel();
    _ticker = null;
    try {
      _ws?.close();
    } catch (_) {}
    _ws = null;
    if (mounted && _running) {
      setState(() => _running = false);
    }
  }

  Future<void> _startDebug({bool useUnsavedJson = false}) async {
    final s = widget.appState.server;
    final key = _keyCtrl.text.trim();
    if (!s.isValid) return;
    if (key.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请输入搜索关键词或书籍链接')),
      );
      return;
    }

    _stopDebug();
    if (_tabController.index != 0) {
      _tabController.animateTo(0);
    }

    setState(() {
      _logs.clear();
      _running = true;
      _startTime = DateTime.now();
      _elapsedMs = 0;
    });
    _ticker = Timer.periodic(const Duration(milliseconds: 120), (_) {
      final started = _startTime;
      if (!mounted || !_running || started == null) return;
      setState(() {
        _elapsedMs = DateTime.now().difference(started).inMilliseconds;
      });
    });

    if (useUnsavedJson && _jsonCtrl.text.trim().isNotEmpty) {
      _appendLog('⇒ 使用当前未保存的 JSON 发起同步调试 (关键词: $key)...',
          level: _LogLevel.stage);
      try {
        final data = await widget.appState.api.debugBookSourceHttp(
          baseUrl: s.baseUrl,
          accessToken: s.accessToken,
          key: key,
          rawSourceJson: _jsonCtrl.text.trim(),
        );
        final logs = (data['logs'] is List) ? (data['logs'] as List) : const [];
        for (final line in logs) {
          _appendLog(line.toString());
        }
        final ms = data['elapsedMs'] ?? _elapsedMs;
        _appendLog('✓ 调试完成（耗时 ${ms}ms）', level: _LogLevel.success);
      } catch (e) {
        _appendLog('× HTTP 调试失败: $e', level: _LogLevel.error);
      } finally {
        _stopDebug();
      }
      return;
    }

    _appendLog(
      '⇒ 连接 NAS 调试通道，开始调试「${widget.source.name}」(关键词: $key)...',
      level: _LogLevel.stage,
    );

    try {
      final wsUrl = widget.appState.api.buildDebugWsUrl(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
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
          if (raw is! String) return;
          for (final chunk in raw.split('\n')) {
            final line = chunk.trim();
            if (line.isEmpty || line.startsWith('event:')) continue;
            try {
              final decoded = jsonDecode(line);
              if (decoded is Map<String, dynamic>) {
                if (decoded['end'] == true) {
                  _appendLog('✓ 调试结束（耗时 ${_elapsedMs}ms）',
                      level: _LogLevel.success);
                  _stopDebug();
                  return;
                }
                if (decoded['msg'] != null) {
                  _appendLog(decoded['msg'].toString());
                  continue;
                }
                if (decoded['isSuccess'] == false &&
                    decoded['errorMsg'] != null) {
                  _appendLog('× ${decoded['errorMsg']}',
                      level: _LogLevel.error);
                  continue;
                }
              }
            } catch (_) {}
            _appendLog(line);
          }
        },
        onError: (e) {
          _appendLog('× WebSocket 连接异常: $e', level: _LogLevel.error);
          _stopDebug();
        },
        onDone: () {
          if (_running) {
            _appendLog('✓ 调试会话已结束（耗时 ${_elapsedMs}ms）',
                level: _LogLevel.success);
          }
          _stopDebug();
        },
        cancelOnError: true,
      );

      socket.add(jsonEncode({'url': _currentSourceUrl, 'key': key}));
    } catch (e) {
      _appendLog('× 连接调试通道失败: $e', level: _LogLevel.error);
      _stopDebug();
    }
  }

  Future<void> _saveSourceJson({bool runAfterSave = false}) async {
    final s = widget.appState.server;
    final raw = _jsonCtrl.text.trim();
    if (!s.isValid || raw.isEmpty) return;

    try {
      final parsed = jsonDecode(raw);
      if (parsed is! Map<String, dynamic>) {
        throw const FormatException('书源必须是 JSON 对象 {...}');
      }
      setState(() => _savingJson = true);
      await widget.appState.api.editBookSourceJson(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        oldSourceUrl: _currentSourceUrl,
        rawJson: raw,
      );
      final newUrl = (parsed['bookSourceUrl'] ?? '').toString().trim();
      if (newUrl.isNotEmpty) {
        _currentSourceUrl = newUrl;
      }
      await widget.appState.refreshSourcesOnly();
      if (mounted) {
        setState(() => _jsonDirty = false);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('书源 JSON 已保存到 NAS')),
        );
      }
      if (runAfterSave && mounted) {
        await _startDebug(useUnsavedJson: false);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _savingJson = false);
    }
  }

  Future<void> _copyAiDebugReport() async {
    final buf = StringBuffer();
    buf.writeln('# 书源调试报告');
    buf.writeln('- 书源名称: ${widget.source.name}');
    buf.writeln('- 书源地址: $_currentSourceUrl');
    buf.writeln('- 调试关键词: ${_keyCtrl.text.trim()}');
    buf.writeln(
        '- Headless WebView (CDP): ${_cdpAvailable == true ? "已启用" : "未检测到"}');
    buf.writeln();
    buf.writeln('## 调试日志');
    buf.writeln('```text');
    for (final e in _logs) {
      final ts =
          '${e.time.hour.toString().padLeft(2, '0')}:${e.time.minute.toString().padLeft(2, '0')}:${e.time.second.toString().padLeft(2, '0')}';
      buf.writeln('[$ts] ${e.text}');
    }
    buf.writeln('```');
    if (_jsonCtrl.text.trim().isNotEmpty) {
      buf.writeln();
      buf.writeln('## 当前书源 JSON');
      buf.writeln('```json');
      buf.writeln(_jsonCtrl.text.trim());
      buf.writeln('```');
    }
    await Clipboard.setData(ClipboardData(text: buf.toString()));
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('已复制完整调试报告（含日志与书源 JSON），可直接发给 AI 分析修复')),
      );
    }
  }

  Color _colorForLevel(_LogLevel level, ColorScheme cs) {
    switch (level) {
      case _LogLevel.error:
        return cs.error;
      case _LogLevel.warn:
        return Colors.orange.shade700;
      case _LogLevel.success:
        return Colors.green.shade700;
      case _LogLevel.stage:
        return cs.primary;
      case _LogLevel.info:
        return cs.onSurface.withValues(alpha: 0.85);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '调试 · ${widget.source.name.isEmpty ? widget.source.url : widget.source.name}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold),
            ),
            Text(
              _cdpAvailable == true
                  ? 'WebView 引擎: NAS Headless Chromium 已就绪'
                  : _currentSourceUrl,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11,
                color: _cdpAvailable == true
                    ? Colors.green.shade700
                    : cs.onSurfaceVariant,
              ),
            ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: '复制 AI 调试报告',
            icon: const Icon(Icons.copy_all_rounded),
            onPressed: _copyAiDebugReport,
          ),
        ],
        bottom: TabBar(
          controller: _tabController,
          tabs: [
            Tab(text: '调试日志 (${_logs.length})'),
            Tab(text: _jsonDirty ? '书源 JSON *' : '书源 JSON'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 0: Debug Console
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                child: Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _keyCtrl,
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          isDense: true,
                          labelText: '搜索关键词 / 书籍详情 URL',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                        ),
                        onSubmitted: (_) =>
                            _startDebug(useUnsavedJson: _jsonDirty),
                      ),
                    ),
                    const SizedBox(width: 8),
                    if (_running)
                      FilledButton.tonalIcon(
                        onPressed: _stopDebug,
                        icon: const Icon(Icons.stop_rounded, size: 18),
                        label: const Text('停止'),
                      )
                    else
                      FilledButton.icon(
                        onPressed: () =>
                            _startDebug(useUnsavedJson: _jsonDirty),
                        icon: const Icon(Icons.play_arrow_rounded, size: 18),
                        label: Text(_jsonDirty ? '试跑' : '调试'),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: _quickKeywords
                              .map(
                                (kw) => Padding(
                                  padding: const EdgeInsets.only(right: 6),
                                  child: ActionChip(
                                    visualDensity: VisualDensity.compact,
                                    label: Text(kw,
                                        style: const TextStyle(fontSize: 12)),
                                    onPressed: () {
                                      _keyCtrl.text = kw;
                                      _startDebug(useUnsavedJson: _jsonDirty);
                                    },
                                  ),
                                ),
                              )
                              .toList(),
                        ),
                      ),
                    ),
                    if (_elapsedMs > 0)
                      Text(
                        '${(_elapsedMs / 1000).toStringAsFixed(1)}s',
                        style: TextStyle(
                          fontSize: 12,
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              if (_running) const LinearProgressIndicator(),
              const Divider(height: 1),
              Expanded(
                child: _logs.isEmpty
                    ? Center(
                        child: Text(
                          '点击右上角「调试」或下方快捷词开始测试\n支持测试搜索 → 详情 → 目录 → 正文全链路',
                          textAlign: TextAlign.center,
                          style: TextStyle(color: cs.onSurfaceVariant),
                        ),
                      )
                    : SelectionArea(
                        child: ListView.builder(
                          controller: _logScrollCtrl,
                          padding: const EdgeInsets.all(14),
                          itemCount: _logs.length,
                          itemBuilder: (_, i) {
                            final item = _logs[i];
                            final ts =
                                '${item.time.hour.toString().padLeft(2, '0')}:${item.time.minute.toString().padLeft(2, '0')}:${item.time.second.toString().padLeft(2, '0')}';
                            return Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Text.rich(
                                TextSpan(
                                  children: [
                                    TextSpan(
                                      text: '[$ts] ',
                                      style: TextStyle(
                                        fontSize: 11.5,
                                        color: cs.onSurfaceVariant,
                                        fontFamily: 'monospace',
                                      ),
                                    ),
                                    TextSpan(
                                      text: item.text,
                                      style: TextStyle(
                                        fontSize: 12.5,
                                        height: 1.4,
                                        color: _colorForLevel(item.level, cs),
                                        fontWeight:
                                            item.level == _LogLevel.stage ||
                                                    item.level ==
                                                        _LogLevel.error
                                                ? FontWeight.w600
                                                : FontWeight.normal,
                                        fontFamily: 'monospace',
                                      ),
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

          // Tab 1: Inline Source JSON Editor
          Column(
            children: [
              if (_loadingJson || _savingJson) const LinearProgressIndicator(),
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    FilledButton.icon(
                      onPressed: _savingJson
                          ? null
                          : () => _saveSourceJson(runAfterSave: true),
                      icon: const Icon(Icons.save_rounded, size: 16),
                      label: const Text('保存并重测'),
                    ),
                    FilledButton.tonalIcon(
                      onPressed: _running
                          ? null
                          : () => _startDebug(useUnsavedJson: true),
                      icon: const Icon(Icons.science_outlined, size: 16),
                      label: const Text('不保存先试跑'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () {
                        try {
                          final decoded = jsonDecode(_jsonCtrl.text);
                          _jsonCtrl.text =
                              const JsonEncoder.withIndent('  ').convert(decoded);
                        } catch (e) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('JSON 语法有误: $e')),
                          );
                        }
                      },
                      icon: const Icon(Icons.auto_fix_high_rounded, size: 16),
                      label: const Text('格式化'),
                    ),
                    OutlinedButton.icon(
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: _jsonCtrl.text),
                        );
                        if (mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            const SnackBar(content: Text('已复制书源 JSON')),
                          );
                        }
                      },
                      icon: const Icon(Icons.content_copy_rounded, size: 16),
                      label: const Text('复制'),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: TextField(
                    controller: _jsonCtrl,
                    expands: true,
                    maxLines: null,
                    minLines: null,
                    textAlignVertical: TextAlignVertical.top,
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 12.5,
                      height: 1.45,
                    ),
                    decoration: InputDecoration(
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      hintText: '正在加载书源 JSON...',
                    ),
                    onChanged: (_) {
                      if (!_jsonDirty) setState(() => _jsonDirty = true);
                    },
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}
