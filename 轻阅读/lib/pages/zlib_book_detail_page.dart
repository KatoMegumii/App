import 'dart:async';
import 'package:flutter/material.dart';
import '../models/zlib_models.dart';
import '../state/app_state.dart';
import '../theme/studio_theme.dart';
import '../widgets/book_cover.dart';
import '../widgets/zlib_sheets.dart';
import 'reader_page.dart';

class ZlibBookDetailPage extends StatefulWidget {
  final AppState appState;
  final ZlibBook book;
  final ValueChanged<String>? onSearchKeyword;

  const ZlibBookDetailPage({
    super.key,
    required this.appState,
    required this.book,
    this.onSearchKeyword,
  });

  @override
  State<ZlibBookDetailPage> createState() => _ZlibBookDetailPageState();
}

class _ZlibBookDetailPageState extends State<ZlibBookDetailPage> {
  late ZlibBook _book;
  bool _loadingDetail = true;
  bool _loadingSimilar = true;
  List<ZlibBook> _similar = [];
  bool _descriptionExpanded = false;
  bool _favorited = false;
  bool _togglingFavorite = false;

  @override
  void initState() {
    super.initState();
    _book = widget.book;
    _favorited = widget.appState.zlib.isBookFavoritedCached(_book.id);
    _loadAll();
  }

  Future<void> _loadAll() async {
    final zlib = widget.appState.zlib;
    unawaited(_loadDetail());
    unawaited(_loadSimilar());
    if (zlib.isLoggedIn) {
      final saved = await zlib.checkBookFavorited(_book.id);
      if (mounted) setState(() => _favorited = saved);
    }
  }

