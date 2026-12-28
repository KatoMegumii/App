import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/book_export_service.dart';
import '../services/cover_cache_service.dart';
import '../services/display_rate_service.dart';
import '../services/font_manager.dart';
import '../services/offline_cache_service.dart';
import '../services/read_api_service.dart';
import '../services/ws_sync_service.dart';
import 'zlib_state.dart';

class SeedColorOption {
  final String name;
  final Color color;

  const SeedColorOption(this.name, this.color);
}

const List<SeedColorOption> kSeedColors = [
  SeedColorOption('温润暖陶 (书房默认)', Color(0xFF9E5436)),
  SeedColorOption('莫兰迪绿', Color(0xFF3B6B58)),
  SeedColorOption('靛海蓝', Color(0xFF3F51B5)),
  SeedColorOption('雾霭紫', Color(0xFF6B5B95)),
  SeedColorOption('琥珀金', Color(0xFFAF7A1B)),
  SeedColorOption('深青色', Color(0xFF006A6A)),
  SeedColorOption('樱花粉', Color(0xFFC25E7C)),
  SeedColorOption('冰川蓝', Color(0xFF2B7BBA)),
  SeedColorOption('抹茶绿', Color(0xFF6D8B48)),
  SeedColorOption('赤陶橙', Color(0xFFD06A32)),
  SeedColorOption('暮光紫', Color(0xFF564D80)),
  SeedColorOption('炭墨灰', Color(0xFF4F5D6B)),
];

class AppState extends ChangeNotifier {
  static const _kServerConfigKey = 'server_config_v2';
  static const _kLegacyProfilesKey = 'server_profiles_v1';
  static const _kThemeModeKey = 'theme_mode_v1';
  static const _kSeedColorKey = 'seed_color_index_v1';
  static const _kUseCustomSeedKey = 'use_custom_seed_v1';
  static const _kCustomSeedColorKey = 'custom_seed_color_v1';
  static const _kGridViewKey = 'bookshelf_grid_view_v1';
  static const _kGridColumnsKey = 'bookshelf_grid_columns_v1';
  static const _kSortModeKey = 'bookshelf_sort_mode_v1';
  static const _kPinnedBooksKey = 'bookshelf_pinned_books_v1';
  static const _kReaderSettingsKey = 'reader_settings_v2';
  static const _kSearchHistoryKey = 'search_history_v1';
  static const _kCustomFontsKey = 'custom_fonts_v1';
  static const _kCloudFontsItemName = 'qingread_custom_fonts_v1';
  static const _kReadingStatsKey = 'reading_stats_v1';
  static const _kDailyReadSecondsKey = 'daily_read_seconds_v1';

  final ReadApiService api = ReadApiService();
  final ZlibState zlib = ZlibState();
  final FontManager fontManager = FontManager();
  final OfflineCacheService offlineCache = OfflineCacheService();
  late final BookExportService exporter = BookExportService(offlineCache);
  late final WsSyncService wsSync = WsSyncService(
    onConnectionChanged: (connected) {
      wsConnected = connected;
      notifyListeners();
    },
    onBookshelfChanged: () {
      _silentRefreshBookshelf();
    },
    onSourcesChanged: () {
      refreshSourcesOnly();
    },
    onReadProgressChanged: (_) {
      _silentRefreshBookshelf();
    },
    onForceLogout: () {
      logout();
    },
  );

  bool initialized = false;
  bool wsConnected = false;
  ServerConfig server = const ServerConfig();

  ThemeMode themeMode = ThemeMode.system;
  int seedColorIndex = 0;
  bool useCustomSeedColor = false;
  int customSeedColorValue = 0xFF3F51B5;

  bool isGridView = true;
  int gridColumns = 3;
  BookshelfSortMode sortMode = BookshelfSortMode.recentRead;
  Set<String> pinnedBookUrls = {};
  ReaderSettings readerSettings = const ReaderSettings();
  List<String> searchHistory = [];
  List<CustomFontItem> customFonts = [];
  bool syncingFonts = false;
  List<ReadingStatItem> readingStats = [];
  Map<String, int> dailyReadSeconds = {};

