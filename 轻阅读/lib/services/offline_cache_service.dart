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
}