  Future<void> _loadDetail() async {
    final zlib = widget.appState.zlib;
    try {
      final full = await zlib.runWithMirrorFailover(
        (host) => zlib.api.bookDetail(
          host: host,
          id: _book.id,
          hash: _book.hash,
          session: zlib.currentSession,
          customHosts: zlib.customHostSet,
        ),
      );
      if (!mounted) return;
      setState(() {
        _book = full;
        _loadingDetail = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingDetail = false);
    }
  }

  Future<void> _loadSimilar() async {
    final zlib = widget.appState.zlib;
    try {
      final list = await zlib.runWithMirrorFailover(
        (host) => zlib.api.similarBooks(
          host: host,
          id: _book.id,
          hash: _book.hash,
          session: zlib.currentSession,
          customHosts: zlib.customHostSet,
        ),
        maxFailovers: 1,
      );
      if (!mounted) return;
      setState(() {
        _similar = list;
        _loadingSimilar = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loadingSimilar = false);
    }
  }

  Future<void> _toggleFavorite() async {
    if (_togglingFavorite) return;
    final zlib = widget.appState.zlib;
    if (!zlib.isLoggedIn) {
      await showZlibAccountSheet(context, widget.appState);
      return;
    }
    setState(() => _togglingFavorite = true);
    try {
      final next = await zlib.toggleBookFavorite(_book.id);
      if (!mounted) return;
      setState(() => _favorited = next);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(next ? '已添加到 Z-Library 云端收藏' : '已取消云端收藏'),
          duration: const Duration(milliseconds: 1200),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('收藏操作失败：$e')),
        );
      }
    } finally {
      if (mounted) setState(() => _togglingFavorite = false);
    }
  }

  Future<void> _startDownload({
    ZlibBookFormat? format,
    ZlibDownloadDestination? destination,
  }) async {
    final zlib = widget.appState.zlib;
    if (!zlib.isLoggedIn) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先登录 Z-Library 账号后再下载')),
      );
      await showZlibAccountSheet(context, widget.appState);
      if (!zlib.isLoggedIn || !mounted) return;
    }

    try {
      final result = await zlib.startDownload(
        book: _book,
        formatOverride: format,
        destinationOverride: destination,
        addToShelf: true,
      );
      if (!mounted) return;
      if (result.status == ZlibDownloadStatus.completed) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(result.phaseText),
            action: (result.nasPath != null && result.nasPath!.isNotEmpty)
                ? SnackBarAction(
                    label: '立即阅读',
                    onPressed: () => _openNasBook(result.nasPath!),
                  )
                : null,
          ),
        );
      }
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('下载失败：$e')),
      );
    }
  }

  Future<void> _openNasBook(String nasPath) async {
    try {
      final book = await widget.appState.openNasWarehouseItem(
        nasPath,
        addToShelf: true,
      );
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => ReaderPage(appState: widget.appState, book: book),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('打开阅读失败：$e')),
        );
      }
    }
  }

  Future<void> _showFormatsSheet() async {
    final zlib = widget.appState.zlib;
    if (!zlib.isLoggedIn) {
      await showZlibAccountSheet(context, widget.appState);
      if (!zlib.isLoggedIn || !mounted) return;
    }

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _FormatsPickerSheet(
        appState: widget.appState,
        book: _book,
        onPickFormat: (fmt, dest) {
          Navigator.pop(ctx);
          _startDownload(format: fmt, destination: dest);
        },
      ),
    );
  }

  void _triggerKeywordSearch(String keyword) {
    final q = keyword.trim();
    if (q.isEmpty) return;
    if (widget.onSearchKeyword != null) {
      Navigator.pop(context);
      widget.onSearchKeyword!(q);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final zlib = widget.appState.zlib;

    return AnimatedBuilder(
      animation: zlib,
      builder: (context, _) {
        final activeTask = zlib.latestTaskForBookId(_book.id);
        final isNasFriendly = _book.isNasReadableFormat && widget.appState.isLoggedIn;

        return Scaffold(
          appBar: AppBar(
            title: const Text('图书详情'),
            actions: [
              IconButton(
                tooltip: _favorited ? '取消云端收藏' : '加入云端收藏',
                onPressed: _togglingFavorite ? null : _toggleFavorite,
                icon: Icon(
                  _favorited
                      ? Icons.favorite_rounded
                      : Icons.favorite_border_rounded,
                  color: _favorited ? p.danger : null,
                ),
              ),
              IconButton(
                tooltip: '下载管理',
                onPressed: () => showZlibDownloadsSheet(context, widget.appState),
                icon: Badge(
                  isLabelVisible: zlib.activeDownloadCount > 0,
                  label: Text('${zlib.activeDownloadCount}'),
                  child: const Icon(Icons.download_for_offline_outlined),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 36),
            children: [
              // Header with 2:3 cover + metadata
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  BookCover(
                    imageUrl: _book.coverUrl,
                    title: _book.title,
                    author: _book.authors,
                    width: 108,
                    height: 156,
                    borderRadius: 11,
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectableText(
                          _book.title,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: p.ink,
                            height: 1.28,
                          ),
                        ),
                        if (_book.subtitle.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          SelectableText(
                            _book.subtitle,
                            style: TextStyle(
                              fontSize: 13,
                              color: p.ink2,
                              height: 1.3,
                            ),
                          ),
                        ],
                        if (_book.authors.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          InkWell(
                            onTap: widget.onSearchKeyword != null
                                ? () => _triggerKeywordSearch(_book.authors)
                                : null,
                            borderRadius: BorderRadius.circular(6),
                            child: Text(
                              _book.authors,
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: widget.onSearchKeyword != null
                                    ? p.accent
                                    : p.ink2,
                              ),
                            ),
                          ),
                        ],
                        const SizedBox(height: 10),
                        Wrap(
                          spacing: 6,
                          runSpacing: 6,
                          children: [
                            if (_book.interestScore != null ||
                                _book.qualityScore != null)
                              _DualRatingBadge(
                                interest: _book.interestScore,
                                quality: _book.qualityScore,
                              ),
                            if (_book.validYear.isNotEmpty)
                              _MetaPill(label: _book.validYear),
                            if (_book.displayLanguage.isNotEmpty)
                              _MetaPill(label: _book.displayLanguage),
                            if (_book.extension.isNotEmpty)
                              _MetaPill(
                                label: _book.extension.toUpperCase(),
                                highlight: _book.isNasReadableFormat,
                              ),
                            if (_book.displaySize.isNotEmpty)
                              _MetaPill(label: _book.displaySize),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),

              // Live download status card if applicable
              if (activeTask != null) ...[
                _DetailDownloadStatusCard(
                  task: activeTask,
                  onCancel: () => zlib.cancelDownload(activeTask.taskId),
                  onOpenReader: activeTask.nasPath != null &&
                          activeTask.nasPath!.isNotEmpty
                      ? () => _openNasBook(activeTask.nasPath!)
                      : null,
                  onReExport: activeTask.localSavedPath != null
                      ? () => zlib.reExportLocalFile(activeTask)
                      : null,
                ),
                const SizedBox(height: 14),
              ],

              // Primary download actions
              if (!_book.downloadable)
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.danger.withValues(alpha: 0.1),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.danger.withValues(alpha: 0.3)),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.copyright_rounded, color: p.danger, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          '该图书因版权受限暂不可下载，可点击下方「其他版本」或搜索同名版本试试。',
                          style: TextStyle(fontSize: 13, color: p.danger),
                        ),
                      ),
                    ],
                  ),
                )
              else
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: _showFormatsSheet,
                          icon: const Icon(Icons.layers_outlined, size: 18),
                          label: const Text('其他格式'),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: FilledButton.icon(
                            onPressed: activeTask?.isActive == true
                                ? null
                                : () => _startDownload(
                                      destination: isNasFriendly
                                          ? ZlibDownloadDestination.nasLibrary
                                          : ZlibDownloadDestination.localDevice,
                                    ),
                            icon: Icon(
                              isNasFriendly
                                  ? Icons.cloud_download_rounded
                                  : Icons.download_rounded,
                              size: 19,
                            ),
                            label: Text(
                              isNasFriendly
                                  ? '下载并存入 NAS 书架'
                                  : '下载到本地 (${_book.extension.isEmpty ? '文件' : _book.extension.toUpperCase()})',
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (isNasFriendly) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '将自动下载并上传至 NAS「${zlib.nasTargetFolder}」目录，加入书架即可开读',
                              style: TextStyle(fontSize: 11.5, color: p.ink3),
                            ),
                          ),
                          TextButton(
                            onPressed: activeTask?.isActive == true
                                ? null
                                : () => _startDownload(
                                      destination:
                                          ZlibDownloadDestination.localDevice,
                                    ),
                            child: const Text(
                              '仅存本机',
                              style: TextStyle(fontSize: 12),
                            ),
                          ),
                        ],
                      ),
                    ] else if (_book.extension.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(
                        '轻阅读 NAS 直读支持 EPUB / TXT / CBZ / ZIP，可点「其他格式」寻找 EPUB 版本，或直接下载到本地阅读。',
                        style: TextStyle(fontSize: 11.5, color: p.ink3),
                      ),
                    ],
                  ],
                ),

              // Description
              if (_loadingDetail && _book.description.isEmpty) ...[
                const SizedBox(height: 20),
                const Center(
                  child: SizedBox(
                    width: 20,
                    height: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                ),
              ] else if (_book.description.isNotEmpty) ...[
                const SizedBox(height: 20),
                Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: p.surface,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: p.border),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '内容简介',
                        style: TextStyle(
                          fontSize: 13.5,
                          fontWeight: FontWeight.w700,
                          color: p.ink,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        _book.description,
                        maxLines: _descriptionExpanded ? null : 6,
                        overflow: _descriptionExpanded
                            ? TextOverflow.visible
                            : TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13.5,
                          height: 1.6,
                          color: p.ink2,
                        ),
                      ),
                      if (_book.description.length > 180)
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: () => setState(
                              () =>
                                  _descriptionExpanded = !_descriptionExpanded,
                            ),
                            child: Text(_descriptionExpanded ? '收起' : '展开全文'),
                          ),
                        ),
                    ],
                  ),
                ),
              ],

              // Publication Info
              const SizedBox(height: 16),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.border),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '出版信息',
                      style: TextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: p.ink,
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (_book.publisher.isNotEmpty)
                      _InfoRow(
                        label: '出版社',
                        value: _book.publisher,
                        onTap: widget.onSearchKeyword != null
                            ? () => _triggerKeywordSearch(_book.publisher)
                            : null,
                      ),
                    if (_book.displayLanguage.isNotEmpty)
                      _InfoRow(label: '语言', value: _book.displayLanguage),
                    if (_book.edition.isNotEmpty)
                      _InfoRow(label: '版次', value: _book.edition),
                    if (_book.pages != null && _book.pages! > 0)
                      _InfoRow(label: '页数', value: '${_book.pages} 页'),
                    if (_book.isbn13.isNotEmpty)
                      _InfoRow(label: 'ISBN-13', value: _book.isbn13),
                    if (_book.isbn10.isNotEmpty)
                      _InfoRow(label: 'ISBN-10', value: _book.isbn10),
                    if (_book.categories.isNotEmpty)
                      _InfoRow(
                        label: '分类',
                        value: _book.categories.join(' / '),
                      ),
                    _InfoRow(label: 'Z-Lib ID', value: _book.id),
                  ],
                ),
              ),

              // Similar books
              if (!_loadingSimilar && _similar.isNotEmpty) ...[
                const SizedBox(height: 22),
                Text(
                  '相似好书推荐',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: p.ink,
                  ),
                ),
                const SizedBox(height: 10),
                SizedBox(
                  height: 196,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    itemCount: _similar.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 12),
                    itemBuilder: (_, idx) {
                      final sim = _similar[idx];
                      return SizedBox(
                        width: 102,
                        child: InkWell(
                          borderRadius: BorderRadius.circular(10),
                          onTap: () {
                            Navigator.of(context).push(
                              MaterialPageRoute(
                                builder: (_) => ZlibBookDetailPage(
                                  appState: widget.appState,
                                  book: sim,
                                  onSearchKeyword: widget.onSearchKeyword,
                                ),
                              ),
                            );
                          },
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              BookCover(
                                imageUrl: sim.coverUrl,
                                title: sim.title,
                                author: sim.authors,
                                width: 102,
                                height: 146,
                                borderRadius: 9,
                              ),
                              const SizedBox(height: 6),
                              Text(
                                sim.title,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: p.ink,
                                  height: 1.22,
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
            ],
          ),
        );
      },
    );
  }
}

