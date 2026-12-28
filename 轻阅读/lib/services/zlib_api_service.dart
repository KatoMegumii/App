import 'dart:async';
import 'dart:convert';
import 'dart:io';
import '../models/zlib_models.dart';
import 'zlib_domain_policy.dart';

class ZlibDownloadCancelToken {
  bool _cancelled = false;
  HttpClient? _activeClient;

  bool get isCancelled => _cancelled;

  void attachClient(HttpClient client) {
    _activeClient = client;
    if (_cancelled) {
      client.close(force: true);
    }
  }

  void cancel() {
    _cancelled = true;
    _activeClient?.close(force: true);
  }
}

class ZlibDownloadedFile {
  final File file;
  final String fileName;
  final int bytesWritten;

  const ZlibDownloadedFile({
    required this.file,
    required this.fileName,
    required this.bytesWritten,
  });
}

/// Z-Library EAPI client ported from qgming/zlib-app.
///
/// Key protocol invariants (see zlib-app `docs/EAPI.md`):
/// - HTTPS only, host validated against [ZlibDomainPolicy].
/// - Always sends desktop Chrome `User-Agent`, `Accept: application/json`,
///   and `source: android` (required by `/eapi/book/search`).
/// - Parses JSON envelope `{ "success": 0|1, "error": "..." }` before HTTP status.
/// - Downloads support both 302 redirect and 200 JSON `file.downloadLink`;
///   credentials (`Cookie`, `remix-userid`, `remix-userkey`) are stripped before
///   following CDN links.
class ZlibApiService {
  static const String userAgent =
      'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 '
      '(KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

  static const String _acceptJson = 'application/json';
  static const String _sourceHeader = 'source';
  static const String _sourceAndroid = 'android';
  static const String _remixUserIdHeader = 'remix-userid';
  static const String _remixUserKeyHeader = 'remix-userkey';

  static final RegExp _safeIdPattern = RegExp(r'^[A-Za-z0-9]{1,32}$');
  static final RegExp _safeNumericId = RegExp(r'^[0-9]{1,32}$');
  static final RegExp _safeHashPattern = RegExp(r'^[A-Za-z0-9]{1,64}$');
  static final RegExp _safeExtPattern = RegExp(r'^[a-z0-9]{1,20}$');

  static bool isSafeRef(String id, String hash) =>
      _safeIdPattern.hasMatch(id) && _safeHashPattern.hasMatch(hash);

  // ------------------------------------------------------------------ Domains

  Future<ZlibDomainCheck> probeHost(
    String rawHost, {
    Set<String> customHosts = const {},
    bool allowUnlisted = false,
    Duration timeout = const Duration(seconds: 8),
  }) async {
    final host = ZlibDomainPolicy.normalizeHostInput(rawHost);
    if (host == null) {
      return ZlibDomainCheck(
        host: rawHost,
        status: ZlibDomainStatus.invalid,
        detail: '域名格式无效',
        checkedAt: DateTime.now(),
      );
    }
    if (!allowUnlisted &&
        !ZlibDomainPolicy.isAllowed(host, customHosts: customHosts)) {
      return ZlibDomainCheck(
        host: host,
        status: ZlibDomainStatus.invalid,
        detail: '不在允许域名列表中',
        checkedAt: DateTime.now(),
      );
    }

    final sw = Stopwatch()..start();
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      var respondingHost = host;
      final visited = <String>{host};
      const maxRedirects = 3;

      while (true) {
        final uri = Uri.parse('https://$respondingHost/eapi/info/domains');
        final req = await client.getUrl(uri).timeout(timeout);
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        req.headers.set(HttpHeaders.acceptHeader, _acceptJson);
        final resp = await req.close().timeout(timeout);

        if (_isRedirectStatus(resp.statusCode)) {
          await resp.drain<void>();
          if (_isDiamWallResponse(resp)) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.diamwall,
              detail: 'DiamWall 人机验证',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          if (visited.length > maxRedirects) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.redirectLoop,
              detail: '重定向次数过多',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          final location = resp.headers.value(HttpHeaders.locationHeader);
          if (location == null || location.trim().isEmpty) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.httpError,
              detail: 'HTTP ${resp.statusCode} 缺少跳转地址',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          final nextUri = uri.resolve(location.trim());
          if (!ZlibDomainPolicy.isStandardHttps(nextUri)) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.invalid,
              detail: '跳转到非 HTTPS 目标',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          final nextHost = ZlibDomainPolicy.normalizeHostInput(nextUri.host);
          if (nextHost == null) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.invalid,
              detail: '重定向主机无效',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          if (!visited.add(nextHost)) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.redirectLoop,
              detail: '发生重定向循环',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          respondingHost = nextHost;
          continue;
        }

        final body = await _readBoundedUtf8(resp, maxBytes: 256 * 1024)
            .timeout(timeout);
        final code = resp.statusCode;

        if (code == 513 ||
            code == 517 ||
            body.toLowerCase().contains('diamwall')) {
          return ZlibDomainCheck(
            host: host,
            status: ZlibDomainStatus.diamwall,
            detail: 'HTTP $code · DiamWall',
            respondingHost: respondingHost,
            checkedAt: DateTime.now(),
          );
        }

        final root = _tryDecodeMap(body);
        if (code >= 200 && code < 300 && root != null) {
          final success = _asInt(root['success']);
          final domains = _extractDomainsList(root);
          if (success == 1 && domains != null) {
            final isTrusted = ZlibDomainPolicy.isAllowed(
              respondingHost,
              customHosts: customHosts,
            );
            if (isTrusted ||
                domains.any(ZlibDomainPolicy.isKnownDomainFamily)) {
              sw.stop();
              final latency = sw.elapsedMilliseconds.clamp(1, 99999);
              final discovered = <String>{};
              if (respondingHost != host &&
                  !ZlibDomainPolicy.isAllowed(respondingHost,
                      customHosts: customHosts) &&
                  !_isLikelyThirdPartyProxy(respondingHost)) {
                discovered.add(respondingHost);
              }
              for (final rawD in domains) {
                final norm = ZlibDomainPolicy.normalizeHostInput(rawD);
                if (norm != null &&
                    !ZlibDomainPolicy.isAllowed(norm,
                        customHosts: customHosts) &&
                    !_isLikelyThirdPartyProxy(norm)) {
                  discovered.add(norm);
                }
              }
              return ZlibDomainCheck(
                host: host,
                status: ZlibDomainStatus.healthy,
                detail: respondingHost != host ? '跳转至 $respondingHost' : '',
                respondingHost: respondingHost,
                latencyMs: latency,
                discoveredHosts: discovered.toList(),
                checkedAt: DateTime.now(),
              );
            }
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.invalid,
              detail: '域名族校验未通过',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
          if (success == 0) {
            return ZlibDomainCheck(
              host: host,
              status: ZlibDomainStatus.httpError,
              detail: 'HTTP $code · success:0',
              respondingHost: respondingHost,
              checkedAt: DateTime.now(),
            );
          }
        }

        if (_looksLikeHtml(body)) {
          return ZlibDomainCheck(
            host: host,
            status: ZlibDomainStatus.challenged,
            detail: 'HTML 人机验证页',
            respondingHost: respondingHost,
            checkedAt: DateTime.now(),
          );
        }

        return ZlibDomainCheck(
          host: host,
          status: ZlibDomainStatus.httpError,
          detail: code >= 200 && code < 300 ? '非 JSON 响应' : 'HTTP $code',
          respondingHost: respondingHost,
          checkedAt: DateTime.now(),
        );
      }
    } on TimeoutException {
      return ZlibDomainCheck(
        host: host,
        status: ZlibDomainStatus.networkError,
        detail: '连接超时',
        checkedAt: DateTime.now(),
      );
    } on HandshakeException {
      return ZlibDomainCheck(
        host: host,
        status: ZlibDomainStatus.networkError,
        detail: 'TLS 证书/握手失败',
        checkedAt: DateTime.now(),
      );
    } on SocketException catch (e) {
      return ZlibDomainCheck(
        host: host,
        status: ZlibDomainStatus.networkError,
        detail: e.osError?.message ?? '无法连接',
        checkedAt: DateTime.now(),
      );
    } catch (_) {
      return ZlibDomainCheck(
        host: host,
        status: ZlibDomainStatus.networkError,
        detail: '网络异常',
        checkedAt: DateTime.now(),
      );
    } finally {
      client.close(force: true);
    }
  }

