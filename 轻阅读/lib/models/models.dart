import 'dart:convert';
import 'package:flutter/material.dart';

class ServerConfig {
  final String baseUrl;
  final String username;
  final String accessToken;

  const ServerConfig({
    this.baseUrl = '',
    this.username = '',
    this.accessToken = '',
  });

  bool get isValid => baseUrl.isNotEmpty && accessToken.isNotEmpty;

  ServerConfig copyWith({
    String? baseUrl,
    String? username,
    String? accessToken,
  }) {
    return ServerConfig(
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      accessToken: accessToken ?? this.accessToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'baseUrl': baseUrl,
        'username': username,
        'accessToken': accessToken,
      };

  factory ServerConfig.fromJson(Map<String, dynamic> json) {
    return ServerConfig(
      baseUrl: (json['baseUrl'] ?? '').toString(),
      username: (json['username'] ?? '').toString(),
      accessToken: (json['accessToken'] ?? '').toString(),
    );
  }
}

class BookItem {
  final String bookUrl;
  final String tocUrl;
  final String origin;
  final String originName;
  final String name;
  final String author;
  final String kind;
  final String coverUrl;
  final String intro;
  final String bookgroup;
  final String latestChapterTitle;
  final int totalChapterNum;
  final String durChapterTitle;
  final int durChapterIndex;
  final double durChapterPos;
  final int durChapterTime;
  final int latestChapterTime;
  final String wordCount;
  final bool useReplaceRule;
  final int type;

  const BookItem({
    required this.bookUrl,
    this.tocUrl = '',
    this.origin = '',
    this.originName = '',
    required this.name,
    this.author = '',
    this.kind = '',
    this.coverUrl = '',
    this.intro = '',
    this.bookgroup = '',
    this.latestChapterTitle = '',
    this.totalChapterNum = 0,
    this.durChapterTitle = '',
    this.durChapterIndex = 0,
    this.durChapterPos = 0.0,
    this.durChapterTime = 0,
    this.latestChapterTime = 0,
    this.wordCount = '',
    this.useReplaceRule = true,
    this.type = 0,
  });

  int get unreadCount {
    if (totalChapterNum <= 0) return 0;
    final left = totalChapterNum - durChapterIndex - 1;
    return left < 0 ? 0 : left;
  }

  bool get isLocal => origin == 'loc_book';

  bool get isNasWarehouse => bookUrl.startsWith('nas://');

  bool get isManga {
    if (type == 2) return true;
    final lower = bookUrl.toLowerCase();
    return lower.endsWith('.cbz') ||
        lower.endsWith('.zip') ||
        originName.contains('漫画') ||
        originName.toUpperCase().contains('CBZ');
  }

  String get formatBadge {
    final lower = bookUrl.toLowerCase();
    if (isManga) return lower.endsWith('.cbz') ? 'CBZ' : '漫画';
    if (isLocal) {
      if (lower.endsWith('.epub')) return 'EPUB';
      if (lower.endsWith('.txt')) return 'TXT';
      return '本地';
    }
    return '连载';
  }

  double get readProgressRatio {
    if (totalChapterNum <= 0) return 0.0;
    return ((durChapterIndex + 1) / totalChapterNum).clamp(0.0, 1.0);
  }

  BookItem copyWith({
    String? bookUrl,
    String? tocUrl,
    String? origin,
    String? originName,
    String? name,
    String? author,
    String? kind,
    String? coverUrl,
    String? intro,
    String? bookgroup,
    String? latestChapterTitle,
    int? totalChapterNum,
    String? durChapterTitle,
    int? durChapterIndex,
    double? durChapterPos,
    int? durChapterTime,
    String? wordCount,
    bool? useReplaceRule,
    int? type,
  }) {
    return BookItem(
      bookUrl: bookUrl ?? this.bookUrl,
      tocUrl: tocUrl ?? this.tocUrl,
      origin: origin ?? this.origin,
      originName: originName ?? this.originName,
      name: name ?? this.name,
      author: author ?? this.author,
      kind: kind ?? this.kind,
      coverUrl: coverUrl ?? this.coverUrl,
      intro: intro ?? this.intro,
      bookgroup: bookgroup ?? this.bookgroup,
      latestChapterTitle: latestChapterTitle ?? this.latestChapterTitle,
      totalChapterNum: totalChapterNum ?? this.totalChapterNum,
      durChapterTitle: durChapterTitle ?? this.durChapterTitle,
      durChapterIndex: durChapterIndex ?? this.durChapterIndex,
      durChapterPos: durChapterPos ?? this.durChapterPos,
      durChapterTime: durChapterTime ?? this.durChapterTime,
      wordCount: wordCount ?? this.wordCount,
      useReplaceRule: useReplaceRule ?? this.useReplaceRule,
      type: type ?? this.type,
    );
  }

  static int _toInt(dynamic v, [int fallback = 0]) {
    if (v == null) return fallback;
    if (v is int) return v;
    if (v is num) return v.toInt();
    return int.tryParse(v.toString()) ?? fallback;
  }

  static double _toDouble(dynamic v, [double fallback = 0.0]) {
    if (v == null) return fallback;
    if (v is double) return v;
    if (v is num) return v.toDouble();
    return double.tryParse(v.toString()) ?? fallback;
  }

