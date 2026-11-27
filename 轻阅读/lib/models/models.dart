import 'dart:convert';
import 'package:flutter/material.dart';

class ServerProfile {
  final String id;
  final String label;
  final String baseUrl;
  final String username;
  final String accessToken;

  const ServerProfile({
    required this.id,
    required this.label,
    required this.baseUrl,
    required this.username,
    required this.accessToken,
  });

  ServerProfile copyWith({
    String? label,
    String? baseUrl,
    String? username,
    String? accessToken,
  }) {
    return ServerProfile(
      id: id,
      label: label ?? this.label,
      baseUrl: baseUrl ?? this.baseUrl,
      username: username ?? this.username,
      accessToken: accessToken ?? this.accessToken,
    );
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'label': label,
        'baseUrl': baseUrl,
        'username': username,
        'accessToken': accessToken,
      };

  factory ServerProfile.fromJson(Map<String, dynamic> json) {
    return ServerProfile(
      id: (json['id'] ?? '').toString(),
      label: (json['label'] ?? '我的 NAS').toString(),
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
    this.wordCount = '',
    this.useReplaceRule = true,
    this.type = 0,
  });

  int get unreadCount {
    if (totalChapterNum <= 0) return 0;
    final left = totalChapterNum - durChapterIndex - 1;
    return left < 0 ? 0 : left;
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
      wordCount: (json['wordCount'] ?? '').toString(),
      useReplaceRule: json['useReplaceRule'] == null
          ? true
          : (json['useReplaceRule'] == true || json['useReplaceRule'] == 1),
      type: _toInt(json['type']),
    );
  }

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

  factory BookSourceItem.fromJson(Map<String, dynamic> json) {
    return BookSourceItem(
      name: (json['bookSourceName'] ?? '').toString(),
      url: (json['bookSourceUrl'] ?? '').toString(),
      group: (json['bookSourceGroup'] ?? '').toString(),
      enabled: json['enabled'] != false,
      enabledExplore: json['enabledExplore'] == true,
    );
  }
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
    name: '静谧灰',
    background: Color(0xFFE7E8EC),
    text: Color(0xFF23252A),
    secondaryText: Color(0xFF646873),
  ),
  ReaderThemePreset(
    name: '深邃夜',
    background: Color(0xFF121316),
    text: Color(0xFFC8CCD4),
    secondaryText: Color(0xFF7A808C),
    isDark: true,
  ),
];

class ReaderSettings {
  final double fontSize;
  final double lineHeight;
  final double paragraphSpacing;
  final double horizontalPadding;
  final int themeIndex;
  final bool isScrollMode;

  const ReaderSettings({
    this.fontSize = 19.0,
    this.lineHeight = 1.75,
    this.paragraphSpacing = 12.0,
    this.horizontalPadding = 20.0,
    this.themeIndex = 0,
    this.isScrollMode = false,
  });

  ReaderThemePreset get preset =>
      kReaderThemes[themeIndex.clamp(0, kReaderThemes.length - 1)];

  ReaderSettings copyWith({
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? horizontalPadding,
    int? themeIndex,
    bool? isScrollMode,
  }) {
    return ReaderSettings(
      fontSize: fontSize ?? this.fontSize,
      lineHeight: lineHeight ?? this.lineHeight,
      paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
      horizontalPadding: horizontalPadding ?? this.horizontalPadding,
      themeIndex: themeIndex ?? this.themeIndex,
      isScrollMode: isScrollMode ?? this.isScrollMode,
    );
  }

  String toJsonString() => jsonEncode({
        'fontSize': fontSize,
        'lineHeight': lineHeight,
        'paragraphSpacing': paragraphSpacing,
        'horizontalPadding': horizontalPadding,
        'themeIndex': themeIndex,
        'isScrollMode': isScrollMode,
      });

  factory ReaderSettings.fromJsonString(String? raw) {
    if (raw == null || raw.isEmpty) return const ReaderSettings();
    try {
      final map = jsonDecode(raw) as Map<String, dynamic>;
      return ReaderSettings(
        fontSize: (map['fontSize'] as num?)?.toDouble() ?? 19.0,
        lineHeight: (map['lineHeight'] as num?)?.toDouble() ?? 1.75,
        paragraphSpacing: (map['paragraphSpacing'] as num?)?.toDouble() ?? 12.0,
        horizontalPadding:
            (map['horizontalPadding'] as num?)?.toDouble() ?? 20.0,
        themeIndex: (map['themeIndex'] as num?)?.toInt() ?? 0,
        isScrollMode: map['isScrollMode'] == true,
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