  List<BookItem> bookshelf = [];
  List<BookGroupItem> groups = [];
  List<BookSourceItem> sources = [];
  List<NasLibraryItem> nasAllItems = [];
  Map<String, dynamic> nasStatus = const {'ok': false};
  bool loadingBookshelf = false;
  String? bookshelfError;

  Timer? _readerSettingsSaveTimer;
  Timer? _librarySaveTimer;
  DateTime _lastNetworkRefreshAt = DateTime.fromMillisecondsSinceEpoch(0);

  bool get isLoggedIn => server.isValid;

  void pauseBackgroundWork() {
    wsSync.pause();
  }

  void resumeBackgroundWork() {
    if (!isLoggedIn) return;
    wsSync.resume();
    // Avoid redundant network refreshes when quickly switching apps (< 60s).
    if (DateTime.now().difference(_lastNetworkRefreshAt).inSeconds >= 60) {
      _silentRefreshBookshelf();
    }
  }

  void _scheduleSaveLibrarySnapshot() {
    _librarySaveTimer?.cancel();
    _librarySaveTimer = Timer(const Duration(milliseconds: 500), () {
      offlineCache.saveLibrarySnapshot(
        bookshelf: bookshelf,
        groups: groups,
        sources: sources,
      );
    });
  }

  Color get seedColor => useCustomSeedColor
      ? Color(customSeedColorValue)
      : kSeedColors[seedColorIndex.clamp(0, kSeedColors.length - 1)].color;

  bool isInBookshelf(String bookUrl) {
    return bookshelf.any((b) => b.bookUrl == bookUrl);
  }

