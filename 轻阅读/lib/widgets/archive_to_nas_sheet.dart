import 'dart:async';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import 'book_cover.dart';

/// 将任意在线网文 / 在线漫画归档打包为本地 EPUB / CBZ 存入 NAS /vol4/1000/阅读/归档/
Future<BookItem?> showArchiveToNasSheet({
  required BuildContext context,
  required AppState appState,
  required BookItem book,
}) {
  return showModalBottomSheet<BookItem?>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => _ArchiveToNasSheet(
      appState: appState,
      book: book,
    ),
  );
}

class _ArchiveToNasSheet extends StatefulWidget {
  final AppState appState;
  final BookItem book;

  const _ArchiveToNasSheet({
    required this.appState,
    required this.book,
  });

  @override
  State<_ArchiveToNasSheet> createState() => _ArchiveToNasSheetState();
}

class _ArchiveToNasSheetState extends State<_ArchiveToNasSheet> {
  late String _format;
  late final TextEditingController _dirCtrl;
  bool _useReplaceRule = true;
  bool _replaceOnShelf = true;
  bool _starting = false;
  ArchiveTaskItem? _task;
  Timer? _pollTimer;
  String? _error;

  @override
  void initState() {
    super.initState();
    _format = widget.book.isManga ? 'cbz' : 'epub';
    _dirCtrl = TextEditingController(text: '归档');
    _useReplaceRule = widget.book.useReplaceRule;
  }

  @override
  void dispose() {
    _pollTimer?.cancel();
    _dirCtrl.dispose();
    super.dispose();
  }

  Future<void> _startArchive() async {
    setState(() {
      _starting = true;
      _error = null;
    });
    try {
      final started = await widget.appState.api.startArchiveToNas(
        baseUrl: widget.appState.server.baseUrl,
        accessToken: widget.appState.server.accessToken,
        bookUrl: widget.book.bookUrl,
        format: _format,
        useReplaceRule: _useReplaceRule,
        replaceOnShelf: _replaceOnShelf,
        targetDir: _dirCtrl.text.trim().isEmpty ? '归档' : _dirCtrl.text.trim(),
      );
      if (!mounted) return;
      setState(() {
        _task = started;
        _starting = false;
      });
      _pollTimer = Timer.periodic(const Duration(milliseconds: 1200), (_) async {
        final cur = _task;
        if (cur == null) return;
        try {
          final updated = await widget.appState.api.getArchiveStatus(
            baseUrl: widget.appState.server.baseUrl,
            accessToken: widget.appState.server.accessToken,
            taskId: cur.taskId,
          );
          if (!mounted) return;
          setState(() => _task = updated);
          if (updated.isFinished) {
            _pollTimer?.cancel();
            if (updated.status == 'done') {
              unawaited(widget.appState.refreshAll());
              unawaited(widget.appState.refreshNasWarehouseRecursive());
            }
          }
        } catch (_) {}
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _starting = false;
        _error = e.toString();
      });
    }
  }

  Future<void> _openArchivedBook() async {
    final path = _task?.savedPath ?? '';
    if (path.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    try {
      final book = await widget.appState.openNasWarehouseItem(path, addToShelf: true);
      if (!mounted) return;
      Navigator.of(context).pop(book);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('打开归档书失败：$e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text(
                  '归档为 NAS 本地电子书',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const Spacer(),
                IconButton(
                  icon: const Icon(Icons.close_rounded),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            const SizedBox(height: 10),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: p.surfaceSoft,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: p.border),
              ),
              child: Row(
                children: [
                  BookCover(
                    imageUrl: widget.appState.resolveCover(widget.book.coverUrl),
                    title: widget.book.name,
                    author: widget.book.author,
                    width: 48,
                    height: 68,
                    showShadow: false,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.book.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${widget.book.author.isEmpty ? "未知作者" : widget.book.author} · 共 ${widget.book.totalChapterNum} 章',
                          style: TextStyle(fontSize: 12.5, color: p.ink2),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            if (_task == null) ...[
              Text('归档格式', style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: p.ink2)),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  ChoiceChip(
                    label: const Text('标准 EPUB（含封面/目录/插图）'),
                    selected: _format == 'epub',
                    onSelected: (_) => setState(() => _format = 'epub'),
                  ),
                  ChoiceChip(
                    label: const Text('CBZ 漫画包'),
                    selected: _format == 'cbz',
                    onSelected: (_) => setState(() => _format = 'cbz'),
                  ),
                  ChoiceChip(
                    label: const Text('纯文本 TXT'),
                    selected: _format == 'txt',
                    onSelected: (_) => setState(() => _format = 'txt'),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _dirCtrl,
                decoration: const InputDecoration(
                  labelText: 'NAS 仓库子目录（位于 /vol4/1000/阅读/ 下）',
                  hintText: '归档',
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('归档时应用净化替换规则', style: TextStyle(fontSize: 14)),
                value: _useReplaceRule,
                onChanged: (v) => setState(() => _useReplaceRule = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('归档后无缝替换书架原网文', style: TextStyle(fontSize: 14)),
                subtitle: Text('自动保留当前阅读进度与分组', style: TextStyle(fontSize: 12, color: p.ink3)),
                value: _replaceOnShelf,
                onChanged: (v) => setState(() => _replaceOnShelf = v),
              ),
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(_error!, style: TextStyle(color: p.danger, fontSize: 13)),
              ],
              const SizedBox(height: 14),
              FilledButton.icon(
                onPressed: _starting ? null : _startArchive,
                icon: _starting
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.inventory_2_outlined),
                label: Text(_starting ? '正在启动归档任务…' : '开始归档存入 NAS'),
              ),
            ] else ...[
              Text(
                _task!.status == 'done'
                    ? '归档完成'
                    : (_task!.status == 'error' ? '归档失败' : '正在后台转换并写入 NAS…'),
                style: TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                  color: _task!.status == 'error' ? p.danger : p.ink,
                ),
              ),
              const SizedBox(height: 6),
              Text(_task!.message, style: TextStyle(fontSize: 13, color: p.ink2)),
              const SizedBox(height: 12),
              ClipRRect(
                borderRadius: BorderRadius.circular(99),
                child: LinearProgressIndicator(
                  minHeight: 7,
                  value: _task!.total > 0 || _task!.status == 'done' ? _task!.progress : null,
                ),
              ),
              if (_task!.total > 0) ...[
                const SizedBox(height: 6),
                Text(
                  '章节进度：${_task!.current} / ${_task!.total} (${(_task!.progress * 100).round()}%)',
                  style: TextStyle(fontSize: 12, color: p.ink3),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: Text(_task!.isFinished ? '关闭' : '转入后台运行'),
                  ),
                  if (_task!.status == 'done') ...[
                    const SizedBox(width: 10),
                    FilledButton(
                      onPressed: _openArchivedBook,
                      child: const Text('立即打开本地归档书'),
                    ),
                  ],
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
