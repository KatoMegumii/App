import 'dart:async';
import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../models/zlib_models.dart';
import '../services/zlib_api_service.dart';
import '../services/zlib_domain_policy.dart';
import 'app_state.dart';

class ZlibCategoryChip {
  final String label;
  final String query;
  final String? fallbackQuery;

  const ZlibCategoryChip({
    required this.label,
    required this.query,
    this.fallbackQuery,
  });
}

const List<ZlibCategoryChip> kZlibChineseCategories = [
  ZlibCategoryChip(label: '综合热榜', query: '出版社', fallbackQuery: '的'),
  ZlibCategoryChip(label: '文学小说', query: '小说'),
  ZlibCategoryChip(label: '科幻奇幻', query: '科幻'),
  ZlibCategoryChip(label: '推理悬疑', query: '推理'),
  ZlibCategoryChip(label: '历史人文', query: '历史'),
  ZlibCategoryChip(label: '心理社科', query: '心理'),
  ZlibCategoryChip(label: '商业经管', query: '经济'),
  ZlibCategoryChip(label: '编程技术', query: '编程'),
];

class ZlibFeedSlice {
  final bool loading;
  final List<ZlibBook> books;
  final String? error;
  final bool loadedOnce;

  const ZlibFeedSlice({
    this.loading = false,
    this.books = const [],
    this.error,
    this.loadedOnce = false,
  });

  ZlibFeedSlice copyWith({
    bool? loading,
    List<ZlibBook>? books,
    String? error,
    bool clearError = false,
    bool? loadedOnce,
  }) {
    return ZlibFeedSlice(
      loading: loading ?? this.loading,
      books: books ?? this.books,
      error: clearError ? null : (error ?? this.error),
      loadedOnce: loadedOnce ?? this.loadedOnce,
    );
  }
}

class ZlibState extends ChangeNotifier {
  static const _kActiveHostKey = 'zlib_active_host_v1';
  static const _kAutoSwitchKey = 'zlib_auto_switch_v1';
  static const _kCustomHostsKey = 'zlib_custom_hosts_v1';
  static const _kAccountsKey = 'zlib_accounts_v1';
  static const _kActiveAccountIdKey = 'zlib_active_account_id_v1';
  static const _kSearchHistoryKey = 'zlib_search_history_v1';
  static const _kNasFolderKey = 'zlib_nas_folder_v1';

  final ZlibApiService api = ZlibApiService();
  AppState? _appState;

  bool initialized = false;
  String activeHost = ZlibDomainPolicy.defaultProbeHosts.first;
  bool autoSwitchMirror = true;
  List<String> customHosts = [];
  String nasTargetFolder = 'Z-Library';

  List<ZlibSession> accounts = [];
  String? activeAccountId;
  List<String> searchHistory = [];
  ZlibFilterOptions filterOptions = ZlibFilterOptions.fallback;
  bool _filterOptionsLoaded = false;

  final Map<String, ZlibDomainCheck> domainChecks = {};
  bool probingDomains = false;
  bool _startupProbed = false;

  final Map<ZlibRankingTab, ZlibFeedSlice> feeds = {
    for (final tab in ZlibRankingTab.values) tab: const ZlibFeedSlice(),
  };
  int chineseCategoryIndex = 0;

  final List<ZlibDownloadTask> downloads = [];
  final Map<String, ZlibDownloadCancelToken> _cancelTokens = {};
  final Set<String> _savedBookIds = {};
  bool _savedIdsLoaded = false;

  void attachAppState(AppState appState) {
    _appState = appState;
  }

  Set<String> get customHostSet => customHosts.toSet();

  ZlibSession? get currentSession {
    if (accounts.isEmpty) return null;
    if (activeAccountId != null) {
      for (final a in accounts) {
        if (a.remixUserId == activeAccountId) return a;
      }
    }
    return accounts.first;
  }

  bool get isLoggedIn => currentSession?.isValid == true;

  ZlibDomainCheck? get activeHostCheck => domainChecks[activeHost];

  int get activeDownloadCount => downloads.where((d) => d.isActive).length;

  List<String> get allCatalogHosts => [
        ...customHosts,
        ...ZlibDomainPolicy.defaultProbeHosts,
        ...ZlibDomainPolicy.communityMirrorHosts,
      ];

