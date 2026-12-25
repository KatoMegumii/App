import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

class WarehouseSourceItem {
  final String id;
  final String title;
  final String updatedAt;
  final String sourceCount;
  final String version;
  final String flags;
  final String author;
  final String downloads;
  final bool isCollection;
  final String host;

  const WarehouseSourceItem({
    required this.id,
    required this.title,
    this.updatedAt = '',
    this.sourceCount = '',
    this.version = '',
    this.flags = '',
    this.author = '',
    this.downloads = '',
    this.isCollection = true,
    this.host = SourceWarehouseService.defaultPrimaryMirror,
  });

  String jsonUrlForHost(String targetHost) => isCollection
      ? 'https://$targetHost/yuedu/shuyuans/json/id/$id.json'
      : 'https://$targetHost/yuedu/shuyuan/json/id/$id.json';

  String get jsonUrl => jsonUrlForHost(host);
}

class WarehousePageResult {
  final List<WarehouseSourceItem> items;
  final String activeHost;
  final List<String> knownMirrors;

  const WarehousePageResult({
    required this.items,
    required this.activeHost,
    required this.knownMirrors,
  });
}

class WarehouseException implements Exception {
  final String message;

  const WarehouseException(this.message);

  @override
  String toString() => message;
}

class SourceWarehouseService {
  static const String defaultPrimaryMirror = 'www.yck2027.vip';
  static const List<String> defaultMirrors = [
    'www.yck2027.vip',
    'www.yck2026.fun',
  ];
  static const String releasePageUrl = 'https://yckceo.vip/';

  static const String _prefActiveHostKey = 'source_warehouse_active_host_v1';
  static const String _prefCustomHostKey = 'source_warehouse_custom_host_v1';
  static const String _prefDiscoveredMirrorsKey =
      'source_warehouse_discovered_mirrors_v1';

  static const Map<String, String> defaultHeaders = {
    'User-Agent':
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120.0.0.0 Mobile Safari/537.36',
  };

  static const List<String> _blockedKeywords = [
    '已被墙',
    '无法使用',
    '已失效',
    '失效',
  ];

  final http.Client _client;
  final bool _ownsClient;

  SourceWarehouseService({http.Client? client})
      : _client = client ?? http.Client(),
        _ownsClient = client == null;

  void dispose() {
    if (_ownsClient) {
      _client.close();
    }
  }

  static String? normalizeHost(String raw) {
    var trimmed = raw.trim();
    if (trimmed.isEmpty) return null;
    if (!trimmed.contains('://')) {
      trimmed = 'https://$trimmed';
    }
    final uri = Uri.tryParse(trimmed);
    final host = uri?.host.trim().toLowerCase() ?? '';
    if (host.isEmpty || !host.contains('.')) return null;
    if (!RegExp(r'^[a-z0-9.-]+$').hasMatch(host)) return null;
    return host;
  }