  factory BookItem.fromJson(Map<String, dynamic> json) {
    final customCover = (json['customCoverUrl'] ?? '').toString().trim();
    final rawCover = (json['coverUrl'] ?? '').toString().trim();
    final customIntro = (json['customIntro'] ?? '').toString().trim();
    final rawIntro = (json['intro'] ?? '').toString().trim();

    return BookItem(
      bookUrl: (json['bookUrl'] ?? '').toString(),
      tocUrl: (json['tocUrl'] ?? '').toString(),
      origin: (json['origin'] ?? '').toString(),
      originName: (json['originName'] ?? '').toString(),
      name: (json['name'] ?? '未命名书籍').toString(),
      author: (json['author'] ?? '').toString(),
      kind: (json['kind'] ?? '').toString(),
      coverUrl: customCover.isNotEmpty ? customCover : rawCover,
      intro: customIntro.isNotEmpty ? customIntro : rawIntro,
      bookgroup: (json['bookgroup'] ?? '').toString(),
      latestChapterTitle: (json['latestChapterTitle'] ?? '').toString(),
      totalChapterNum: _toInt(json['totalChapterNum']),
      durChapterTitle: (json['durChapterTitle'] ?? '').toString(),
      durChapterIndex: _toInt(json['durChapterIndex']),
      durChapterPos: _toDouble(json['durChapterPos']),
      durChapterTime: _toInt(json['durChapterTime']),
      latestChapterTime: _toInt(json['latestChapterTime']),
      wordCount: (json['wordCount'] ?? '').toString(),
      useReplaceRule: json['useReplaceRule'] == null
          ? true
          : (json['useReplaceRule'] == true || json['useReplaceRule'] == 1),
      type: _toInt(json['type']),
    );
  }

  Map<String, dynamic> toCacheJson() => {
        'bookUrl': bookUrl,
        'tocUrl': tocUrl,
        'origin': origin,
        'originName': originName,
        'name': name,
        'author': author,
        'kind': kind,
        'coverUrl': coverUrl,
        'intro': intro,
        'bookgroup': bookgroup,
        'latestChapterTitle': latestChapterTitle,
        'totalChapterNum': totalChapterNum,
        'durChapterTitle': durChapterTitle,
        'durChapterIndex': durChapterIndex,
        'durChapterPos': durChapterPos,
        'durChapterTime': durChapterTime,
        'latestChapterTime': latestChapterTime,
        'wordCount': wordCount,
        'useReplaceRule': useReplaceRule,
        'type': type,
      };

  Map<String, dynamic> toSearchBookJson() => {
        'bookUrl': bookUrl,
        'tocUrl': tocUrl,
        'origin': origin,
        'originName': originName,
        'name': name,
        'author': author,
        'kind': kind,
        'coverUrl': coverUrl,
        'intro': intro,
        'wordCount': wordCount,
        'latestChapterTitle': latestChapterTitle,
        'type': type,
      };
}

class BookGroupItem {
  final String name;
  final int order;

  const BookGroupItem({required this.name, this.order = 0});

  factory BookGroupItem.fromJson(Map<String, dynamic> json) {
    return BookGroupItem(
      name: (json['bookgroup'] ?? '').toString(),
      order: BookItem._toInt(json['grouporder']),
    );
  }

  Map<String, dynamic> toJson() => {
        'bookgroup': name,
        'grouporder': order,
      };
}

class BookSourceItem {
  final String name;
  final String url;
  final String group;
  final bool enabled;
  final bool enabledExplore;

  const BookSourceItem({
    required this.name,
    required this.url,
    this.group = '',
    this.enabled = true,
    this.enabledExplore = false,
  });

  BookSourceItem copyWith({
    String? name,
    String? url,
    String? group,
    bool? enabled,
    bool? enabledExplore,
  }) {
    return BookSourceItem(
      name: name ?? this.name,
      url: url ?? this.url,
      group: group ?? this.group,
      enabled: enabled ?? this.enabled,
      enabledExplore: enabledExplore ?? this.enabledExplore,
    );
  }

  factory BookSourceItem.fromJson(Map<String, dynamic> json) {
    return BookSourceItem(
      name: (json['bookSourceName'] ?? '').toString(),
      url: (json['bookSourceUrl'] ?? '').toString(),
      group: (json['bookSourceGroup'] ?? '').toString(),
      enabled: json['enabled'] != false,
      enabledExplore: json['enabledExplore'] == true,
    );
  }

  Map<String, dynamic> toJson() => {
        'bookSourceName': name,
        'bookSourceUrl': url,
        'bookSourceGroup': group,
        'enabled': enabled,
        'enabledExplore': enabledExplore,
      };
}

class ExploreKindItem {
  final String title;
  final String url;

  const ExploreKindItem({required this.title, required this.url});

  factory ExploreKindItem.fromJson(Map<String, dynamic> json) {
    return ExploreKindItem(
      title: (json['title'] ?? '').toString(),
      url: (json['url'] ?? '').toString(),
    );
  }
}

class ChapterItem {
  final String title;
  final String url;
  final int index;
  final bool isVolume;

  const ChapterItem({
    required this.title,
    required this.url,
    required this.index,
    this.isVolume = false,
  });

