import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class CoverResolution {
  final int width;
  final int height;
  final int bytes;

  const CoverResolution({
    required this.width,
    required this.height,
    this.bytes = 0,
  });

  int get pixels => width * height;

  double get score {
    if (width < 60 || height < 80) return 0;
    final ratio = width / height;
    // Standard portrait book covers are roughly 0.52 ~ 0.85 (e.g. 2:3 or 3:4).
    final ratioFactor = (ratio >= 0.50 && ratio <= 0.88)
        ? 1.35
        : (ratio > 1.25 ? 0.35 : 0.9);
    return pixels * ratioFactor;
  }

  String get label => '${width}×$height';
}

class CoverPickResult {
  final String rawUrl;
  final String resolvedUrl;
  final CoverResolution resolution;

  const CoverPickResult({
    required this.rawUrl,
    required this.resolvedUrl,
    required this.resolution,
  });
}

class CoverCacheService {
  CoverCacheService._();

  static final CoverCacheService instance = CoverCacheService._();

  static const Map<String, String> _imageHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
            '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36',
    'Accept': 'image/avif,image/webp,image/apng,image/*,*/*;q=0.8',
  };

  Directory? _cacheDir;
  final Set<String> _existingFiles = {};
  final Map<String, Future<File?>> _inFlight = {};
  final Map<String, CoverResolution?> _resolutionCache = {};
  final Map<String, Future<CoverResolution?>> _resolutionInFlight = {};
  bool _initialized = false;

  /// Automatically upgrades known novel/book thumbnail URLs to official HD sizes.
  static String upgradeToHdUrl(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return trimmed;
    var out = trimmed;

    // 1. Qidian / Yuewen covers: .../90 or /150 or /180 -> /600
    final qidianRe = RegExp(
      r'^(https?://(?:bookcover\.yuewen\.com|qidian\.qpic\.cn)/qdbimg/[^?#]+/)(?:90|120|150|180)(?:\.jpg|\.jpeg|\.webp)?$',
      caseSensitive: false,
    );
    final qm = qidianRe.firstMatch(out);
    if (qm != null) {
      return '${qm.group(1)}600';
    }

    // 2. Douban book covers: /view/subject/s/ or /m/ -> /l/
    if (out.contains('doubanio.com/view/subject/')) {
      out = out.replaceFirst(
        RegExp(r'/view/subject/(?:s|m)/'),
        '/view/subject/l/',
      );
    }

    // 3. WeRead covers: /s_ or /t6_ -> /t7_
    if (out.contains('wfqqreader') && out.contains('myqcloud.com')) {
      out = out.replaceFirst(RegExp(r'/(?:s|t6)_'), '/t7_');
    }

    // 4. Strip small OSS/COS resize query parameters when width < 400
    final smallOssResize = RegExp(
      r'([?&])x-oss-process=image/resize,[^&]*w_(\d+)[^&]*',
      caseSensitive: false,
    );
    final om = smallOssResize.firstMatch(out);
    if (om != null) {
      final w = int.tryParse(om.group(2) ?? '') ?? 999;
      if (w < 400) {
        out = out.replaceFirst(smallOssResize, '');
        out = out.replaceAll(RegExp(r'[?&]$'), '');
      }
    }

    return out;
  }

  String _urlKey(String url) {
    var hash1 = 0x811c9dc5;
    var hash2 = 0x01000193;
    for (final unit in utf8.encode(url)) {
      hash1 = ((hash1 ^ unit) * 0x01000193) & 0xFFFFFFFF;
      hash2 = ((hash2 * 31) + unit) & 0xFFFFFFFF;
    }
    return '${hash1.toRadixString(16).padLeft(8, '0')}_${hash2.toRadixString(16).padLeft(8, '0')}.img';
  }

  Future<void> init() async {
    if (_initialized) return;
    try {
      final base = await getApplicationDocumentsDirectory();
      final dir = Directory('${base.path}/cover_cache');
      if (!await dir.exists()) {
        await dir.create(recursive: true);
      }
      _cacheDir = dir;
      await for (final entity in dir.list()) {
        if (entity is File) {
          final name = entity.uri.pathSegments.last;
          if (name.endsWith('.img')) {
            _existingFiles.add(name);
          }
        }
      }
    } catch (_) {}
    _initialized = true;
  }

  /// Synchronous lookup so cached covers paint on the very first frame
  /// with zero placeholder flicker and zero network requests.
  File? getCachedFileSync(String url) {
    final trimmed = url.trim();
    if (trimmed.isEmpty || _cacheDir == null) return null;
    final hd = upgradeToHdUrl(trimmed);
    for (final candidate in hd == trimmed ? [trimmed] : [hd, trimmed]) {
      final key = _urlKey(candidate);
      if (_existingFiles.contains(key)) {
        return File('${_cacheDir!.path}/$key');
      }
    }
    return null;
  }

  /// Returns cached cover file from disk, or downloads and persists the sharpest variant.
  Future<File?> getOrFetch(String url) async {
    final trimmed = url.trim();
    if (trimmed.isEmpty) return null;
    if (!_initialized) {
      await init();
    }
    final existing = getCachedFileSync(trimmed);
    if (existing != null && await existing.exists()) {
      return existing;
    }
    final inFlight = _inFlight[trimmed];
    if (inFlight != null) return inFlight;

    final future = _downloadBestAndSave(trimmed);
    _inFlight[trimmed] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(trimmed);
    }
  }

  Future<File?> _downloadBestAndSave(String originalUrl) async {
    if (_cacheDir == null) return null;
    final hdUrl = upgradeToHdUrl(originalUrl);
    if (hdUrl != originalUrl) {
      final hdFile = await _downloadSingle(hdUrl, cacheKeyUrl: hdUrl);
      if (hdFile != null) return hdFile;
    }
    return _downloadSingle(originalUrl, cacheKeyUrl: originalUrl);
  }

  Future<File?> _downloadSingle(
    String url, {
    required String cacheKeyUrl,
  }) async {
    if (_cacheDir == null) return null;
    try {
      final res = await http
          .get(Uri.parse(url), headers: _imageHeaders)
          .timeout(const Duration(seconds: 12));
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          res.bodyBytes.length < 128) {
        return null;
      }
      final ct = (res.headers['content-type'] ?? '').toLowerCase();
      if (ct.contains('text/html') || ct.contains('application/json')) {
        return null;
      }
      final key = _urlKey(cacheKeyUrl);
      final file = File('${_cacheDir!.path}/$key');
      final tmp = File('${_cacheDir!.path}/$key.tmp');
      await tmp.writeAsBytes(res.bodyBytes, flush: true);
      await tmp.rename(file.path);
      _existingFiles.add(key);
      return file;
    } catch (_) {
      return null;
    }
  }

  /// Measures the real natural pixel dimensions of a cover URL (cached in memory).
  Future<CoverResolution?> probeCoverResolution(String resolvedUrl) async {
    final trimmed = resolvedUrl.trim();
    if (trimmed.isEmpty) return null;
    if (_resolutionCache.containsKey(trimmed)) {
      return _resolutionCache[trimmed];
    }
    final inFlight = _resolutionInFlight[trimmed];
    if (inFlight != null) return inFlight;

    final future = _doProbeResolution(trimmed);
    _resolutionInFlight[trimmed] = future;
    try {
      final res = await future;
      _resolutionCache[trimmed] = res;
      return res;
    } finally {
      _resolutionInFlight.remove(trimmed);
    }
  }

  Future<CoverResolution?> _doProbeResolution(String resolvedUrl) async {
    try {
      final file = await getOrFetch(resolvedUrl).timeout(
        const Duration(seconds: 6),
        onTimeout: () => null,
      );
      if (file == null || !await file.exists()) return null;
      final bytes = await file.readAsBytes();
      if (bytes.length < 128) return null;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      final w = frame.image.width;
      final h = frame.image.height;
      frame.image.dispose();
      codec.dispose();
      if (w <= 0 || h <= 0) return null;
      return CoverResolution(width: w, height: h, bytes: bytes.length);
    } catch (_) {
      return null;
    }
  }

  /// Probes a list of candidate raw cover URLs concurrently and returns the sharpest one.
  Future<CoverPickResult?> pickClearestCover(
    Iterable<String> rawUrls, {
    required String Function(String raw) resolveUrl,
    int maxCandidates = 10,
  }) async {
    final seen = <String>{};
    final candidates = <String>[];
    for (final raw in rawUrls) {
      final t = raw.trim();
      if (t.isEmpty) continue;
      final upgraded = upgradeToHdUrl(t);
      if (seen.add(upgraded)) {
        candidates.add(upgraded);
        if (candidates.length >= maxCandidates) break;
      }
    }
    if (candidates.isEmpty) return null;

    final results = await Future.wait(
      candidates.map((raw) async {
        final resolved = resolveUrl(raw);
        final res = await probeCoverResolution(resolved);
        if (res == null || res.score <= 0) return null;
        return CoverPickResult(
          rawUrl: raw,
          resolvedUrl: resolved,
          resolution: res,
        );
      }),
    );

    CoverPickResult? best;
    for (final item in results) {
      if (item == null) continue;
      if (best == null || item.resolution.score > best.resolution.score) {
        best = item;
      }
    }
    return best;
  }

  Future<void> removeCachedUrl(String url) async {
    final trimmed = url.trim();
    final dir = _cacheDir;
    if (trimmed.isEmpty || dir == null) return;
    final hd = upgradeToHdUrl(trimmed);
    for (final candidate in hd == trimmed ? [trimmed] : [hd, trimmed]) {
      final key = _urlKey(candidate);
      _existingFiles.remove(key);
      _resolutionCache.remove(candidate);
      try {
        final file = File('${dir.path}/$key');
        if (await file.exists()) {
          await file.delete();
        }
      } catch (_) {}
    }
  }

  Future<void> clearAll() async {
    _existingFiles.clear();
    _resolutionCache.clear();
    if (_cacheDir != null && await _cacheDir!.exists()) {
      try {
        await _cacheDir!.delete(recursive: true);
        await _cacheDir!.create(recursive: true);
      } catch (_) {}
    }
  }
}