class _DetailDownloadStatusCard extends StatelessWidget {
  final ZlibDownloadTask task;
  final VoidCallback onCancel;
  final VoidCallback? onOpenReader;
  final VoidCallback? onReExport;

  const _DetailDownloadStatusCard({
    required this.task,
    required this.onCancel,
    this.onOpenReader,
    this.onReExport,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(13),
      decoration: BoxDecoration(
        color: p.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: task.status == ZlibDownloadStatus.completed
              ? p.sage
              : (task.error != null ? p.danger : p.accent),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                task.status == ZlibDownloadStatus.completed
                    ? Icons.check_circle_rounded
                    : (task.error != null
                        ? Icons.error_outline_rounded
                        : Icons.downloading_rounded),
                size: 18,
                color: task.status == ZlibDownloadStatus.completed
                    ? p.sage
                    : (task.error != null ? p.danger : p.accent),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  task.error ?? task.phaseText,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: task.error != null ? p.danger : p.ink,
                  ),
                ),
              ),
              if (task.speedLabel.isNotEmpty)
                Text(
                  task.speedLabel,
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                    color: p.accent,
                  ),
                ),
              if (task.isActive)
                TextButton(
                  onPressed: onCancel,
                  child: const Text('取消'),
                )
              else if (task.status == ZlibDownloadStatus.completed &&
                  onOpenReader != null)
                FilledButton.tonal(
                  onPressed: onOpenReader,
                  child: const Text('立即阅读'),
                )
              else if (task.status == ZlibDownloadStatus.completed &&
                  onReExport != null)
                OutlinedButton(
                  onPressed: onReExport,
                  child: const Text('再次另存'),
                ),
            ],
          ),
          if (task.isActive) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: LinearProgressIndicator(
                value: task.progress,
                minHeight: 5,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _FormatsPickerSheet extends StatefulWidget {
  final AppState appState;
  final ZlibBook book;
  final void Function(ZlibBookFormat format, ZlibDownloadDestination dest)
      onPickFormat;

  const _FormatsPickerSheet({
    required this.appState,
    required this.book,
    required this.onPickFormat,
  });

  @override
  State<_FormatsPickerSheet> createState() => _FormatsPickerSheetState();
}

class _FormatsPickerSheetState extends State<_FormatsPickerSheet> {
  bool _loading = true;
  String? _error;
  List<ZlibBookFormat> _formats = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final zlib = widget.appState.zlib;
    final currentFmt = ZlibBookFormat(
      id: widget.book.id,
      hash: widget.book.hash,
      extension: widget.book.extension.isEmpty ? 'file' : widget.book.extension,
      sizeBytes: widget.book.sizeBytes,
      sizeText: widget.book.sizeText,
    );
    try {
      final list = await zlib.runWithMirrorFailover(
        (host) => zlib.api.bookFormats(
          host: host,
          id: widget.book.id,
          hash: widget.book.hash,
          session: zlib.currentSession!,
          customHosts: zlib.customHostSet,
        ),
        maxFailovers: 1,
      );
      final merged = <ZlibBookFormat>[currentFmt];
      for (final f in list) {
        if (f.ref != currentFmt.ref) {
          merged.add(f);
        }
      }
      if (!mounted) return;
      setState(() {
        _formats = merged;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _formats = [currentFmt];
        _error = e.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 14, 18, 24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                '选择下载格式 / 版本',
                style: TextStyle(
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                  color: p.ink,
                ),
              ),
              const Spacer(),
              IconButton(
                icon: const Icon(Icons.close_rounded),
                onPressed: () => Navigator.pop(context),
              ),
            ],
          ),
          if (_loading)
            const Padding(
              padding: EdgeInsets.all(28),
              child: Center(child: CircularProgressIndicator()),
            )
          else ...[
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '获取更多格式失败（已保留当前格式）：$_error',
                        style: TextStyle(fontSize: 12, color: p.danger),
                      ),
                    ),
                    TextButton(onPressed: _load, child: const Text('重试')),
                  ],
                ),
              ),
            ..._formats.asMap().entries.map((entry) {
              final idx = entry.key;
              final fmt = entry.value;
              final canNas =
                  fmt.isNasReadable && widget.appState.isLoggedIn;
              return Container(
                margin: const EdgeInsets.only(bottom: 8),
                decoration: BoxDecoration(
                  color: p.surface,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: idx == 0 ? p.accent : p.border,
                  ),
                ),
                child: ListTile(
                  title: Text(
                    '${fmt.extension.toUpperCase()}${idx == 0 ? '（当前版本）' : ''}',
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  subtitle: Text(
                    [
                      if (fmt.displaySize.isNotEmpty) fmt.displaySize,
                      canNas ? '支持直传 NAS 书架开读' : '保存到本机',
                    ].join(' · '),
                    style: TextStyle(fontSize: 12, color: p.ink2),
                  ),
                  trailing: FilledButton.tonal(
                    onPressed: () => widget.onPickFormat(
                      fmt,
                      canNas
                          ? ZlibDownloadDestination.nasLibrary
                          : ZlibDownloadDestination.localDevice,
                    ),
                    child: Text(canNas ? '存 NAS' : '存本机'),
                  ),
                ),
              );
            }),
          ],
        ],
      ),
    );
  }
}