  static String stripHtml(String raw) {
    return raw
        .replaceAll(RegExp(r'<[^>]*>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  static bool _looksBlocked(String text) {
    for (final kw in _blockedKeywords) {
      if (text.contains(kw)) return true;
    }
    return false;
  }

  /// Parses active mirror hostnames from the official release page (`yckceo.vip`),
  /// automatically excluding domains marked as blocked/dead (e.g. `www.yckceo.com`).
  static List<String> parseMirrorsFromReleasePage(String html) {
    final result = <String>[];
    final blockedHosts = <String>{};

    void addHost(String? raw, {required bool isBlocked}) {
      final host = normalizeHost(raw ?? '');
      if (host == null) return;
      if (host == 'yckceo.vip' || host == 'www.yckceo.vip') return;
      if (isBlocked) {
        blockedHosts.add(host);
        return;
      }
      if (!blockedHosts.contains(host) && !result.contains(host)) {
        result.add(host);
      }
    }

    // 1. Parse address cards in HTML body first (order matches official priority).
    final itemRegex = RegExp(
      r'<a\b[^>]*class="[^"]*address-item[^"]*"[^>]*>(.*?)</a>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final m in itemRegex.allMatches(html)) {
      final fullTag = m.group(0) ?? '';
      final inner = m.group(1) ?? '';
      final plain = stripHtml(inner);
      final isBlocked = _looksBlocked(plain);

      final hrefMatch = RegExp(
        r'href="(https?://[^"]+)"',
        caseSensitive: false,
      ).firstMatch(fullTag);
      final urlDivMatch = RegExp(
        r'<div class="address-url"[^>]*>(.*?)</div>',
        dotAll: true,
        caseSensitive: false,
      ).firstMatch(inner);

      final rawTarget = hrefMatch?.group(1) ?? stripHtml(urlDivMatch?.group(1) ?? '');
      addHost(rawTarget, isBlocked: isBlocked);
    }

    // 2. Fallback/supplement: parse JSON-LD ItemList if present.
    final ldRegex = RegExp(
      r'<script[^>]*type="application/ld\+json"[^>]*>(.*?)</script>',
      dotAll: true,
      caseSensitive: false,
    );
    for (final m in ldRegex.allMatches(html)) {
      final rawJson = (m.group(1) ?? '').trim();
      if (rawJson.isEmpty) continue;
      try {
        final decoded = jsonDecode(rawJson);
        if (decoded is Map<String, dynamic>) {
          final mainEntity = decoded['mainEntity'];
          if (mainEntity is Map<String, dynamic>) {
            final elements = mainEntity['itemListElement'];
            if (elements is List) {
              for (final el in elements) {
                if (el is! Map) continue;
                final name = (el['name'] ?? '').toString();
                final url = (el['url'] ?? '').toString();
                addHost(url, isBlocked: _looksBlocked(name));
              }
            }
          }
        }
      } catch (_) {
        // Ignore malformed JSON-LD blocks.
      }
    }

    return result;
  }

  static List<WarehouseSourceItem> parseWarehouseHtml(
    String html, {
    required bool isCollection,
    required String host,
  }) {
    final results = <WarehouseSourceItem>[];
    final cardRegex = RegExp(
      r'<div class="ylist"[^>]*>(.*?)</div>\s*</div>',
      dotAll: true,
    );
    final pathSegment = isCollection ? 'shuyuans' : 'shuyuan';

    for (final m in cardRegex.allMatches(html)) {
      final block = m.group(1) ?? '';
      final linkMatch = RegExp(
        'href="/yuedu/$pathSegment/content/id/(\\d+)\\.html"[^>]*>(.*?)</a>',
        dotAll: true,
      ).firstMatch(block);
      if (linkMatch == null) continue;

      final id = linkMatch.group(1) ?? '';
      final title = stripHtml(linkMatch.group(2) ?? '');
      if (id.isEmpty || title.isEmpty) continue;

      final timeMatch = RegExp(
        r'<p class="m-right"[^>]*>(.*?)</p>',
        dotAll: true,
      ).firstMatch(block);
      final updatedAt = stripHtml(timeMatch?.group(1) ?? '');

      final badges = RegExp(
        r'<span class="layui-badge-rim[^"]*"[^>]*>(.*?)</span>',
        dotAll: true,
      ).allMatches(block).map((b) => stripHtml(b.group(1) ?? '')).toList();

      var sourceCount = '';
      var version = '';
      var flags = '';
      var author = '';
      var downloads = '';

      for (final b in badges) {
        if (b.startsWith('源数量:')) {
          sourceCount = b;
        } else if (b.contains('.X')) {
          version = b;
        } else if (b.startsWith('用户:')) {
          author = b;
        } else if (b.startsWith('下载:')) {
          downloads = b;
        } else if (b.isNotEmpty) {
          flags = b;
        }
      }

      results.add(
        WarehouseSourceItem(
          id: id,
          title: title,
          updatedAt: updatedAt,
          sourceCount: sourceCount,
          version: version,
          flags: flags,
          author: author,
          downloads: downloads,
          isCollection: isCollection,
          host: host,
        ),
      );
    }
    return results;
  }

  Future<String?> loadActiveHost() async {
    final prefs = await SharedPreferences.getInstance();
    return normalizeHost(prefs.getString(_prefActiveHostKey) ?? '');
  }

  Future<String?> loadCustomHost() async {
    final prefs = await SharedPreferences.getInstance();
    return normalizeHost(prefs.getString(_prefCustomHostKey) ?? '');
  }

  Future<void> saveActiveHost(String host) async {
    final normalized = normalizeHost(host);
    if (normalized == null) return;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_prefActiveHostKey, normalized);
  }

  Future<void> saveCustomHost(String? rawHost) async {
    final prefs = await SharedPreferences.getInstance();
    final normalized = normalizeHost(rawHost ?? '');
    if (normalized == null) {
      await prefs.remove(_prefCustomHostKey);
    } else {
      await prefs.setString(_prefCustomHostKey, normalized);
      await prefs.setString(_prefActiveHostKey, normalized);
    }
  }

  Future<List<String>> loadKnownMirrors() async {
    final prefs = await SharedPreferences.getInstance();
    final custom = normalizeHost(prefs.getString(_prefCustomHostKey) ?? '');
    final active = normalizeHost(prefs.getString(_prefActiveHostKey) ?? '');
    final discovered = prefs.getStringList(_prefDiscoveredMirrorsKey) ?? const [];

    final hosts = <String>[];
    void addUnique(String? h) {
      final normalized = normalizeHost(h ?? '');
      if (normalized != null && !hosts.contains(normalized)) {
        hosts.add(normalized);
      }
    }

    addUnique(custom);
    addUnique(active);
    for (final h in discovered) {
      addUnique(h);
    }
    for (final h in defaultMirrors) {
      addUnique(h);
    }
    return hosts;
  }

  Future<List<String>> discoverMirrorsFromReleasePage() async {
    final res = await _client
        .get(Uri.parse(releasePageUrl), headers: defaultHeaders)
        .timeout(const Duration(seconds: 10));
    if (res.statusCode < 200 || res.statusCode >= 300) {
      throw WarehouseException('发布页返回错误 (HTTP ${res.statusCode})');
    }
    final html = utf8.decode(res.bodyBytes, allowMalformed: true);
    final parsed = parseMirrorsFromReleasePage(html);
    if (parsed.isEmpty) {
      throw const WarehouseException('未能从发布页解析到可用镜像地址');
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_prefDiscoveredMirrorsKey, parsed);
    return parsed;
  }

  Future<List<String>> _buildCandidates({String? preferredHost}) async {
    final known = await loadKnownMirrors();
    final ordered = <String>[];
    final pref = normalizeHost(preferredHost ?? '');
    if (pref != null) ordered.add(pref);
    for (final h in known) {
      if (!ordered.contains(h)) ordered.add(h);
    }
    return ordered;
  }

  Future<WarehousePageResult> fetchPage({
    required bool isCollection,
    required String orderBy,
    required int page,
    String query = '',
    String? preferredHost,
    bool allowDiscoveryOnFailure = true,
  }) async {
    final params = <String, String>{
      'order1': orderBy,
      'order2': '1',
      'page': page.toString(),
    };
    if (!isCollection) {
      params['ver'] = '3';
    }
    final trimmedQuery = query.trim();
    if (trimmedQuery.isNotEmpty) {
      params['keys'] = trimmedQuery;
    }

    final path =
        isCollection ? '/yuedu/shuyuans/index.html' : '/yuedu/shuyuan/index.html';

    final candidates = await _buildCandidates(preferredHost: preferredHost);
    final tried = <String>{};
    Object? lastError;

    Future<WarehousePageResult?> tryHosts(Iterable<String> hosts) async {
      for (final host in hosts) {
        if (!tried.add(host)) continue;
        try {
          final uri = Uri.https(host, path, params);
          final res = await _client
              .get(uri, headers: defaultHeaders)
              .timeout(const Duration(seconds: 14));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            throw WarehouseException('HTTP ${res.statusCode}');
          }
          final html = utf8.decode(res.bodyBytes, allowMalformed: true);
          final parsed = parseWarehouseHtml(
            html,
            isCollection: isCollection,
            host: host,
          );
          // Guard against ISP block/hijack pages that return HTTP 200 HTML
          // without warehouse markup on an unfiltered first-page load.
          if (parsed.isEmpty &&
              page == 1 &&
              trimmedQuery.isEmpty &&
              !html.contains('/yuedu/') &&
              !html.contains('ylist')) {
            throw const WarehouseException('页面结构异常，可能被网络拦截');
          }
          await saveActiveHost(host);
          final updatedKnown = await loadKnownMirrors();
          return WarehousePageResult(
            items: parsed,
            activeHost: host,
            knownMirrors: updatedKnown,
          );
        } catch (e) {
          lastError = e;
        }
      }
      return null;
    }

    final firstTry = await tryHosts(candidates);
    if (firstTry != null) return firstTry;

    if (allowDiscoveryOnFailure) {
      try {
        final discovered = await discoverMirrorsFromReleasePage();
        final secondTry = await tryHosts(discovered);
        if (secondTry != null) return secondTry;
      } catch (_) {
        // Keep the original warehouse error if discovery also fails.
      }
    }

    throw WarehouseException(_formatFailureMessage(tried.toList(), lastError));
  }