  factory ChapterItem.fromJson(Map<String, dynamic> json, int fallbackIndex) {
    return ChapterItem(
      title: (json['title'] ?? '第 ${fallbackIndex + 1} 章').toString(),
      url: (json['url'] ?? '').toString(),
      index: BookItem._toInt(json['index'], fallbackIndex),
      isVolume: json['isVolume'] == true,
    );
  }
}

class BookmarkItem {
  final String id;
  final String chapterName;
  final int chapterIndex;
  final double chapterPos;

  const BookmarkItem({
    required this.id,
    required this.chapterName,
    required this.chapterIndex,
    required this.chapterPos,
  });

  factory BookmarkItem.fromJson(Map<String, dynamic> json) {
    return BookmarkItem(
      id: (json['id'] ?? '').toString(),
      chapterName: (json['cname'] ?? json['chapterName'] ?? '书签').toString(),
      chapterIndex: BookItem._toInt(json['cindex']),
      chapterPos: BookItem._toDouble(json['cpos']),
    );
  }
}

class ReplaceRuleItem {
  final String id;
  final String name;
  final String groupName;
  final String pattern;
  final String replacement;
  final String scope;
  final bool scopeTitle;
  final bool scopeContent;
  final String excludeScope;
  final bool isEnabled;
  final bool isRegex;

  const ReplaceRuleItem({
    this.id = '',
    required this.name,
    this.groupName = '',
    required this.pattern,
    this.replacement = '',
    this.scope = '',
    this.scopeTitle = false,
    this.scopeContent = true,
    this.excludeScope = '',
    this.isEnabled = true,
    this.isRegex = false,
  });

  ReplaceRuleItem copyWith({
    String? id,
    String? name,
    String? groupName,
    String? pattern,
    String? replacement,
    String? scope,
    bool? scopeTitle,
    bool? scopeContent,
    String? excludeScope,
    bool? isEnabled,
    bool? isRegex,
  }) {
    return ReplaceRuleItem(
      id: id ?? this.id,
      name: name ?? this.name,
      groupName: groupName ?? this.groupName,
      pattern: pattern ?? this.pattern,
      replacement: replacement ?? this.replacement,
      scope: scope ?? this.scope,
      scopeTitle: scopeTitle ?? this.scopeTitle,
      scopeContent: scopeContent ?? this.scopeContent,
      excludeScope: excludeScope ?? this.excludeScope,
      isEnabled: isEnabled ?? this.isEnabled,
      isRegex: isRegex ?? this.isRegex,
    );
  }

  Map<String, dynamic> toJson() => {
        if (id.isNotEmpty) 'id': id,
        'name': name,
        'groupname': groupName,
        'pattern': pattern,
        'replacement': replacement,
        'scope': scope,
        'scopeTitle': scopeTitle,
        'scopeContent': scopeContent,
        'excludeScope': excludeScope,
        'isEnabled': isEnabled,
        'isRegex': isRegex,
        'timeoutMillisecond': 3000,
      };

