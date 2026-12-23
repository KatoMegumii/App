import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:http/http.dart' as http;
import '../models/models.dart';
import 'offline_cache_service.dart';

class ExportResult {
  final Uint8List bytes;
  final String fileName;
  final int exportedChapters;

  const ExportResult({
    required this.bytes,
    required this.fileName,
    required this.exportedChapters,
  });
}

class BookExportService {
  final OfflineCacheService cache;

  BookExportService(this.cache);

  String _sanitizeFileName(String raw) {
    final cleaned = raw
        .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
        .trim();
    return cleaned.isEmpty ? 'exported_book' : cleaned;
  }

  String _escapeXml(String input) {
    return input
        .replaceAll('&', '&amp;')
        .replaceAll('<', '&lt;')
        .replaceAll('>', '&gt;')
        .replaceAll('"', '&quot;')
        .replaceAll("'", '&apos;');
  }

  Future<List<({ChapterItem chapter, String text})>> _loadCachedChapters(
    BookItem book,
    List<ChapterItem>? fallbackChapters,
  ) async {
    var chapters = await cache.loadChapters(book.bookUrl);
    if (chapters.isEmpty && fallbackChapters != null) {
      chapters = fallbackChapters;
    }

    final result = <({ChapterItem chapter, String text})>[];
    for (final ch in chapters) {
      final text = await cache.loadChapterContent(book.bookUrl, ch.index);
      if (text != null && text.trim().isNotEmpty) {
        result.add((chapter: ch, text: text));
      }
    }
    return result;
  }

  Future<ExportResult> exportTxt({
    required BookItem book,
    List<ChapterItem>? fallbackChapters,
  }) async {
    final items = await _loadCachedChapters(book, fallbackChapters);
    if (items.isEmpty) {
      throw Exception('本书暂无本地缓存章节，请先在阅读器中点击「离线缓存」下载章节后再导出');
    }

    final sb = StringBuffer();
    sb.writeln('书名：${book.name}');
    if (book.author.isNotEmpty) {
      sb.writeln('作者：${book.author}');
    }
    if (book.intro.trim().isNotEmpty) {
      sb.writeln('简介：${book.intro.trim()}');
    }
    sb.writeln('====================================');
    sb.writeln();

    for (final entry in items) {
      sb.writeln(entry.chapter.title);
      sb.writeln();
      final lines = entry.text
          .replaceAll('\r\n', '\n')
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      for (final line in lines) {
        sb.writeln('　　$line');
      }
      sb.writeln();
      sb.writeln();
    }

    final bytes = Uint8List.fromList(utf8.encode(sb.toString()));
    return ExportResult(
      bytes: bytes,
      fileName: '${_sanitizeFileName(book.name)}.txt',
      exportedChapters: items.length,
    );
  }

  Future<ExportResult> exportEpub({
    required BookItem book,
    required String resolvedCoverUrl,
    String baseUrl = '',
    List<ChapterItem>? fallbackChapters,
  }) async {
    final items = await _loadCachedChapters(book, fallbackChapters);
    if (items.isEmpty) {
      throw Exception('本书暂无本地缓存章节，请先在阅读器中点击「离线缓存」下载章节后再导出');
    }

    Uint8List? coverBytes;
    String coverMediaType = 'image/jpeg';
    String coverExt = 'jpg';

    if (resolvedCoverUrl.startsWith('http://') ||
        resolvedCoverUrl.startsWith('https://')) {
      try {
        final res = await http
            .get(Uri.parse(resolvedCoverUrl))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode >= 200 &&
            res.statusCode < 300 &&
            res.bodyBytes.isNotEmpty) {
          coverBytes = res.bodyBytes;
          final ct = (res.headers['content-type'] ?? '').toLowerCase();
          if (ct.contains('png')) {
            coverMediaType = 'image/png';
            coverExt = 'png';
          } else if (ct.contains('webp')) {
            coverMediaType = 'image/webp';
            coverExt = 'webp';
          }
        }
      } catch (_) {}
    }

