import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/book_export_service.dart';
import '../services/font_manager.dart';
import '../services/offline_cache_service.dart';
import '../services/read_api_service.dart';
import '../services/ws_sync_service.dart';

class SeedColorOption {
  final String name;
  final Color color;

  const SeedColorOption(this.name, this.color);
}

const List<SeedColorOption> kSeedColors = [
  SeedColorOption('靛海蓝', Color(0xFF3F51B5)),
  SeedColorOption('莫兰迪绿', Color(0xFF4A7C59)),
  SeedColorOption('暖陶红', Color(0xFFB5533C)),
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
  static const _kReadingStatsKey = 'reading_stats_v1';
  static const _kDailyReadSecondsKey = 'daily_read_seconds_v1';

  final ReadApiService api = ReadApiService();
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
  List<ReadingStatItem> readingStats = [];
  Map<String, int> dailyReadSeconds = {};

  List<BookItem> bookshelf = [];
  List<BookGroupItem> groups = [];
  List<BookSourceItem> sources = [];
  bool loadingBookshelf = false;
  String? bookshelfError;

  bool get isLoggedIn => server.isValid;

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

    initialized = true;
    notifyListeners();

    if (isLoggedIn) {
      await refreshAll();
      wsSync.connect(
        baseUrl: server.baseUrl,
        accessToken: server.accessToken,
      );
    }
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
    notifyListeners();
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
    bookshelf.removeWhere((b) => b.bookUrl == book.bookUrl);
    notifyListeners();
  }

  void updateLocalBookProgress({
    required String bookUrl,
    required int chapterIndex,
    required String chapterTitle,
    required double pos,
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
      notifyListeners();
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
    readerSettings = next;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_kReaderSettingsKey, next.toJsonString());
  }

  Future<void> addCustomFont(CustomFontItem item) async {
    customFonts.add(item);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kCustomFontsKey,
      jsonEncode(customFonts.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> removeCustomFont(CustomFontItem item) async {
    customFonts.removeWhere((f) => f.id == item.id);
    if (readerSettings.fontFamily == item.familyName) {
      await updateReaderSettings(readerSettings.copyWith(fontFamily: ''));
    }
    await fontManager.deleteFontFile(item);
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kCustomFontsKey,
      jsonEncode(customFonts.map((e) => e.toJson()).toList()),
    );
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
