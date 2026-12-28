import 'dart:convert';
import '../models/zlib_models.dart';

/// Ported from qgming/zlib-app `DomainPolicy.kt` (ADR-138).
///
/// Rules:
/// - HTTPS only, no port/path/query/userinfo, no IP literal, no single-label host.
/// - Built-in official suffixes trust the exact host and its subdomains.
/// - Built-in community mirrors and user custom mirrors trust the exact host only.
class ZlibDomainPolicy {
  static const List<String> builtInSuffixes = [
    '1lib.sk',
    'article.sk',
    'articles.sk',
    'bookabooki.fi',
    'bookabooki.tw',
    'czechbooks.sk',
    'frenchbooks.sk',
    'german-books.sk',
    'italian-books.sk',
    'japanese-books.sk',
    'lexlib.fi',
    'lexlib.tw',
    'library-access.sk',
    'librella.fi',
    'librella.tw',
    'portuguese-books.sk',
    'spanish-books.sk',
    'thai-books.sk',
    'urdu-books.sk',
    'z-lib.by',
    'z-lib.bz',
    'z-lib.fo',
    'z-lib.gd',
    'z-lib.gl',
    'z-lib.sk',
    'z-library.ec',
    'z-library.gy',
    'z-library.hn',
    'z-library.im',
    'z-library.qa',
    'z-library.sk',
    'z-library.website',
    'z101.by',
    'zlib.bz',
  ];

  /// Ordered by failover priority: dual-route (VPN + direct) hosts first,
  /// followed by fast VPN-reachable official hosts, and DiamWall hosts last.
  static const List<String> defaultProbeHosts = [
    // Tier 1: Dual-route (VPN + Direct) EAPI healthy
    'zlib.bz',
    'librella.tw',
    'lexlib.tw',
    'lexlib.fi',
    'bookabooki.fi',
    'librella.fi',
    'bookabooki.tw',
    // Tier 2: Fast VPN EAPI healthy
    'z-lib.by',
    'z-library.ec',
    'z-library.website',
    'japanese-books.sk',
    'urdu-books.sk',
    'z101.by',
    'thai-books.sk',
    'frenchbooks.sk',
    'german-books.sk',
    'spanish-books.sk',
    'italian-books.sk',
    'portuguese-books.sk',
    'czechbooks.sk',
    'z-lib.gl',
    'z-library.gy',
    // Tier 3: Secondary VPN EAPI healthy
    'articles.sk',
    'article.sk',
    'z-lib.gd',
    'z-library.qa',
    'z-lib.fo',
    'z-library.hn',
    'z-lib.bz',
    'library-access.sk',
    // Tier 4: Active DiamWall official
    'z-library.im',
    'z-lib.sk',
    'z-library.sk',
    '1lib.sk',
  ];

  static const List<String> communityMirrorHosts = [
    'bookroom.lifestyle',
    'bibliotheca.world',
    'bibliotheca.study',
    'bibliotheca.lifestyle',
    'luto.top',
    'bibliotheca.life',
    'anthology.lifestyle',
    'elaborate.monster',
    's0u1.top',
    '26h2.tech',
    'orangerain.space',
    'zouwu.top',
    'xn--t8j0bxa8hymnb.jp',
    '553211.xyz',
    'loves.works',
    'elaborate.quest',
    'elaborate.wtf',
    '9libmirror.tech',
    'shunfei.shop',
    'elaboratethinking.online',
    'bookorg.tech',
    'booook.me',
    '95427279.xyz',
    'zkoo.site',
    '817523.xyz',
    'toffeeboba.com',
    'interflow.ch',
    '110434.xyz',
    '226272.xyz',
    '86110101.xyz',
    '909190.xyz',
    'libb.la',
  ];

  static final Set<String> _communitySet = communityMirrorHosts.toSet();
  static final RegExp _hostPattern = RegExp(
    r'^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?(\.[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?)+$',
  );
  static final RegExp _ipv4Pattern = RegExp(r'^\d{1,3}(\.\d{1,3}){3}$');

  static bool isCommunityMirror(String host) =>
      _communitySet.contains(host.toLowerCase());

  static bool isBuiltIn(String host) {
    final h = host.toLowerCase();
    return builtInSuffixes
        .any((suffix) => h == suffix || h.endsWith('.$suffix'));
  }

  static bool isAllowed(String host, {Set<String> customHosts = const {}}) {
    final h = host.toLowerCase();
    if (isBuiltIn(h) || isCommunityMirror(h)) return true;
    return customHosts.any((c) => c.toLowerCase() == h);
  }

  static bool isKnownDomainFamily(String host) {
    final h = host.toLowerCase().trim();
    if (h.isEmpty) return false;
    return builtInSuffixes
        .any((suffix) => h == suffix || h.endsWith('.$suffix'));
  }

  static String baseUrl(String host) => 'https://$host';

  static bool isStandardHttps(Uri uri) {
    if (uri.scheme.toLowerCase() != 'https') return false;
    if (uri.hasPort && uri.port != 443) return false;
    if (uri.userInfo.isNotEmpty) return false;
    final normalized = normalizeHostInput(uri.host);
    return normalized != null && normalized == uri.host.toLowerCase();
  }

