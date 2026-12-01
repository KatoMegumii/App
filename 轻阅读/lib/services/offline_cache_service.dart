import 'dart:convert';
import 'dart:io';
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';

class OfflineCacheService {
  String _bookKey(String bookUrl) {
    // Simple deterministic hex hash safe for filenames on Android & iOS.
    var hash1 = 0x811c9dc5;
    var hash2 = 0x01000193;
    for (final unit in utf8.encode(bookUrl)) {
      hash1 = ((hash1 ^ unit) * 0x01000193) & 0xFFFFFFFF;
      hash2 = ((hash2 * 31) + unit) & 0xFFFFFFFF;
    }
    return '${hash1.toRadixString(16).padLeft(8, '0')}_${hash2.toRadixString(16).padLeft(8, '0')}';
  }

  Future<Directory> _bookDir(String bookUrl, {bool create = false}) async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/book_cache/${_bookKey(bookUrl)}');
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

  Future<void> clearBookCache(String bookUrl) async {
    try {
      final dir = await _bookDir(bookUrl);
      if (await dir.exists()) {
        await dir.delete(recursive: true);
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