    final archive = Archive();

    // 1. mimetype MUST be the first entry and stored uncompressed per EPUB spec.
    final mimeBytes = utf8.encode('application/epub+zip');
    final mimeFile = ArchiveFile('mimetype', mimeBytes.length, mimeBytes);
    mimeFile.compress = false;
    archive.addFile(mimeFile);

    // 2. META-INF/container.xml
    const containerXml = '''<?xml version="1.0" encoding="UTF-8"?>
<container version="1.0" xmlns="urn:oasis:names:tc:opendocument:xmlns:container">
  <rootfiles>
    <rootfile full-path="OEBPS/content.opf" media-type="application/oebps-package+xml"/>
  </rootfiles>
</container>''';
    _addTextFile(archive, 'META-INF/container.xml', containerXml);

    // 3. OEBPS/style.css
    const css = '''
body { font-family: serif; line-height: 1.75; margin: 5%; }
h1, h2 { text-align: left; font-weight: bold; margin-bottom: 1em; }
p { text-indent: 2em; margin: 0.6em 0; text-align: justify; }
.cover { text-align: center; margin: 0; padding: 0; }
.cover img { max-width: 100%; max-height: 95vh; }
.illus { text-align: center; margin: 0.8em 0; text-indent: 0; }
.illus img { max-width: 100%; height: auto; }
.meta { text-indent: 0; color: #555; font-size: 0.9em; }
''';
    _addTextFile(archive, 'OEBPS/style.css', css);

    final bookId = 'qingread-${book.bookUrl.hashCode.abs()}';
    final titleEsc = _escapeXml(book.name);
    final authorEsc = _escapeXml(book.author.isEmpty ? '未知作者' : book.author);
    final introEsc = _escapeXml(book.intro.trim());

    final manifest = StringBuffer();
    final spine = StringBuffer();
    final navPoints = StringBuffer();
    var playOrder = 1;

    manifest.writeln(
      '    <item id="ncx" href="toc.ncx" media-type="application/x-dtbncx+xml"/>',
    );
    manifest.writeln(
      '    <item id="css" href="style.css" media-type="text/css"/>',
    );