  static String? normalizeHostInput(String? raw) {
    final input = (raw ?? '').trim();
    if (input.isEmpty) return null;
    final lower = input.toLowerCase();

    String hostPart;
    if (lower.startsWith('http://')) {
      return null;
    } else if (lower.startsWith('https://')) {
      final rest = input.substring(8);
      final slash = rest.indexOf('/');
      final withoutPath = slash < 0 ? rest : rest.substring(0, slash);
      final path = slash < 0 ? '' : rest.substring(slash);
      if (path.isNotEmpty && path != '/') return null;
      hostPart = withoutPath;
    } else if (input.contains('://')) {
      return null;
    } else {
      if (input.contains('/')) return null;
      hostPart = input;
    }

    if (hostPart.isEmpty) return null;
    if (hostPart.contains('@') ||
        hostPart.contains(':') ||
        hostPart.contains('?') ||
        hostPart.contains('#')) {
      return null;
    }
    var host = hostPart.toLowerCase();
    while (host.endsWith('.')) {
      host = host.substring(0, host.length - 1);
    }
    if (host.isEmpty || host.contains('..') || host.length > 253) return null;
    if (_ipv4Pattern.hasMatch(host)) return null;
    if (!host.contains('.') || host == 'localhost') return null;
    if (!_hostPattern.hasMatch(host)) return null;
    return host;
  }

  static String? validateCustomHostError(String raw) {
    final host = normalizeHostInput(raw);
    if (host == null) {
      return '域名格式无效：请输入纯 HTTPS 主机名（如 z-lib.gd），不含端口、路径或 IP';
    }
    if (isBuiltIn(host) || isCommunityMirror(host)) {
      return '该域名已在内置列表中，无需重复添加';
    }
    return null;
  }
}

class ZlibImportedCookies {
  final String remixUserId;
  final String remixUserKey;

  const ZlibImportedCookies({
    required this.remixUserId,
    required this.remixUserKey,
  });
}

/// Ported from qgming/zlib-app `CookieImporter.kt`.
/// Supports:
/// 1. Raw Cookie header: `remix_userid=...; remix_userkey=...`
/// 2. JSON object or browser-exported cookie array
/// 3. Netscape `cookies.txt` (including `#HttpOnly_` lines)
class ZlibCookieImporter {
  static const int _maxImportChars = 1024 * 1024;
  static const String _httpOnlyPrefix = '#HttpOnly_';

  static ZlibImportedCookies parse(String raw, {String? expectedHost}) {
    if (raw.length > _maxImportChars) {
      throw const ZlibApiException(
        'Cookie 内容过长，无法解析',
        kind: ZlibErrorKind.parse,
      );
    }
    var text = raw.trim();
    if (text.toLowerCase().startsWith('cookie:')) {
      text = text.substring(7).trim();
    }
    if (text.isEmpty) {
      throw const ZlibApiException(
        'Cookie 内容为空',
        kind: ZlibErrorKind.parse,
      );
    }

    String? host;
    if (expectedHost != null && expectedHost.trim().isNotEmpty) {
      host = ZlibDomainPolicy.normalizeHostInput(expectedHost);
    }

    final List<_ExportedCookie> cookies;
    if (text.startsWith('{') || text.startsWith('[')) {
      cookies = _parseJson(text, host);
    } else if (_looksLikeNetscape(text)) {
      cookies = _parseNetscape(text, host);
    } else {
      cookies = _parseHeader(text);
    }

    if (cookies.isEmpty) {
      throw const ZlibApiException(
        '未识别到 remix_userid 和 remix_userkey，请检查 Cookie 格式',
        kind: ZlibErrorKind.parse,
      );
    }

    // Group by domain (most specific domain first), fallback to domainless entries.
    final grouped = <String?, List<_ExportedCookie>>{};
    for (final c in cookies) {
      grouped.putIfAbsent(c.domain, () => []).add(c);
    }
    final sortedGroups = grouped.entries.toList()
      ..sort((a, b) => (b.key?.length ?? 0).compareTo(a.key?.length ?? 0));

    for (final entry in sortedGroups) {
      String? userId;
      String? userKey;
      for (final item in entry.value) {
        if (item.name == ZlibSession.userIdCookie) userId ??= item.value;
        if (item.name == ZlibSession.userKeyCookie) userKey ??= item.value;
      }
      if (userId != null && userKey != null) {
        return ZlibImportedCookies(remixUserId: userId, remixUserKey: userKey);
      }
    }

    // Also allow combining across all extracted cookies if no single domain matched both.
    String? anyId;
    String? anyKey;
    for (final c in cookies) {
      if (c.name == ZlibSession.userIdCookie) anyId ??= c.value;
      if (c.name == ZlibSession.userKeyCookie) anyKey ??= c.value;
    }
    if (anyId != null && anyKey != null) {
      return ZlibImportedCookies(remixUserId: anyId, remixUserKey: anyKey);
    }

    throw const ZlibApiException(
      'Cookie 缺少 remix_userid 或 remix_userkey',
      kind: ZlibErrorKind.parse,
    );
  }

