import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:http/http.dart' as http;
import '../models/models.dart';

class ApiException implements Exception {
  final String message;
  final bool needLogin;

  ApiException(this.message, {this.needLogin = false});

  @override
  String toString() => message;
}

class ReadApiService {
  static const int apiVersion = 5;
  static const String clientVersion = '3.1.0';
  static const Duration _defaultTimeout = Duration(seconds: 25);

  final http.Client _client;

  ReadApiService({http.Client? client}) : _client = client ?? http.Client();

  String normalizeBaseUrl(String raw) {
    var url = raw.trim();
    if (url.isEmpty) return '';
    if (!url.startsWith('http://') && !url.startsWith('https://')) {
      url = 'http://$url';
    }
    while (url.endsWith('/')) {
      url = url.substring(0, url.length - 1);
    }
    return url;
  }

  String resolveCoverUrl(String baseUrl, String rawCoverUrl) {
    final cover = rawCoverUrl.trim();
    if (cover.isEmpty) return '';
    final normalizedBase = normalizeBaseUrl(baseUrl);
    if (cover.startsWith('http//')) {
      return '$normalizedBase/${cover.substring('http//'.length)}';
    }
    if (cover.startsWith('https//')) {
      return '$normalizedBase/${cover.substring('https//'.length)}';
    }
    if (cover.startsWith('http/')) {
      return '$normalizedBase/${cover.substring('http/'.length).replaceFirst(RegExp(r'^/+'), '')}';
    }
    if (cover.startsWith('baseurl/')) {
      return '$normalizedBase/${cover.substring('baseurl/'.length)}';
    }
    if (cover.startsWith('/')) {
      return '$normalizedBase$cover';
    }
    return cover;
  }

  /// 解析正文 <img src="..."> 中的图片地址与可选 Legado headers（如 url,{"headers":{...}}）
  ({String url, Map<String, String> headers}) resolveContentImage(
    String baseUrl,
    String rawSrc,
  ) {
    var src = rawSrc.trim();
    final headers = <String, String>{};
    if (src.isEmpty) return (url: '', headers: headers);

    final optMatch = RegExp(r',\s*(\{[\s\S]*\})\s*$').firstMatch(src);
    if (optMatch != null) {
      final jsonPart = optMatch.group(1) ?? '';
      src = src.substring(0, optMatch.start).trim();
      try {
        final decoded = jsonDecode(jsonPart);
        if (decoded is Map && decoded['headers'] is Map) {
          (decoded['headers'] as Map).forEach((k, v) {
            if (k != null && v != null) {
              headers[k.toString()] = v.toString();
            }
          });
        }
      } catch (_) {}
    }

    final resolved = resolveCoverUrl(baseUrl, src);
    return (url: resolved, headers: headers);
  }

  /// 通过 NAS 后端 /proxyImage 代理在线漫画或防盗链图片（自动附带书源 Referer/Cookie）
  String resolveProxiedImageUrl({
    required String baseUrl,
    required String accessToken,
    required String rawSrc,
    String bookSourceUrl = '',
  }) {
    final s = rawSrc.trim();
    if (s.isEmpty) return '';
    if (s.startsWith('/') || s.startsWith('http//') || s.startsWith('baseurl/')) {
      return resolveCoverUrl(baseUrl, s);
    }
    final normalizedBase = normalizeBaseUrl(baseUrl);
    if (s.startsWith(normalizedBase)) return s;
    if (s.startsWith('http://') || s.startsWith('https://')) {
      final q = <String, String>{
        'url': s,
        if (bookSourceUrl.isNotEmpty && bookSourceUrl != 'loc_book')
          'bookSourceUrl': bookSourceUrl,
        if (accessToken.isNotEmpty) 'accessToken': accessToken,
      };
      return _buildUri(baseUrl, '/proxyImage', q).toString();
    }
    return resolveCoverUrl(baseUrl, s);
  }

  String _wsBaseUrl(String baseUrl) {
    var url = normalizeBaseUrl(baseUrl);
    if (url.startsWith('https://')) {
      return 'wss://${url.substring('https://'.length)}';
    }
    if (url.startsWith('http://')) {
      return 'ws://${url.substring('http://'.length)}';
    }
    return 'ws://$url';
  }

  String buildDebugWsUrl({
    required String baseUrl,
    required String accessToken,
  }) {
    return '${_wsBaseUrl(baseUrl)}/api/$apiVersion/debug?id=${Uri.encodeQueryComponent(accessToken)}';
  }

  String buildCheckDebugWsUrl({
    required String baseUrl,
    required String accessToken,
    required String checkId,
  }) {
    return '${_wsBaseUrl(baseUrl)}/api/$apiVersion/checkdebug'
        '?id=${Uri.encodeQueryComponent(accessToken)}'
        '&checkid=${Uri.encodeQueryComponent(checkId)}'
        '&detail=1';
  }