  Future<ZlibDomainCheck?> probeFirstHealthy(
    List<String> hosts, {
    Set<String> customHosts = const {},
    int concurrency = 8,
    void Function(ZlibDomainCheck check)? onEach,
  }) async {
    final unique = hosts.toSet().toList();
    if (unique.isEmpty) return null;
    final winner = Completer<ZlibDomainCheck?>();
    var cursor = 0;

    Future<void> worker() async {
      while (!winner.isCompleted && cursor < unique.length) {
        final host = unique[cursor++];
        final check = await probeHost(host, customHosts: customHosts);
        onEach?.call(check);
        if (check.isHealthy && !winner.isCompleted) {
          winner.complete(check);
          return;
        }
      }
    }

    await Future.wait(
      List.generate(concurrency.clamp(1, unique.length), (_) => worker()),
    );
    if (!winner.isCompleted) {
      winner.complete(null);
    }
    return winner.future;
  }

  Future<List<ZlibDomainCheck>> probeAll(
    List<String> hosts, {
    Set<String> customHosts = const {},
    int concurrency = 8,
    void Function(ZlibDomainCheck check)? onEach,
  }) async {
    final unique = hosts.toSet().toList();
    final results = <ZlibDomainCheck>[];
    var cursor = 0;

    Future<void> worker() async {
      while (cursor < unique.length) {
        final host = unique[cursor++];
        final check = await probeHost(host, customHosts: customHosts);
        results.add(check);
        onEach?.call(check);
      }
    }

    await Future.wait(
      List.generate(concurrency.clamp(1, unique.length), (_) => worker()),
    );
    return results;
  }

  // ------------------------------------------------------------------ Auth

  Future<ZlibSession> login({
    required String host,
    required String email,
    required String password,
    Set<String> customHosts = const {},
  }) async {
    final exchange = await _execute(
      host: host,
      path: '/eapi/user/login',
      form: [
        MapEntry('email', email.trim()),
        MapEntry('password', password),
      ],
      customHosts: customHosts,
      allowRetry: false,
    );
    final root = exchange.root;
    final user = _asMap(root['user']);
    final cookies = _parseSetCookies(exchange.setCookies);

    final userId = _asString(user?['id']) ??
        cookies[ZlibSession.userIdCookie] ??
        _asString(root['remix_userid']) ??
        _asString(root['user_id']) ??
        '';
    final userKey = _asString(user?['remix_userkey']) ??
        _asString(user?['remix_user_key']) ??
        cookies[ZlibSession.userKeyCookie] ??
        cookies[ZlibSession.userKeyCookieAlt] ??
        _asString(root['remix_userkey']) ??
        _asString(root['remix_user_key']) ??
        '';

    if (!ZlibSession.isCredentialValue(userId) ||
        !ZlibSession.isCredentialValue(userKey)) {
      throw const ZlibApiException(
        '登录响应缺少凭据（remix_userid / remix_userkey），请尝试 Cookie 导入',
        kind: ZlibErrorKind.parse,
      );
    }

    return ZlibSession(
      remixUserId: userId,
      remixUserKey: userKey,
      domain: exchange.responseHost,
      email: _asString(user?['email']) ?? email.trim(),
      name: _asString(user?['name']) ?? '',
    );
  }