  factory ReplaceRuleItem.fromJson(Map<String, dynamic> json) {
    return ReplaceRuleItem(
      id: (json['id'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      groupName: (json['groupname'] ?? json['group'] ?? '').toString(),
      pattern: (json['pattern'] ?? '').toString(),
      replacement: (json['replacement'] ?? '').toString(),
      scope: (json['scope'] ?? '').toString(),
      scopeTitle: json['scopeTitle'] == true,
      scopeContent: json['scopeContent'] != false,
      excludeScope: (json['excludeScope'] ?? '').toString(),
      isEnabled: json['isEnabled'] != false,
      isRegex: json['isRegex'] == true,
    );
  }
}

enum BookshelfSortMode {
  recentRead,
  recentUpdate,
  bookName,
}

class CustomFontItem {
  final String id;
  final String displayName;
  final String familyName;
  final String filePath;
  final String remoteUrl;
  final List<String> remoteChunks;
  final bool remoteCompressed;

  const CustomFontItem({
    required this.id,
    required this.displayName,
    required this.familyName,
    required this.filePath,
    this.remoteUrl = '',
    this.remoteChunks = const [],
    this.remoteCompressed = false,
  });

  bool get hasCloudSource => remoteUrl.isNotEmpty || remoteChunks.isNotEmpty;

  CustomFontItem copyWith({
    String? id,
    String? displayName,
    String? familyName,
    String? filePath,
    String? remoteUrl,
    List<String>? remoteChunks,
    bool? remoteCompressed,
  }) {
    return CustomFontItem(
      id: id ?? this.id,
      displayName: displayName ?? this.displayName,
      familyName: familyName ?? this.familyName,
      filePath: filePath ?? this.filePath,
      remoteUrl: remoteUrl ?? this.remoteUrl,
      remoteChunks: remoteChunks ?? this.remoteChunks,
      remoteCompressed: remoteCompressed ?? this.remoteCompressed,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'displayName': displayName,
        'familyName': familyName,
        'filePath': filePath,
        'remoteUrl': remoteUrl,
        'remoteChunks': remoteChunks,
        'remoteCompressed': remoteCompressed,
      };

  factory CustomFontItem.fromJson(Map<String, dynamic> json) {
    final chunks = json['remoteChunks'] is List
        ? (json['remoteChunks'] as List)
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList()
        : const <String>[];
    return CustomFontItem(
      id: (json['id'] ?? '').toString(),
      displayName: (json['displayName'] ?? '').toString(),
      familyName: (json['familyName'] ?? '').toString(),
      filePath: (json['filePath'] ?? '').toString(),
      remoteUrl: (json['remoteUrl'] ?? '').toString(),
      remoteChunks: chunks,
      remoteCompressed: json['remoteCompressed'] == true,
    );
  }
}

class ReadingStatItem {
  final String bookUrl;
  final String bookName;
  final String author;
  final int readSeconds;
  final int lastReadAt;

  const ReadingStatItem({
    required this.bookUrl,
    required this.bookName,
    this.author = '',
    required this.readSeconds,
    required this.lastReadAt,
  });

  Map<String, dynamic> toJson() => {
        'bookUrl': bookUrl,
        'bookName': bookName,
        'author': author,
        'readSeconds': readSeconds,
        'lastReadAt': lastReadAt,
      };

  factory ReadingStatItem.fromJson(Map<String, dynamic> json) {
    return ReadingStatItem(
      bookUrl: (json['bookUrl'] ?? '').toString(),
      bookName: (json['bookName'] ?? '').toString(),
      author: (json['author'] ?? '').toString(),
      readSeconds: BookItem._toInt(json['readSeconds']),
      lastReadAt: BookItem._toInt(json['lastReadAt']),
    );
  }
}

enum PageTurnMode {
  slide,
  none,
  scroll,
}

enum TapZoneAction {
  prevPage,
  nextPage,
  menu,
  prevChapter,
  nextChapter,
  none,
}

extension TapZoneActionExt on TapZoneAction {
  String get label {
    switch (this) {
      case TapZoneAction.prevPage:
        return '上一页';
      case TapZoneAction.nextPage:
        return '下一页';
      case TapZoneAction.menu:
        return '呼出菜单';
      case TapZoneAction.prevChapter:
        return '上一章';
      case TapZoneAction.nextChapter:
        return '下一章';
      case TapZoneAction.none:
        return '无操作';
    }
  }
}

const List<int> kDefaultTapZoneActions = [
  0, 0, 1, // 左上: 上一页, 中上: 上一页, 右上: 下一页
  0, 2, 1, // 左中: 上一页, 正中: 呼出菜单, 右中: 下一页
  0, 1, 1, // 左下: 上一页, 中下: 下一页, 右下: 下一页
];

class ReaderThemePreset {
  final String name;
  final Color background;
  final Color text;
  final Color secondaryText;
  final bool isDark;

  const ReaderThemePreset({
    required this.name,
    required this.background,
    required this.text,
    required this.secondaryText,
    this.isDark = false,
  });
}

const List<ReaderThemePreset> kReaderThemes = [
  ReaderThemePreset(
    name: '羊皮纸',
    background: Color(0xFFF5EFE0),
    text: Color(0xFF2D261E),
    secondaryText: Color(0xFF7B6E5D),
  ),
  ReaderThemePreset(
    name: '素雅白',
    background: Color(0xFFFAFAFA),
    text: Color(0xFF1F1F1F),
    secondaryText: Color(0xFF6E6E6E),
  ),
  ReaderThemePreset(
    name: '护眼绿',
    background: Color(0xFFDCECD5),
    text: Color(0xFF1E2D1E),
    secondaryText: Color(0xFF566E56),
  ),
  ReaderThemePreset(
    name: '松雾青',
    background: Color(0xFFDCEAE7),
    text: Color(0xFF1C2D2A),
    secondaryText: Color(0xFF54706B),
  ),
  ReaderThemePreset(
    name: '静谧灰',
    background: Color(0xFFE7E8EC),
    text: Color(0xFF23252A),
    secondaryText: Color(0xFF646873),
  ),
  ReaderThemePreset(
    name: '暖杏黄',
    background: Color(0xFFF6E7CE),
    text: Color(0xFF3A2918),
    secondaryText: Color(0xFF836A4E),
  ),
  ReaderThemePreset(
    name: '樱花粉',
    background: Color(0xFFF8EBF0),
    text: Color(0xFF332028),
    secondaryText: Color(0xFF7E616D),
  ),
  ReaderThemePreset(
    name: '墨蓝夜',
    background: Color(0xFF161B22),
    text: Color(0xFFC9D1D9),
    secondaryText: Color(0xFF7D8590),
    isDark: true,
  ),
  ReaderThemePreset(
    name: '深邃黑',
    background: Color(0xFF0E0F11),
    text: Color(0xFFBFC4CC),
    secondaryText: Color(0xFF6F7682),
    isDark: true,
  ),
];

enum HeaderFooterItem {
  none,
  bookTitle,
  chapterTitle,
  chapterProgress,
  bookPercent,
  pageNumber,
  time,
  chapterAndPercent,
}

extension HeaderFooterItemExt on HeaderFooterItem {
  String get label {
    switch (this) {
      case HeaderFooterItem.none:
        return '不显示';
      case HeaderFooterItem.bookTitle:
        return '书名';
      case HeaderFooterItem.chapterTitle:
        return '章节名';
      case HeaderFooterItem.chapterProgress:
        return '章节数';
      case HeaderFooterItem.bookPercent:
        return '阅读进度%';
      case HeaderFooterItem.pageNumber:
        return '当前页码';
      case HeaderFooterItem.time:
        return '当前时间';
      case HeaderFooterItem.chapterAndPercent:
        return '章节+进度';
    }
  }
}

class ReaderSettings {
  final double fontSize;
  final int fontWeightIndex; // 0: w300, 1: w400, 2: w500, 3: w600
  final double lineHeight;
  final double letterSpacing;
  final double paragraphSpacing;
  final int paragraphIndent; // 0, 2, 4
  final double paddingLeft;
  final double paddingRight;
  final double paddingTop;
  final double paddingBottom;
  final bool justifyText;
  final PageTurnMode pageTurnMode;
  final List<int> tapZoneActions;
  final bool showHeader;
  final bool showFooter;
  final bool showTime;
  final HeaderFooterItem headerLeft;
  final HeaderFooterItem headerCenter;
  final HeaderFooterItem headerRight;
  final HeaderFooterItem footerLeft;
  final HeaderFooterItem footerCenter;
  final HeaderFooterItem footerRight;
  final double headerFooterFontSize;
  final double headerPaddingTop;
  final double headerPaddingBottom;
  final double headerPaddingLeft;
  final double headerPaddingRight;
  final double footerPaddingTop;
  final double footerPaddingBottom;
  final double footerPaddingLeft;
  final double footerPaddingRight;
  final String fontFamily; // '' = system, 'serif', 'sans-serif', 'monospace', or custom family
  final int themeIndex;
  final bool followSystemTheme;
  final int dayThemeIndex;
  final int nightThemeIndex;
  final bool useCustomColors;
  final int customBgColor;
  final int customTextColor;

  const ReaderSettings({
    this.fontSize = 19.0,
    this.fontWeightIndex = 1,
    this.lineHeight = 1.75,
    this.letterSpacing = 0.2,
    this.paragraphSpacing = 12.0,
    this.paragraphIndent = 2,
    this.paddingLeft = 20.0,
    this.paddingRight = 20.0,
    this.paddingTop = 12.0,
    this.paddingBottom = 12.0,
    this.justifyText = true,
    this.pageTurnMode = PageTurnMode.slide,
    this.tapZoneActions = kDefaultTapZoneActions,
    this.showHeader = true,
    this.showFooter = true,
    this.showTime = true,
    this.headerLeft = HeaderFooterItem.chapterTitle,
    this.headerCenter = HeaderFooterItem.none,
    this.headerRight = HeaderFooterItem.none,
    this.footerLeft = HeaderFooterItem.chapterAndPercent,
    this.footerCenter = HeaderFooterItem.time,
    this.footerRight = HeaderFooterItem.pageNumber,
    this.headerFooterFontSize = 12.0,
    this.headerPaddingTop = 6.0,
    this.headerPaddingBottom = 2.0,
    this.headerPaddingLeft = 20.0,
    this.headerPaddingRight = 20.0,
    this.footerPaddingTop = 2.0,
    this.footerPaddingBottom = 8.0,
    this.footerPaddingLeft = 20.0,
    this.footerPaddingRight = 20.0,
    this.fontFamily = '',
    this.themeIndex = 0,
    this.followSystemTheme = false,
    this.dayThemeIndex = 0,
    this.nightThemeIndex = 8,
    this.useCustomColors = false,
    this.customBgColor = 0xFFF5EFE0,
    this.customTextColor = 0xFF2D261E,
  });

  double get horizontalPadding => paddingLeft;
  double get verticalPadding => paddingTop;

  TapZoneAction actionForZone(int zoneIndex) {
    final safeIdx = zoneIndex.clamp(0, 8);
    final raw = safeIdx < tapZoneActions.length
        ? tapZoneActions[safeIdx]
        : kDefaultTapZoneActions[safeIdx];
    return TapZoneAction
        .values[raw.clamp(0, TapZoneAction.values.length - 1)];
  }

  bool get isScrollMode => pageTurnMode == PageTurnMode.scroll;

  FontWeight get fontWeight {
    switch (fontWeightIndex) {
      case 0:
        return FontWeight.w300;
      case 2:
        return FontWeight.w500;
      case 3:
        return FontWeight.w600;
      default:
        return FontWeight.w400;
    }
  }

  ReaderThemePreset get preset {
    if (useCustomColors) {
      final bg = Color(customBgColor);
      final txt = Color(customTextColor);
      final dark = bg.computeLuminance() < 0.35;
      return ReaderThemePreset(
        name: '自定义',
        background: bg,
        text: txt,
        secondaryText: txt.withValues(alpha: 0.6),
        isDark: dark,
      );
    }
    return kReaderThemes[themeIndex.clamp(0, kReaderThemes.length - 1)];
  }

  ReaderThemePreset resolvePreset(Brightness platformBrightness) {
    if (followSystemTheme) {
      if (platformBrightness == Brightness.dark) {
        final idx = nightThemeIndex.clamp(0, kReaderThemes.length - 1);
        final candidate = kReaderThemes[idx];
        return candidate.isDark ? candidate : kReaderThemes.last;
      } else {
        final idx = dayThemeIndex.clamp(0, kReaderThemes.length - 1);
        final candidate = kReaderThemes[idx];
        return !candidate.isDark ? candidate : kReaderThemes.first;
      }
    }
    return preset;
  }

  ReaderSettings copyWith({
    double? fontSize,
    int? fontWeightIndex,
    double? lineHeight,
    double? letterSpacing,
    double? paragraphSpacing,
    int? paragraphIndent,
    double? paddingLeft,
    double? paddingRight,
    double? paddingTop,
    double? paddingBottom,
    bool? justifyText,
    PageTurnMode? pageTurnMode,
    List<int>? tapZoneActions,
    bool? showHeader,
    bool? showFooter,
    bool? showTime,
    HeaderFooterItem? headerLeft,
    HeaderFooterItem? headerCenter,
    HeaderFooterItem? headerRight,
    HeaderFooterItem? footerLeft,
    HeaderFooterItem? footerCenter,
    HeaderFooterItem? footerRight,
    double? headerFooterFontSize,
    double? headerPaddingTop,
    double? headerPaddingBottom,
    double? headerPaddingLeft,
    double? headerPaddingRight,
    double? footerPaddingTop,
    double? footerPaddingBottom,
    double? footerPaddingLeft,
    double? footerPaddingRight,
    String? fontFamily,
    int? themeIndex,
    bool? followSystemTheme,
    int? dayThemeIndex,
    int? nightThemeIndex,
    bool? useCustomColors,
    int? customBgColor,
    int? customTextColor,
  }) {
    return ReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      fontWeightIndex: fontWeightIndex ?? this.fontWeightIndex,
      lineHeight: lineHeight ?? this.lineHeight,
      letterSpacing: letterSpacing ?? this.letterSpacing,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      paragraphIndent: paragraphIndent ?? this.paragraphIndent,
      paddingLeft: paddingLeft ?? this.paddingLeft,
      paddingRight: paddingRight ?? this.paddingRight,
      paddingTop: paddingTop ?? this.paddingTop,
      paddingBottom: paddingBottom ?? this.paddingBottom,
      justifyText: justifyText ?? this.justifyText,
      pageTurnMode: pageTurnMode ?? this.pageTurnMode,
      tapZoneActions: tapZoneActions ?? this.tapZoneActions,
      showHeader: showHeader ?? this.showHeader,
      showFooter: showFooter ?? this.showFooter,
      showTime: showTime ?? this.showTime,
      headerLeft: headerLeft ?? this.headerLeft,
      headerCenter: headerCenter ?? this.headerCenter,
      headerRight: headerRight ?? this.headerRight,
      footerLeft: footerLeft ?? this.footerLeft,
      footerCenter: footerCenter ?? this.footerCenter,
      footerRight: footerRight ?? this.footerRight,
      headerFooterFontSize: headerFooterFontSize ?? this.headerFooterFontSize,
      headerPaddingTop: headerPaddingTop ?? this.headerPaddingTop,
      headerPaddingBottom: headerPaddingBottom ?? this.headerPaddingBottom,
      headerPaddingLeft: headerPaddingLeft ?? this.headerPaddingLeft,
      headerPaddingRight: headerPaddingRight ?? this.headerPaddingRight,
      footerPaddingTop: footerPaddingTop ?? this.footerPaddingTop,
      footerPaddingBottom: footerPaddingBottom ?? this.footerPaddingBottom,
      footerPaddingLeft: footerPaddingLeft ?? this.footerPaddingLeft,
      footerPaddingRight: footerPaddingRight ?? this.footerPaddingRight,
      fontFamily: fontFamily ?? this.fontFamily,
      themeIndex: themeIndex ?? this.themeIndex,
      followSystemTheme: followSystemTheme ?? this.followSystemTheme,
      dayThemeIndex: dayThemeIndex ?? this.dayThemeIndex,
      nightThemeIndex: nightThemeIndex ?? this.nightThemeIndex,
      useCustomColors: useCustomColors ?? this.useCustomColors,
      customBgColor: customBgColor ?? this.customBgColor,
      customTextColor: customTextColor ?? this.customTextColor,
    );
  }

  String toJsonString() => jsonEncode({
        'fontSize': fontSize,
        'fontWeightIndex': fontWeightIndex,
        'lineHeight': lineHeight,
        'letterSpacing': letterSpacing,
        'paragraphSpacing': paragraphSpacing,
        'paragraphIndent': paragraphIndent,
        'paddingLeft': paddingLeft,
        'paddingRight': paddingRight,
        'paddingTop': paddingTop,
        'paddingBottom': paddingBottom,
        'horizontalPadding': paddingLeft,
        'verticalPadding': paddingTop,
        'justifyText': justifyText,
        'pageTurnMode': pageTurnMode.index,
        'tapZoneActions': tapZoneActions,
        'showHeader': showHeader,
        'showFooter': showFooter,
        'showTime': showTime,
        'headerLeft': headerLeft.index,
        'headerCenter': headerCenter.index,
        'headerRight': headerRight.index,
        'footerLeft': footerLeft.index,
        'footerCenter': footerCenter.index,
        'footerRight': footerRight.index,
        'headerFooterFontSize': headerFooterFontSize,
        'headerPaddingTop': headerPaddingTop,
        'headerPaddingBottom': headerPaddingBottom,
        'headerPaddingLeft': headerPaddingLeft,
        'headerPaddingRight': headerPaddingRight,
        'footerPaddingTop': footerPaddingTop,
        'footerPaddingBottom': footerPaddingBottom,
        'footerPaddingLeft': footerPaddingLeft,
        'footerPaddingRight': footerPaddingRight,
        'fontFamily': fontFamily,
        'themeIndex': themeIndex,
        'followSystemTheme': followSystemTheme,
        'dayThemeIndex': dayThemeIndex,
        'nightThemeIndex': nightThemeIndex,
        'useCustomColors': useCustomColors,
        'customBgColor': customBgColor,
        'customTextColor': customTextColor,
      });

  static HeaderFooterItem _hfItem(dynamic raw, HeaderFooterItem fallback) {
    if (raw is num) {
      final idx = raw.toInt();
      if (idx >= 0 && idx < HeaderFooterItem.values.length) {
        return HeaderFooterItem.values[idx];
      }
    }
    return fallback;
  }

  factory ReaderSettings.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return const ReaderSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      final modeIdx = (map['pageTurnMode'] as num?)?.toInt() ?? 0;
      List<int> zones = kDefaultTapZoneActions;
      if (map['tapZoneActions'] is List &&
          (map['tapZoneActions'] as List).length == 9) {
        zones = (map['tapZoneActions'] as List)
            .map((e) => (e as num?)?.toInt() ?? 0)
            .toList();
      }
      final legacyH = (map['horizontalPadding'] as num?)?.toDouble() ?? 20.0;
      final legacyV = (map['verticalPadding'] as num?)?.toDouble() ?? 12.0;
      final legacyShowTime = map['showTime'] != false;
      return ReaderSettings(
        fontSize: (map['fontSize'] as num?)?.toDouble() ?? 19.0,
        fontWeightIndex: (map['fontWeightIndex'] as num?)?.toInt() ?? 1,
        lineHeight: (map['lineHeight'] as num?)?.toDouble() ?? 1.75,
        letterSpacing: (map['letterSpacing'] as num?)?.toDouble() ?? 0.2,
        paragraphSpacing: (map['paragraphSpacing'] as num?)?.toDouble() ?? 12.0,
        paragraphIndent: (map['paragraphIndent'] as num?)?.toInt() ?? 2,
        paddingLeft: (map['paddingLeft'] as num?)?.toDouble() ?? legacyH,
        paddingRight: (map['paddingRight'] as num?)?.toDouble() ?? legacyH,
        paddingTop: (map['paddingTop'] as num?)?.toDouble() ?? legacyV,
        paddingBottom: (map['paddingBottom'] as num?)?.toDouble() ?? legacyV,
        justifyText: map['justifyText'] != false,
        pageTurnMode: PageTurnMode
            .values[modeIdx.clamp(0, PageTurnMode.values.length - 1)],
        tapZoneActions: zones,
        showHeader: map['showHeader'] != false,
        showFooter: map['showFooter'] != false,
        showTime: legacyShowTime,
        headerLeft: _hfItem(map['headerLeft'], HeaderFooterItem.chapterTitle),
        headerCenter: _hfItem(map['headerCenter'], HeaderFooterItem.none),
        headerRight: _hfItem(map['headerRight'], HeaderFooterItem.none),
        footerLeft:
            _hfItem(map['footerLeft'], HeaderFooterItem.chapterAndPercent),
        footerCenter: _hfItem(
          map['footerCenter'],
          legacyShowTime ? HeaderFooterItem.time : HeaderFooterItem.none,
        ),
        footerRight: _hfItem(map['footerRight'], HeaderFooterItem.pageNumber),
        headerFooterFontSize:
            (map['headerFooterFontSize'] as num?)?.toDouble() ?? 12.0,
        headerPaddingTop:
            (map['headerPaddingTop'] as num?)?.toDouble() ?? 6.0,
        headerPaddingBottom:
            (map['headerPaddingBottom'] as num?)?.toDouble() ?? 2.0,
        headerPaddingLeft:
            (map['headerPaddingLeft'] as num?)?.toDouble() ?? legacyH,
        headerPaddingRight:
            (map['headerPaddingRight'] as num?)?.toDouble() ?? legacyH,
        footerPaddingTop:
            (map['footerPaddingTop'] as num?)?.toDouble() ?? 2.0,
        footerPaddingBottom:
            (map['footerPaddingBottom'] as num?)?.toDouble() ?? 8.0,
        footerPaddingLeft:
            (map['footerPaddingLeft'] as num?)?.toDouble() ?? legacyH,
        footerPaddingRight:
            (map['footerPaddingRight'] as num?)?.toDouble() ?? legacyH,
        fontFamily: (map['fontFamily'] ?? '').toString(),
        themeIndex: (map['themeIndex'] as num?)?.toInt() ?? 0,
        followSystemTheme: map['followSystemTheme'] == true,
        dayThemeIndex: (map['dayThemeIndex'] as num?)?.toInt() ?? 0,
        nightThemeIndex: (map['nightThemeIndex'] as num?)?.toInt() ?? 8,
        useCustomColors: map['useCustomColors'] == true,
        customBgColor: (map['customBgColor'] as num?)?.toInt() ?? 0xFFF5EFE0,
        customTextColor:
            (map['customTextColor'] as num?)?.toInt() ?? 0xFF2D261E,
      );
    } catch (_) {
      return const ReaderSettings();
    }
  }
}

class GroupedSearchResult {
  final BookItem primary;
  final List<BookItem> sources;

