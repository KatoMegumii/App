import 'dart:async';
import 'dart:convert';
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
    if (cover.startsWith('baseurl/')) {
      return '$normalizedBase/${cover.substring('baseurl/'.length)}';
    }
    if (cover.startsWith('/')) {
      return '$normalizedBase$cover';
    }
    return cover;
  }

  Uri _buildUri(String baseUrl, String path, [Map<String, String>? query]) {
    final normalized = normalizeBaseUrl(baseUrl);
    final uri = Uri.parse('$normalized/api/$apiVersion$path');
    if (query == null || query.isEmpty) return uri;
    return uri.replace(queryParameters: query);
  }

  dynamic _parseJsonResponse(http.Response response) {
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw ApiException('服务器返回错误 (HTTP ${response.statusCode})');
    }
    final text = utf8.decode(response.bodyBytes);
    if (text.trim().isEmpty) {
      throw ApiException('服务器返回空内容');
    }
    final dynamic decoded = jsonDecode(text);
    if (decoded is! Map<String, dynamic>) {
      return decoded;
    }
    final isSuccess = decoded['isSuccess'] == true;
    if (!isSuccess) {
      final msg = (decoded['errorMsg'] ?? '请求失败').toString();
      final needLogin = msg.contains('NEED_LOGIN') ||
          msg.contains('登录') ||
          msg.toLowerCase().contains('login');
      throw ApiException(msg, needLogin: needLogin);
    }
    return decoded['data'];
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

  Future<dynamic> _postJson(
    String baseUrl,
    String path,
    Map<String, String> query,
    Object body, {
    Duration timeout = _defaultTimeout,
  }) async {
    final uri = _buildUri(baseUrl, path, query);
    final response = await _client
        .post(
          uri,
          headers: {'Content-Type': 'application/json; charset=utf-8'},
          body: jsonEncode(body),
        )
        .timeout(timeout);
    return _parseJsonResponse(response);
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

  Future<Map<String, dynamic>> getUserInfo({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/getUserInfo', {
      'accessToken': accessToken,
    });
    if (data is Map<String, dynamic>) {
      final info = data['userInfo'];
      if (info is Map<String, dynamic>) return info;
      return data;
    }
    return {};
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

  Future<List<BookSourceItem>> getBookSources({
    required String baseUrl,
    required String accessToken,
  }) async {
    final data = await _get(baseUrl, '/getBookSources', {
      'accessToken': accessToken,
    });
    if (data is List) {
      return data
          .whereType<Map<String, dynamic>>()
          .map(BookSourceItem.fromJson)
          .where((s) => s.url.isNotEmpty)
          .toList();
    }
    return [];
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
      'type': forceRefresh ? '1' : '0',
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
}
