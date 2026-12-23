import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';

class OfflineCacheService {
  final Map<String, Future<File?>> _imageInFlight = {};

  String _hashKey(String raw) {
    // Simple deterministic hex hash safe for filenames on Android, iOS & Windows.
    var hash1 = 0x811c9dc5;
    var hash2 = 0x01000193;
    for (final unit in utf8.encode(raw)) {
      hash1 = ((hash1 ^ unit) * 0x01000193) & 0xFFFFFFFF;
      hash2 = ((hash2 * 31) + unit) & 0xFFFFFFFF;
    }
    return '${hash1.toRadixString(16).padLeft(8, '0')}_${hash2.toRadixString(16).padLeft(8, '0')}';
  }

  String _bookKey(String bookUrl) => _hashKey(bookUrl);

  Future<Directory> _bookDir(String bookUrl, {bool create = false}) async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/book_cache/${_bookKey(bookUrl)}');
    if (create && !await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<Directory> _bookImagesDir(String bookUrl, {bool create = false}) async {
    final bDir = await _bookDir(bookUrl, create: create);
    final dir = Directory('${bDir.path}/images');
    if (create && !await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> saveChapters(String bookUrl, List<ChapterItem> chapters) async {
    try {
      final dir = await _bookDir(bookUrl, create: true);
      final file = File('${dir.path}/chapters.json');
      final data = chapters
          .map((c) => {
                'title': c.title,
                'url': c.url,
                'index': c.index,
                'isVolume': c.isVolume,
              })
          .toList();
      await file.writeAsString(jsonEncode(data), flush: true);
    } catch (_) {}
  }

  Future<List<ChapterItem>> loadChapters(String bookUrl) async {
    try {
      final dir = await _bookDir(bookUrl);
      final file = File('${dir.path}/chapters.json');
      if (!await file.exists()) return [];
      final decoded = jsonDecode(await file.readAsString()) as List;
      final out = <ChapterItem>[];
      for (var i = 0; i < decoded.length; i++) {
        if (decoded[i] is Map<String, dynamic>) {
          out.add(ChapterItem.fromJson(decoded[i] as Map<String, dynamic>, i));
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveChapterContent(
    String bookUrl,
    int index,
    String text,
  ) async {
    if (text.isEmpty) return;
    try {
      final dir = await _bookDir(bookUrl, create: true);
      final file = File('${dir.path}/ch_$index.txt');
      await file.writeAsString(text, flush: true);
    } catch (_) {}
  }

  Future<String?> loadChapterContent(String bookUrl, int index) async {
    try {
      final dir = await _bookDir(bookUrl);
      final file = File('${dir.path}/ch_$index.txt');
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteChapterContent(String bookUrl, int index) async {
    try {
      final dir = await _bookDir(bookUrl);
      final file = File('${dir.path}/ch_$index.txt');
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }

  Future<bool> hasChapterContent(String bookUrl, int index) async {
    try {
      final dir = await _bookDir(bookUrl);
      return await File('${dir.path}/ch_$index.txt').exists();
    } catch (_) {
      return false;
    }
  }

  Future<int> cachedChapterCount(String bookUrl) async {
    try {
      final dir = await _bookDir(bookUrl);
      if (!await dir.exists()) return 0;
      var count = 0;
      await for (final entity in dir.list()) {
        if (entity is File && entity.path.endsWith('.txt')) {
          count++;
        }
      }
      return count;
    } catch (_) {
      return 0;
    }
  }

  /// 获取某本书在客户端本地占用的磁盘总大小（章节正文 + EPUB/插图缓存）
  Future<int> getBookCacheSizeBytes(String bookUrl) async {
    try {
      final dir = await _bookDir(bookUrl);
      if (!await dir.exists()) return 0;
      var total = 0;
      await for (final entity in dir.list(recursive: true, followLinks: false)) {
        if (entity is File) {
          total += await entity.length();
        }
      }
      return total;
    } catch (_) {
      return 0;
    }
  }

  static String formatBytes(int bytes) {
    if (bytes <= 0) return '0 B';
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }

  /// 获取/下载某本书的正文图片并持久化到本地，断网可看图、删书自动清理
  Future<File?> getOrFetchBookImage({
    required String bookUrl,
    required String imageUrl,
    Map<String, String>? headers,
  }) async {
    final trimmed = imageUrl.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.startsWith('http://') && !trimmed.startsWith('https://')) {
      return null;
    }
    final imgDir = await _bookImagesDir(bookUrl, create: true);
    final key = '${_hashKey(trimmed)}.img';
    final target = File('${imgDir.path}/$key');
    if (await target.exists() && await target.length() > 0) {
      return target;
    }

    final flightKey = '${_bookKey(bookUrl)}|$trimmed';
    final existing = _imageInFlight[flightKey];
    if (existing != null) return existing;

    final future = () async {
      try {
        final res = await http
            .get(Uri.parse(trimmed), headers: headers)
            .timeout(const Duration(seconds: 25));
        if (res.statusCode < 200 ||
            res.statusCode >= 300 ||
            res.bodyBytes.isEmpty) {
          return null;
        }
        final tmp = File('${target.path}.tmp');
        await tmp.writeAsBytes(res.bodyBytes, flush: true);
        await tmp.rename(target.path);
        return target;
      } catch (_) {
        return null;
      }
    }();

    _imageInFlight[flightKey] = future;
    try {
      return await future;
    } finally {
      _imageInFlight.remove(flightKey);
    }
  }

  Future<void> clearBookCache(String bookUrl) async {
    try {
      final dir = await _bookDir(bookUrl);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
      }
    } catch (_) {}
  }

  /// 清空所有书籍的本地离线章节正文缓存（例如修改全局净化规则后）
  Future<void> clearAllChapterTextCaches() async {
    try {
      final base = await getApplicationDocumentsDirectory();
      final root = Directory('${base.path}/book_cache');
      if (!await root.exists()) return;
      await for (final entity in root.list(recursive: true, followLinks: false)) {
        if (entity is File && entity.path.endsWith('.txt')) {
          try {
            await entity.delete();
          } catch (_) {}
        }
      }
    } catch (_) {}
  }

  Future<File> _librarySnapshotFile() async {
    final base = await getApplicationDocumentsDirectory();
    return File('${base.path}/library_cache_v1.json');
  }

  Future<void> saveLibrarySnapshot({
    required List<BookItem> bookshelf,
    required List<BookGroupItem> groups,
    required List<BookSourceItem> sources,
  }) async {
    try {
      final file = await _librarySnapshotFile();
      final payload = jsonEncode({
        'bookshelf': bookshelf.map((b) => b.toCacheJson()).toList(),
        'groups': groups.map((g) => g.toJson()).toList(),
        'sources': sources.map((s) => s.toJson()).toList(),
        'savedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await file.writeAsString(payload, flush: true);
    } catch (_) {}
  }

  Future<
      ({
        List<BookItem> bookshelf,
        List<BookGroupItem> groups,
        List<BookSourceItem> sources,
      })?> loadLibrarySnapshot() async {
    try {
      final file = await _librarySnapshotFile();
      if (!await file.exists()) return null;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic>) return null;
      final books = (decoded['bookshelf'] is List)
          ? (decoded['bookshelf'] as List)
              .whereType<Map<String, dynamic>>()
              .map(BookItem.fromJson)
              .toList()
          : <BookItem>[];
      final grps = (decoded['groups'] is List)
          ? (decoded['groups'] as List)
              .whereType<Map<String, dynamic>>()
              .map(BookGroupItem.fromJson)
              .where((g) => g.name.isNotEmpty)
              .toList()
          : <BookGroupItem>[];
      final srcs = (decoded['sources'] is List)
          ? (decoded['sources'] as List)
              .whereType<Map<String, dynamic>>()
              .map(BookSourceItem.fromJson)
              .where((s) => s.url.isNotEmpty)
              .toList()
          : <BookSourceItem>[];
      return (bookshelf: books, groups: grps, sources: srcs);
    } catch (_) {
      return null;
    }
  }

  Future<void> clearLibrarySnapshot() async {
    try {
      final file = await _librarySnapshotFile();
      if (await file.exists()) {
        await file.delete();
      }
    } catch (_) {}
  }
}