  const GroupedSearchResult({
    required this.primary,
    required this.sources,
  });
}

class NasLibraryItem {
  final String name;
  final String path;
  final String bookUrl;
  final bool isDir;
  final String format; // dir, epub, txt, cbz, manga_dir
  final bool isManga;
  final String title;
  final String author;
  final String intro;
  final int size;
  final int mtime;
  final int childCount;
  final int directImageCount;
  final int subMangaChapters;
  final bool hasCover;
  final String coverUrl;
  final bool inShelf;
  final int durChapterIndex;
  final int totalChapterNum;
  final String durChapterTitle;

  const NasLibraryItem({
    required this.name,
    required this.path,
    required this.bookUrl,
    this.isDir = false,
    this.format = '',
    this.isManga = false,
    this.title = '',
    this.author = '',
    this.intro = '',
    this.size = 0,
    this.mtime = 0,
    this.childCount = 0,
    this.directImageCount = 0,
    this.subMangaChapters = 0,
    this.hasCover = false,
    this.coverUrl = '',
    this.inShelf = false,
    this.durChapterIndex = 0,
    this.totalChapterNum = 0,
    this.durChapterTitle = '',
  });

  String get displayTitle => title.isNotEmpty ? title : name;

  String get formatBadge {
    switch (format.toLowerCase()) {
      case 'epub':
        return 'EPUB';
      case 'txt':
        return 'TXT';
      case 'cbz':
      case 'zip':
        return 'CBZ';
      case 'manga_dir':
        return '漫画';
      default:
        return isManga ? '漫画' : format.toUpperCase();
    }
  }