  Uri _buildUri(String baseUrl, String path, [Map<String, String>? query]) {
    final normalized = normalizeBaseUrl(baseUrl);
    final uri = Uri.parse('$normalized/api/$apiVersion$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  Map<String, dynamic> _parseEnvelope(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException('服务器返回错误 (HTTP ${response.statusCode})');
    }
    final text = utf8.decode(response.bodyBytes);
    if (text.trim().isEmpty) {
      throw ApiException('服务器返回空内容');
    }
    final dynamic decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      return {'isSuccess': true, 'errorMsg': '', 'data': decoded};
    }
    final isSuccess = decoded['isSuccess'] == true;
    if (!isSuccess) {
      final msg = (decoded['errorMsg'] ?? '请求失败').toString();
      final needLogin = msg.contains('NEED_LOGIN') ||
          msg.contains('登录') ||
          msg.toLowerCase().contains('login');
      throw ApiException(msg, needLogin: needLogin);
    }
    return decoded;
  }

  dynamic _parseJsonResponse(http.Response response) {
    return _parseEnvelope(response)['data'];
  }

  Future<dynamic> _get(
    String baseUrl,
    String path,
    Map<String, String> query, {
    Duration timeout = _defaultTimeout,
  }) async {
    final uri = _buildUri(baseUrl, path, query);
    final response = await _client.get(uri).timeout(timeout);
    return _parseJsonResponse(response);
  }

  Future<dynamic> _postForm(
    String baseUrl,
    String path,
    Map<String, String> params, {
    Duration timeout = _defaultTimeout,
  }) async {
    final uri = _buildUri(baseUrl, path, params);
    final response = await _client.post(uri).timeout(timeout);
    return _parseJsonResponse(response);
  }

  Future<Map<String, dynamic>> _postRawBody(
    String baseUrl,
    String path,
    Map<String, String> query,
    String rawBody, {
    Duration timeout = _defaultTimeout,
  }) async {
    final uri = _buildUri(baseUrl, path, query);
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: rawBody,
        )
        .timeout(timeout);
    return _parseEnvelope(response);
  }

  Future<dynamic> _postJson(
    String baseUrl,
    String path,
    Map<String, String> query,
    Object body, {
    Duration timeout = _defaultTimeout,
  }) async {
    final env = await _postRawBody(
      baseUrl,
      path,
      query,
      jsonEncode(body),
      timeout: timeout,
    );
    return env['data'];
  }

  Future<String> login({
    required String baseUrl,
    required String username,
    required String password,
    String model = 'QingRead MD3',
  }) async {
    final uri = _buildUri(baseUrl, '/login');
    final response = await _client
        .post(
          uri,
          body: {
            'username': username,
            'password': password,
            'model': model,
          },
        )
        .timeout(_defaultTimeout);
    final data = _parseJsonResponse(response);
    if (data is Map && data['accessToken'] != null) {
      return data['accessToken'].toString();
    }
    throw ApiException('登录成功但未获取到 accessToken');
  }

  Future<List<BookItem>> getBookshelf({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/getBookshelf', {
      'accessToken': accessToken,
      'version': clientVersion,
    });
    if (data is List) {
      final items = data
          .whereType<Map<String, dynamic>>()
          .map(BookItem.fromJson)
          .toList();
      items.sort((a, b) => b.durChapterTime.compareTo(a.durChapterTime));
      return items;
    }
    return [];
  }

  Future<List<BookGroupItem>> getGroups({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/getgroup', {
      'accessToken': accessToken,
    });
    if (data is List) {
      final groups = data
          .whereType<Map<String, dynamic>>()
          .map(BookGroupItem.fromJson)
          .where((g) => g.name.isNotEmpty)
          .toList();
      groups.sort((a, b) => a.order.compareTo(b.order));
      return groups;
    }
    return [];
  }

  Future<void> addGroup({
    required String baseUrl,
    required String accessToken,
    required String name,
  }) async {
    await _get(baseUrl, '/addgroup', {
      'accessToken': accessToken,
      'name': name,
    });
  }

  Future<void> deleteGroup({
    required String baseUrl,
    required String accessToken,
    required String name,
  }) async {
    await _get(baseUrl, '/delgroup', {
      'accessToken': accessToken,
      'name': name,
    });
  }

  Future<void> setBookGroup({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
    required String groupName,
  }) async {
    await _get(baseUrl, '/setgroup', {
      'accessToken': accessToken,
      'url': bookUrl,
      'name': groupName,
    });
  }

  Future<List<BookSourceItem>> getBookSources({
    required String baseUrl,
    required String accessToken,
    bool includeDisabled = false,
  }) async {
    final query = <String, String>{'accessToken': accessToken};
    if (includeDisabled) {
      query['isall'] = '1';
    }
    final data = await _get(baseUrl, '/getBookSources', query);
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookSourceItem.fromJson)
          .where((s) => s.url.isNotEmpty)
          .toList();
    }
    return [];
  }

  Future<String> saveBookSourcesJson({
    required String baseUrl,
    required String accessToken,
    required String rawJson,
  }) async {
    final trimmed = rawJson.trim();
    if (trimmed.isEmpty) {
      throw ApiException('书源内容不能为空');
    }
    final isArray = trimmed.startsWith('[');
    final env = await _postRawBody(
      baseUrl,
      isArray ? '/saveBookSources' : '/saveBookSource',
      {'accessToken': accessToken},
      trimmed,
      timeout: const Duration(seconds: 40),
    );
    return (env['errorMsg'] ?? '导入成功').toString();
  }

  Future<String> fetchRawTextFromUrl(
    String url, {
    Map<String, String>? headers,
  }) async {
    final uri = Uri.parse(url.trim());
    final res = await _client
        .get(
          uri,
          headers: headers ??
              const {
                'User-Agent':
                    'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
              },
        )
        .timeout(const Duration(seconds: 30));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw ApiException('拉取远程书源失败 (HTTP ${res.statusCode})');
    }
    return utf8.decode(res.bodyBytes, allowMalformed: true);
  }

  Future<void> toggleBookSource({
    required String baseUrl,
    required String accessToken,
    required String sourceUrl,
    required bool enabled,
  }) async {
    await _get(baseUrl, '/stopbookSource', {
      'accessToken': accessToken,
      'id': sourceUrl,
      'st': enabled ? '1' : '0',
    });
  }

  Future<void> deleteBookSource({
    required String baseUrl,
    required String accessToken,
    required String sourceUrl,
  }) async {
    await _get(baseUrl, '/delbookSource', {
      'accessToken': accessToken,
      'id': sourceUrl,
    });
  }

  Future<void> deleteBookSources({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
  }) async {
    await _postJson(
      baseUrl,
      '/delbookSources',
      {'accessToken': accessToken},
      sourceUrls,
    );
  }

  Future<void> topBookSource({
    required String baseUrl,
    required String accessToken,
    required String sourceUrl,
  }) async {
    await _get(baseUrl, '/topSource', {
      'accessToken': accessToken,
      'id': sourceUrl,
    });
  }

  Future<List<BookItem>> searchBook({
    required String baseUrl,
    required String accessToken,
    required String bookSourceUrl,
    required String key,
    int page = 1,
  }) async {
    final data = await _get(
      baseUrl,
      '/searchBook',
      {
        'accessToken': accessToken,
        'bookSourceUrl': bookSourceUrl,
        'page': page.toString(),
        'key': key,
      },
      timeout: const Duration(seconds: 15),
    );
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookItem.fromJson)
          .toList();
    }
    return [];
  }

  Future<List<ExploreKindItem>> getExploreKinds({
    required String baseUrl,
    required String accessToken,
    required String bookSourceUrl,
  }) async {
    final data = await _get(baseUrl, '/getBookSourcesExploreUrl', {
      'accessToken': accessToken,
      'bookSourceUrl': bookSourceUrl,
      'need': '0',
    });
    if (data is Map && data['found'] is List) {
      return (data['found'] as List)
          .whereType<Map<String, dynamic>>()
          .map(ExploreKindItem.fromJson)
          .where((e) => e.title.isNotEmpty)
          .toList();
    }
    return [];
  }

  Future<List<BookItem>> exploreBook({
    required String baseUrl,
    required String accessToken,
    required String bookSourceUrl,
    required String ruleFindUrl,
    int page = 1,
  }) async {
    final data = await _get(baseUrl, '/exploreBook', {
      'accessToken': accessToken,
      'bookSourceUrl': bookSourceUrl,
      'page': page.toString(),
      'ruleFindUrl': ruleFindUrl,
    });
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookItem.fromJson)
          .toList();
    }
    return [];
  }

  Future<BookItem> getBookInfo({
    required String baseUrl,
    required String accessToken,
    required BookItem book,
  }) async {
    final data = await _postJson(
      baseUrl,
      '/getBookinfo',
      {'accessToken': accessToken},
      book.toSearchBookJson(),
    );
    if (data is Map<String, dynamic>) {
      return BookItem.fromJson(data);
    }
    return book;
  }

  Future<void> saveBook({
    required String baseUrl,
    required String accessToken,
    required BookItem book,
    bool useReplaceRule = true,
  }) async {
    await _postJson(
      baseUrl,
      '/saveBook',
      {
        'accessToken': accessToken,
        'useReplaceRule': useReplaceRule ? '1' : '0',
      },
      book.toSearchBookJson(),
    );
  }

  Future<void> deleteBook({
    required String baseUrl,
    required String accessToken,
    required BookItem book,
  }) async {
    await _postJson(
      baseUrl,
      '/deleteBook',
      {'accessToken': accessToken},
      book.toSearchBookJson(),
    );
  }

  Future<BookItem?> refreshBook({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
  }) async {
    final data = await _get(baseUrl, '/refreshBook', {
      'accessToken': accessToken,
      'bookurl': bookUrl,
    });
    if (data is Map<String, dynamic>) {
      return BookItem.fromJson(data);
    }
    return null;
  }

  Future<List<ChapterItem>> getChapterList({
    required String baseUrl,
    required String accessToken,
    required String bookSourceUrl,
    required String url,
    required String bookName,
    bool useReplaceRule = true,
    bool needRefresh = false,
  }) async {
    final data = await _get(baseUrl, '/getChapterListNew', {
      'accessToken': accessToken,
      'bookSourceUrl': bookSourceUrl,
      'url': url,
      'bookname': bookName,
      'useReplaceRule': useReplaceRule ? '1' : '0',
      'needRefresh': needRefresh ? '1' : '0',
    });
    if (data is List) {
      final list = <ChapterItem>[];
      for (var i = 0; i < data.length; i++) {
        final item = data[i];
        if (item is Map<String, dynamic>) {
          list.add(ChapterItem.fromJson(item, i));
        }
      }
      return list;
    }
    return [];
  }

  Future<String> getBookContent({
    required String baseUrl,
    required String accessToken,
    required String bookSourceUrl,
    required String url,
    required int index,
    required String bookName,
    bool useReplaceRule = true,
    bool forceRefresh = false,
  }) async {
    if (forceRefresh) {
      try {
        await _get(baseUrl, '/fetchBookContent', {
          'accessToken': accessToken,
          'url': url,
          'index': index.toString(),
        });
      } catch (_) {}
    }
    final data = await _get(baseUrl, '/getBookContentNew', {
      'accessToken': accessToken,
      'bookSourceUrl': bookSourceUrl,
      'url': url,
      'index': index.toString(),
      // 先通过 /fetchBookContent 清掉后端缓存，这里始终传 type=0 确保后端正常执行净化替换规则
      'type': '0',
      'bookname': bookName,
      'useReplaceRule': useReplaceRule ? '1' : '0',
    });
    if (data is Map && data['text'] != null) {
      return data['text'].toString();
    }
    if (data is String) {
      return data;
    }
    return '';
  }

  Future<void> saveBookProgress({
    required String baseUrl,
    required String accessToken,
    required String url,
    required int index,
    required String title,
    required double pos,
  }) async {
    await _get(baseUrl, '/saveBookProgress', {
      'accessToken': accessToken,
      'url': url,
      'index': index.toString(),
      'title': title,
      'pos': pos.clamp(0.0, 1.0).toStringAsFixed(4),
    });
  }

  Future<BookItem?> setBookSource({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
    required String newUrl,
    required String bookSourceUrl,
  }) async {
    final data = await _get(baseUrl, '/setBookSource', {
      'accessToken': accessToken,
      'bookUrl': bookUrl,
      'newUrl': newUrl,
      'bookSourceUrl': bookSourceUrl,
    });
    if (data is Map<String, dynamic>) {
      return BookItem.fromJson(data);
    }
    return null;
  }

  Future<List<BookmarkItem>> getBookmarks({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
  }) async {
    final data = await _get(baseUrl, '/getbookmark', {
      'accessToken': accessToken,
      'url': bookUrl,
    });
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookmarkItem.fromJson)
          .toList();
    }
    return [];
  }

  Future<void> addBookmark({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
    required String chapterName,
    required int chapterIndex,
    required double chapterPos,
  }) async {
    await _get(baseUrl, '/addbookmark', {
      'accessToken': accessToken,
      'url': bookUrl,
      'name': chapterName,
      'index': chapterIndex.toString(),
      'pos': chapterPos.clamp(0.0, 1.0).toStringAsFixed(4),
    });
  }

  Future<void> deleteBookmark({
    required String baseUrl,
    required String accessToken,
    required String bookmarkId,
  }) async {
    await _get(baseUrl, '/delbookmark', {
      'accessToken': accessToken,
      'id': bookmarkId,
    });
  }

  String _sanitizeUploadFileName(
    String rawName, {
    bool normalizeBookExtension = false,
  }) {
    var name = rawName.replaceAll('\\', '/').split('/').last.trim();
    name = name.replaceAll(RegExp(r'[\r\n"]'), '_');
    if (name.isEmpty) {
      name = normalizeBookExtension ? 'book.txt' : 'file.bin';
    }
    if (normalizeBookExtension) {
      final lower = name.toLowerCase();
      for (final ext in const ['.txt', '.epub', '.cbz', '.zip']) {
        if (lower.endsWith(ext)) {
          name = '${name.substring(0, name.length - ext.length)}$ext';
          break;
        }
      }
    }
    return name;
  }

  String _guessBookContentType(String fileName) {
    final lower = fileName.toLowerCase();
    if (lower.endsWith('.txt')) return 'text/plain; charset=utf-8';
    if (lower.endsWith('.epub')) return 'application/epub+zip';
    if (lower.endsWith('.cbz')) return 'application/vnd.comicbook+zip';
    if (lower.endsWith('.zip')) return 'application/zip';
    return 'application/octet-stream';
  }

  Future<dynamic> _postMultipartFile({
    required String baseUrl,
    required String path,
    required Map<String, String> query,
    required String fieldName,
    required String fileName,
    List<int>? bytes,
    File? file,
    String contentType = 'application/octet-stream',
    Duration timeout = const Duration(seconds: 90),
  }) async {
    assert(bytes != null || file != null, 'Either bytes or file must be set');
    final uri = _buildUri(baseUrl, path, query);
    final rand = Random();
    final boundary =
        '----QingReadBoundary${DateTime.now().microsecondsSinceEpoch}${rand.nextInt(1 << 30).toRadixString(36)}';

    // Use standard Title-Case MIME part headers (Content-Disposition / Content-Type).
    // package:http's MultipartRequest emits lowercase "content-disposition",
    // which strict reverse proxies / WAFs (e.g. Lucky) reject with HTTP 400 and
    // immediately reset the TCP connection mid-upload.
    final partHeader = utf8.encode(
      '--$boundary\r\n'
      'Content-Disposition: form-data; name="$fieldName"; filename="$fileName"\r\n'
      'Content-Type: $contentType\r\n'
      '\r\n',
    );
    final partFooter = utf8.encode('\r\n--$boundary--\r\n');
    final bodyLength = bytes != null ? bytes.length : await file!.length();
    final totalLength = partHeader.length + bodyLength + partFooter.length;

    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 25);

    try {
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers.set(
        'Content-Type',
        'multipart/form-data; boundary=$boundary',
        preserveHeaderCase: true,
      );
      request.contentLength = totalLength;
      request.add(partHeader);

      if (bytes != null) {
        const chunkSize = 64 * 1024;
        for (var offset = 0; offset < bytes.length; offset += chunkSize) {
          final end = (offset + chunkSize < bytes.length)
              ? offset + chunkSize
              : bytes.length;
          request.add(bytes.sublist(offset, end));
          if (offset % (512 * 1024) == 0) {
            await request.flush().timeout(timeout);
          }
        }
      } else {
        var buffered = 0;
        await for (final chunk in file!.openRead()) {
          request.add(chunk);
          buffered += chunk.length;
          if (buffered >= 512 * 1024) {
            await request.flush().timeout(timeout);
            buffered = 0;
          }
        }
      }
      request.add(partFooter);

      final response = await request.close().timeout(timeout);
      final builder = BytesBuilder(copy: false);
      await for (final chunk in response.timeout(timeout)) {
        builder.add(chunk);
      }
      final respBytes = builder.takeBytes();
      if (response.statusCode == 413) {
        throw ApiException('文件过大，超过服务器上传限制 (HTTP 413)');
      }
      final httpResp = http.Response.bytes(respBytes, response.statusCode);
      return _parseJsonResponse(httpResp);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> uploadLocalBook({
    required String baseUrl,
    required String accessToken,
    required String fileName,
    required List<int> bytes,
  }) async {
    final safeName = _sanitizeUploadFileName(
      fileName,
      normalizeBookExtension: true,
    );
    final contentType = safeName.endsWith('.txt')
        ? 'text/plain; charset=utf-8'
        : (safeName.endsWith('.epub')
            ? 'application/epub+zip'
            : 'application/octet-stream');
    final data = await _postMultipartFile(
      baseUrl: baseUrl,
      path: '/importBookPreview',
      query: {'accessToken': accessToken},
      fieldName: 'file',
      fileName: safeName,
      bytes: bytes,
      contentType: contentType,
      timeout: const Duration(seconds: 180),
    );
    if (data is Map<String, dynamic>) {
      return data;
    }
    return {};
  }

  Future<void> saveBookInfo({
    required String baseUrl,
    required String accessToken,
    required BookItem book,
  }) async {
    await _postJson(
      baseUrl,
      '/saveBookInfo',
      {'accessToken': accessToken},
      book.toSearchBookJson(),
    );
  }

  Future<String> uploadCoverImage({
    required String baseUrl,
    required String accessToken,
    required String fileName,
    required List<int> bytes,
  }) async {
    final safeName = _sanitizeUploadFileName(fileName);
    final data = await _postMultipartFile(
      baseUrl: baseUrl,
      path: '/uploadimage',
      query: {'accessToken': accessToken},
      fieldName: 'file',
      fileName: safeName,
      bytes: bytes,
      timeout: const Duration(seconds: 45),
    );
    var url = (data ?? '').toString().trim();
    if (url.startsWith('http//assets/')) {
      url = '${normalizeBaseUrl(baseUrl)}/${url.substring('http//'.length)}';
    }
    return url;
  }

  Future<String> uploadFontFile({
    required String baseUrl,
    required String accessToken,
    required String fileName,
    required List<int> bytes,
  }) async {
    final safeName = _sanitizeUploadFileName(fileName);
    final data = await _postMultipartFile(
      baseUrl: baseUrl,
      path: '/uploadimage',
      query: {'accessToken': accessToken},
      fieldName: 'file',
      fileName: safeName,
      bytes: bytes,
      timeout: const Duration(seconds: 180),
    );
    var url = (data ?? '').toString().trim();
    if (url.startsWith('http//assets/')) {
      return url.substring('http//'.length);
    }
    final normalized = normalizeBaseUrl(baseUrl);
    if (normalized.isNotEmpty && url.startsWith('$normalized/')) {
      return url.substring(normalized.length + 1);
    }
    return url;
  }

  Future<String?> getItem({
    required String baseUrl,
    required String accessToken,
    required String name,
  }) async {
    final data = await _get(
      baseUrl,
      '/getitem',
      {
        'accessToken': accessToken,
        'name': name,
      },
      timeout: const Duration(seconds: 60),
    );
    if (data == null) return null;
    final text = data.toString();
    return text.isEmpty ? null : text;
  }

  Future<void> setItem({
    required String baseUrl,
    required String accessToken,
    required String name,
    required String value,
  }) async {
    final uri = _buildUri(baseUrl, '/setitem', {
      'accessToken': accessToken,
    });
    final response = await _client
        .post(
          uri,
          body: {
            'name': name,
            'value': value,
          },
        )
        .timeout(const Duration(seconds: 60));
    _parseEnvelope(response);
  }

  Future<List<ReplaceRuleItem>> getReplaceRules({
    required String baseUrl,
    required String accessToken,
  }) async {
    final pageMeta = await _get(baseUrl, '/getReplaceRulesPage', {
      'accessToken': accessToken,
    });
    if (pageMeta is! Map) return [];
    final totalPages = (pageMeta['page'] as num?)?.toInt() ?? 1;
    final md5 = (pageMeta['md5'] ?? '').toString();
    final all = <ReplaceRuleItem>[];
    for (var p = 1; p <= totalPages; p++) {
      final list = await _get(baseUrl, '/getReplaceRulesNew', {
        'accessToken': accessToken,
        'md5': md5,
        'page': p.toString(),
      });
      if (list is List) {
        all.addAll(
          list
              .whereType<Map<String, dynamic>>()
              .map(ReplaceRuleItem.fromJson),
        );
      }
    }
    return all;
  }

  Future<void> addOrUpdateReplaceRule({
    required String baseUrl,
    required String accessToken,
    required ReplaceRuleItem rule,
  }) async {
    await _postJson(
      baseUrl,
      '/addReplaceRule',
      {'accessToken': accessToken},
      rule.toJson(),
    );
  }

  Future<void> toggleReplaceRule({
    required String baseUrl,
    required String accessToken,
    required String id,
    required bool enabled,
  }) async {
    await _get(baseUrl, '/stopReplaceRules', {
      'accessToken': accessToken,
      'id': id,
      'st': enabled ? '1' : '0',
    });
  }

  Future<void> deleteReplaceRule({
    required String baseUrl,
    required String accessToken,
    required String id,
  }) async {
    await _get(baseUrl, '/delReplaceRule', {
      'accessToken': accessToken,
      'id': id,
    });
  }

  Future<String> getBookSourceRawJson({
    required String baseUrl,
    required String accessToken,
    required String sourceUrl,
  }) async {
    final data = await _get(baseUrl, '/getbookSources', {
      'accessToken': accessToken,
      'id': sourceUrl,
    });
    if (data is Map && data['json'] != null) {
      return data['json'].toString();
    }
    throw ApiException('未获取到书源原始 JSON');
  }

  Future<void> editBookSourceJson({
    required String baseUrl,
    required String accessToken,
    required String oldSourceUrl,
    required String rawJson,
  }) async {
    await _postJson(
      baseUrl,
      '/editbookSources',
      {'accessToken': accessToken},
      {
        'id': oldSourceUrl,
        'json': rawJson,
      },
    );
  }

  Future<void> batchToggleBookSources({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
    required bool enabled,
  }) async {
    if (sourceUrls.isEmpty) return;
    await _postJson(
      baseUrl,
      enabled ? '/startbookSources' : '/stopbookSources',
      {'accessToken': accessToken},
      sourceUrls,
    );
  }

  Future<void> bottomBookSource({
    required String baseUrl,
    required String accessToken,
    required String sourceUrl,
  }) async {
    await _get(baseUrl, '/bottomSource', {
      'accessToken': accessToken,
      'id': sourceUrl,
    });
  }

  Future<void> batchTopBookSources({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
  }) async {
    if (sourceUrls.isEmpty) return;
    await _postJson(
      baseUrl,
      '/topallSource',
      {'accessToken': accessToken},
      sourceUrls,
    );
  }

  Future<void> batchBottomBookSources({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
  }) async {
    if (sourceUrls.isEmpty) return;
    await _postJson(
      baseUrl,
      '/bottomallSource',
      {'accessToken': accessToken},
      sourceUrls,
    );
  }

  /// 批量为书源加入或移出分组：add=true 时 st='0'（加入），add=false 时 st='1'（移出）
  Future<void> batchEditBookSourcesGroup({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
    required String groupName,
    required bool add,
  }) async {
    if (sourceUrls.isEmpty || groupName.trim().isEmpty) return;
    await _postJson(
      baseUrl,
      '/editsourcegroup',
      {
        'accessToken': accessToken,
        'st': add ? '0' : '1',
        'group': groupName.trim(),
      },
      sourceUrls,
    );
  }

  Future<String> exportBookSourcesJson({
    required String baseUrl,
    required String accessToken,
    required List<String> sourceUrls,
  }) async {
    if (sourceUrls.isEmpty) return '[]';
    final data = await _postJson(
      baseUrl,
      '/getbookSourcejson',
      {'accessToken': accessToken},
      sourceUrls,
      timeout: const Duration(seconds: 40),
    );
    return (data ?? '[]').toString();
  }

  Future<Map<String, dynamic>> debugBookSourceHttp({
    required String baseUrl,
    required String accessToken,
    String? sourceUrl,
    required String key,
    String? rawSourceJson,
  }) async {
    final data = await _postJson(
      baseUrl,
      '/debugSource',
      {'accessToken': accessToken},
      {
        if (sourceUrl != null && sourceUrl.isNotEmpty) 'url': sourceUrl,
        'key': key,
        if (rawSourceJson != null && rawSourceJson.isNotEmpty)
          'sourceJson': rawSourceJson,
      },
      timeout: const Duration(seconds: 90),
    );
    if (data is Map<String, dynamic>) return data;
    return {};
  }

  Future<Map<String, dynamic>> getCdpStatus({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/cdpStatus', {
      'accessToken': accessToken,
    });
    if (data is Map<String, dynamic>) return data;
    return {'available': false};
  }

  Future<String> importReplaceRulesJson({
    required String baseUrl,
    required String accessToken,
    required String rawJson,
  }) async {
    final trimmed = rawJson.trim();
    final isArray = trimmed.startsWith('[');
    final env = await _postRawBody(
      baseUrl,
      isArray ? '/saverules' : '/saverule',
      {'accessToken': accessToken},
      trimmed,
    );
    return (env['errorMsg'] ?? '导入成功').toString();
  }

  // ===== NAS 本地仓库 (/vol4/1000/阅读) =====

  Future<Map<String, dynamic>> getLibraryStatus({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/library/status', {
      'accessToken': accessToken,
    });
    if (data is Map) return Map<String, dynamic>.from(data);
    return {'ok': false};
  }

  Future<NasLibraryListing> listNasLibrary({
    required String baseUrl,
    required String accessToken,
    String path = '',
    String query = '',
    bool recursive = false,
  }) async {
    final data = await _get(
      baseUrl,
      '/library/list',
      {
        'accessToken': accessToken,
        'path': path,
        if (query.isNotEmpty) 'q': query,
        'recursive': recursive ? '1' : '0',
      },
      timeout: const Duration(seconds: 40),
    );
    if (data is Map) {
      return NasLibraryListing.fromJson(Map<String, dynamic>.from(data));
    }
    return const NasLibraryListing();
  }

  Future<({BookItem book, List<ChapterItem> chapters})> openNasLibraryItem({
    required String baseUrl,
    required String accessToken,
    required String path,
    bool addToShelf = true,
  }) async {
    final data = await _postForm(
      baseUrl,
      '/library/open',
      {
        'accessToken': accessToken,
        'path': path,
        'addToShelf': addToShelf ? '1' : '0',
      },
      timeout: const Duration(seconds: 45),
    );
    if (data is Map) {
      final bookMap = data['book'];
      final chList = data['chapters'];
      final book = bookMap is Map
          ? BookItem.fromJson(Map<String, dynamic>.from(bookMap))
          : BookItem(bookUrl: 'nas://$path', name: path.split('/').last, origin: 'loc_book');
      final chapters = chList is List
          ? [
              for (var i = 0; i < chList.length; i++)
                if (chList[i] is Map)
                  ChapterItem.fromJson(
                    Map<String, dynamic>.from(chList[i] as Map),
                    i,
                  ),
            ]
          : <ChapterItem>[];
      return (book: book, chapters: chapters);
    }
    throw ApiException('无法打开 NAS 仓库书籍');
  }

  Future<Map<String, dynamic>> uploadToNasLibrary({
    required String baseUrl,
    required String accessToken,
    required String targetDir,
    String? filePath,
    List<int>? bytes,
    required String fileName,
    bool addToShelf = true,
  }) async {
    final safeName = _sanitizeUploadFileName(
      fileName,
      normalizeBookExtension: true,
    );
    final query = <String, String>{
      'accessToken': accessToken,
      'addToShelf': addToShelf ? '1' : '0',
    };
    final cleanDir = targetDir.trim().replaceAll('\\', '/');
    if (cleanDir.isNotEmpty) {
      query['path'] = cleanDir;
    }

    final file = (filePath != null && filePath.isNotEmpty)
        ? File(filePath)
        : null;
    if (file == null && bytes == null) {
      throw ApiException('无法读取待上传文件');
    }

    final data = await _postMultipartFile(
      baseUrl: baseUrl,
      path: '/library/upload',
      query: query,
      fieldName: 'file',
      fileName: safeName,
      file: file,
      bytes: file == null ? bytes : null,
      contentType: _guessBookContentType(safeName),
      timeout: const Duration(minutes: 5),
    );
    if (data is Map) {
      return Map<String, dynamic>.from(data);
    }
    return {};
  }

  Future<void> mkdirNasLibrary({
    required String baseUrl,
    required String accessToken,
    required String path,
  }) async {
    await _postForm(baseUrl, '/library/mkdir', {
      'accessToken': accessToken,
      'path': path,
    });
  }

  Future<void> deleteNasLibraryEntry({
    required String baseUrl,
    required String accessToken,
    required String path,
  }) async {
    await _postForm(baseUrl, '/library/delete', {
      'accessToken': accessToken,
      'path': path,
    });
  }

  // ===== 网文 / 在线漫画归档至 NAS =====

  Future<ArchiveTaskItem> startArchiveToNas({
    required String baseUrl,
    required String accessToken,
    required String bookUrl,
    String format = 'auto',
    bool useReplaceRule = true,
    bool replaceOnShelf = true,
    String targetDir = '归档',
  }) async {
    final data = await _postForm(
      baseUrl,
      '/archive/start',
      {
        'accessToken': accessToken,
        'bookUrl': bookUrl,
        'format': format,
        'useReplaceRule': useReplaceRule ? '1' : '0',
        'replaceOnShelf': replaceOnShelf ? '1' : '0',
        'targetDir': targetDir,
      },
    );
    if (data is Map) {
      return ArchiveTaskItem.fromJson(Map<String, dynamic>.from(data));
    }
    throw ApiException('启动归档任务失败');
  }

  Future<ArchiveTaskItem> getArchiveStatus({
    required String baseUrl,
    required String accessToken,
    required String taskId,
  }) async {
    final data = await _get(baseUrl, '/archive/status', {
      'accessToken': accessToken,
      'taskId': taskId,
    });
    if (data is Map) {
      return ArchiveTaskItem.fromJson(Map<String, dynamic>.from(data));
    }
    throw ApiException('查询归档进度失败');
  }

  Future<List<ArchiveTaskItem>> listArchiveTasks({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/archive/list', {
      'accessToken': accessToken,
    });
    if (data is List) {
      return data
          .whereType<Map>()
          .map((e) => ArchiveTaskItem.fromJson(Map<String, dynamic>.from(e)))
          .toList();
    }
    return [];
  }
}