  String resolveCover(String rawCoverUrl) {
    if (server.baseUrl.isEmpty) return rawCoverUrl;
    return api.resolveCoverUrl(server.baseUrl, rawCoverUrl);
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    final rawServer = prefs.getString(_kServerConfigKey);
    if (rawServer != null && rawServer.isNotEmpty) {
      try {
        server = ServerConfig.fromJson(
          jsonDecode(rawServer) as Map<String, dynamic>,
        );
      } catch (_) {}
    } else {
      // Migrate from v1 profiles if present.
      final legacy = prefs.getString(_kLegacyProfilesKey);
      if (legacy != null && legacy.isNotEmpty) {
        try {
          final list = jsonDecode(legacy) as List;
          if (list.isNotEmpty && list.first is Map<String, dynamic>) {
            final first = list.first as Map<String, dynamic>;
            server = ServerConfig(
              baseUrl: (first['baseUrl'] ?? '').toString(),
              username: (first['username'] ?? '').toString(),
              accessToken: (first['accessToken'] ?? '').toString(),
            );
            await _persistServer();
          }
        } catch (_) {}
      }
    }

    final tm = prefs.getInt(_kThemeModeKey);
    if (tm != null && tm >= 0 && tm < ThemeMode.values.length) {
      themeMode = ThemeMode.values[tm];
    }
    seedColorIndex = prefs.getInt(_kSeedColorKey) ?? 0;
    useCustomSeedColor = prefs.getBool(_kUseCustomSeedKey) ?? false;
    customSeedColorValue = prefs.getInt(_kCustomSeedColorKey) ?? 0xFF3F51B5;
    isGridView = prefs.getBool(_kGridViewKey) ?? true;
    gridColumns = (prefs.getInt(_kGridColumnsKey) ?? 3).clamp(2, 4);
    final sm = prefs.getInt(_kSortModeKey) ?? 0;
    sortMode = BookshelfSortMode
        .values[sm.clamp(0, BookshelfSortMode.values.length - 1)];
    pinnedBookUrls = (prefs.getStringList(_kPinnedBooksKey) ?? []).toSet();
    readerSettings =
        ReaderSettings.fromJsonString(prefs.getString(_kReaderSettingsKey));
    searchHistory = prefs.getStringList(_kSearchHistoryKey) ?? [];

    final rawDaily = prefs.getString(_kDailyReadSecondsKey);
    if (rawDaily != null && rawDaily.isNotEmpty) {
      try {
        final map = jsonDecode(rawDaily) as Map<String, dynamic>;
        dailyReadSeconds = map.map((k, v) => MapEntry(k, (v as num).toInt()));
      } catch (_) {}
    }

    final rawFonts = prefs.getString(_kCustomFontsKey);
    if (rawFonts != null && rawFonts.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawFonts) as List;
        customFonts = decoded
            .whereType<Map<String, dynamic>>()
            .map(CustomFontItem.fromJson)
            .toList();
        for (final f in customFonts) {
          await fontManager.loadFontItem(f);
        }
      } catch (_) {}
    }

    final rawStats = prefs.getString(_kReadingStatsKey);
    if (rawStats != null && rawStats.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawStats) as List;
        readingStats = decoded
            .whereType<Map<String, dynamic>>()
            .map(ReadingStatItem.fromJson)
            .toList();
        readingStats.sort((a, b) => b.lastReadAt.compareTo(a.lastReadAt));
      } catch (_) {}
    }

    // Pre-warm local cover file index, adaptive display refresh rate, and Z-Library bookstore state.
    await CoverCacheService.instance.init();
    await DisplayRateService.instance.init();
    zlib.attachAppState(this);
    await zlib.init();

    // Load cached bookshelf, groups & sources from local disk for instant cold start.
    if (isLoggedIn) {
      final cached = await offlineCache.loadLibrarySnapshot();
      if (cached != null) {
        bookshelf = cached.bookshelf;
        groups = cached.groups;
        sources = cached.sources;
      }
    }

    initialized = true;
    notifyListeners();

    if (isLoggedIn) {
      // If we already have cached books, sync quietly in background without spinner.
      if (bookshelf.isNotEmpty) {
        _silentRefreshAll();
      } else {
        await refreshAll();
      }
      syncFontsWithCloud(applyRemoteActiveFont: true);
      wsSync.connect(
        baseUrl: server.baseUrl,
        accessToken: server.accessToken,
      );
    }
  }

  Future<void> _silentRefreshAll() async {
    if (!server.isValid) return;
    try {
      final results = await Future.wait([
        api.getBookshelf(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
        api.getGroups(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
        api.getBookSources(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
          includeDisabled: true,
        ),
      ]);
      bookshelf = results[0] as List<BookItem>;
      groups = results[1] as List<BookGroupItem>;
      sources = results[2] as List<BookSourceItem>;
      _lastNetworkRefreshAt = DateTime.now();
      _scheduleSaveLibrarySnapshot();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _silentRefreshBookshelf() async {
    if (!server.isValid) return;
    try {
      final results = await Future.wait([
        api.getBookshelf(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
        api.getGroups(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
      ]);
      bookshelf = results[0] as List<BookItem>;
      groups = results[1] as List<BookGroupItem>;
      _lastNetworkRefreshAt = DateTime.now();
      _scheduleSaveLibrarySnapshot();
      notifyListeners();
    } catch (_) {}
  }

  Future<void> _persistServer() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kServerConfigKey, jsonEncode(server.toJson()));
  }

  Future<void> login({
    required String baseUrl,
    required String username,
    required String password,
  }) async {
    final normalizedUrl = api.normalizeBaseUrl(baseUrl);
    final token = await api.login(
      baseUrl: normalizedUrl,
      username: username.trim(),
      password: password,
    );
    server = ServerConfig(
      baseUrl: normalizedUrl,
      username: username.trim(),
      accessToken: token,
    );
    await _persistServer();
    notifyListeners();
    await refreshAll();
    wsSync.connect(baseUrl: server.baseUrl, accessToken: server.accessToken);
  }

  Future<void> logout() async {
    wsSync.disconnect();
    server = server.copyWith(accessToken: '');
    bookshelf = [];
    groups = [];
    sources = [];
    await offlineCache.clearLibrarySnapshot();
    await _persistServer();
    notifyListeners();
  }

  Future<void> refreshAll() async {
    if (!server.isValid) return;

    loadingBookshelf = true;
    bookshelfError = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        api.getBookshelf(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
        api.getGroups(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
        ),
        api.getBookSources(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
          includeDisabled: true,
        ),
      ]);
      bookshelf = results[0] as List<BookItem>;
      groups = results[1] as List<BookGroupItem>;
      sources = results[2] as List<BookSourceItem>;
      _lastNetworkRefreshAt = DateTime.now();
      _scheduleSaveLibrarySnapshot();
    } catch (e) {
      bookshelfError = e.toString();
    } finally {
      loadingBookshelf = false;
      notifyListeners();
    }
  }

  Future<void> refreshSourcesOnly() async {
    if (!server.isValid) return;
    sources = await api.getBookSources(
      baseUrl: server.baseUrl,
      accessToken: server.accessToken,
      includeDisabled: true,
    );
    _scheduleSaveLibrarySnapshot();
    notifyListeners();
  }

  Future<void> refreshNasWarehouseRecursive() async {
    if (!server.isValid) return;
    try {
      final results = await Future.wait<dynamic>([
        api
            .getLibraryStatus(
              baseUrl: server.baseUrl,
              accessToken: server.accessToken,
            )
            .catchError((_) => <String, dynamic>{'ok': false}),
        api.listNasLibrary(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
          path: '',
          recursive: true,
        ),
      ]);
      nasStatus = results[0] as Map<String, dynamic>;
      nasAllItems = (results[1] as NasLibraryListing).items;
      notifyListeners();
    } catch (_) {}
  }

  Future<BookItem> openNasWarehouseItem(
    String relPath, {
    bool addToShelf = true,
  }) async {
    final opened = await api.openNasLibraryItem(
      baseUrl: server.baseUrl,
      accessToken: server.accessToken,
      path: relPath,
      addToShelf: addToShelf,
    );
    if (addToShelf) {
      if (!bookshelf.any((b) => b.bookUrl == opened.book.bookUrl)) {
        bookshelf = [opened.book, ...bookshelf];
        notifyListeners();
      }
      unawaited(refreshAll());
    }
    return opened.book;
  }

  Future<void> addBookToShelf(BookItem book) async {
    if (!server.isValid) return;
    await api.saveBook(
      baseUrl: server.baseUrl,
      accessToken: server.accessToken,
      book: book,
    );
    await refreshAll();
  }

  Future<void> removeBookFromShelf(BookItem book) async {
    if (!server.isValid) return;
    await api.deleteBook(
      baseUrl: server.baseUrl,
      accessToken: server.accessToken,
      book: book,
    );
    // 同步清理客户端本地章节正文、插图缓存与封面缓存
    await offlineCache.clearBookCache(book.bookUrl);
    final resolvedCover = resolveCover(book.coverUrl);
    if (resolvedCover.isNotEmpty) {
      await CoverCacheService.instance.removeCachedUrl(resolvedCover);
    }
    bookshelf.removeWhere((b) => b.bookUrl == book.bookUrl);
    if (pinnedBookUrls.remove(book.bookUrl)) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_kPinnedBooksKey, pinnedBookUrls.toList());
    }
    _scheduleSaveLibrarySnapshot();
    notifyListeners();
  }

  void updateLocalBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required String chapterTitle,
    required double pos,
    bool notify = true,
  }) {
    final idx = bookshelf.indexWhere((b) => b.bookUrl == bookUrl);
    if (idx >= 0) {
      bookshelf[idx] = bookshelf[idx].copyWith(
        durChapterIndex: chapterIndex,
        durChapterTitle: chapterTitle,
        durChapterPos: pos,
        durChapterTime: DateTime.now().millisecondsSinceEpoch,
      );
      bookshelf.sort((a, b) => b.durChapterTime.compareTo(a.durChapterTime));
      _scheduleSaveLibrarySnapshot();
      if (notify) notifyListeners();
    }
  }

  Future<void> recordReadingTime({
    required BookItem book,
    required int addedSeconds,
  }) async {
    if (addedSeconds <= 2) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    final idx = readingStats.indexWhere((s) => s.bookUrl == book.bookUrl);
    if (idx >= 0) {
      final old = readingStats[idx];
      readingStats[idx] = ReadingStatItem(
        bookUrl: book.bookUrl,
        bookName: book.name,
        author: book.author,
        readSeconds: old.readSeconds + addedSeconds,
        lastReadAt: now,
      );
    } else {
      readingStats.add(
        ReadingStatItem(
          bookUrl: book.bookUrl,
          bookName: book.name,
          author: book.author,
          readSeconds: addedSeconds,
          lastReadAt: now,
        ),
      );
    }
    readingStats.sort((a, b) => b.lastReadAt.compareTo(a.lastReadAt));
    final today = DateTime.now();
    final dayKey =
        '${today.year}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
    dailyReadSeconds[dayKey] = (dailyReadSeconds[dayKey] ?? 0) + addedSeconds;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kReadingStatsKey,
      jsonEncode(readingStats.map((e) => e.toJson()).toList()),
    );
    await prefs.setString(
      _kDailyReadSecondsKey,
      jsonEncode(dailyReadSeconds),
    );
  }

  bool isPinned(String bookUrl) => pinnedBookUrls.contains(bookUrl);

  Future<void> togglePinBook(String bookUrl) async {
    if (pinnedBookUrls.contains(bookUrl)) {
      pinnedBookUrls.remove(bookUrl);
    } else {
      pinnedBookUrls.add(bookUrl);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kPinnedBooksKey, pinnedBookUrls.toList());
  }

  Future<void> setGridView(bool grid) async {
    isGridView = grid;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kGridViewKey, isGridView);
  }

  Future<void> setGridColumns(int cols) async {
    gridColumns = cols.clamp(2, 4);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kGridColumnsKey, gridColumns);
  }

  Future<void> setSortMode(BookshelfSortMode mode) async {
    sortMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSortModeKey, mode.index);
  }

  List<BookItem> sortedBooks(List<BookItem> input) {
    final list = List<BookItem>.from(input);
    list.sort((a, b) {
      final aPin = pinnedBookUrls.contains(a.bookUrl) ? 1 : 0;
      final bPin = pinnedBookUrls.contains(b.bookUrl) ? 1 : 0;
      if (aPin != bPin) return bPin - aPin;
      switch (sortMode) {
        case BookshelfSortMode.recentRead:
          return b.durChapterTime.compareTo(a.durChapterTime);
        case BookshelfSortMode.recentUpdate:
          return b.latestChapterTime.compareTo(a.latestChapterTime);
        case BookshelfSortMode.bookName:
          return a.name.compareTo(b.name);
      }
    });
    return list;
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThemeModeKey, mode.index);
  }

  Future<void> setPresetSeedColor(int index) async {
    seedColorIndex = index;
    useCustomSeedColor = false;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSeedColorKey, index);
    await prefs.setBool(_kUseCustomSeedKey, false);
  }

  Future<void> setCustomSeedColor(Color color) async {
    customSeedColorValue = color.toARGB32();
    useCustomSeedColor = true;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kCustomSeedColorKey, customSeedColorValue);
    await prefs.setBool(_kUseCustomSeedKey, true);
  }

  Future<void> toggleGridView() async {
    isGridView = !isGridView;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_kGridViewKey, isGridView);
  }

  Future<void> updateReaderSettings(ReaderSettings next) async {
    final fontChanged = next.fontFamily != readerSettings.fontFamily;
    readerSettings = next;
    notifyListeners();
    _readerSettingsSaveTimer?.cancel();
    _readerSettingsSaveTimer = Timer(const Duration(milliseconds: 350), () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_kReaderSettingsKey, readerSettings.toJsonString());
    });
    if (fontChanged && server.isValid) {
      _pushFontsToCloud();
    }
  }

  Future<void> _persistCustomFonts() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kCustomFontsKey,
      jsonEncode(customFonts.map((e) => e.toJson()).toList()),
    );
  }

  String _resolveFontRemoteUrl(String raw) {
    final trimmed = raw.trim();
    if (trimmed.isEmpty) return '';
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final base = api.normalizeBaseUrl(server.baseUrl);
    if (trimmed.startsWith('/')) return '$base$trimmed';
    return '$base/$trimmed';
  }

  Future<int> _pushFontsToCloud({
    Set<String> removedIds = const {},
    bool throwOnError = false,
  }) async {
    if (!server.isValid) return 0;
    try {
      // Merge with existing cloud fonts so a fresh device never wipes another device's fonts.
      final mergedByKey = <String, Map<String, dynamic>>{};
      try {
        final existingRaw = await api.getItem(
          baseUrl: server.baseUrl,
          accessToken: server.accessToken,
          name: _kCloudFontsItemName,
        );
        if (existingRaw != null && existingRaw.trim().isNotEmpty) {
          final decoded = jsonDecode(existingRaw);
          if (decoded is Map<String, dynamic> && decoded['fonts'] is List) {
            for (final entry
                in (decoded['fonts'] as List).whereType<Map<String, dynamic>>()) {
              final id = (entry['id'] ?? '').toString();
              final family = (entry['familyName'] ?? '').toString();
              final remote = (entry['remoteUrl'] ?? '').toString();
              final chunks = entry['remoteChunks'] is List
                  ? (entry['remoteChunks'] as List)
                  : const [];
              if (id.isEmpty ||
                  family.isEmpty ||
                  (remote.isEmpty && chunks.isEmpty)) {
                continue;
              }
              if (removedIds.contains(id)) continue;
              mergedByKey[id] = Map<String, dynamic>.from(entry);
            }
          }
        }
      } catch (_) {}

      for (final f in customFonts) {
        if (!f.hasCloudSource || removedIds.contains(f.id)) continue;
        mergedByKey[f.id] = {
          'id': f.id,
          'displayName': f.displayName,
          'familyName': f.familyName,
          'ext': f.filePath.toLowerCase().endsWith('.otf') ? 'otf' : 'ttf',
          'remoteUrl': f.remoteUrl,
          'remoteChunks': f.remoteChunks,
          'remoteCompressed': f.remoteCompressed,
        };
      }

      final mergedList = mergedByKey.values.toList();
      final payload = jsonEncode({
        'fonts': mergedList,
        'activeFontFamily': readerSettings.fontFamily,
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      });
      await api.setItem(
        baseUrl: server.baseUrl,
        accessToken: server.accessToken,
        name: _kCloudFontsItemName,
        value: payload,
      );
      return mergedList.length;
    } catch (e) {
      if (throwOnError) rethrow;
      return 0;
    }
  }

  Future<CustomFontItem> _ensureFontUploaded(CustomFontItem item) async {
    if (item.hasCloudSource || !server.isValid) return item;
    final file = File(item.filePath);
    if (!await file.exists()) {
      throw Exception('本地字体文件不存在');
    }
    final bytes = await file.readAsBytes();
    final b64Chunks = fontManager.compressAndSplitToBase64Chunks(bytes);
    final chunkKeys = <String>[];
    for (var i = 0; i < b64Chunks.length; i++) {
      final key = 'qingread_font_chunk_${item.id}_$i';
      await api.setItem(
        baseUrl: server.baseUrl,
        accessToken: server.accessToken,
        name: key,
        value: b64Chunks[i],
      );
      chunkKeys.add('item:$key');
    }
    return item.copyWith(
      remoteChunks: chunkKeys,
      remoteCompressed: true,
    );
  }

  Future<String?> syncFontsWithCloud({
    bool applyRemoteActiveFont = false,
  }) async {
    if (!server.isValid) return '请先登录 NAS 服务器';
    if (syncingFonts) return null;
    syncingFonts = true;
    notifyListeners();

    int downloaded = 0;
    int uploaded = 0;
    int cloudCount = 0;
    bool changed = false;
    final errors = <String>[];
    final cloudIds = <String>{};

    try {
      final raw = await api.getItem(
        baseUrl: server.baseUrl,
        accessToken: server.accessToken,
        name: _kCloudFontsItemName,
      );

      String cloudActiveFont = '';
      if (raw != null && raw.trim().isNotEmpty) {
        final decoded = jsonDecode(raw);
        if (decoded is Map<String, dynamic>) {
          cloudActiveFont = (decoded['activeFontFamily'] ?? '').toString();
          final list = decoded['fonts'];
          if (list is List) {
            for (final entry in list.whereType<Map<String, dynamic>>()) {
              final id = (entry['id'] ?? '').toString();
              final displayName = (entry['displayName'] ?? '').toString();
              final familyName = (entry['familyName'] ?? '').toString();
              final remoteUrl = (entry['remoteUrl'] ?? '').toString();
              final remoteChunks = entry['remoteChunks'] is List
                  ? (entry['remoteChunks'] as List)
                      .map((e) => e.toString())
                      .where((e) => e.isNotEmpty)
                      .toList()
                  : const <String>[];
              final remoteCompressed = entry['remoteCompressed'] == true;
              final ext = (entry['ext'] ?? 'ttf').toString();
              if (id.isEmpty ||
                  familyName.isEmpty ||
                  (remoteUrl.isEmpty && remoteChunks.isEmpty)) {
                continue;
              }
              cloudIds.add(id);
              final existingIdx = customFonts.indexWhere(
                (f) => f.id == id || f.familyName == familyName,
              );
              final needsDownload = existingIdx < 0 ||
                  !await File(customFonts[existingIdx].filePath).exists();
              if (needsDownload) {
                try {
                  final cloudItem = CustomFontItem(
                    id: id,
                    displayName: displayName,
                    familyName: familyName,
                    filePath: '$familyName.$ext',
                    remoteUrl: remoteUrl,
                    remoteChunks: remoteChunks,
                    remoteCompressed: remoteCompressed,
                  );
                  final CustomFontItem localItem;
                  if (remoteChunks.isNotEmpty &&
                      remoteChunks.first.startsWith('item:')) {
                    final b64Parts = <String>[];
                    for (final ref in remoteChunks) {
                      final key = ref.substring('item:'.length);
                      final part = await api.getItem(
                        baseUrl: server.baseUrl,
                        accessToken: server.accessToken,
                        name: key,
                      );
                      if (part == null || part.isEmpty) {
                        throw Exception('云端分片缺失: $key');
                      }
                      b64Parts.add(part);
                    }
                    localItem = await fontManager.importFromBase64Chunks(
                      cloudItem: cloudItem,
                      base64Chunks: b64Parts,
                    );
                  } else {
                    final rawSources = remoteChunks.isNotEmpty
                        ? remoteChunks
                        : <String>[remoteUrl];
                    final resolvedUrls = rawSources
                        .map(_resolveFontRemoteUrl)
                        .where((u) => u.isNotEmpty)
                        .toList();
                    localItem = await fontManager.downloadCloudFont(
                      cloudItem: cloudItem,
                      resolvedUrls: resolvedUrls,
                    );
                  }
                  if (existingIdx >= 0) {
                    customFonts[existingIdx] = localItem;
                  } else {
                    customFonts.add(localItem);
                  }
                  downloaded++;
                  changed = true;
                } catch (e) {
                  errors.add('下载《$displayName》失败: $e');
                }
              } else if (!customFonts[existingIdx].hasCloudSource) {
                customFonts[existingIdx] = customFonts[existingIdx].copyWith(
                  remoteUrl: remoteUrl,
                  remoteChunks: remoteChunks,
                  remoteCompressed: remoteCompressed,
                );
                changed = true;
              }
            }
          }
        }
      }

      // Upload any local fonts that don't have a cloud source yet
      for (var i = 0; i < customFonts.length; i++) {
        if (!customFonts[i].hasCloudSource) {
          try {
            final updated = await _ensureFontUploaded(customFonts[i]);
            if (updated.hasCloudSource) {
              customFonts[i] = updated;
              uploaded++;
              changed = true;
            }
          } catch (e) {
            errors.add('上传《${customFonts[i].displayName}》失败: $e');
          }
        }
      }

      if (changed) {
        await _persistCustomFonts();
      }

      final hasLocalNotInCloud = customFonts.any(
        (f) => f.hasCloudSource && !cloudIds.contains(f.id),
      );
      if (uploaded > 0 || hasLocalNotInCloud) {
        cloudCount = await _pushFontsToCloud(throwOnError: true);
      } else {
        cloudCount = cloudIds.length;
      }

      if (applyRemoteActiveFont && cloudActiveFont.isNotEmpty) {
        final hasCloudFont = !cloudActiveFont.startsWith('custom_font_') ||
            customFonts.any((f) => f.familyName == cloudActiveFont);
        if (hasCloudFont &&
            readerSettings.fontFamily != cloudActiveFont &&
            (readerSettings.fontFamily.isEmpty ||
                cloudActiveFont.startsWith('custom_font_'))) {
          readerSettings =
              readerSettings.copyWith(fontFamily: cloudActiveFont);
          final prefs = await SharedPreferences.getInstance();
          await prefs.setString(
              _kReaderSettingsKey, readerSettings.toJsonString());
        }
      }

      if (errors.isNotEmpty) {
        return '同步有异常（下载 $downloaded / 上传 $uploaded）：${errors.first}';
      }
      if (downloaded > 0 || uploaded > 0) {
        return '云端字体同步完成（下载 $downloaded 个，上传 $uploaded 个，云端共 $cloudCount 个）';
      }
      return '云端字体已是最新（云端 $cloudCount 个，本地 ${customFonts.length} 个）';
    } catch (e) {
      return '字体同步失败: $e';
    } finally {
      syncingFonts = false;
      notifyListeners();
    }
  }

  Future<void> addCustomFont(CustomFontItem item) async {
    customFonts.add(item);
    notifyListeners();
    await _persistCustomFonts();

    if (server.isValid) {
      try {
        final uploaded = await _ensureFontUploaded(item);
        final idx = customFonts.indexWhere((f) => f.id == item.id);
        if (idx >= 0 && uploaded.hasCloudSource) {
          customFonts[idx] = uploaded;
          await _persistCustomFonts();
          notifyListeners();
        }
        await _pushFontsToCloud();
      } catch (_) {}
    }
  }

  Future<void> removeCustomFont(CustomFontItem item) async {
    customFonts.removeWhere((f) => f.id == item.id);
    if (readerSettings.fontFamily == item.familyName) {
      await updateReaderSettings(readerSettings.copyWith(fontFamily: ''));
    }
    await fontManager.deleteFontFile(item);
    notifyListeners();
    await _persistCustomFonts();
    if (server.isValid) {
      await _pushFontsToCloud(removedIds: {item.id});
    }
  }

  Future<void> addSearchHistory(String query) async {
    final trimmed = query.trim();
    if (trimmed.isEmpty) return;
    searchHistory.remove(trimmed);
    searchHistory.insert(0, trimmed);
    if (searchHistory.length > 15) {
      searchHistory = searchHistory.sublist(0, 15);
    }
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList(_kSearchHistoryKey, searchHistory);
  }

  Future<void> clearSearchHistory() async {
    searchHistory = [];
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_kSearchHistoryKey);
  }
}