  factory NasLibraryItem.fromJson(Map<String, dynamic> j) {
    int toInt(dynamic v) {
      if (v is int) return v;
      if (v is num) return v.toInt();
      return int.tryParse(v?.toString() ?? '') ?? 0;
    }

    return NasLibraryItem(
      name: (j['name'] ?? '').toString(),
      path: (j['path'] ?? '').toString(),
      bookUrl: (j['bookUrl'] ?? '').toString(),
      isDir: j['isDir'] == true,
      format: (j['format'] ?? '').toString(),
      isManga: j['isManga'] == true,
      title: (j['title'] ?? '').toString(),
      author: (j['author'] ?? '').toString(),
      intro: (j['intro'] ?? '').toString(),
      size: toInt(j['size']),
      mtime: toInt(j['mtime']),
      childCount: toInt(j['childCount']),
      directImageCount: toInt(j['directImageCount']),
      subMangaChapters: toInt(j['subMangaChapters']),
      hasCover: j['hasCover'] == true,
      coverUrl: (j['coverUrl'] ?? '').toString(),
      inShelf: j['inShelf'] == true,
      durChapterIndex: toInt(j['durChapterIndex']),
      totalChapterNum: toInt(j['totalChapterNum']),
      durChapterTitle: (j['durChapterTitle'] ?? '').toString(),
    );
  }
}

class NasLibraryListing {
  final String path;
  final String warehouseRoot;
  final bool selfIsManga;
  final List<NasLibraryItem> items;

