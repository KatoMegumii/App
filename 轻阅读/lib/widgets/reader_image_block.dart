import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../state/app_state.dart';

class ReaderImageBlock extends StatefulWidget {
  final AppState appState;
  final String bookUrl;
  final String rawSrc;
  final double? maxHeight;
  final bool isDarkTheme;
  final bool edgeToEdge;
  final VoidCallback? onTapFallback;
  final VoidCallback? onImageTapped;

  const ReaderImageBlock({
    super.key,
    required this.appState,
    required this.bookUrl,
    required this.rawSrc,
    this.maxHeight,
    this.isDarkTheme = false,
    this.edgeToEdge = false,
    this.onTapFallback,
    this.onImageTapped,
  });

  @override
  State<ReaderImageBlock> createState() => _ReaderImageBlockState();
}

class _ReaderImageBlockState extends State<ReaderImageBlock> {
  File? _file;
  bool _loading = true;
  bool _failed = false;
  String _resolvedUrl = '';
  Map<String, String> _headers = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant ReaderImageBlock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.rawSrc != widget.rawSrc ||
        oldWidget.bookUrl != widget.bookUrl) {
      _load();
    }
  }

  Future<void> _load() async {
    final baseUrl = widget.appState.server.baseUrl;
    final parsed = widget.appState.api.resolveContentImage(
      baseUrl,
      widget.rawSrc,
    );
    _resolvedUrl = parsed.url;
    _headers = parsed.headers;

    if (!mounted) return;
    setState(() {
      _loading = true;
      _failed = false;
    });

    if (_resolvedUrl.isEmpty ||
        (!_resolvedUrl.startsWith('http://') &&
            !_resolvedUrl.startsWith('https://'))) {
      if (mounted) {
        setState(() {
          _loading = false;
          _failed = true;
        });
      }
      return;
    }

    final file = await widget.appState.offlineCache.getOrFetchBookImage(
      bookUrl: widget.bookUrl,
      imageUrl: _resolvedUrl,
      headers: _headers.isEmpty ? null : _headers,
    );

    if (!mounted) return;
    setState(() {
      _file = file;
      _loading = false;
      _failed = file == null;
    });
  }

  void _openFullscreen() {
    if (_file == null) return;
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => FullscreenImageViewerPage(
          imageFile: _file!,
          sourceUrl: _resolvedUrl,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;

    if (_loading) {
      return SizedBox(
        height: widget.maxHeight != null
            ? widget.maxHeight!.clamp(120.0, 260.0)
            : 220,
        child: Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: cs.onSurfaceVariant.withValues(alpha: 0.6),
            ),
          ),
        ),
      );
    }

    if (_failed || _file == null) {
      return Container(
        height: widget.maxHeight != null
            ? widget.maxHeight!.clamp(96.0, 160.0)
            : 120,
        margin: widget.edgeToEdge
            ? const EdgeInsets.symmetric(horizontal: 12, vertical: 6)
            : EdgeInsets.zero,
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: cs.surfaceContainerHighest.withValues(alpha: 0.35),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: cs.outlineVariant.withValues(alpha: 0.45),
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              Icons.broken_image_outlined,
              size: 26,
              color: cs.onSurfaceVariant,
            ),
            const SizedBox(height: 6),
            Text(
              '图片加载失败',
              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
            ),
            const SizedBox(height: 4),
            TextButton(
              style: TextButton.styleFrom(
                visualDensity: VisualDensity.compact,
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              ),
              onPressed: _load,
              child: const Text('点击重试', style: TextStyle(fontSize: 12)),
            ),
          ],
        ),
      );
    }

    Widget img = Image.file(
      _file!,
      fit: widget.maxHeight != null ? BoxFit.contain : BoxFit.fitWidth,
      width: widget.edgeToEdge ? double.infinity : null,
      gaplessPlayback: true,
      errorBuilder: (_, __, ___) => Center(
        child: Icon(Icons.broken_image_outlined, color: cs.onSurfaceVariant),
      ),
    );

    // 夜间阅读主题下对亮白插图做轻微柔和压暗，避免刺眼
    if (widget.isDarkTheme) {
      img = ColorFiltered(
        colorFilter: const ColorFilter.mode(
          Color(0x24000000),
          BlendMode.darken,
        ),
        child: img,
      );
    }

    if (!widget.edgeToEdge) {
      img = ClipRRect(
        borderRadius: BorderRadius.circular(8),
        child: img,
      );
    }

    final wrapped = widget.maxHeight != null
        ? SizedBox(
            height: widget.maxHeight,
            width: double.infinity,
            child: Center(child: img),
          )
        : img;

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: (_) {
        if (!widget.edgeToEdge) {
          widget.onImageTapped?.call();
        }
      },
      onTap: widget.edgeToEdge
          ? widget.onTapFallback
          : () {
              widget.onImageTapped?.call();
              _openFullscreen();
            },
      onDoubleTap: () {
        widget.onImageTapped?.call();
        _openFullscreen();
      },
      onLongPress: () {
        widget.onImageTapped?.call();
        _openFullscreen();
      },
      child: Stack(
        alignment: Alignment.center,
        children: [
          wrapped,
          if (!widget.edgeToEdge)
            Positioned(
              right: 6,
              bottom: 6,
              child: IgnorePointer(
                child: Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Colors.black.withValues(alpha: 0.42),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(
                    Icons.zoom_in_rounded,
                    size: 14,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class FullscreenImageViewerPage extends StatefulWidget {
  final File imageFile;
  final String sourceUrl;

  const FullscreenImageViewerPage({
    super.key,
    required this.imageFile,
    required this.sourceUrl,
  });

  @override
  State<FullscreenImageViewerPage> createState() =>
      _FullscreenImageViewerPageState();
}

class _FullscreenImageViewerPageState extends State<FullscreenImageViewerPage> {
  final TransformationController _transformCtrl = TransformationController();
  bool _saving = false;

  @override
  void dispose() {
    _transformCtrl.dispose();
    super.dispose();
  }

  void _toggleDoubleTapZoom(TapDownDetails details) {
    final currentScale = _transformCtrl.value.getMaxScaleOnAxis();
    if (currentScale > 1.2) {
      _transformCtrl.value = Matrix4.identity();
    } else {
      final pos = details.localPosition;
      const scale = 2.6;
      _transformCtrl.value = Matrix4.identity()
        ..setEntry(0, 0, scale)
        ..setEntry(1, 1, scale)
        ..setEntry(0, 3, -pos.dx * (scale - 1))
        ..setEntry(1, 3, -pos.dy * (scale - 1));
    }
  }

  Future<void> _saveImage() async {
    if (_saving) return;
    setState(() => _saving = true);
    try {
      final bytes = await widget.imageFile.readAsBytes();
      var ext = 'jpg';
      if (bytes.length >= 4 && bytes[0] == 0x89 && bytes[1] == 0x50) {
        ext = 'png';
      } else if (bytes.length >= 4 && bytes[0] == 0x47 && bytes[1] == 0x49) {
        ext = 'gif';
      } else if (bytes.length >= 12 && bytes[8] == 0x57 && bytes[9] == 0x45) {
        ext = 'webp';
      }
      final fileName =
          'qingread_img_${DateTime.now().millisecondsSinceEpoch}.$ext';
      final savedPath = await FilePicker.platform.saveFile(
        dialogTitle: '保存插图',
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
          SnackBar(content: Text('已保存图片：$fileName')),
        );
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
    TapDownDetails? doubleTapDetails;
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black.withValues(alpha: 0.72),
        foregroundColor: Colors.white,
        title: const Text('插图预览', style: TextStyle(fontSize: 16)),
        actions: [
          IconButton(
            tooltip: '保存图片',
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.white,
                    ),
                  )
                : const Icon(Icons.download_rounded),
            onPressed: _saving ? null : _saveImage,
          ),
        ],
      ),
      body: GestureDetector(
        onDoubleTapDown: (d) => doubleTapDetails = d,
        onDoubleTap: () {
          if (doubleTapDetails != null) {
            _toggleDoubleTapZoom(doubleTapDetails!);
          }
        },
        child: InteractiveViewer(
          transformationController: _transformCtrl,
          minScale: 0.8,
          maxScale: 5.0,
          child: Center(
            child: Image.file(
              widget.imageFile,
              fit: BoxFit.contain,
            ),
          ),
        ),
      ),
    );
  }
}