    if (coverBytes != null) {
      archive.addFile(
        ArchiveFile('OEBPS/Images/cover.$coverExt', coverBytes.length, coverBytes),
      );
      manifest.writeln(
        '    <item id="cover-image" href="Images/cover.$coverExt" media-type="$coverMediaType" properties="cover-image"/>',
      );
      final coverHtml = '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN">
<head><title>$titleEsc</title><link rel="stylesheet" type="text/css" href="../style.css"/></head>
<body class="cover">
  <div><img src="../Images/cover.$coverExt" alt="$titleEsc"/></div>
</body>
</html>''';
      _addTextFile(archive, 'OEBPS/Text/cover.xhtml', coverHtml);
      manifest.writeln(
        '    <item id="cover" href="Text/cover.xhtml" media-type="application/xhtml+xml"/>',
      );
      spine.writeln('    <itemref idref="cover"/>');
    }

    // Info page
    final infoHtml = '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN">
<head><title>$titleEsc</title><link rel="stylesheet" type="text/css" href="../style.css"/></head>
<body>
  <h1>$titleEsc</h1>
  <p class="meta">作者：$authorEsc</p>
  ${introEsc.isNotEmpty ? '<p class="meta">$introEsc</p>' : ''}
</body>
</html>''';
    _addTextFile(archive, 'OEBPS/Text/info.xhtml', infoHtml);
    manifest.writeln(
      '    <item id="info" href="Text/info.xhtml" media-type="application/xhtml+xml"/>',
    );
    spine.writeln('    <itemref idref="info"/>');
    navPoints.writeln('''    <navPoint id="nav-info" playOrder="${playOrder++}">
      <navLabel><text>书籍信息</text></navLabel>
      <content src="Text/info.xhtml"/>
    </navPoint>''');

    // Chapters (supporting embedded <img> illustrations)
    final imgTagRegex = RegExp(
      r'''<img\b[^>]*?\bsrc\s*=\s*["']([^"']+)["'][^>]*>''',
      caseSensitive: false,
    );
    var imgCounter = 0;
    final normBase = baseUrl.trim().replaceFirst(RegExp(r'/+$'), '');

    String resolveImgUrl(String raw) {
      var s = raw.trim();
      final optIdx = s.indexOf(',{');
      if (optIdx > 0) s = s.substring(0, optIdx).trim();
      if (s.startsWith('http//')) {
        return normBase.isNotEmpty ? '$normBase/${s.substring(6)}' : s;
      }
      if (s.startsWith('https//')) {
        return normBase.isNotEmpty ? '$normBase/${s.substring(7)}' : s;
      }
      if (s.startsWith('http/')) {
        return normBase.isNotEmpty
            ? '$normBase/${s.substring(5).replaceFirst(RegExp(r'^/+'), '')}'
            : s;
      }
      if (s.startsWith('baseurl/')) {
        return normBase.isNotEmpty ? '$normBase/${s.substring(8)}' : s;
      }
      if (s.startsWith('/')) {
        return normBase.isNotEmpty ? '$normBase$s' : s;
      }
      return s;
    }

    for (var i = 0; i < items.length; i++) {
      final entry = items[i];
      final chTitleEsc = _escapeXml(entry.chapter.title);
      final bodyBuf = StringBuffer();
      final lines = entry.text
          .replaceAll('\r\n', '\n')
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      for (final line in lines) {
        final matches = imgTagRegex.allMatches(line).toList();
        if (matches.isEmpty) {
          bodyBuf.writeln('  <p>${_escapeXml(line)}</p>');
          continue;
        }
        var lastEnd = 0;
        for (final m in matches) {
          final before = line.substring(lastEnd, m.start).trim();
          if (before.isNotEmpty) {
            bodyBuf.writeln('  <p>${_escapeXml(before)}</p>');
          }
          final rawSrc = m.group(1) ?? '';
          final resolved = resolveImgUrl(rawSrc);
          if (resolved.startsWith('http://') || resolved.startsWith('https://')) {
            try {
              final cachedFile = await cache.getOrFetchBookImage(
                bookUrl: book.bookUrl,
                imageUrl: resolved,
              );
              if (cachedFile != null && await cachedFile.exists()) {
                final imgBytes = await cachedFile.readAsBytes();
                if (imgBytes.isNotEmpty) {
                  var ext = 'jpg';
                  var mediaType = 'image/jpeg';
                  if (imgBytes.length >= 4 &&
                      imgBytes[0] == 0x89 &&
                      imgBytes[1] == 0x50) {
                    ext = 'png';
                    mediaType = 'image/png';
                  } else if (imgBytes.length >= 4 &&
                      imgBytes[0] == 0x47 &&
                      imgBytes[1] == 0x49) {
                    ext = 'gif';
                    mediaType = 'image/gif';
                  } else if (imgBytes.length >= 12 &&
                      imgBytes[8] == 0x57 &&
                      imgBytes[9] == 0x45) {
                    ext = 'webp';
                    mediaType = 'image/webp';
                  }
                  final imgId = 'img_${imgCounter++}';
                  final imgHref = 'Images/$imgId.$ext';
                  archive.addFile(
                    ArchiveFile('OEBPS/$imgHref', imgBytes.length, imgBytes),
                  );
                  manifest.writeln(
                    '    <item id="$imgId" href="$imgHref" media-type="$mediaType"/>',
                  );
                  bodyBuf.writeln(
                    '  <div class="illus"><img src="../$imgHref" alt=""/></div>',
                  );
                }
              }
            } catch (_) {}
          }
          lastEnd = m.end;
        }
        final tail = line.substring(lastEnd).trim();
        if (tail.isNotEmpty) {
          bodyBuf.writeln('  <p>${_escapeXml(tail)}</p>');
        }
      }

      final chHtml = '''<?xml version="1.0" encoding="utf-8"?>
<!DOCTYPE html PUBLIC "-//W3C//DTD XHTML 1.1//EN" "http://www.w3.org/TR/xhtml11/DTD/xhtml11.dtd">
<html xmlns="http://www.w3.org/1999/xhtml" xml:lang="zh-CN">
<head><title>$chTitleEsc</title><link rel="stylesheet" type="text/css" href="../style.css"/></head>
<body>
  <h2>$chTitleEsc</h2>
${bodyBuf.toString()}
</body>
</html>''';
      final fileName = 'ch_$i.xhtml';
      _addTextFile(archive, 'OEBPS/Text/$fileName', chHtml);
      manifest.writeln(
        '    <item id="ch_$i" href="Text/$fileName" media-type="application/xhtml+xml"/>',
      );
      spine.writeln('    <itemref idref="ch_$i"/>');
      navPoints.writeln('''    <navPoint id="nav-$i" playOrder="${playOrder++}">
      <navLabel><text>$chTitleEsc</text></navLabel>
      <content src="Text/$fileName"/>
    </navPoint>''');
    }

    // 4. OEBPS/content.opf
    final opf = '''<?xml version="1.0" encoding="utf-8"?>
<package xmlns="http://www.idpf.org/2007/opf" unique-identifier="BookId" version="2.0">
  <metadata xmlns:dc="http://purl.org/dc/elements/1.1/" xmlns:opf="http://www.idpf.org/2007/opf">
    <dc:title>$titleEsc</dc:title>
    <dc:creator opf:role="aut">$authorEsc</dc:creator>
    <dc:language>zh-CN</dc:language>
    <dc:identifier id="BookId">$bookId</dc:identifier>
    ${introEsc.isNotEmpty ? '<dc:description>$introEsc</dc:description>' : ''}
    ${coverBytes != null ? '<meta name="cover" content="cover-image"/>' : ''}
  </metadata>
  <manifest>
${manifest.toString()}  </manifest>
  <spine toc="ncx">
${spine.toString()}  </spine>
</package>''';
    _addTextFile(archive, 'OEBPS/content.opf', opf);

    // 5. OEBPS/toc.ncx
    final ncx = '''<?xml version="1.0" encoding="UTF-8"?>
<ncx xmlns="http://www.daisy.org/z3986/2005/ncx/" version="2005-1">
  <head>
    <meta name="dtb:uid" content="$bookId"/>
    <meta name="dtb:depth" content="1"/>
    <meta name="dtb:totalPageCount" content="0"/>
    <meta name="dtb:maxPageNumber" content="0"/>
  </head>
  <docTitle><text>$titleEsc</text></docTitle>
  <navMap>
${navPoints.toString()}  </navMap>
</ncx>''';
    _addTextFile(archive, 'OEBPS/toc.ncx', ncx);

    final encoded = ZipEncoder().encode(archive);
    if (encoded == null) {
      throw Exception('生成 EPUB 压缩包失败');
    }

    return ExportResult(
      bytes: Uint8List.fromList(encoded),
      fileName: '${_sanitizeFileName(book.name)}.epub',
      exportedChapters: items.length,
    );
  }