  Future<String> fetchSourceJson({
    required WarehouseSourceItem item,
    String? preferredHost,
  }) async {
    final candidates = await _buildCandidates(
      preferredHost: preferredHost ?? item.host,
    );
    if (!candidates.contains(item.host)) {
      candidates.insert(0, item.host);
    }

    final tried = <String>{};
    Object? lastError;

    Future<String?> tryHosts(Iterable<String> hosts) async {
      for (final host in hosts) {
        if (!tried.add(host)) continue;
        try {
          final uri = Uri.parse(item.jsonUrlForHost(host));
          final res = await _client
              .get(uri, headers: defaultHeaders)
              .timeout(const Duration(seconds: 25));
          if (res.statusCode < 200 || res.statusCode >= 300) {
            throw WarehouseException('HTTP ${res.statusCode}');
          }
          final raw = utf8.decode(res.bodyBytes, allowMalformed: true).trim();
          if (raw.isEmpty || (!raw.startsWith('[') && !raw.startsWith('{'))) {
            throw const WarehouseException('返回的书源内容不是有效 JSON');
          }
          await saveActiveHost(host);
          return raw;
        } catch (e) {
          lastError = e;
        }
      }
      return null;
    }

    final firstTry = await tryHosts(candidates);
    if (firstTry != null) return firstTry;

    try {
      final discovered = await discoverMirrorsFromReleasePage();
      final secondTry = await tryHosts(discovered);
      if (secondTry != null) return secondTry;
    } catch (_) {
      // Ignore discovery failure and report original error.
    }

    throw WarehouseException(_formatFailureMessage(tried.toList(), lastError));
  }

  static String _formatFailureMessage(List<String> triedHosts, Object? error) {
    final hostText = triedHosts.isEmpty ? '无' : triedHosts.join('、');
    final reason = switch (error) {
      HandshakeException _ => 'TLS 证书校验失败（域名可能已失效或被网络拦截）',
      TimeoutException _ => '连接超时',
      SocketException _ => '网络连接失败或域名无法解析',
      WarehouseException e => e.message,
      _ => error?.toString() ?? '未知网络错误',
    };
    return '源仓库连接失败：$reason\n已尝试节点：$hostText\n可点击右上角切换镜像地址或稍后重试。';
  }
}
