import 'dart:io';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import '../models/models.dart';

class FontManager {
  final Set<String> _loadedFamilies = {};

  Future<Directory> _fontsDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/custom_fonts');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  Future<void> loadFontItem(CustomFontItem item) async {
    if (_loadedFamilies.contains(item.familyName)) return;
    final file = File(item.filePath);
    if (!await file.exists()) return;
    final bytes = await file.readAsBytes();
    final loader = FontLoader(item.familyName);
    loader.addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _loadedFamilies.add(item.familyName);
  }

  Future<CustomFontItem> importFromBytes({
    required Uint8List bytes,
    required String originalFileName,
    String? fixedId,
    String? fixedFamilyName,
    String remoteUrl = '',
  }) async {
    final dir = await _fontsDir();
    final id = fixedId ?? DateTime.now().millisecondsSinceEpoch.toString();
    final ext = originalFileName.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf';
    final cleanName = originalFileName
        .replaceAll(RegExp(r'\.(ttf|otf)$', caseSensitive: false), '')
        .trim();
    final displayName = cleanName.isEmpty ? '自定义字体' : cleanName;
    final familyName = fixedFamilyName ?? 'custom_font_$id';
    final targetPath = '${dir.path}/$familyName.$ext';

    await File(targetPath).writeAsBytes(bytes, flush: true);

    final item = CustomFontItem(
      id: id,
      displayName: displayName,
      familyName: familyName,
      filePath: targetPath,
      remoteUrl: remoteUrl,
    );
    await loadFontItem(item);
    return item;
  }

  Future<CustomFontItem> importFromUrl(String url, {String? customName}) async {
    final trimmed = url.trim();
    final uri = Uri.parse(trimmed);
    final res = await http.get(uri).timeout(const Duration(seconds: 45));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('下载字体失败 (HTTP ${res.statusCode})');
    }
    final fallbackName = uri.pathSegments.isNotEmpty
        ? uri.pathSegments.last
        : 'online_font.ttf';
    return importFromBytes(
      bytes: res.bodyBytes,
      originalFileName:
          (customName != null && customName.trim().isNotEmpty)
              ? customName.trim()
              : fallbackName,
      remoteUrl: trimmed,
    );
  }

  Future<CustomFontItem> downloadCloudFont({
    required CustomFontItem cloudItem,
    required String resolvedUrl,
  }) async {
    final uri = Uri.parse(resolvedUrl);
    final res = await http.get(uri).timeout(const Duration(seconds: 60));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw Exception('同步字体失败 (HTTP ${res.statusCode})');
    }
    final ext = cloudItem.filePath.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf';
    return importFromBytes(
      bytes: res.bodyBytes,
      originalFileName: '${cloudItem.displayName}.$ext',
      fixedId: cloudItem.id,
      fixedFamilyName: cloudItem.familyName,
      remoteUrl: cloudItem.remoteUrl,
    );
  }

  Future<void> deleteFontFile(CustomFontItem item) async {
    try {
      final f = File(item.filePath);
      if (await f.exists()) {
        await f.delete();
      }
    } catch (_) {}
  }
}