  void _addTextFile(Archive archive, String path, String content) {
    final bytes = utf8.encode(content);
    archive.addFile(ArchiveFile(path, bytes.length, bytes));
  }

  /// Generates a Kindle-native MOBI 6 file (uncompressed PalmDOC + EXTH + cover + clickable TOC)
  /// compatible with Kindle Oasis 2 and all Kindle e-ink devices via direct USB sideload.
  Future<ExportResult> exportMobi({
    required BookItem book,
    required String resolvedCoverUrl,
    List<ChapterItem>? fallbackChapters,
  }) async {
    final items = await _loadCachedChapters(book, fallbackChapters);
    if (items.isEmpty) {
      throw Exception('本书暂无本地缓存章节，请先在阅读器中点击「离线缓存」下载章节后再导出');
    }

    Uint8List? coverBytes;
    if (resolvedCoverUrl.startsWith('http://') ||
        resolvedCoverUrl.startsWith('https://')) {
      try {
        final res = await http
            .get(Uri.parse(resolvedCoverUrl))
            .timeout(const Duration(seconds: 12));
        if (res.statusCode >= 200 &&
            res.statusCode < 300 &&
            res.bodyBytes.isNotEmpty) {
          coverBytes = res.bodyBytes;
        }
      } catch (_) {}
    }

    final titleEsc = _escapeXml(book.name);
    final authorEsc = _escapeXml(book.author.isEmpty ? '未知作者' : book.author);
    final introEsc = _escapeXml(book.intro.trim());

    // Build MOBI HTML with fixed-width 10-byte filepos placeholders for clickable TOC
    final tocTemplate = StringBuffer();
    tocTemplate.write('<html><head><meta http-equiv="Content-Type" content="text/html; charset=utf-8"/></head><body>');
    tocTemplate.write('<h1>$titleEsc</h1>');
    tocTemplate.write('<p>作者：$authorEsc</p>');
    if (introEsc.isNotEmpty) {
      tocTemplate.write('<p>$introEsc</p>');
    }
    tocTemplate.write('<mbp:pagebreak/>');
    tocTemplate.write('<h2>目录</h2>');
    for (var i = 0; i < items.length; i++) {
      final token = '_F${i.toString().padLeft(6, '0')}F_'; // exact 10 ASCII bytes
      tocTemplate.write(
        '<p><a filepos="$token">${_escapeXml(items[i].chapter.title)}</a></p>',
      );
    }
    tocTemplate.write('<mbp:pagebreak/>');

    var runningOffset = utf8.encode(tocTemplate.toString()).length;
    final chapterOffsets = <int>[];
    final chaptersSb = StringBuffer();

    for (var i = 0; i < items.length; i++) {
      chapterOffsets.add(runningOffset);
      final chSb = StringBuffer();
      chSb.write('<h2>${_escapeXml(items[i].chapter.title)}</h2>');
      final lines = items[i]
          .text
          .replaceAll('\r\n', '\n')
          .split('\n')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty);
      for (final line in lines) {
        chSb.write('<p>　　${_escapeXml(line)}</p>');
      }
      chSb.write('<mbp:pagebreak/>');
      final chStr = chSb.toString();
      runningOffset += utf8.encode(chStr).length;
      chaptersSb.write(chStr);
    }
    chaptersSb.write('</body></html>');

