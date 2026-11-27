import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../models/models.dart';
import '../services/read_api_service.dart';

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
];

class AppState extends ChangeNotifier {
  static const _kProfilesKey = 'server_profiles_v1';
  static const _kActiveProfileIdKey = 'active_profile_id_v1';
  static const _kThemeModeKey = 'theme_mode_v1';
  static const _kSeedColorKey = 'seed_color_index_v1';
  static const _kGridViewKey = 'bookshelf_grid_view_v1';
  static const _kReaderSettingsKey = 'reader_settings_v1';
  static const _kSearchHistoryKey = 'search_history_v1';

  final ReadApiService api = ReadApiService();

  bool initialized = false;
  List<ServerProfile> profiles = [];
  String? activeProfileId;

  ThemeMode themeMode = ThemeMode.system;
  int seedColorIndex = 0;
  bool isGridView = true;
  ReaderSettings readerSettings = const ReaderSettings();
  List<String> searchHistory = [];

  List<BookItem> bookshelf = [];
  List<BookGroupItem> groups = [];
  List<BookSourceItem> sources = [];
  bool loadingBookshelf = false;
  String? bookshelfError;

  ServerProfile? get activeProfile {
    if (profiles.isEmpty) return null;
    if (activeProfileId == null) return profiles.first;
    for (final p in profiles) {
      if (p.id == activeProfileId) return p;
    }
    return profiles.first;
  }

  bool get isLoggedIn =>
      activeProfile != null &&
      activeProfile!.baseUrl.isNotEmpty &&
      activeProfile!.accessToken.isNotEmpty;

  Color get seedColor =>
      kSeedColors[seedColorIndex.clamp(0, kSeedColors.length - 1)].color;

  bool isInBookshelf(String bookUrl) {
    return bookshelf.any((b) => b.bookUrl == bookUrl);
  }

  String resolveCover(String rawCoverUrl) {
    final p = activeProfile;
    if (p == null) return rawCoverUrl;
    return api.resolveCoverUrl(p.baseUrl, rawCoverUrl);
  }

  Future<void> init() async {
    final prefs = await SharedPreferences.getInstance();

    final rawProfiles = prefs.getString(_kProfilesKey);
    if (rawProfiles != null && rawProfiles.isNotEmpty) {
      try {
        final decoded = jsonDecode(rawProfiles) as List;
        profiles = decoded
            .whereType<Map<String, dynamic>>()
            .map(ServerProfile.fromJson)
            .toList();
      } catch (_) {}
    }
    activeProfileId = prefs.getString(_kActiveProfileIdKey);

    final tm = prefs.getInt(_kThemeModeKey);
    if (tm != null && tm >= 0 && tm < ThemeMode.values.length) {
      themeMode = ThemeMode.values[tm];
    }
    seedColorIndex = prefs.getInt(_kSeedColorKey) ?? 0;
    isGridView = prefs.getBool(_kGridViewKey) ?? true;
    readerSettings =
        ReaderSettings.fromJsonString(prefs.getString(_kReaderSettingsKey));
    searchHistory = prefs.getStringList(_kSearchHistoryKey) ?? [];

    initialized = true;
    notifyListeners();

    if (isLoggedIn) {
      await refreshAll();
    }
  }

  Future<void> _persistProfiles() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _kProfilesKey,
      jsonEncode(profiles.map((e) => e.toJson()).toList()),
    );
    if (activeProfileId != null) {
      await prefs.setString(_kActiveProfileIdKey, activeProfileId!);
    } else {
      await prefs.remove(_kActiveProfileIdKey);
    }
  }

  Future<void> loginAndSaveProfile({
    required String label,
    required String baseUrl,
    required String username,
    required String password,
    String? existingId,
  }) async {
    final normalizedUrl = api.normalizeBaseUrl(baseUrl);
    final token = await api.login(
      baseUrl: normalizedUrl,
      username: username.trim(),
      password: password,
    );

    final id = existingId ?? DateTime.now().millisecondsSinceEpoch.toString();
    final profile = ServerProfile(
      id: id,
      label: label.trim().isEmpty ? '我的 NAS' : label.trim(),
      baseUrl: normalizedUrl,
      username: username.trim(),
      accessToken: token,
    );

    final idx = profiles.indexWhere((p) => p.id == id);
    if (idx >= 0) {
      profiles[idx] = profile;
    } else {
      profiles.add(profile);
    }
    activeProfileId = profile.id;
    await _persistProfiles();
    notifyListeners();
    await refreshAll();
  }

  Future<void> switchProfile(String id) async {
    activeProfileId = id;
    bookshelf = [];
    groups = [];
    sources = [];
    await _persistProfiles();
    notifyListeners();
    await refreshAll();
  }

  Future<void> removeProfile(String id) async {
    profiles.removeWhere((p) => p.id == id);
    if (activeProfileId == id) {
      activeProfileId = profiles.isNotEmpty ? profiles.first.id : null;
      bookshelf = [];
      groups = [];
      sources = [];
    }
    await _persistProfiles();
    notifyListeners();
    if (isLoggedIn) {
      await refreshAll();
    }
  }

  Future<void> logoutCurrent() async {
    final p = activeProfile;
    if (p == null) return;
    final idx = profiles.indexWhere((e) => e.id == p.id);
    if (idx >= 0) {
      profiles[idx] = p.copyWith(accessToken: '');
    }
    bookshelf = [];
    groups = [];
    sources = [];
    await _persistProfiles();
    notifyListeners();
  }

  Future<void> refreshAll() async {
    final p = activeProfile;
    if (p == null || p.accessToken.isEmpty) return;

    loadingBookshelf = true;
    bookshelfError = null;
    notifyListeners();

    try {
      final results = await Future.wait([
        api.getBookshelf(baseUrl: p.baseUrl, accessToken: p.accessToken),
        api.getGroups(baseUrl: p.baseUrl, accessToken: p.accessToken),
        api.getBookSources(baseUrl: p.baseUrl, accessToken: p.accessToken),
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

  Future<void> addBookToShelf(BookItem book) async {
    final p = activeProfile;
    if (p == null) return;
    await api.saveBook(
      baseUrl: p.baseUrl,
      accessToken: p.accessToken,
      book: book,
    );
    await refreshAll();
  }

  Future<void> removeBookFromShelf(BookItem book) async {
    final p = activeProfile;
    if (p == null) return;
    await api.deleteBook(
      baseUrl: p.baseUrl,
      accessToken: p.accessToken,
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

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kThemeModeKey, mode.index);
  }

  Future<void> setSeedColorIndex(int index) async {
    seedColorIndex = index;
    notifyListeners();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_kSeedColorKey, index);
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
