import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../services/cover_cache_service.dart';
import '../state/app_state.dart';
import '../widgets/book_cover.dart';

class EditBookInfoPage extends StatefulWidget {
  final AppState appState;
  final BookItem book;

  const EditBookInfoPage({
    super.key,
    required this.appState,
    required this.book,
  });

  @override
  State<EditBookInfoPage> createState() => _EditBookInfoPageState();
}

class _EditBookInfoPageState extends State<EditBookInfoPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _coverCtrl;
  late final TextEditingController _introCtrl;

  bool _saving = false;
  bool _searchingCovers = false;
  bool _uploadingCover = false;
  List<BookItem> _coverCandidates = [];
  final Map<String, CoverResolution> _coverResolutions = {};

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(text: widget.book.name);
    _authorCtrl = TextEditingController(text: widget.book.author);
    _coverCtrl = TextEditingController(text: widget.book.coverUrl);
    _introCtrl = TextEditingController(text: widget.book.intro);
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _authorCtrl.dispose();
    _coverCtrl.dispose();
    _introCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchCoversOnline() async {
    final keyword = _nameCtrl.text.trim();
    if (keyword.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先填写书名再搜索封面')),
      );
      return;
    }
    final s = widget.appState.server;
    if (!s.isValid) return;

    final sources = widget.appState.sources.where((e) => e.enabled).toList();
    if (sources.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('后端暂无可用书源，无法联网搜封面')),
      );
      return;
    }

    setState(() {
      _searchingCovers = true;
      _coverCandidates = [];
      _coverResolutions.clear();
    });

    final seenCovers = <String>{};
    final found = <BookItem>[];
    final authorFilter = _authorCtrl.text.trim().toLowerCase();
    final targetSources = sources.take(18).toList();
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < targetSources.length && mounted) {
        final src = targetSources[cursor++];
        try {
          final items = await widget.appState.api.searchBook(
            baseUrl: s.baseUrl,
            accessToken: s.accessToken,
            bookSourceUrl: src.url,
            key: keyword,
            page: 1,
          );
          for (final item in items) {
            final rawCover = item.coverUrl.trim();
            if (rawCover.isEmpty) continue;
            final cover = CoverCacheService.upgradeToHdUrl(rawCover);
            if (seenCovers.contains(cover)) continue;
            final nameMatch = item.name.contains(keyword) ||
                keyword.contains(item.name);
            final authorMatch = authorFilter.isEmpty ||
                item.author.toLowerCase().contains(authorFilter);
            if (nameMatch || authorMatch) {
              seenCovers.add(cover);
              found.add(item.copyWith(coverUrl: cover));
            }
          }
          if (mounted) {
            setState(() {
              _coverCandidates = List<BookItem>.from(found);
            });
          }
        } catch (_) {}
      }
    }

    await Future.wait(List.generate(5, (_) => worker()));

    // Measure actual pixel resolution of every candidate, sort sharpest first,
    // and automatically apply the clearest cover by default.
    if (mounted && found.isNotEmpty) {
      await Future.wait(
        found.take(16).map((cand) async {
          final resolved = widget.appState.resolveCover(cand.coverUrl);
          final res =
              await CoverCacheService.instance.probeCoverResolution(resolved);
          if (res != null && mounted) {
            _coverResolutions[cand.coverUrl] = res;
          }
        }),
      );
      found.sort((a, b) {
        final sa = _coverResolutions[a.coverUrl]?.score ?? 0;
        final sb = _coverResolutions[b.coverUrl]?.score ?? 0;
        return sb.compareTo(sa);
      });
      if (mounted) {
        final best = found.first;
        final bestRes = _coverResolutions[best.coverUrl];
        setState(() {
          _coverCandidates = List<BookItem>.from(found);
          _coverCtrl.text = best.coverUrl;
          if (_authorCtrl.text.trim().isEmpty && best.author.isNotEmpty) {
            _authorCtrl.text = best.author;
          }
          if (_introCtrl.text.trim().isEmpty && best.intro.isNotEmpty) {
            _introCtrl.text = best.intro;
          }
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              bestRes != null
                  ? '已默认选用最清晰封面（${bestRes.label}，共 ${found.length} 个候选按清晰度排序）'
                  : '已自动匹配 ${found.length} 个候选封面并默认填入最佳项',
            ),
          ),
        );
      }
    }

    if (mounted) {
      setState(() => _searchingCovers = false);
      if (found.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('未搜到匹配封面，可尝试简化书名或本地上传图片')),
        );
      }
    }
  }

  Future<void> _uploadLocalCover() async {
    final s = widget.appState.server;
    if (!s.isValid) return;
    try {
      final result = await FilePicker.platform.pickFiles(
        type: FileType.image,
        withData: true,
      );
      if (result == null || result.files.isEmpty) return;
      final file = result.files.first;
      final bytes = file.bytes ??
          (file.path != null ? await File(file.path!).readAsBytes() : null);
      if (bytes == null) return;
      setState(() => _uploadingCover = true);
      final uploadedUrl = await widget.appState.api.uploadCoverImage(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        fileName: file.name,
        bytes: bytes,
      );
      if (mounted && uploadedUrl.isNotEmpty) {
        setState(() {
          _coverCtrl.text = uploadedUrl;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('封面图片已上传到 NAS')),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('上传封面失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploadingCover = false);
    }
  }

  Future<void> _save() async {
    final name = _nameCtrl.text.trim();
    if (name.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('书名不能为空')),
      );
      return;
    }
    final s = widget.appState.server;
    if (!s.isValid) return;

    setState(() => _saving = true);
    try {
      final updated = widget.book.copyWith(
        name: name,
        author: _authorCtrl.text.trim(),
        coverUrl: _coverCtrl.text.trim(),
        intro: _introCtrl.text.trim(),
      );
      await widget.appState.api.saveBookInfo(
        baseUrl: s.baseUrl,
        accessToken: s.accessToken,
        book: updated,
      );
      await widget.appState.refreshAll();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('书籍信息与封面已保存到 NAS')),
        );
        Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('保存失败: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final previewCover = widget.appState.resolveCover(_coverCtrl.text);

    return Scaffold(
      appBar: AppBar(
        title: const Text('编辑书籍信息与封面'),
        actions: [
          Padding(
            padding: const EdgeInsets.only(right: 12),
            child: FilledButton(
              onPressed: _saving ? null : _save,
              child: Text(_saving ? '保存中...' : '保存'),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Card(
            elevation: 0,
            color: cs.surfaceContainerLow,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(20),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookCover(
                    imageUrl: previewCover,
                    title: _nameCtrl.text,
                    author: _authorCtrl.text,
                    width: 84,
                    height: 116,
                    borderRadius: 12,
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _nameCtrl,
                          decoration: const InputDecoration(
                            labelText: '书名',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                        const SizedBox(height: 10),
                        TextField(
                          controller: _authorCtrl,
                          decoration: const InputDecoration(
                            labelText: '作者',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          onChanged: (_) => setState(() {}),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 10,
            runSpacing: 8,
            children: [
              FilledButton.tonalIcon(
                onPressed: _searchingCovers ? null : _searchCoversOnline,
                icon: _searchingCovers
                    ? const SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.image_search_rounded),
                label: Text(_searchingCovers ? '正在匹配封面...' : '按书名/作者联网找封面'),
              ),
              OutlinedButton.icon(
                onPressed: _uploadingCover ? null : _uploadLocalCover,
                icon: const Icon(Icons.upload_rounded),
                label: Text(_uploadingCover ? '上传中...' : '从本地选图'),
              ),
            ],
          ),
          if (_coverCandidates.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              '已按清晰度从高到低排序并默认选中最清晰封面（可点选切换）',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 154,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _coverCandidates.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final cand = _coverCandidates[idx];
                  final selected = _coverCtrl.text.trim() == cand.coverUrl.trim();
                  final res = _coverResolutions[cand.coverUrl];
                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _coverCtrl.text = cand.coverUrl;
                        if (_authorCtrl.text.trim().isEmpty &&
                            cand.author.isNotEmpty) {
                          _authorCtrl.text = cand.author;
                        }
                        if (_introCtrl.text.trim().isEmpty &&
                            cand.intro.isNotEmpty) {
                          _introCtrl.text = cand.intro;
                        }
                      });
                    },
                    child: Container(
                      width: 88,
                      padding: const EdgeInsets.all(4),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected ? cs.primary : cs.outlineVariant,
                          width: selected ? 2 : 1,
                        ),
                      ),
                      child: Column(
                        children: [
                          Expanded(
                            child: BookCover(
                              imageUrl:
                                  widget.appState.resolveCover(cand.coverUrl),
                              title: cand.name,
                              author: cand.author,
                              width: 78,
                              height: 104,
                              borderRadius: 8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            res != null
                                ? res.label
                                : (cand.originName.isEmpty
                                    ? cand.name
                                    : cand.originName),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: res != null
                                  ? FontWeight.w600
                                  : FontWeight.normal,
                              color: selected
                                  ? cs.primary
                                  : cs.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
          const SizedBox(height: 14),
          TextField(
            controller: _coverCtrl,
            decoration: const InputDecoration(
              labelText: '封面图片链接',
              border: OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _introCtrl,
            maxLines: 5,
            decoration: const InputDecoration(
              labelText: '书籍简介',
              alignLabelWithHint: true,
              border: OutlineInputBorder(),
            ),
          ),
        ],
      ),
    );
  }
}