    var tocResolved = tocTemplate.toString();
    for (var i = 0; i < items.length; i++) {
      final token = '_F${i.toString().padLeft(6, '0')}F_';
      final posStr = chapterOffsets[i].toString().padLeft(10, '0');
      tocResolved = tocResolved.replaceFirst(token, posStr);
    }

    final htmlBytes = Uint8List.fromList(
      utf8.encode(tocResolved + chaptersSb.toString()),
    );

    // Split uncompressed text into 4096-byte PalmDOC records
    const chunkSize = 4096;
    final textRecords = <Uint8List>[];
    for (var offset = 0; offset < htmlBytes.length; offset += chunkSize) {
      final end = (offset + chunkSize).clamp(0, htmlBytes.length);
      textRecords.add(Uint8List.sublistView(htmlBytes, offset, end));
    }
    if (textRecords.isEmpty) {
      textRecords.add(Uint8List.fromList(utf8.encode('<html><body></body></html>')));
    }

    final numTextRecords = textRecords.length;
    final hasCover = coverBytes != null && coverBytes.isNotEmpty;

    // Build EXTH header
    final exthRecords = <Uint8List>[];
    void addExthString(int type, String value) {
      if (value.isEmpty) return;
      final data = utf8.encode(value);
      final rec = ByteData(8 + data.length);
      rec.setUint32(0, type, Endian.big);
      rec.setUint32(4, 8 + data.length, Endian.big);
      final out = rec.buffer.asUint8List();
      out.setRange(8, 8 + data.length, data);
      exthRecords.add(out);
    }

