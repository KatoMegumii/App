import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

class CoverCacheService {
  CoverCacheService._();

  static final CoverCacheService instance = CoverCacheService._();

  Directory? _cacheDir;
  final Set<String> _existingFiles = {};
  final Map<String, Future<File?>> _inFlight = {};
  bool _initialized = false;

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
    final key = _urlKey(trimmed);
    if (_existingFiles.contains(key)) {
      return File('${_cacheDir!.path}/$key');
    }
    return null;
  }

  /// Returns cached cover file from disk, or downloads and persists it once.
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

    final future = _downloadAndSave(trimmed);
    _inFlight[trimmed] = future;
    try {
      return await future;
    } finally {
      _inFlight.remove(trimmed);
    }
  }

  Future<File?> _downloadAndSave(String url) async {
    if (_cacheDir == null) return null;
    try {
      final res = await http
          .get(Uri.parse(url))
          .timeout(const Duration(seconds: 15));
      if (res.statusCode < 200 ||
          res.statusCode >= 300 ||
          res.bodyBytes.isEmpty) {
        return null;
      }
      final key = _urlKey(url);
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

  Future<void> removeCachedUrl(String url) async {
    final trimmed = url.trim();
    final dir = _cacheDir;
    if (trimmed.isEmpty || dir == null) return;
    final key = _urlKey(trimmed);
    _existingFiles.remove(key);
    try {
      final file = File('${dir.path}/$key');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<void> clearAll() async {
    _existingFiles.clear();
    if (_cacheDir != null && await _cacheDir!.exists()) {
      try {
        await _cacheDir!.delete(recursive: true);
        await _cacheDir!.create(recursive: true);
      } catch (_) {}
    }
  }
}