  const NasLibraryListing({
    this.path = '',
    this.warehouseRoot = '/vol4/1000/阅读',
    this.selfIsManga = false,
    this.items = const [],
  });

  factory NasLibraryListing.fromJson(Map<String, dynamic> j) {
    final raw = j['items'];
    final items = raw is List
        ? raw
            .whereType<Map>()
            .map((e) => NasLibraryItem.fromJson(Map<String, dynamic>.from(e)))
            .toList()
        : <NasLibraryItem>[];
    return NasLibraryListing(
      path: (j['path'] ?? '').toString(),
      warehouseRoot: (j['warehouseRoot'] ?? '/vol4/1000/阅读').toString(),
      selfIsManga: j['selfIsManga'] == true,
      items: items,
    );
  }
}

class ArchiveTaskItem {
  final String taskId;
  final String bookName;
  final String bookUrl;
  final String format;
  final String status; // queued, fetching, packaging, saving, done, error
  final String message;
  final int current;
  final int total;
  final String savedPath;
  final String newBookUrl;
  final String error;

  const ArchiveTaskItem({
    required this.taskId,
    required this.bookName,
    required this.bookUrl,
    required this.format,
    required this.status,
    required this.message,
    this.current = 0,
    this.total = 0,
    this.savedPath = '',
    this.newBookUrl = '',
    this.error = '',
  });

  bool get isFinished => status == 'done' || status == 'error';
  double get progress =>
      status == 'done' ? 1.0 : (total > 0 ? (current / total).clamp(0.0, 1.0) : 0.0);

  factory ArchiveTaskItem.fromJson(Map<String, dynamic> j) {
    int toInt(dynamic v) => v is num ? v.toInt() : (int.tryParse(v?.toString() ?? '') ?? 0);
    return ArchiveTaskItem(
      taskId: (j['taskId'] ?? '').toString(),
      bookName: (j['bookName'] ?? '').toString(),
      bookUrl: (j['bookUrl'] ?? '').toString(),
      format: (j['format'] ?? 'epub').toString(),
      status: (j['status'] ?? 'queued').toString(),
      message: (j['message'] ?? '').toString(),
      current: toInt(j['current']),
      total: toInt(j['total']),
      savedPath: (j['savedPath'] ?? '').toString(),
      newBookUrl: (j['newBookUrl'] ?? '').toString(),
      error: (j['error'] ?? '').toString(),
    );
  }
}