    void addExthUint32(int type, int value) {
      final rec = ByteData(12);
      rec.setUint32(0, type, Endian.big);
      rec.setUint32(4, 12, Endian.big);
      rec.setUint32(8, value, Endian.big);
      exthRecords.add(rec.buffer.asUint8List());
    }

    addExthString(100, book.author.isEmpty ? '未知作者' : book.author);
    addExthString(101, '轻阅读');
    if (book.intro.trim().isNotEmpty) {
      addExthString(103, book.intro.trim());
    }
    addExthString(501, 'EBOK'); // Marks as Book (not Doc) on Kindle Oasis 2
    addExthString(503, book.name);
    if (hasCover) {
      addExthUint32(201, 0); // CoverOffset relative to firstImageIndex
      addExthUint32(202, 0); // ThumbOffset
      addExthUint32(203, 0); // HasFakeCover = 0
    }

    final exthBodyLen =
        exthRecords.fold<int>(0, (sum, r) => sum + r.length);
    final rawExthLen = 12 + exthBodyLen;
    final exthPad = (4 - (rawExthLen % 4)) % 4;
    final exthTotalLen = rawExthLen + exthPad;

    final exthBytes = Uint8List(exthTotalLen);
    final exthView = ByteData.sublistView(exthBytes);
    exthBytes.setRange(0, 4, utf8.encode('EXTH'));
    exthView.setUint32(4, exthTotalLen, Endian.big);
    exthView.setUint32(8, exthRecords.length, Endian.big);
    var exthCursor = 12;
    for (final r in exthRecords) {
      exthBytes.setRange(exthCursor, exthCursor + r.length, r);
      exthCursor += r.length;
    }

    // Build Record 0 (PalmDOC 16B + MOBI 232B + EXTH + FullName + padding)
    final titleUtf8 = utf8.encode(book.name);
    const palmDocLen = 16;
    const mobiHeaderLen = 232;
    final fullNameOffset = palmDocLen + mobiHeaderLen + exthBytes.length;
    final rec0RawLen = fullNameOffset + titleUtf8.length + 2;
    final rec0Pad = (4 - (rec0RawLen % 4)) % 4;
    final rec0Bytes = Uint8List(rec0RawLen + rec0Pad);
    final rec0 = ByteData.sublistView(rec0Bytes);

    // PalmDOC Header (16 bytes)
    rec0.setUint16(0, 1, Endian.big); // compression = 1 (uncompressed)
    rec0.setUint16(2, 0, Endian.big);
    rec0.setUint32(4, htmlBytes.length, Endian.big);
    rec0.setUint16(8, numTextRecords, Endian.big);
    rec0.setUint16(10, chunkSize, Endian.big);
    rec0.setUint32(12, 0, Endian.big);