  static bool _looksLikeNetscape(String text) {
    for (final line in const LineSplitter().convert(text)) {
      final row = line.trimLeft();
      if (row.toLowerCase().startsWith('# netscape http cookie file')) {
        return true;
      }
      final validPrefix =
          !row.startsWith('#') || row.startsWith(_httpOnlyPrefix);
      if (validPrefix && '\t'.allMatches(row).length >= 6) {
        return true;
      }
    }
    return false;
  }

  static _ExportedCookie? _safeCookie(
    String? name,
    String? value,
    String? domain,
  ) {
    final trimmedName = (name ?? '').trim();
    String key;
    if (trimmedName == ZlibSession.userIdCookie) {
      key = ZlibSession.userIdCookie;
    } else if (trimmedName == ZlibSession.userKeyCookie ||
        trimmedName == ZlibSession.userKeyCookieAlt) {
      key = ZlibSession.userKeyCookie;
    } else {
      return null;
    }
    var v = (value ?? '').trim();
    if (v.length >= 2 && v.startsWith('"') && v.endsWith('"')) {
      v = v.substring(1, v.length - 1);
    }
    if (!ZlibSession.isCredentialValue(v)) return null;
    return _ExportedCookie(name: key, value: v, domain: domain);
  }

  static String? _matchingDomain(
    String? rawDomain,
    String? host,
    bool includeSubdomains,
  ) {
    if (rawDomain == null) return null;
    var raw = rawDomain.trim();
    while (raw.startsWith('.')) {
      raw = raw.substring(1);
    }
    final domain = ZlibDomainPolicy.normalizeHostInput(raw);
    if (domain == null) return null;
    if (host == null) return domain;
    if (host == domain || (includeSubdomains && host.endsWith('.$domain'))) {
      return domain;
    }
    return null;
  }

  static List<_ExportedCookie> _parseJson(String text, String? host) {
    try {
      final decoded = jsonDecode(text);
      final target = (decoded is Map && decoded.containsKey('cookies'))
          ? decoded['cookies']
          : decoded;
      final out = <_ExportedCookie>[];
      if (target is Map) {
        for (final e in target.entries) {
          final k = e.key.toString();
          final v = e.value;
          if (v is String || v is num) {
            final c = _safeCookie(k, v.toString(), null);
            if (c != null) out.add(c);
          } else if (v is Map) {
            final row = Map<String, dynamic>.from(v);
            final domain = row.containsKey('domain')
                ? _matchingDomain(
                    row['domain']?.toString(),
                    host,
                    row['hostOnly'] is bool
                        ? !(row['hostOnly'] as bool)
                        : (row['domain']?.toString().startsWith('.') ?? false),
                  )
                : null;
            final c = _safeCookie(k, row['value']?.toString(), domain);
            if (c != null) out.add(c);
          }
        }
      } else if (target is List) {
        for (final item in target) {
          if (item is! Map) continue;
          final row = Map<String, dynamic>.from(item);
          final name = (row['name'] ?? row['key'])?.toString();
          final domain = row.containsKey('domain')
              ? _matchingDomain(
                  row['domain']?.toString(),
                  host,
                  row['hostOnly'] is bool
                      ? !(row['hostOnly'] as bool)
                      : (row['domain']?.toString().startsWith('.') ?? false),
                )
              : null;
          final c = _safeCookie(name, row['value']?.toString(), domain);
          if (c != null) out.add(c);
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  static List<_ExportedCookie> _parseNetscape(String text, String? host) {
    final out = <_ExportedCookie>[];
    for (final line in const LineSplitter().convert(text)) {
      var row = line.trimLeft();
      if (row.startsWith(_httpOnlyPrefix)) {
        row = row.substring(_httpOnlyPrefix.length);
      }
      if (row.isEmpty || row.startsWith('#')) continue;
      final parts = row.split('\t');
      if (parts.length < 7) continue;
      final sub = parts[1].trim().toUpperCase();
      if (sub != 'TRUE' && sub != 'FALSE') continue;
      final domain = _matchingDomain(parts[0], host, sub == 'TRUE');
      if (host != null && domain == null) continue;
      final value = parts.sublist(6).join('\t');
      final c = _safeCookie(parts[5], value, domain);
      if (c != null) out.add(c);
    }
    return out;
  }

  static List<_ExportedCookie> _parseHeader(String text) {
    final out = <_ExportedCookie>[];
    for (final part in text.split(RegExp(r'[;\n]'))) {
      final idx = part.indexOf('=');
      if (idx <= 0) continue;
      final c = _safeCookie(
        part.substring(0, idx),
        part.substring(idx + 1),
        null,
      );
      if (c != null) out.add(c);
    }
    return out;
  }
}

class _ExportedCookie {
  final String name;
  final String value;
  final String? domain;

  const _ExportedCookie({
    required this.name,
    required this.value,
    this.domain,
  });
}