class _DualRatingBadge extends StatelessWidget {
  final double? interest;
  final double? quality;

  const _DualRatingBadge({this.interest, this.quality});

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    final iText = interest != null ? interest!.toStringAsFixed(1) : '—';
    final qText = quality != null ? quality!.toStringAsFixed(1) : '—';
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: p.surfaceSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: p.border),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.star_rounded, size: 13, color: Color(0xFFD99A1E)),
          const SizedBox(width: 3),
          Text(
            iText,
            style: const TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: Color(0xFFD99A1E),
            ),
          ),
          Text(' / ', style: TextStyle(fontSize: 11, color: p.ink3)),
          Text(
            qText,
            style: TextStyle(
              fontSize: 11.5,
              fontWeight: FontWeight.w700,
              color: p.sage,
            ),
          ),
        ],
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  final String label;
  final bool highlight;

  const _MetaPill({required this.label, this.highlight = false});

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: highlight ? p.sageSoft : p.surfaceSoft,
        borderRadius: BorderRadius.circular(8),
        border: Border.all(
          color: highlight ? p.sage.withValues(alpha: 0.35) : p.border,
        ),
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
          color: highlight ? p.sage : p.ink2,
        ),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  final String label;
  final String value;
  final VoidCallback? onTap;

  const _InfoRow({
    required this.label,
    required this.value,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final p = StudioPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 7),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 68,
            child: Text(
              label,
              style: TextStyle(fontSize: 12.5, color: p.ink3),
            ),
          ),
          Expanded(
            child: onTap != null
                ? InkWell(
                    onTap: onTap,
                    child: Text(
                      value,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                        color: p.accent,
                      ),
                    ),
                  )
                : SelectableText(
                    value,
                    style: TextStyle(fontSize: 12.5, color: p.ink),
                  ),
          ),
        ],
      ),
    );
  }
}
