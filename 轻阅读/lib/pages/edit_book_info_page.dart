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
  final bool autoSearchMissingInfo;

  const EditBookInfoPage({
    super.key,
    required this.appState,
    required this.book,
    this.autoSearchMissingInfo = false,
  });

  @override
  State<EditBookInfoPage> createState() => _EditBookInfoPageState();
}

class _EditBookInfoPageState extends State<EditBookInfoPage> {
  late final TextEditingController _nameCtrl;
  late final TextEditingController _authorCtrl;
  late final TextEditingController _coverCtrl;
  late final TextEditingController _introCtrl;
  late final String _originalCoverUrl;

  bool _saving = false;
  bool _searchingCovers = false;
  bool _uploadingCover = false;
  List<BookItem> _coverCandidates = [];
  final Map<String, CoverResolution> _coverResolutions = {};

  @override
  void initState() {
    super.initState();
    _originalCoverUrl = widget.book.coverUrl.trim();
    _nameCtrl = TextEditingController(text: widget.book.name);
    _authorCtrl = TextEditingController(text: widget.book.author);
    _coverCtrl = TextEditingController(text: widget.book.coverUrl);
    _introCtrl = TextEditingController(text: widget.book.intro);

    if (widget.autoSearchMissingInfo && _isMissingMetadata()) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _searchCoversOnline(isAuto: true);
      });
    }
  }

  bool _isMissingMetadata() {
    final cover = _coverCtrl.text.trim();
    final author = _authorCtrl.text.trim();
    final intro = _introCtrl.text.trim();
    final validAuthor =
        author.isNotEmpty && author != '未知' && author != '未知作者';
    return cover.isEmpty || !validAuthor || intro.isEmpty;
  }

  bool _isOriginalCoverCandidate(BookItem cand) {
    return _originalCoverUrl.isNotEmpty &&
        cand.coverUrl.trim() == _originalCoverUrl;
  }

  BookItem? _buildOriginalCoverCandidate() {
    if (_originalCoverUrl.isEmpty) return null;
    return widget.book.copyWith(
      coverUrl: _originalCoverUrl,
      originName: '原封面',
    );
  }

  List<BookItem> _composeCandidates(List<BookItem> onlineFound) {
    final orig = _buildOriginalCoverCandidate();
    return [
      if (orig != null) orig,
      ...onlineFound,
    ];
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _authorCtrl.dispose();
    _coverCtrl.dispose();
    _introCtrl.dispose();
    super.dispose();
  }

  Future<void> _searchCoversOnline({bool isAuto = false}) async {
    final keyword = _nameCtrl.text.trim();
    if (keyword.isEmpty) {
      if (!isAuto) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先填写书名再搜索封面')),
        );
      }
      return;
    }
    final s = widget.appState.server;
    if (!s.isValid) return;

    final sources = widget.appState.sources.where((e) => e.enabled).toList();
    if (sources.isEmpty) {
      if (!isAuto) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('后端暂无可用书源，无法联网搜封面')),
        );
      }
      return;
    }

    final initialCandidates = _composeCandidates(const []);
    setState(() {
      _searchingCovers = true;
      _coverCandidates = initialCandidates;
      _coverResolutions.clear();
    });

    final seenCovers = <String>{
      if (_originalCoverUrl.isNotEmpty) _originalCoverUrl,
    };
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
              _coverCandidates = _composeCandidates(found);
            });
          }
        } catch (_) {}
      }
    }

    await Future.wait(List.generate(5, (_) => worker()));

    // Measure actual pixel resolution of original cover + online candidates,
    // sort online candidates sharpest first while keeping "原封面" pinned first.
    if (mounted && (found.isNotEmpty || _originalCoverUrl.isNotEmpty)) {
      final probeUrls = <String>[
        if (_originalCoverUrl.isNotEmpty) _originalCoverUrl,
        ...found.take(16).map((c) => c.coverUrl),
      ];
      await Future.wait(
        probeUrls.map((rawUrl) async {
          final resolved = widget.appState.resolveCover(rawUrl);
          final res =
              await CoverCacheService.instance.probeCoverResolution(resolved);
          if (res != null && mounted) {
            _coverResolutions[rawUrl] = res;
          }
        }),
      );
      found.sort((a, b) {
        final sa = _coverResolutions[a.coverUrl]?.score ?? 0;
        final sb = _coverResolutions[b.coverUrl]?.score ?? 0;
        return sb.compareTo(sa);
      });
      if (mounted) {
        final hadCoverBefore = _coverCtrl.text.trim().isNotEmpty;
        final best = found.isNotEmpty ? found.first : null;
        final bestRes = best != null ? _coverResolutions[best.coverUrl] : null;
        final bestAuthor = found
            .map((e) => e.author.trim())
            .firstWhere((e) => e.isNotEmpty, orElse: () => '');
        final bestIntro = found
            .map((e) => e.intro.trim())
            .firstWhere((e) => e.isNotEmpty, orElse: () => '');

        setState(() {
          _coverCandidates = _composeCandidates(found);
          // Only auto-apply an online cover when the book didn't already have one.
          // If it already had a cover, preserve it and let the user pick from candidates.
          if (!hadCoverBefore && best != null) {
            _coverCtrl.text = best.coverUrl;
          }
          final curAuthor = _authorCtrl.text.trim();
          if ((curAuthor.isEmpty || curAuthor == '未知' || curAuthor == '未知作者') &&
              bestAuthor.isNotEmpty) {
            _authorCtrl.text = bestAuthor;
          }
          if (_introCtrl.text.trim().isEmpty && bestIntro.isNotEmpty) {
            _introCtrl.text = bestIntro;
          }
        });

        if (found.isNotEmpty) {
          final tip = hadCoverBefore
              ? '已匹配 ${found.length} 个候选封面，保留原封面（可在下方点选切换）'
              : (bestRes != null
                  ? '已默认选用最清晰封面（${bestRes.label}，共 ${found.length} 个候选按清晰度排序）'
                  : '已自动匹配 ${found.length} 个候选封面并默认填入最佳项');
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tip)),
          );
        }
      }
    }

    if (mounted) {
      setState(() => _searchingCovers = false);
      if (found.isEmpty && !isAuto) {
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
                onPressed: _searchingCovers ? null : () => _searchCoversOnline(),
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
              if (_originalCoverUrl.isNotEmpty &&
                  _coverCtrl.text.trim() != _originalCoverUrl)
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() => _coverCtrl.text = _originalCoverUrl);
                  },
                  icon: const Icon(Icons.restore_rounded),
                  label: const Text('恢复原封面'),
                ),
            ],
          ),
          if (_coverCandidates.isNotEmpty) ...[
            const SizedBox(height: 14),
            Text(
              _originalCoverUrl.isNotEmpty
                  ? '已保留「原封面」在首位，其余候选按清晰度从高到低排序（可点选切换）'
                  : '已按清晰度从高到低排序并默认选中最清晰封面（可点选切换）',
              style: Theme.of(context)
                  .textTheme
                  .labelMedium
                  ?.copyWith(color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 8),
            SizedBox(
              height: 158,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: _coverCandidates.length,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, idx) {
                  final cand = _coverCandidates[idx];
                  final isOriginal = _isOriginalCoverCandidate(cand);
                  final selected =
                      _coverCtrl.text.trim() == cand.coverUrl.trim();
                  final res = _coverResolutions[cand.coverUrl];
                  final label = isOriginal
                      ? (res != null ? '原封面 · ${res.label}' : '原封面')
                      : (res != null
                          ? res.label
                          : (cand.originName.isEmpty
                              ? cand.name
                              : cand.originName));

                  return InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      setState(() {
                        _coverCtrl.text = cand.coverUrl;
                        if (!isOriginal) {
                          if (_authorCtrl.text.trim().isEmpty &&
                              cand.author.isNotEmpty) {
                            _authorCtrl.text = cand.author;
                          }
                          if (_introCtrl.text.trim().isEmpty &&
                              cand.intro.isNotEmpty) {
                            _introCtrl.text = cand.intro;
                          }
                        }
                      });
                    },
                    child: Container(
                      width: 92,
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
                              width: 82,
                              height: 108,
                              borderRadius: 8,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              fontWeight: (isOriginal || res != null)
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