  Future<ZlibSession> fetchProfile(
    ZlibSession session, {
    String? overrideHost,
    Set<String> customHosts = const {},
  }) async {
    final host = overrideHost ?? session.domain;
    final exchange = await _execute(
      host: host,
      path: '/eapi/user/profile',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    final user = _asMap(exchange.root['user']) ?? exchange.root;
    final used = _asInt(user['downloads_today']) ??
        _asInt(user['dailyDownloadsCount']);
    final limit =
        _asInt(user['downloads_limit']) ?? _asInt(user['dailyDownloadLimit']);
    final personal = _extractPersonalDomains(user);
    return session.copyWith(
      domain: exchange.responseHost,
      name: _asString(user['name']) ?? session.name,
      email: _asString(user['email']) ?? session.email,
      isPremium: _asBool(user['isPremium']),
      downloadsToday: used,
      downloadsLimit: limit,
      personalDomains: personal.isNotEmpty ? personal : session.personalDomains,
    );
  }

  /// Fetches a remote mirror list (JSON object/array or plain text lines) anonymously.
  /// Never sends any Z-Library account credentials.
  Future<List<String>> fetchMirrorSubscription(
    String rawUrl, {
    Duration timeout = const Duration(seconds: 15),
  }) async {
    final trimmed = rawUrl.trim();
    final uri = Uri.tryParse(trimmed);
    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        uri.host.isEmpty) {
      throw const ZlibApiException(
        '订阅地址无效，请输入完整的 https:// 或局域网 http:// 链接',
        kind: ZlibErrorKind.parse,
      );
    }

    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(uri).timeout(timeout);
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, 'application/json, text/plain, */*');
      final resp = await req.close().timeout(timeout);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        await resp.drain<void>();
        throw ZlibApiException(
          '拉取镜像订阅失败（HTTP ${resp.statusCode}）',
          kind: ZlibErrorKind.server,
          httpStatus: resp.statusCode,
        );
      }
      final body =
          await _readBoundedUtf8(resp, maxBytes: 512 * 1024).timeout(timeout);
      final hosts = parseMirrorSubscriptionText(body);
      if (hosts.isEmpty) {
        throw const ZlibApiException(
          '订阅内容中未解析到有效 HTTPS 镜像域名',
          kind: ZlibErrorKind.parse,
        );
      }
      return hosts;
    } on ZlibApiException {
      rethrow;
    } on TimeoutException {
      throw const ZlibApiException(
        '拉取镜像订阅超时，请检查网络连接',
        kind: ZlibErrorKind.network,
      );
    } on SocketException catch (e) {
      throw ZlibApiException(
        '无法连接订阅地址：${e.osError?.message ?? '网络异常'}',
        kind: ZlibErrorKind.network,
      );
    } finally {
      client.close(force: true);
    }
  }

  /// Pure parser for remote mirror subscription payloads.
  /// Supports:
  /// 1. JSON array: `["z-lib.gd", "https://zlib.bz"]`
  /// 2. JSON object: `{"mirrors": [...], "domains": [...], "official": [...], "community": [...]}`
  /// 3. Plain text: one host or URL per line (`#` comments ignored)
  static List<String> parseMirrorSubscriptionText(String raw) {
    final cleaned = raw.replaceFirst('\uFEFF', '').trim();
    if (cleaned.isEmpty) return const [];
    final out = <String>[];
    final seen = <String>{};

    void addCandidate(dynamic item) {
      if (item == null) return;
      if (item is String) {
        final norm = ZlibDomainPolicy.normalizeHostInput(item);
        if (norm != null && seen.add(norm)) out.add(norm);
      } else if (item is Map) {
        for (final key in const ['domain', 'host', 'url']) {
          final v = item[key];
          if (v is String) {
            final norm = ZlibDomainPolicy.normalizeHostInput(v);
            if (norm != null && seen.add(norm)) out.add(norm);
          }
        }
      }
    }

    if (cleaned.startsWith('{') || cleaned.startsWith('[')) {
      try {
        final decoded = jsonDecode(cleaned);
        if (decoded is List) {
          for (final item in decoded) {
            addCandidate(item);
          }
        } else if (decoded is Map) {
          for (final key in const [
            'mirrors',
            'domains',
            'hosts',
            'official',
            'community',
          ]) {
            final v = decoded[key];
            if (v is List) {
              for (final item in v) {
                addCandidate(item);
              }
            }
          }
        }
        return out;
      } catch (_) {
        // Fall through to line-by-line parsing if malformed JSON.
      }
    }

    for (final line in const LineSplitter().convert(cleaned)) {
      final trimmed = line.trim();
      if (trimmed.isEmpty ||
          trimmed.startsWith('#') ||
          trimmed.startsWith('//')) {
        continue;
      }
      final token = trimmed.split(RegExp(r'[\s,]+')).first;
      addCandidate(token);
    }
    return out;
  }

  static List<String> _extractPersonalDomains(Map<String, dynamic> user) {
    final raw = user['personalDomains'] ?? user['personal_domains'];
    if (raw is! List) return const [];
    final out = <String>[];
    final seen = <String>{};
    for (final item in raw) {
      String? candidate;
      if (item is String) {
        candidate = item;
      } else if (item is Map) {
        candidate = _asString(item['domain']) ??
            _asString(item['host']) ??
            _asString(item['url']);
      }
      final norm = ZlibDomainPolicy.normalizeHostInput(candidate);
      if (norm != null && seen.add(norm)) {
        out.add(norm);
      }
    }
    return out;
  }

  static bool _isLikelyThirdPartyProxy(String host) {
    final h = host.toLowerCase();
    return h.endsWith('.workers.dev') ||
        h.endsWith('.pages.dev') ||
        h.endsWith('.vercel.app') ||
        h.endsWith('.netlify.app');
  }

  // ------------------------------------------------------------------ Feeds & Search

  Future<List<ZlibBook>> mostPopular({
    required String host,
    ZlibSession? session,
    Set<String> customHosts = const {},
  }) async {
    final exchange = await _execute(
      host: host,
      path: '/eapi/book/most-popular',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    return _parseBookList(exchange.root);
  }

  Future<List<ZlibBook>> recommended({
    required String host,
    required ZlibSession session,
    Set<String> customHosts = const {},
  }) async {
    final exchange = await _execute(
      host: host,
      path: '/eapi/user/book/recommended',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    return _parseBookList(exchange.root);
  }

  Future<List<ZlibBook>> recentlyAdded({
    required String host,
    ZlibSession? session,
    Set<String> customHosts = const {},
  }) async {
    final exchange = await _execute(
      host: host,
      path: '/eapi/book/recently',
      isGet: true,
      session: session,
      customHosts: customHosts,
      allowRetry: false,
    );
    return _parseBookList(exchange.root);
  }

  Future<ZlibFilterOptions> searchFilterOptions({
    required String host,
    Set<String> customHosts = const {},
  }) async {
    final results = await Future.wait([
      _execute(
        host: host,
        path: '/eapi/info/languages',
        isGet: true,
        customHosts: customHosts,
      ),
      _execute(
        host: host,
        path: '/eapi/info/extensions',
        isGet: true,
        customHosts: customHosts,
      ),
    ]);
    final langMap = _asMap(results[0].root['languages']);
    final extRaw = results[1].root['extensions'];
    if (langMap == null || extRaw is! List) {
      return ZlibFilterOptions.fallback;
    }

    final langs = <ZlibSearchLanguage>[];
    for (final entry in langMap.entries) {
      final code = entry.key.trim().toLowerCase();
      final label = entry.value?.toString().trim() ?? '';
      if (code.isNotEmpty && code.length <= 80 && label.isNotEmpty) {
        langs.add(ZlibSearchLanguage(
          code: code,
          name: ZlibBook.localizedLanguageName(code) != code
              ? ZlibBook.localizedLanguageName(code)
              : label,
        ));
      }
    }
    // Pin common languages to the top for fast selection.
    const pinnedLangs = ['chinese', 'english', 'japanese', 'korean'];
    langs.sort((a, b) {
      final ai = pinnedLangs.indexOf(a.code);
      final bi = pinnedLangs.indexOf(b.code);
      if (ai >= 0 && bi >= 0) return ai.compareTo(bi);
      if (ai >= 0) return -1;
      if (bi >= 0) return 1;
      return a.name.compareTo(b.name);
    });

    final exts = <String>[];
    final seenExt = <String>{};
    for (final item in extRaw) {
      final ext = item?.toString().trim().toLowerCase() ?? '';
      if (_safeExtPattern.hasMatch(ext) && seenExt.add(ext)) {
        exts.add(ext);
      }
    }
    // Put NAS-readable formats first.
    const pinnedExts = ['epub', 'txt', 'cbz', 'zip', 'pdf', 'mobi', 'azw3'];
    exts.sort((a, b) {
      final ai = pinnedExts.indexOf(a);
      final bi = pinnedExts.indexOf(b);
      if (ai >= 0 && bi >= 0) return ai.compareTo(bi);
      if (ai >= 0) return -1;
      if (bi >= 0) return 1;
      return a.compareTo(b);
    });

    if (langs.isEmpty || exts.isEmpty) return ZlibFilterOptions.fallback;
    return ZlibFilterOptions(languages: langs, extensions: exts);
  }

  Future<ZlibBookPage> search({
    required String host,
    required String message,
    ZlibSearchFilter filter = const ZlibSearchFilter(),
    int page = 1,
    int limit = 50,
    ZlibSession? session,
    Set<String> customHosts = const {},
  }) async {
    final requestedPage = page < 1 ? 1 : page;
    final form = <MapEntry<String, String>>[
      MapEntry('message', message.trim()),
      MapEntry('page', requestedPage.toString()),
      MapEntry('limit', limit.clamp(1, 50).toString()),
    ];
    if (filter.exact) form.add(const MapEntry('e', '1'));
    if (filter.yearFrom != null) {
      form.add(MapEntry('yearFrom', filter.yearFrom.toString()));
    }
    if (filter.yearTo != null) {
      form.add(MapEntry('yearTo', filter.yearTo.toString()));
    }
    if (filter.sort.wireValue != null) {
      form.add(MapEntry('order', filter.sort.wireValue!));
    }
    for (final lang in filter.languages) {
      form.add(MapEntry('languages[]', lang.trim().toLowerCase()));
    }
    for (final ext in filter.extensions) {
      form.add(MapEntry('extensions[]', ext.trim().toLowerCase()));
    }

    try {
      final exchange = await _execute(
        host: host,
        path: '/eapi/book/search',
        form: form,
        session: session,
        customHosts: customHosts,
      );
      return _parseBookPage(exchange.root, requestedPage);
    } on ZlibApiException catch (e) {
      final lower = e.message.toLowerCase();
      if (e.kind == ZlibErrorKind.server &&
          (lower == 'access denied' || e.message.trim() == '拒绝访问')) {
        throw const ZlibApiException(
          'Z-Library 拒绝了本次搜索请求，请尝试登录后重试或切换其他镜像',
          kind: ZlibErrorKind.searchRefused,
        );
      }
      rethrow;
    }
  }

  // ------------------------------------------------------------------ Detail, Formats, Similar, Favorites

  Future<ZlibBook> bookDetail({
    required String host,
    required String id,
    required String hash,
    ZlibSession? session,
    Set<String> customHosts = const {},
  }) async {
    if (!isSafeRef(id, hash)) {
      throw const ZlibApiException('无效的图书 ID 或 Hash', kind: ZlibErrorKind.parse);
    }
    final exchange = await _execute(
      host: host,
      path: '/eapi/book/$id/$hash',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    final obj = _asMap(exchange.root['book']) ?? exchange.root;
    final book = _mapBook(obj);
    if (book == null) {
      throw const ZlibApiException('图书详情解析失败', kind: ZlibErrorKind.parse);
    }
    return book;
  }

  Future<List<ZlibBookFormat>> bookFormats({
    required String host,
    required String id,
    required String hash,
    required ZlibSession session,
    Set<String> customHosts = const {},
  }) async {
    if (!isSafeRef(id, hash)) {
      throw const ZlibApiException('无效的图书标识', kind: ZlibErrorKind.parse);
    }
    final exchange = await _execute(
      host: host,
      path: '/eapi/book/$id/$hash/formats',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    final rows = exchange.root['books'];
    if (rows is! List) return [];
    final seen = <String>{};
    final out = <ZlibBookFormat>[];
    for (final item in rows) {
      final row = _asMap(item);
      if (row == null) continue;
      final fid = _asString(row['id']) ?? '';
      final fhash = _asString(row['hash']) ?? '';
      final ext = (_asString(row['extension']) ?? '').trim().toLowerCase();
      if (!isSafeRef(fid, fhash) || !_safeExtPattern.hasMatch(ext)) continue;
      final ref = '$fid:$fhash';
      if (!seen.add(ref)) continue;
      out.add(ZlibBookFormat(
        id: fid,
        hash: fhash,
        extension: ext,
        sizeBytes: _asInt(row['filesize']),
        sizeText: _asString(row['filesizeString']) ?? '',
      ));
    }
    return out;
  }

  Future<List<ZlibBook>> similarBooks({
    required String host,
    required String id,
    required String hash,
    ZlibSession? session,
    Set<String> customHosts = const {},
  }) async {
    if (!isSafeRef(id, hash)) return [];
    final exchange = await _execute(
      host: host,
      path: '/eapi/book/$id/$hash/similar',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    final list = _parseBookList(exchange.root);
    final selfRef = '$id:$hash';
    final seen = <String>{};
    return list.where((b) => b.ref != selfRef && seen.add(b.ref)).toList();
  }

  Future<ZlibBookPage> savedBooks({
    required String host,
    required ZlibSession session,
    int page = 1,
    Set<String> customHosts = const {},
  }) async {
    final p = page < 1 ? 1 : page;
    final exchange = await _execute(
      host: host,
      path: '/eapi/user/book/saved?page=$p&limit=50',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    return _parseBookPage(exchange.root, p);
  }

  Future<ZlibBookPage> downloadHistory({
    required String host,
    required ZlibSession session,
    int page = 1,
    Set<String> customHosts = const {},
  }) async {
    final p = page < 1 ? 1 : page;
    final exchange = await _execute(
      host: host,
      path: '/eapi/user/book/downloaded?page=$p&limit=50',
      isGet: true,
      session: session,
      customHosts: customHosts,
    );
    return _parseBookPage(exchange.root, p, includeHistoryDate: true);
  }

  Future<void> setBookSaved({
    required String host,
    required String bookId,
    required bool saved,
    required ZlibSession session,
    Set<String> customHosts = const {},
  }) async {
    if (!_safeNumericId.hasMatch(bookId)) {
      throw const ZlibApiException('收藏操作需要数字图书 ID', kind: ZlibErrorKind.parse);
    }
    final action = saved ? 'save' : 'unsave';
    await _execute(
      host: host,
      path: '/eapi/user/book/$bookId/$action',
      isGet: true,
      session: session,
      customHosts: customHosts,
      allowRetry: false,
    );
  }

  // ------------------------------------------------------------------ Download

  /// Downloads `/eapi/book/{id}/{hash}/file` into [outputFile].
  /// Supports both 302 redirect and 200 JSON `file.downloadLink`,
  /// strictly stripping credentials when hopping to CDN hosts.
  Future<ZlibDownloadedFile> downloadBookFile({
    required String host,
    required String id,
    required String hash,
    required String fallbackFileName,
    required String extension,
    required ZlibSession session,
    required File outputFile,
    Set<String> customHosts = const {},
    ZlibDownloadCancelToken? cancelToken,
    void Function(int received, int? total, int? bytesPerSecond)? onProgress,
  }) async {
    if (!isSafeRef(id, hash)) {
      throw const ZlibApiException('无效的图书下载标识', kind: ZlibErrorKind.parse);
    }
    final cleanHost = ZlibDomainPolicy.normalizeHostInput(host);
    if (cleanHost == null ||
        !ZlibDomainPolicy.isAllowed(cleanHost, customHosts: customHosts)) {
      throw const ZlibApiException('当前镜像域名无效或不在白名单中',
          kind: ZlibErrorKind.noDomain);
    }

    final initialUri = Uri.parse('https://$cleanHost/eapi/book/$id/$hash/file');
    final authClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    cancelToken?.attachClient(authClient);

    Uri? cdnUri;

    try {
      final req = await authClient
          .getUrl(initialUri)
          .timeout(const Duration(seconds: 25));
      req.followRedirects = false;
      req.headers.set(HttpHeaders.userAgentHeader, userAgent);
      req.headers.set(HttpHeaders.acceptHeader, _acceptJson);
      req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
      req.headers.set(_sourceHeader, _sourceAndroid);
      req.headers.set(HttpHeaders.cookieHeader, session.cookieHeader);
      req.headers.set(_remixUserIdHeader, session.remixUserId);
      req.headers.set(_remixUserKeyHeader, session.remixUserKey);

      final resp = await req.close().timeout(const Duration(seconds: 30));

      if (_isDiamWallResponse(resp) ||
          resp.statusCode == 513 ||
          resp.statusCode == 517) {
        await resp.drain<void>();
        throw const ZlibApiException(
          '当前镜像触发防壁垒验证，请切换其他可用镜像重试',
          kind: ZlibErrorKind.domainBlocked,
        );
      }

      if (_isRedirectStatus(resp.statusCode)) {
        final loc = resp.headers.value(HttpHeaders.locationHeader);
        await resp.drain<void>();
        if (loc == null || loc.trim().isEmpty) {
          throw const ZlibApiException('下载重定向缺少目标地址',
              kind: ZlibErrorKind.parse);
        }
        final resolved = initialUri.resolve(loc.trim());
        if (!ZlibDomainPolicy.isStandardHttps(resolved)) {
          throw const ZlibApiException('下载链接不是安全 HTTPS 地址',
              kind: ZlibErrorKind.parse);
        }
        cdnUri = resolved;
      } else {
        final ct = (resp.headers.contentType?.mimeType ?? '').toLowerCase();
        if (ct.contains('json') ||
            ct.contains('text/html') ||
            resp.statusCode < 200 ||
            resp.statusCode >= 300) {
          final body = await _readBoundedUtf8(resp, maxBytes: 64 * 1024);
          cdnUri = _parseDownloadJsonOrThrow(
            body: body,
            statusCode: resp.statusCode,
            baseUri: initialUri,
          );
        } else {
          // Some mirrors return JSON with `application/octet-stream` or no MIME.
          // Inspect the first chunk before deciding whether it's JSON or binary.
          final firstBytes = <int>[];
          final iterator = StreamIterator<List<int>>(resp);
          final hasMore = await iterator.moveNext();
          if (!hasMore) {
            throw const ZlibApiException('下载返回空内容', kind: ZlibErrorKind.parse);
          }
          firstBytes.addAll(iterator.current);

          if (_looksLikeJsonProtocolBytes(firstBytes)) {
            while (firstBytes.length <= 64 * 1024 && await iterator.moveNext()) {
              firstBytes.addAll(iterator.current);
            }
            await iterator.cancel();
            final body = utf8.decode(firstBytes, allowMalformed: true);
            cdnUri = _parseDownloadJsonOrThrow(
              body: body,
              statusCode: resp.statusCode,
              baseUri: initialUri,
            );
          } else if (_looksLikeHtmlBytes(firstBytes)) {
            await iterator.cancel();
            throw const ZlibApiException(
              '下载内容为网页页面而非电子书，请切换镜像重试',
              kind: ZlibErrorKind.parse,
            );
          } else {
            // Direct binary stream! Write firstBytes + remaining chunks.
            final fileName = _resolveDownloadFileName(
              contentDisposition: resp.headers.value('content-disposition'),
              urlSegment: initialUri.pathSegments.isNotEmpty
                  ? initialUri.pathSegments.last
                  : null,
              fallbackTitle: fallbackFileName,
              extension: extension,
            );
            final total =
                resp.contentLength > 0 ? resp.contentLength : null;
            final written = await _writeChunksToFile(
              firstChunk: firstBytes,
              iterator: iterator,
              outputFile: outputFile,
              totalBytes: total,
              cancelToken: cancelToken,
              onProgress: onProgress,
            );
            return ZlibDownloadedFile(
              file: outputFile,
              fileName: fileName,
              bytesWritten: written,
            );
          }
        }
      }
    } finally {
      authClient.close(force: true);
    }

    if (cancelToken?.isCancelled == true) {
      throw const ZlibApiException('下载已取消', kind: ZlibErrorKind.network);
    }

    // Follow CDN download URL using a clean, anonymous HttpClient (NO credentials).
    final anonClient = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    cancelToken?.attachClient(anonClient);
    try {
      var currentUri = cdnUri;
      const maxHops = 5;
      for (var hop = 0; hop <= maxHops; hop++) {
        final req = await anonClient
            .getUrl(currentUri)
            .timeout(const Duration(seconds: 25));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        req.headers.set(HttpHeaders.acceptHeader, '*/*');
        req.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
        final resp = await req.close().timeout(const Duration(seconds: 30));

        if (_isRedirectStatus(resp.statusCode)) {
          final loc = resp.headers.value(HttpHeaders.locationHeader);
          await resp.drain<void>();
          if (loc == null || loc.trim().isEmpty || hop == maxHops) {
            throw const ZlibApiException('CDN 下载重定向异常',
                kind: ZlibErrorKind.parse);
          }
          final next = currentUri.resolve(loc.trim());
          if (!ZlibDomainPolicy.isStandardHttps(next)) {
            throw const ZlibApiException('CDN 跳转目标非安全 HTTPS',
                kind: ZlibErrorKind.parse);
          }
          currentUri = next;
          continue;
        }

        if (resp.statusCode < 200 || resp.statusCode >= 300) {
          await resp.drain<void>();
          throw ZlibApiException(
            'CDN 文件下载失败（HTTP ${resp.statusCode}）',
            kind: ZlibErrorKind.server,
            httpStatus: resp.statusCode,
          );
        }

        final ct = (resp.headers.contentType?.mimeType ?? '').toLowerCase();
        if (ct.contains('text/html') || ct.contains('json')) {
          await resp.drain<void>();
          throw const ZlibApiException(
            '下载返回了网页而非图书文件，请切换镜像后重试',
            kind: ZlibErrorKind.parse,
          );
        }

        final fileName = _resolveDownloadFileName(
          contentDisposition: resp.headers.value('content-disposition'),
          urlSegment: currentUri.pathSegments.isNotEmpty
              ? currentUri.pathSegments.last
              : null,
          fallbackTitle: fallbackFileName,
          extension: extension,
        );
        final total = resp.contentLength > 0 ? resp.contentLength : null;
        final iterator = StreamIterator<List<int>>(resp);
        final hasFirst = await iterator.moveNext();
        if (!hasFirst) {
          throw const ZlibApiException('下载文件内容为空', kind: ZlibErrorKind.parse);
        }
        final first = iterator.current;
        if (_looksLikeHtmlBytes(first)) {
          await iterator.cancel();
          throw const ZlibApiException(
            '下载内容为网页页面而非电子书，请切换镜像重试',
            kind: ZlibErrorKind.parse,
          );
        }

        final written = await _writeChunksToFile(
          firstChunk: first,
          iterator: iterator,
          outputFile: outputFile,
          totalBytes: total,
          cancelToken: cancelToken,
          onProgress: onProgress,
        );
        return ZlibDownloadedFile(
          file: outputFile,
          fileName: fileName,
          bytesWritten: written,
        );
      }

      throw const ZlibApiException('下载重定向次数过多', kind: ZlibErrorKind.parse);
    } finally {
      anonClient.close(force: true);
    }
  }

  Future<int> _writeChunksToFile({
    required List<int> firstChunk,
    required StreamIterator<List<int>> iterator,
    required File outputFile,
    required int? totalBytes,
    ZlibDownloadCancelToken? cancelToken,
    void Function(int received, int? total, int? bytesPerSecond)? onProgress,
  }) async {
    await outputFile.parent.create(recursive: true);
    final sink = outputFile.openWrite();
    var written = 0;
    var lastWindowBytes = 0;
    var lastReportAt = DateTime.now();
    int? currentBps;

    try {
      void emit(bool force) {
        final now = DateTime.now();
        final elapsedMs = now.difference(lastReportAt).inMilliseconds;
        if (!force && elapsedMs < 350) return;
        if (elapsedMs > 0) {
          final delta = written - lastWindowBytes;
          currentBps = (delta * 1000) ~/ elapsedMs;
          lastWindowBytes = written;
          lastReportAt = now;
        }
        onProgress?.call(written, totalBytes, currentBps);
      }

      sink.add(firstChunk);
      written += firstChunk.length;
      emit(true);

      while (await iterator.moveNext()) {
        if (cancelToken?.isCancelled == true) {
          throw const ZlibApiException('下载已取消', kind: ZlibErrorKind.network);
        }
        final chunk = iterator.current;
        if (chunk.isNotEmpty) {
          sink.add(chunk);
          written += chunk.length;
          emit(false);
        }
      }
      await sink.flush();
      await sink.close();
      onProgress?.call(written, totalBytes ?? written, currentBps);
      return written;
    } catch (e) {
      await sink.close();
      try {
        if (await outputFile.exists()) await outputFile.delete();
      } catch (_) {}
      rethrow;
    }
  }

  Uri _parseDownloadJsonOrThrow({
    required String body,
    required int statusCode,
    required Uri baseUri,
  }) {
    final cleaned = body.replaceFirst('\uFEFF', '').trim();
    final root = _tryDecodeMap(cleaned);
    if (root == null) {
      if (_looksLikeHtml(cleaned)) {
        throw const ZlibApiException(
          '镜像返回了网页验证页，请切换其他可用镜像重试',
          kind: ZlibErrorKind.domainBlocked,
        );
      }
      throw ZlibApiException(
        '下载请求失败（HTTP $statusCode）',
        kind: ZlibErrorKind.server,
        httpStatus: statusCode,
      );
    }

    final success = _asInt(root['success']);
    if (success == 0) {
      throw _mapEnvelopeError(root, statusCode);
    }

    if (statusCode < 200 || statusCode >= 300) {
      throw ZlibApiException(
        _asString(root['error']) ?? '下载请求失败（HTTP $statusCode）',
        kind: ZlibErrorKind.server,
        httpStatus: statusCode,
      );
    }

    final fileField = root['file'] ?? root['url'] ?? root['link'] ?? root['download'];
    String? link;
    if (fileField is String && fileField.trim().isNotEmpty) {
      link = fileField.trim();
    } else if (fileField is List && fileField.isNotEmpty) {
      link = fileField.first?.toString().trim();
    } else if (fileField is Map) {
      final map = Map<String, dynamic>.from(fileField);
      final allow = map['allowDownload'];
      if (allow == false || allow == 0 || allow?.toString() == 'false' || allow?.toString() == '0') {
        final reason = (_asString(map['disallowDownloadMessage']) ?? '')
            .replaceAll(RegExp(r'<[^>]+>'), ' ')
            .trim();
        final lower = reason.toLowerCase();
        if (lower.contains('daily limit') || lower.contains('daily download') || lower.contains('limit')) {
          throw ZlibApiException(
            reason.isNotEmpty ? reason : '今日下载额度已用完，请明天再试或切换其他账号',
            kind: ZlibErrorKind.quotaExceeded,
          );
        }
        throw ZlibApiException(
          reason.isNotEmpty ? reason : '该图书因版权或站方限制暂不可下载',
          kind: ZlibErrorKind.unsupported,
        );
      }
      for (final key in const [
        'downloadLink',
        'downloadUrl',
        'download',
        'url',
        'link',
        'href',
        'path',
        'file',
      ]) {
        final v = _asString(map[key]);
        if (v != null && v.trim().isNotEmpty) {
          link = v.trim();
          break;
        }
      }
    }

    if (link == null || link.isEmpty) {
      throw const ZlibApiException(
        '服务端未返回有效下载链接',
        kind: ZlibErrorKind.parse,
      );
    }

    final resolved = baseUri.resolve(link);
    if (!ZlibDomainPolicy.isStandardHttps(resolved)) {
      throw const ZlibApiException(
        '下载链接不是安全的 HTTPS 地址',
        kind: ZlibErrorKind.parse,
      );
    }
    return resolved;
  }

  // ------------------------------------------------------------------ Transport

  Future<_EapiExchange> _execute({
    required String host,
    required String path,
    List<MapEntry<String, String>>? form,
    bool isGet = false,
    ZlibSession? session,
    Set<String> customHosts = const {},
    bool allowRetry = true,
  }) async {
    final cleanHost = ZlibDomainPolicy.normalizeHostInput(host);
    if (cleanHost == null ||
        !ZlibDomainPolicy.isAllowed(cleanHost, customHosts: customHosts)) {
      throw const ZlibApiException('请先在镜像管理中选择可用域名',
          kind: ZlibErrorKind.noDomain);
    }
    final uri = Uri.parse('https://$cleanHost$path');
    final maxAttempts = allowRetry ? 3 : 1;
    ZlibApiException? lastError;

    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 15);
      try {
        final req = isGet
            ? await client.getUrl(uri).timeout(const Duration(seconds: 20))
            : await client.postUrl(uri).timeout(const Duration(seconds: 20));
        req.followRedirects = false;
        req.headers.set(HttpHeaders.userAgentHeader, userAgent);
        req.headers.set(HttpHeaders.acceptHeader, _acceptJson);
        req.headers.set(_sourceHeader, _sourceAndroid);
        if (session != null && session.isValid) {
          req.headers.set(HttpHeaders.cookieHeader, session.cookieHeader);
          req.headers.set(_remixUserIdHeader, session.remixUserId);
          req.headers.set(_remixUserKeyHeader, session.remixUserKey);
        }
        if (!isGet) {
          final encoded = _encodeForm(form ?? const []);
          final bytes = utf8.encode(encoded);
          req.headers.contentType = ContentType(
            'application',
            'x-www-form-urlencoded',
            charset: 'utf-8',
          );
          req.contentLength = bytes.length;
          req.add(bytes);
        }

        final resp = await req.close().timeout(const Duration(seconds: 25));
        final code = resp.statusCode;

        if (_isRedirectStatus(code)) {
          final isDiam = _isDiamWallResponse(resp);
          await resp.drain<void>();
          if (isDiam) {
            throw const ZlibApiException(
              '当前镜像触发防壁垒验证，请切换其他可用镜像',
              kind: ZlibErrorKind.domainBlocked,
            );
          }
          throw ZlibApiException(
            '当前镜像发生了跳转（HTTP $code），建议切换直连可用镜像',
            kind: ZlibErrorKind.domainBlocked,
            httpStatus: code,
          );
        }

        final body = await _readBoundedUtf8(resp, maxBytes: 4 * 1024 * 1024)
            .timeout(const Duration(seconds: 25));
        final setCookies = resp.headers[HttpHeaders.setCookieHeader] ?? const [];
        final root = _tryDecodeMap(body);

        if (root != null) {
          final success = _asInt(root['success']);
          if (success == 1 && code >= 200 && code < 300) {
            return _EapiExchange(
              root: root,
              setCookies: setCookies,
              responseHost: cleanHost,
            );
          }
          if (success == 0) {
            final err = _mapEnvelopeError(root, code);
            if (allowRetry &&
                (code == 502 || code == 503 || code == 504) &&
                attempt < maxAttempts) {
              lastError = err;
              await Future<void>.delayed(Duration(seconds: 1 << (attempt - 1)));
              continue;
            }
            throw err;
          }
        }

        if (code == 513 ||
            code == 517 ||
            body.toLowerCase().contains('diamwall')) {
          throw const ZlibApiException(
            '当前镜像触发 DiamWall 防壁垒，请切换其他镜像',
            kind: ZlibErrorKind.domainBlocked,
          );
        }
        if (_looksLikeHtml(body) || code == 401 || code == 403) {
          throw const ZlibApiException(
            '当前镜像返回人机验证或访问受限，请切换其他可用镜像',
            kind: ZlibErrorKind.domainBlocked,
          );
        }
        if ((code == 502 || code == 503 || code == 504) &&
            allowRetry &&
            attempt < maxAttempts) {
          lastError = ZlibApiException(
            '服务暂时不可用（HTTP $code）',
            kind: ZlibErrorKind.server,
            httpStatus: code,
          );
          await Future<void>.delayed(Duration(seconds: 1 << (attempt - 1)));
          continue;
        }
        throw ZlibApiException(
          code >= 200 && code < 300
              ? '服务端返回了非 JSON 数据，请尝试切换镜像'
              : '请求失败（HTTP $code）',
          kind: ZlibErrorKind.server,
          httpStatus: code,
        );
      } on ZlibApiException {
        rethrow;
      } on TimeoutException {
        lastError = const ZlibApiException(
          '请求超时，请检查网络/代理或切换更快的镜像',
          kind: ZlibErrorKind.network,
        );
        if (attempt < maxAttempts) {
          await Future<void>.delayed(Duration(seconds: 1 << (attempt - 1)));
          continue;
        }
        throw lastError;
      } on SocketException catch (e) {
        lastError = ZlibApiException(
          '网络连接失败（${e.osError?.message ?? '无法访问镜像'}），请切换镜像或检查网络',
          kind: ZlibErrorKind.network,
        );
        if (attempt < maxAttempts) {
          await Future<void>.delayed(Duration(seconds: 1 << (attempt - 1)));
          continue;
        }
        throw lastError;
      } on HandshakeException {
        throw const ZlibApiException(
          'HTTPS 证书校验失败，请切换其他可用镜像',
          kind: ZlibErrorKind.network,
        );
      } finally {
        client.close(force: true);
      }
    }

    throw lastError ??
        const ZlibApiException('请求失败，请稍后重试', kind: ZlibErrorKind.network);
  }

  // ------------------------------------------------------------------ Parsing & Helpers

  ZlibApiException _mapEnvelopeError(Map<String, dynamic> root, int httpCode) {
    final msg = (_asString(root['error']) ?? '').trim();
    final lower = msg.toLowerCase();
    if (lower.contains('daily limit') || lower.contains('daily download')) {
      return ZlibApiException(
        msg.isNotEmpty ? msg : '今日下载额度已用完',
        kind: ZlibErrorKind.quotaExceeded,
        httpStatus: httpCode,
      );
    }
    if (lower.contains('invalid credentials') ||
        lower.contains('please login') ||
        lower.contains('session expired') ||
        lower.contains('not authorized')) {
      return const ZlibApiException(
        '登录会话已失效，请重新登录或导入新 Cookie',
        kind: ZlibErrorKind.sessionExpired,
      );
    }
    if (lower.contains('incorrect email or password')) {
      return const ZlibApiException(
        '邮箱或密码错误',
        kind: ZlibErrorKind.authFailed,
      );
    }
    if (lower.contains('authorization failed')) {
      return const ZlibApiException(
        '账号密码登录被服务端拒绝（Authorization failed），请改用「Cookie 导入」登录',
        kind: ZlibErrorKind.authFailed,
      );
    }
    return ZlibApiException(
      msg.isNotEmpty ? msg : '请求失败（HTTP $httpCode）',
      kind: ZlibErrorKind.server,
      httpStatus: httpCode,
    );
  }

  ZlibBookPage _parseBookPage(
    Map<String, dynamic> root,
    int requestedPage, {
    bool includeHistoryDate = false,
  }) {
    final books = _parseBookList(root, includeHistoryDate: includeHistoryDate);
    final pagination = _asMap(root['pagination']);
    final current = _asInt(pagination?['current']);
    final page = (current != null && current > 0) ? current : requestedPage;
    final hasExplicitEnd = pagination?['next'] == false ||
        pagination?['next']?.toString() == 'false';
    final rawTotal = _asInt(pagination?['total_pages']);
    final totalPages = (books.isEmpty || hasExplicitEnd)
        ? page
        : (rawTotal != null && rawTotal >= page ? rawTotal : page);
    return ZlibBookPage(books: books, page: page, totalPages: totalPages);
  }

  List<ZlibBook> _parseBookList(
    Map<String, dynamic> root, {
    bool includeHistoryDate = false,
  }) {
    final raw = root['books'];
    if (raw is! List) return [];
    final out = <ZlibBook>[];
    for (final item in raw) {
      final map = _asMap(item);
      if (map == null) continue;
      final book = _mapBook(map, includeHistoryDate: includeHistoryDate);
      if (book != null) out.add(book);
    }
    return out;
  }

  ZlibBook? _mapBook(
    Map<String, dynamic> obj, {
    bool includeHistoryDate = false,
  }) {
    final id = _asString(obj['id']) ?? '';
    final hash = _asString(obj['hash']) ?? '';
    if (!isSafeRef(id, hash)) return null;

    final categories = <String>[];
    final rawCats = obj['categories'];
    if (rawCats is List) {
      for (final c in rawCats) {
        if (c is String && c.trim().isNotEmpty) {
          categories.add(c.trim());
        } else if (c is Map) {
          final m = Map<String, dynamic>.from(c);
          final name = _asString(m['name']) ??
              _asString(m['title']) ??
              _asString(m['path']);
          if (name != null && name.trim().isNotEmpty) {
            categories.add(name.trim());
          }
        }
      }
    } else if (rawCats is Map) {
      for (final v in rawCats.values) {
        final s = v?.toString().trim() ?? '';
        if (s.isNotEmpty) categories.add(s);
      }
    } else if (rawCats is String && rawCats.trim().isNotEmpty) {
      categories.addAll(
        rawCats.split(RegExp(r'[,;]')).map((e) => e.trim()).where((e) => e.isNotEmpty),
      );
    }
    if (categories.isEmpty) {
      final singleCat = (_asString(obj['category']) ?? '').trim();
      if (singleCat.isNotEmpty) categories.add(singleCat);
    }

    final interest = _asDouble(obj['interestScore']);
    final quality = _asDouble(obj['qualityScore']);

    final hasAvailabilityMeta = obj.containsKey('active') ||
        obj.containsKey('deleted') ||
        obj.containsKey('dl');
    final isDeleted = (_asInt(obj['deleted']) ?? 0) != 0;
    final isInactive = obj.containsKey('active') && _asInt(obj['active']) == 0;
    final hasDl = (_asString(obj['dl']) ?? '').trim().isNotEmpty;
    final downloadable = (isDeleted || isInactive)
        ? false
        : (hasAvailabilityMeta ? hasDl : true);

    final isbns = _extractIsbns([
      _asString(obj['isbn13']),
      _asString(obj['isbn10']),
      _asString(obj['isbn']),
      _asString(obj['identifier']),
    ]);

    return ZlibBook(
      id: id,
      hash: hash,
      title: (_asString(obj['title']) ?? '').trim().isEmpty
          ? '未命名图书'
          : (_asString(obj['title']) ?? '').trim(),
      subtitle: (_asString(obj['subtitle']) ?? '').trim(),
      authors: ((_asString(obj['author']) ?? '').trim().isNotEmpty
              ? _asString(obj['author'])!
              : (_asString(obj['authors']) ?? ''))
          .trim(),
      publisher: (_asString(obj['publisher']) ?? '').trim(),
      year: (_asString(obj['year']) ?? '').trim(),
      language: (_asString(obj['language']) ?? '').trim(),
      extension: (_asString(obj['extension']) ?? '').trim().toLowerCase(),
      sizeBytes: _asInt(obj['filesize']),
      sizeText: (_asString(obj['filesizeString']) ?? '').trim(),
      isbn10: isbns.isbn10,
      isbn13: isbns.isbn13,
      coverUrl: _usableCover(_asString(obj['cover'])),
      description: _cleanDescription(_asString(obj['description']) ?? ''),
      categories: categories.toSet().toList(),
      edition: (_asString(obj['edition']) ?? '').trim(),
      pages: _asInt(obj['pages']),
      interestScore: (interest != null && interest.isFinite && interest >= 0)
          ? interest
          : null,
      qualityScore: (quality != null && quality.isFinite && quality >= 0)
          ? quality
          : null,
      href: (_asString(obj['href']) ?? '').trim(),
      downloadable: downloadable,
      historyDate: includeHistoryDate
          ? (_asString(obj['date_download']) ??
              _asString(obj['date']) ??
              _asString(obj['downloaded_at']))
          : null,
    );
  }

  static String _usableCover(String? raw) {
    final s = (raw ?? '').trim();
    if (s.isEmpty) return '';
    final uri = Uri.tryParse(s);
    if (uri == null || !ZlibDomainPolicy.isStandardHttps(uri)) return '';
    if (uri.path.contains('//') || uri.path.endsWith('/cover-not-exists.png')) {
      return '';
    }
    return uri.toString();
  }

  static String _cleanDescription(String raw) {
    if (raw.trim().isEmpty) return '';
    return raw
        .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
        .replaceAll(RegExp(r'</p\s*>', caseSensitive: false), '\n\n')
        .replaceAll(RegExp(r'<[^>]+>'), '')
        .replaceAll('&nbsp;', ' ')
        .replaceAll('&amp;', '&')
        .replaceAll('&lt;', '<')
        .replaceAll('&gt;', '>')
        .replaceAll('&quot;', '"')
        .replaceAll('&#39;', "'")
        .replaceAll(RegExp(r'\n{3,}'), '\n\n')
        .trim();
  }

  static ({String isbn10, String isbn13}) _extractIsbns(List<String?> sources) {
    var isbn10 = '';
    var isbn13 = '';
    for (final src in sources) {
      if (src == null || src.trim().isEmpty) continue;
      for (final token in src.split(RegExp(r'[,;|\s]+'))) {
        final cleaned = token.replaceAll('-', '').toUpperCase().trim();
        if (cleaned.length == 13 &&
            RegExp(r'^\d{13}$').hasMatch(cleaned) &&
            isbn13.isEmpty) {
          isbn13 = cleaned;
        } else if (cleaned.length == 10 &&
            RegExp(r'^\d{9}[\dX]$').hasMatch(cleaned) &&
            isbn10.isEmpty) {
          isbn10 = cleaned;
        }
      }
    }
    return (isbn10: isbn10, isbn13: isbn13);
  }

  static String _resolveDownloadFileName({
    String? contentDisposition,
    String? urlSegment,
    required String fallbackTitle,
    required String extension,
  }) {
    String? name;
    if (contentDisposition != null && contentDisposition.isNotEmpty) {
      final utf8Match = RegExp(
        r"filename\*\s*=\s*(?:UTF-8|utf-8)''([^;]+)",
      ).firstMatch(contentDisposition);
      if (utf8Match != null) {
        try {
          name = Uri.decodeComponent(utf8Match.group(1)!.trim());
        } catch (_) {}
      }
      if (name == null || name.isEmpty) {
        final plainMatch = RegExp(
          r'filename\s*=\s*"?([^";]+)"?',
          caseSensitive: false,
        ).firstMatch(contentDisposition);
        if (plainMatch != null) {
          name = plainMatch.group(1)?.trim();
        }
      }
    }
    if ((name == null || name.isEmpty) &&
        urlSegment != null &&
        urlSegment.trim().isNotEmpty &&
        urlSegment.contains('.')) {
      try {
        name = Uri.decodeComponent(urlSegment.trim());
      } catch (_) {
        name = urlSegment.trim();
      }
    }

    var safe = (name ?? fallbackTitle)
        .replaceAll(RegExp(r'[\x00-\x1F\\/:*?"<>|]'), '_')
        .replaceAll('..', '_')
        .trim();
    if (safe.isEmpty) safe = 'zlib_book';

    final cleanExt = extension.trim().toLowerCase();
    if (cleanExt.isNotEmpty && !safe.toLowerCase().endsWith('.$cleanExt')) {
      safe = '$safe.$cleanExt';
    }
    if (safe.length > 140) {
      final dot = safe.lastIndexOf('.');
      if (dot > 0 && dot > safe.length - 12) {
        final extPart = safe.substring(dot);
        safe = '${safe.substring(0, 140 - extPart.length)}$extPart';
      } else {
        safe = safe.substring(0, 140);
      }
    }
    return safe;
  }

  static String _encodeForm(List<MapEntry<String, String>> entries) {
    return entries
        .map((e) =>
            '${Uri.encodeQueryComponent(e.key)}=${Uri.encodeQueryComponent(e.value)}')
        .join('&');
  }

  static bool _isRedirectStatus(int code) =>
      code == 301 || code == 302 || code == 303 || code == 307 || code == 308;

  static bool _isDiamWallResponse(HttpClientResponse resp) {
    final server = (resp.headers.value('server') ?? '').toLowerCase();
    if (server.contains('diamwall')) return true;
    final cookies = resp.headers[HttpHeaders.setCookieHeader] ?? const [];
    return cookies.any((c) => c.toLowerCase().contains('__diamwall'));
  }

  static Future<String> _readBoundedUtf8(
    HttpClientResponse resp, {
    required int maxBytes,
  }) async {
    final bytes = <int>[];
    await for (final chunk in resp) {
      if (bytes.length + chunk.length > maxBytes) {
        bytes.addAll(chunk.take(maxBytes - bytes.length));
        break;
      }
      bytes.addAll(chunk);
    }
    return utf8.decode(bytes, allowMalformed: true);
  }

  static bool _looksLikeHtml(String body) {
    final t = body.trimLeft().toLowerCase();
    return t.startsWith('<') &&
        (t.contains('<html') || t.contains('<!doctype'));
  }

  static bool _looksLikeHtmlBytes(List<int> bytes) {
    final sample = utf8.decode(bytes.take(512).toList(), allowMalformed: true);
    return _looksLikeHtml(sample);
  }

  static bool _looksLikeJsonProtocolBytes(List<int> bytes) {
    var i = 0;
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      i = 3;
    }
    while (i < bytes.length &&
        (bytes[i] == 0x20 ||
            bytes[i] == 0x09 ||
            bytes[i] == 0x0A ||
            bytes[i] == 0x0D)) {
      i++;
    }
    if (i >= bytes.length || bytes[i] != 0x7B) return false; // '{'
    i++;
    while (i < bytes.length &&
        (bytes[i] == 0x20 ||
            bytes[i] == 0x09 ||
            bytes[i] == 0x0A ||
            bytes[i] == 0x0D)) {
      i++;
    }
    if (i >= bytes.length) return false;
    return bytes[i] == 0x22 || bytes[i] == 0x7D; // '"' or '}'
  }

  static Map<String, String> _parseSetCookies(List<String> setCookies) {
    final out = <String, String>{};
    for (final header in setCookies) {
      final first = header.split(';').first.trim();
      final eq = first.indexOf('=');
      if (eq <= 0) continue;
      final k = first.substring(0, eq).trim();
      final v = first.substring(eq + 1).trim();
      if (k.isNotEmpty && v.isNotEmpty) {
        out[k] = v;
      }
    }
    return out;
  }

  static List<String>? _extractDomainsList(Map<String, dynamic> root) {
    final raw = root['domains'];
    if (raw is! List) return null;
    final out = <String>[];
    for (final item in raw) {
      if (item is String && item.trim().isNotEmpty) {
        out.add(item.trim());
      } else if (item is Map) {
        final d = _asString(item['domain']) ??
            _asString(item['host']) ??
            _asString(item['url']);
        if (d != null && d.trim().isNotEmpty) out.add(d.trim());
      }
    }
    return out;
  }

  static Map<String, dynamic>? _tryDecodeMap(String body) {
    try {
      final d = jsonDecode(body);
      if (d is Map) return Map<String, dynamic>.from(d);
    } catch (_) {}
    return null;
  }

  static Map<String, dynamic>? _asMap(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : null;

  static String? _asString(dynamic v) {
    if (v == null) return null;
    if (v is String) return v;
    if (v is num || v is bool) return v.toString();
    return null;
  }

  static int? _asInt(dynamic v) {
    if (v == null) return null;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString().trim());
  }

  static double? _asDouble(dynamic v) {
    if (v == null) return null;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString().trim());
  }

  static bool? _asBool(dynamic v) {
    if (v == null) return null;
    if (v is bool) return v;
    if (v is num) return v != 0;
    final s = v.toString().trim().toLowerCase();
    if (s == '1' || s == 'true') return true;
    if (s == '0' || s == 'false') return false;
    return null;
  }
}

class _EapiExchange {
  final Map<String, dynamic> root;
  final List<String> setCookies;
  final String responseHost;

  const _EapiExchange({
    required this.root,
    required this.setCookies,
    required this.responseHost,
  });
}