  Future<void> init() async {
    if (initialized) return;
    final prefs = await SharedPreferences.getInstance();
    final savedHost = ZlibDomainPolicy.normalizeHostInput(
      prefs.getString(_kActiveHostKey),
    );
    customHosts = (prefs.getStringList(_kCustomHostsKey) ?? [])
        .map(ZlibDomainPolicy.normalizeHostInput)
        .whereType<String>()
        .toSet()
        .toList();
    if (savedHost != null &&
        ZlibDomainPolicy.isAllowed(savedHost, customHosts: customHostSet)) {
      activeHost = savedHost;
    }
    autoSwitchMirror = prefs.getBool(_kAutoSwitchKey) ?? true;
    accounts = decodeZlibSessionsJson(prefs.getString(_kAccountsKey));
    activeAccountId = prefs.getString(_kActiveAccountIdKey);
    if (accounts.isNotEmpty &&
        !accounts.any((a) => a.remixUserId == activeAccountId)) {
      activeAccountId = accounts.first.remixUserId;
    }
    searchHistory = prefs.getStringList(_kSearchHistoryKey) ?? [];
    final folder = (prefs.getString(_kNasFolderKey) ?? '').trim();
    if (folder.isNotEmpty) {
      nasTargetFolder = folder;
    }

    initialized = true;
    notifyListeners();
  }

  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kActiveHostKey, activeHost);
    await prefs.setBool(_kAutoSwitchKey, autoSwitchMirror);
    await prefs.setStringList(_kCustomHostsKey, customHosts);
    await prefs.setString(_kAccountsKey, encodeZlibSessionsJson(accounts));
    if (activeAccountId != null) {
      await prefs.setString(_kActiveAccountIdKey, activeAccountId!);
    } else {
      await prefs.remove(_kActiveAccountIdKey);
    }
    await prefs.setStringList(_kSearchHistoryKey, searchHistory);
    await prefs.setString(_kNasFolderKey, nasTargetFolder);
  }

  // ------------------------------------------------------------------ Mirror Management

  Future<void> ensureBookstoreReady() async {
    if (!initialized) await init();
    if (!_startupProbed) {
      _startupProbed = true;
      await _verifyOrAutoSelectMirror();
    }
    if (!_filterOptionsLoaded) {
      unawaited(refreshFilterOptions());
    }
    if (isLoggedIn) {
      unawaited(refreshCurrentProfile());
    }
    final popular = feeds[ZlibRankingTab.popular]!;
    if (!popular.loadedOnce && !popular.loading) {
      unawaited(loadFeed(ZlibRankingTab.popular));
    }
  }

  Future<void> _verifyOrAutoSelectMirror() async {
    probingDomains = true;
    notifyListeners();
    try {
      final currentCheck = await api.probeHost(
        activeHost,
        customHosts: customHostSet,
        timeout: const Duration(seconds: 6),
      );
      domainChecks[activeHost] = currentCheck;
      if (currentCheck.isHealthy) {
        notifyListeners();
        return;
      }
      if (!autoSwitchMirror) {
        notifyListeners();
        return;
      }

      // Active host failed: race top official & community mirrors for first healthy host.
      final candidates = [
        ...customHosts,
        ...ZlibDomainPolicy.defaultProbeHosts,
        ...ZlibDomainPolicy.communityMirrorHosts,
      ].where((h) => h != activeHost).toList();

      final winner = await api.probeFirstHealthy(
        candidates,
        customHosts: customHostSet,
        concurrency: 10,
        onEach: (check) {
          domainChecks[check.host] = check;
        },
      );
      if (winner != null) {
        await selectMirror(winner.host, lockManual: false);
      }
    } finally {
      probingDomains = false;
      notifyListeners();
    }
  }

  Future<ZlibDomainCheck> probeSingleMirror(String host) async {
    domainChecks[host] = ZlibDomainCheck(
      host: host,
      status: ZlibDomainStatus.probing,
      checkedAt: DateTime.now(),
    );
    notifyListeners();
    final res = await api.probeHost(host, customHosts: customHostSet);
    domainChecks[host] = res;
    notifyListeners();
    return res;
  }

  Future<ZlibDomainCheck?> probeAllMirrors({bool switchToFastest = true}) async {
    if (probingDomains) return null;
    probingDomains = true;
    notifyListeners();
    try {
      final results = await api.probeAll(
        allCatalogHosts,
        customHosts: customHostSet,
        concurrency: 10,
        onEach: (check) {
          domainChecks[check.host] = check;
          notifyListeners();
        },
      );
      final healthy = results.where((c) => c.isHealthy).toList()
        ..sort((a, b) => (a.latencyMs ?? 99999).compareTo(b.latencyMs ?? 99999));
      if (healthy.isNotEmpty && switchToFastest) {
        await selectMirror(healthy.first.host, lockManual: false);
        return healthy.first;
      }
      return healthy.isNotEmpty ? healthy.first : null;
    } finally {
      probingDomains = false;
      notifyListeners();
    }
  }

  Future<void> selectMirror(String rawHost, {bool lockManual = false}) async {
    final host = ZlibDomainPolicy.normalizeHostInput(rawHost);
    if (host == null ||
        !ZlibDomainPolicy.isAllowed(host, customHosts: customHostSet)) {
      return;
    }
    activeHost = host;
    if (lockManual) {
      autoSwitchMirror = false;
    }
    // Sync active session domain while preserving credentials.
    accounts = accounts.map((a) => a.copyWith(domain: host)).toList();
    await _persist();
    notifyListeners();
  }

  Future<void> setAutoSwitchMirror(bool value) async {
    autoSwitchMirror = value;
    await _persist();
    notifyListeners();
  }

  Future<String?> addCustomMirror(String rawInput) async {
    final err = ZlibDomainPolicy.validateCustomHostError(rawInput);
    if (err != null) return err;
    final host = ZlibDomainPolicy.normalizeHostInput(rawInput)!;
    if (!customHosts.contains(host)) {
      customHosts = [host, ...customHosts];
      await _persist();
      notifyListeners();
    }
    unawaited(probeSingleMirror(host));
    return null;
  }

  Future<void> removeCustomMirror(String host) async {
    customHosts.remove(host);
    domainChecks.remove(host);
    if (activeHost == host) {
      activeHost = ZlibDomainPolicy.defaultProbeHosts.first;
    }
    await _persist();
    notifyListeners();
  }

  Future<void> setNasTargetFolder(String folder) async {
    final clean = folder.trim().replaceAll('\\', '/');
    nasTargetFolder = clean.isEmpty ? 'Z-Library' : clean;
    await _persist();
    notifyListeners();
  }

  // ------------------------------------------------------------------ Accounts

  Future<ZlibSession> loginWithPassword({
    required String email,
    required String password,
  }) async {
    final session = await api.login(
      host: activeHost,
      email: email,
      password: password,
      customHosts: customHostSet,
    );
    return _saveAndActivateSession(session);
  }

  Future<ZlibSession> loginWithCookie(String rawCookie) async {
    final imported = ZlibCookieImporter.parse(rawCookie);
    final candidate = ZlibSession(
      remixUserId: imported.remixUserId,
      remixUserKey: imported.remixUserKey,
      domain: activeHost,
    );
    // Verify cookie against /eapi/user/profile before persisting.
    final verified = await api.fetchProfile(
      candidate,
      overrideHost: activeHost,
      customHosts: customHostSet,
    );
    return _saveAndActivateSession(verified);
  }

  Future<ZlibSession> _saveAndActivateSession(ZlibSession raw) async {
    var enriched = raw;
    try {
      enriched = await api.fetchProfile(
        raw,
        overrideHost: activeHost,
        customHosts: customHostSet,
      );
    } catch (_) {
      // Keep the valid session even if profile fetch momentarily fails.
    }
    accounts.removeWhere((a) => a.remixUserId == enriched.remixUserId);
    accounts.insert(0, enriched);
    activeAccountId = enriched.remixUserId;
    _savedBookIds.clear();
    _savedIdsLoaded = false;
    await _persist();
    notifyListeners();
    unawaited(loadFeed(ZlibRankingTab.recommended, force: true));
    return enriched;
  }

  Future<void> switchAccount(String userId) async {
    if (!accounts.any((a) => a.remixUserId == userId)) return;
    activeAccountId = userId;
    _savedBookIds.clear();
    _savedIdsLoaded = false;
    feeds[ZlibRankingTab.recommended] = const ZlibFeedSlice();
    await _persist();
    notifyListeners();
    unawaited(refreshCurrentProfile());
  }

  Future<void> removeAccount(String userId) async {
    accounts.removeWhere((a) => a.remixUserId == userId);
    if (activeAccountId == userId) {
      activeAccountId =
          accounts.isNotEmpty ? accounts.first.remixUserId : null;
      _savedBookIds.clear();
      _savedIdsLoaded = false;
      feeds[ZlibRankingTab.recommended] = const ZlibFeedSlice();
    }
    await _persist();
    notifyListeners();
  }

  Future<void> refreshCurrentProfile() async {
    final session = currentSession;
    if (session == null || !session.isValid) return;
    try {
      final updated = await api.fetchProfile(
        session,
        overrideHost: activeHost,
        customHosts: customHostSet,
      );
      final idx =
          accounts.indexWhere((a) => a.remixUserId == updated.remixUserId);
      if (idx >= 0) {
        accounts[idx] = updated;
        await _persist();
        notifyListeners();
      }
    } catch (_) {
      // Non-fatal background refresh.
    }
  }

  // ------------------------------------------------------------------ Feeds & Rankings

  Future<void> refreshFilterOptions() async {
    try {
      filterOptions = await api.searchFilterOptions(
        host: activeHost,
        customHosts: customHostSet,
      );
      _filterOptionsLoaded = true;
      notifyListeners();
    } catch (_) {
      // Keep fallback options.
    }
  }

  Future<void> selectChineseCategory(int index) async {
    if (index < 0 || index >= kZlibChineseCategories.length) return;
    if (chineseCategoryIndex == index &&
        feeds[ZlibRankingTab.chineseEpub]!.books.isNotEmpty) {
      return;
    }
    chineseCategoryIndex = index;
    notifyListeners();
    await loadFeed(ZlibRankingTab.chineseEpub, force: true);
  }

  Future<void> loadFeed(ZlibRankingTab tab, {bool force = false}) async {
    final current = feeds[tab]!;
    if (current.loading) return;
    if (!force && current.loadedOnce && current.books.isNotEmpty) return;

    if (tab == ZlibRankingTab.recommended && !isLoggedIn) {
      feeds[tab] = const ZlibFeedSlice(
        loading: false,
        books: [],
        error: '登录后即可查看 Z-Library 为你定制的「猜你喜欢」推荐榜',
        loadedOnce: true,
      );
      notifyListeners();
      return;
    }

    feeds[tab] = current.copyWith(loading: true, clearError: true);
    notifyListeners();

    try {
      final List<ZlibBook> items;
      switch (tab) {
        case ZlibRankingTab.popular:
          items = await api.mostPopular(
            host: activeHost,
            session: currentSession,
            customHosts: customHostSet,
          );
          break;
        case ZlibRankingTab.recommended:
          items = await api.recommended(
            host: activeHost,
            session: currentSession!,
            customHosts: customHostSet,
          );
          break;
        case ZlibRankingTab.chineseEpub:
          final chip = kZlibChineseCategories[chineseCategoryIndex];
          const filter = ZlibSearchFilter(
            languages: {'chinese'},
            extensions: {'epub'},
            sort: ZlibSearchSort.popular,
          );
          var page = await api.search(
            host: activeHost,
            message: chip.query,
            filter: filter,
            page: 1,
            limit: 40,
            session: currentSession,
            customHosts: customHostSet,
          );
          if (page.books.isEmpty && chip.fallbackQuery != null) {
            page = await api.search(
              host: activeHost,
              message: chip.fallbackQuery!,
              filter: filter,
              page: 1,
              limit: 40,
              session: currentSession,
              customHosts: customHostSet,
            );
          }
          items = page.books;
          break;
        case ZlibRankingTab.recent:
          List<ZlibBook> fetched = [];
          try {
            fetched = await api.recentlyAdded(
              host: activeHost,
              session: currentSession,
              customHosts: customHostSet,
            );
          } catch (_) {
            // Fallback to search ordered by recently added when mirror lacks /recently.
          }
          if (fetched.isEmpty) {
            final year = DateTime.now().year;
            final page = await api.search(
              host: activeHost,
              message: '$year',
              filter: ZlibSearchFilter(
                extensions: const {'epub'},
                yearFrom: year - 1,
                sort: ZlibSearchSort.recent,
              ),
              page: 1,
              limit: 40,
              session: currentSession,
              customHosts: customHostSet,
            );
            fetched = page.books;
          }
          items = fetched;
          break;
      }

      final seen = <String>{};
      final deduped = items.where((b) => seen.add(b.ref)).toList();
      feeds[tab] = ZlibFeedSlice(
        loading: false,
        books: deduped,
        loadedOnce: true,
      );
    } catch (e) {
      feeds[tab] = current.copyWith(
        loading: false,
        error: e.toString(),
        loadedOnce: true,
      );
    }
    notifyListeners();
  }

  // ------------------------------------------------------------------ Search History

  Future<void> addSearchHistory(String term) async {
    final q = term.trim();
    if (q.isEmpty) return;
    searchHistory.remove(q);
    searchHistory.insert(0, q);
    if (searchHistory.length > 20) {
      searchHistory = searchHistory.sublist(0, 20);
    }
    await _persist();
    notifyListeners();
  }

  Future<void> removeSearchHistory(String term) async {
    searchHistory.remove(term);
    await _persist();
    notifyListeners();
  }

  Future<void> clearSearchHistory() async {
    searchHistory.clear();
    await _persist();
    notifyListeners();
  }

  // ------------------------------------------------------------------ Cloud Favorites

  bool isBookFavoritedCached(String bookId) => _savedBookIds.contains(bookId);

  Future<bool> checkBookFavorited(String bookId) async {
    final session = currentSession;
    if (session == null || !session.isValid) return false;
    if (_savedIdsLoaded) return _savedBookIds.contains(bookId);
    try {
      for (var page = 1; page <= 5; page++) {
        final res = await api.savedBooks(
          host: activeHost,
          session: session,
          page: page,
          customHosts: customHostSet,
        );
        for (final b in res.books) {
          _savedBookIds.add(b.id);
        }
        if (!res.hasNext || res.books.isEmpty) break;
      }
      _savedIdsLoaded = true;
      notifyListeners();
      return _savedBookIds.contains(bookId);
    } catch (_) {
      return _savedBookIds.contains(bookId);
    }
  }

  Future<bool> toggleBookFavorite(String bookId) async {
    final session = currentSession;
    if (session == null || !session.isValid) {
      throw const ZlibApiException('请先登录 Z-Library 账号后再收藏',
          kind: ZlibErrorKind.notLoggedIn);
    }
    final nextSaved = !_savedBookIds.contains(bookId);
    await api.setBookSaved(
      host: activeHost,
      bookId: bookId,
      saved: nextSaved,
      session: session,
      customHosts: customHostSet,
    );
    if (nextSaved) {
      _savedBookIds.add(bookId);
    } else {
      _savedBookIds.remove(bookId);
    }
    notifyListeners();
    return nextSaved;
  }

  // ------------------------------------------------------------------ Downloads & NAS Sync

  ZlibDownloadTask? latestTaskForRef(String ref) {
    for (final t in downloads) {
      if (t.ref == ref) return t;
    }
    return null;
  }

  ZlibDownloadTask? latestTaskForBookId(String bookId) {
    for (final t in downloads) {
      if (t.bookId == bookId) return t;
    }
    return null;
  }

  void cancelDownload(String taskId) {
    _cancelTokens[taskId]?.cancel();
    _cancelTokens.remove(taskId);
    _updateTask(
      taskId,
      (t) => t.copyWith(
        status: ZlibDownloadStatus.cancelled,
        clearSpeed: true,
        phaseText: '已取消',
      ),
    );
  }

  void removeDownloadRecord(String taskId) {
    _cancelTokens[taskId]?.cancel();
    _cancelTokens.remove(taskId);
    downloads.removeWhere((t) => t.taskId == taskId);
    notifyListeners();
  }

  /// Downloads [book] (or [formatOverride]), then either uploads to NAS library
  /// + adds to bookshelf (default for EPUB/TXT/CBZ/ZIP) or saves locally.
  Future<ZlibDownloadTask> startDownload({
    required ZlibBook book,
    ZlibBookFormat? formatOverride,
    ZlibDownloadDestination? destinationOverride,
    bool addToShelf = true,
  }) async {
    final session = currentSession;
    if (session == null || !session.isValid) {
      throw const ZlibApiException(
        '下载图书需要先登录 Z-Library 账号（支持邮箱密码或 Cookie 导入）',
        kind: ZlibErrorKind.notLoggedIn,
      );
    }

    final targetId = formatOverride?.id ?? book.id;
    final targetHash = formatOverride?.hash ?? book.hash;
    final targetExt =
        (formatOverride?.extension ?? book.extension).trim().toLowerCase();
    final ref = '$targetId:$targetHash';

    // Prevent duplicate active downloads for the same file reference.
    for (final existing in downloads) {
      if (existing.ref == ref && existing.isActive) {
        return existing;
      }
    }

    final app = _appState;
    final canAutoNas =
        ZlibBook.isNasReadableExtension(targetExt) && (app?.isLoggedIn == true);
    final destination = destinationOverride ??
        (canAutoNas
            ? ZlibDownloadDestination.nasLibrary
            : ZlibDownloadDestination.localDevice);

    final taskId = '${DateTime.now().microsecondsSinceEpoch}_$targetId';
    final initialTask = ZlibDownloadTask(
      taskId: taskId,
      bookId: targetId,
      hash: targetHash,
      title: book.title,
      authors: book.authors,
      coverUrl: book.coverUrl,
      extension: targetExt,
      destination: destination,
      status: ZlibDownloadStatus.resolving,
      totalBytes: formatOverride?.sizeBytes ?? book.sizeBytes,
      phaseText: '正在解析下载链接…',
      createdAt: DateTime.now(),
    );
    downloads.insert(0, initialTask);
    if (downloads.length > 50) {
      downloads.removeRange(50, downloads.length);
    }
    final cancelToken = ZlibDownloadCancelToken();
    _cancelTokens[taskId] = cancelToken;
    notifyListeners();

    try {
      final tempRoot = await getTemporaryDirectory();
      final tempFile = File(
        '${tempRoot.path}${Platform.pathSeparator}zlib_dl_$taskId.${targetExt.isEmpty ? 'bin' : targetExt}',
      );

      final downloaded = await api.downloadBookFile(
        host: activeHost,
        id: targetId,
        hash: targetHash,
        fallbackFileName: book.title,
        extension: targetExt,
        session: session,
        outputFile: tempFile,
        customHosts: customHostSet,
        cancelToken: cancelToken,
        onProgress: (received, total, bps) {
          _updateTask(
            taskId,
            (t) => t.copyWith(
              status: ZlibDownloadStatus.downloading,
              bytesReceived: received,
              totalBytes: total ?? t.totalBytes,
              bytesPerSecond: bps,
              phaseText: '正在下载…',
            ),
          );
        },
      );

      if (cancelToken.isCancelled) {
        try {
          if (await tempFile.exists()) await tempFile.delete();
        } catch (_) {}
        return _findTask(taskId) ?? initialTask;
      }

      if (destination == ZlibDownloadDestination.nasLibrary &&
          app != null &&
          app.isLoggedIn) {
        _updateTask(
          taskId,
          (t) => t.copyWith(
            status: ZlibDownloadStatus.uploadingToNas,
            clearSpeed: true,
            savedFileName: downloaded.fileName,
            phaseText: '正在存入 NAS「$nasTargetFolder」并加入书架…',
          ),
        );

        // Ensure target directory exists on NAS (ignore if already created).
        if (nasTargetFolder.trim().isNotEmpty) {
          try {
            await app.api.mkdirNasLibrary(
              baseUrl: app.server.baseUrl,
              accessToken: app.server.accessToken,
              path: nasTargetFolder,
            );
          } catch (_) {}
        }

        final uploadData = await app.api.uploadToNasLibrary(
          baseUrl: app.server.baseUrl,
          accessToken: app.server.accessToken,
          targetDir: nasTargetFolder,
          filePath: downloaded.file.path,
          fileName: downloaded.fileName,
          addToShelf: addToShelf,
        );

        String? nasBookUrl;
        String? nasPath;
        final opened = uploadData['opened'];
        if (opened is Map && opened['book'] is Map) {
          final b = BookItem.fromJson(
            Map<String, dynamic>.from(opened['book'] as Map),
          );
          nasBookUrl = b.bookUrl;
          if (b.bookUrl.startsWith('nas://')) {
            nasPath = b.bookUrl.substring('nas://'.length);
          }
        }
        nasPath ??= (uploadData['path'] ?? '').toString().trim();
        if (nasPath.isEmpty) {
          nasPath = nasTargetFolder.isEmpty
              ? downloaded.fileName
              : '$nasTargetFolder/${downloaded.fileName}';
        }

        // Clean temp file after NAS confirms upload.
        try {
          if (await downloaded.file.exists()) await downloaded.file.delete();
        } catch (_) {}

        unawaited(app.refreshAll());
        unawaited(app.refreshNasWarehouseRecursive());
        unawaited(refreshCurrentProfile());

        _updateTask(
          taskId,
          (t) => t.copyWith(
            status: ZlibDownloadStatus.completed,
            clearSpeed: true,
            savedFileName: downloaded.fileName,
            nasBookUrl: nasBookUrl,
            nasPath: nasPath,
            phaseText: addToShelf
                ? '已存入 NAS「$nasTargetFolder」并加入书架'
                : '已存入 NAS「$nasTargetFolder」',
          ),
        );
      } else {
        // Save locally via system FilePicker, with fallback copy in app documents
        // so quota isn't wasted if the user cancels the save dialog.
        final bytes = await downloaded.file.readAsBytes();
        final docsDir = await getApplicationDocumentsDirectory();
        final backupDir = Directory(
          '${docsDir.path}${Platform.pathSeparator}zlib_downloads',
        );
        await backupDir.create(recursive: true);
        final backupFile = File(
          '${backupDir.path}${Platform.pathSeparator}${downloaded.fileName}',
        );
        await backupFile.writeAsBytes(bytes, flush: true);
        try {
          if (await downloaded.file.exists()) await downloaded.file.delete();
        } catch (_) {}

        String? exportedPath;
        try {
          final savedPath = await FilePicker.platform.saveFile(
            dialogTitle: '保存电子书',
            fileName: downloaded.fileName,
            bytes: bytes,
          );
          if (savedPath != null && savedPath.isNotEmpty) {
            if (Platform.isWindows || Platform.isLinux || Platform.isMacOS) {
              await File(savedPath).writeAsBytes(bytes, flush: true);
            }
            exportedPath = savedPath;
          }
        } catch (_) {
          // Keep backupFile in app storage.
        }

        unawaited(refreshCurrentProfile());

        _updateTask(
          taskId,
          (t) => t.copyWith(
            status: ZlibDownloadStatus.completed,
            clearSpeed: true,
            savedFileName: downloaded.fileName,
            localSavedPath: exportedPath ?? backupFile.path,
            phaseText: exportedPath != null
                ? '已保存到本机：${downloaded.fileName}'
                : '已缓存到本机目录（可点击再次另存）',
          ),
        );
      }

      return _findTask(taskId) ?? initialTask;
    } catch (e) {
      if (cancelToken.isCancelled) {
        return _findTask(taskId) ?? initialTask;
      }
      _updateTask(
        taskId,
        (t) => t.copyWith(
          status: ZlibDownloadStatus.failed,
          clearSpeed: true,
          error: e.toString(),
          phaseText: '下载失败',
        ),
      );
      rethrow;
    } finally {
      _cancelTokens.remove(taskId);
    }
  }

  /// Re-export a locally cached file via system file picker.
  Future<String?> reExportLocalFile(ZlibDownloadTask task) async {
    final path = task.localSavedPath;
    if (path == null || path.isEmpty) return null;
    final file = File(path);
    if (!await file.exists()) return null;
    final bytes = await file.readAsBytes();
    final name = task.savedFileName ?? file.uri.pathSegments.last;
    final savedPath = await FilePicker.platform.saveFile(
      dialogTitle: '另存电子书',
      fileName: name,
      bytes: bytes,
    );
    if (savedPath != null &&
        savedPath.isNotEmpty &&
        (Platform.isWindows || Platform.isLinux || Platform.isMacOS)) {
      await File(savedPath).writeAsBytes(bytes, flush: true);
    }
    return savedPath;
  }

  void _updateTask(
    String taskId,
    ZlibDownloadTask Function(ZlibDownloadTask current) updater,
  ) {
    final idx = downloads.indexWhere((t) => t.taskId == taskId);
    if (idx < 0) return;
    downloads[idx] = updater(downloads[idx]);
    notifyListeners();
  }

  ZlibDownloadTask? _findTask(String taskId) {
    for (final t in downloads) {
      if (t.taskId == taskId) return t;
    }
    return null;
  }
}