    // MOBI Header (232 bytes starting at offset 16)
    rec0Bytes.setRange(16, 20, utf8.encode('MOBI'));
    rec0.setUint32(20, mobiHeaderLen, Endian.big);
    rec0.setUint32(24, 2, Endian.big); // MOBI book
    rec0.setUint32(28, 65001, Endian.big); // UTF-8
    rec0.setUint32(32, book.bookUrl.hashCode & 0x7FFFFFFF, Endian.big);
    rec0.setUint32(36, 6, Endian.big); // file version 6
    for (var off = 40; off < 80; off += 4) {
      rec0.setUint32(off, 0xFFFFFFFF, Endian.big);
    }
    rec0.setUint32(80, 1 + numTextRecords, Endian.big); // firstNonBookIndex
    rec0.setUint32(84, fullNameOffset, Endian.big);
    rec0.setUint32(88, titleUtf8.length, Endian.big);
    rec0.setUint32(92, 0x0804, Endian.big); // zh-CN locale
    rec0.setUint32(96, 0, Endian.big);
    rec0.setUint32(100, 0, Endian.big);
    rec0.setUint32(104, 6, Endian.big); // minVersion 6
    rec0.setUint32(
      108,
      hasCover ? (1 + numTextRecords) : 0xFFFFFFFF,
      Endian.big,
    );
    rec0.setUint32(128, 0x40, Endian.big); // EXTH present flag
    rec0.setUint32(164, 0xFFFFFFFF, Endian.big);
    rec0.setUint32(168, 0xFFFFFFFF, Endian.big); // drmOffset
    rec0.setUint32(172, 0xFFFFFFFF, Endian.big); // drmCount
    rec0.setUint16(192, 1, Endian.big); // firstContentRecord
    rec0.setUint16(194, numTextRecords, Endian.big); // lastContentRecord
    rec0.setUint32(196, 1, Endian.big);
    rec0.setUint32(200, 0xFFFFFFFF, Endian.big); // fcis
    rec0.setUint32(204, 1, Endian.big);
    rec0.setUint32(208, 0xFFFFFFFF, Endian.big); // flis
    rec0.setUint32(212, 1, Endian.big);
    rec0.setUint32(224, 0xFFFFFFFF, Endian.big);
    rec0.setUint32(232, 0xFFFFFFFF, Endian.big);
    rec0.setUint32(236, 0xFFFFFFFF, Endian.big);
    rec0.setUint32(240, 0, Endian.big); // extraRecordDataFlags = 0
    rec0.setUint32(244, 0xFFFFFFFF, Endian.big); // indxRecordOffset

    rec0Bytes.setRange(248, 248 + exthBytes.length, exthBytes);
    rec0Bytes.setRange(
      fullNameOffset,
      fullNameOffset + titleUtf8.length,
      titleUtf8,
    );

    // Assemble all PDB records
    final eofRecord = Uint8List.fromList([0xE9, 0x8E, 0x0D, 0x0A]);
    final allRecords = <Uint8List>[
      rec0Bytes,
      ...textRecords,
      if (hasCover) coverBytes,
      eofRecord,
    ];

    final numRecords = allRecords.length;
    final pdbHeaderLen = 78 + (numRecords * 8) + 2;
    final totalFileLen =
        pdbHeaderLen + allRecords.fold<int>(0, (s, r) => s + r.length);

    final outBytes = Uint8List(totalFileLen);
    final outView = ByteData.sublistView(outBytes);

    // PDB Name (32 bytes, ASCII safe)
    final asciiName = _sanitizeFileName(book.name)
        .replaceAll(RegExp(r'[^\x20-\x7E]'), '_');
    final pdbNameStr =
        (asciiName.isEmpty ? 'QingRead' : asciiName).substring(
      0,
      (asciiName.isEmpty ? 8 : asciiName.length).clamp(0, 31),
    );
    final pdbNameBytes = utf8.encode(pdbNameStr);
    outBytes.setRange(0, pdbNameBytes.length, pdbNameBytes);

    final nowSec = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    outView.setUint32(36, nowSec, Endian.big);
    outView.setUint32(40, nowSec, Endian.big);
    outBytes.setRange(60, 64, utf8.encode('BOOK'));
    outBytes.setRange(64, 68, utf8.encode('MOBI'));
    outView.setUint16(76, numRecords, Endian.big);

    var dataOffset = pdbHeaderLen;
    for (var i = 0; i < numRecords; i++) {
      final entryOff = 78 + i * 8;
      outView.setUint32(entryOff, dataOffset, Endian.big);
      outBytes[entryOff + 4] = 0;
      outBytes[entryOff + 5] = (i >> 16) & 0xFF;
      outBytes[entryOff + 6] = (i >> 8) & 0xFF;
      outBytes[entryOff + 7] = i & 0xFF;
      outBytes.setRange(dataOffset, dataOffset + allRecords[i].length, allRecords[i]);
      dataOffset += allRecords[i].length;
    }

    return ExportResult(
      bytes: outBytes,
      fileName: '${_sanitizeFileName(book.name)}.mobi',
      exportedChapters: items.length,
    );
  }
}
