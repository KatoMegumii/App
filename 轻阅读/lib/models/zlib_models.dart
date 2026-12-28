import 'dart:convert';

enum ZlibRankingTab {
  popular('全站热门', '全站下载热度榜'),
  recommended('猜你喜欢', '基于账号偏好推荐'),
  chineseEpub('中文 EPUB', '中文高分精选 · 直传开读'),
  recent('新书上架', '最新收录电子书');

  final String label;
  final String subtitle;
  const ZlibRankingTab(this.label, this.subtitle);
}

enum ZlibSearchSort {
  defaultOrder(null, '默认排序'),
  popular('popular', '最受欢迎'),
  bestMatch('bestmatch', '最佳匹配'),
  recent('date', '最近添加'),
  yearDesc('year', '出版年份（新到旧）'),
  titleAsc('titleA', '书名（A-Z）'),
  titleDesc('title', '书名（Z-A）'),
  sizeDesc('filesize', '文件体积（大到小）'),
  sizeAsc('filesizeA', '文件体积（小到大）');

  final String? wireValue;
  final String label;
  const ZlibSearchSort(this.wireValue, this.label);

  static ZlibSearchSort fromWire(String? raw) {
    if (raw == null || raw.isEmpty) return ZlibSearchSort.defaultOrder;
    for (final v in values) {
      if (v.wireValue == raw) return v;
    }
    return ZlibSearchSort.defaultOrder;
  }
}

class ZlibSearchLanguage {
  final String code;
  final String name;

  const ZlibSearchLanguage({required this.code, required this.name});

  factory ZlibSearchLanguage.fromJson(Map<String, dynamic> json) {
    return ZlibSearchLanguage(
      code: (json['code'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
    );
  }

  Map<String, dynamic> toJson() => {'code': code, 'name': name};
}

class ZlibFilterOptions {
  final List<ZlibSearchLanguage> languages;
  final List<String> extensions;

  const ZlibFilterOptions({
    required this.languages,
    required this.extensions,
  });

  static const ZlibFilterOptions fallback = ZlibFilterOptions(
    languages: [
      ZlibSearchLanguage(code: 'chinese', name: '中文'),
      ZlibSearchLanguage(code: 'english', name: '英语'),
      ZlibSearchLanguage(code: 'japanese', name: '日语'),
      ZlibSearchLanguage(code: 'korean', name: '韩语'),
      ZlibSearchLanguage(code: 'french', name: '法语'),
      ZlibSearchLanguage(code: 'german', name: '德语'),
      ZlibSearchLanguage(code: 'russian', name: '俄语'),
      ZlibSearchLanguage(code: 'spanish', name: '西班牙语'),
    ],
    extensions: [
      'epub',
      'txt',
      'pdf',
      'mobi',
      'azw3',
      'cbz',
      'fb2',
      'djvu',
      'rtf',
    ],
  );
}

class ZlibSearchFilter {
  final Set<String> languages;
  final Set<String> extensions;
  final int? yearFrom;
  final int? yearTo;
  final bool exact;
  final ZlibSearchSort sort;

  const ZlibSearchFilter({
    this.languages = const {},
    this.extensions = const {},
    this.yearFrom,
    this.yearTo,
    this.exact = false,
    this.sort = ZlibSearchSort.defaultOrder,
  });

  bool get isActive =>
      languages.isNotEmpty ||
      extensions.isNotEmpty ||
      yearFrom != null ||
      yearTo != null ||
      exact ||
      sort != ZlibSearchSort.defaultOrder;

  int get activeCount {
    var count = 0;
    if (languages.isNotEmpty) count++;
    if (extensions.isNotEmpty) count++;
    if (yearFrom != null || yearTo != null) count++;
    if (exact) count++;
    if (sort != ZlibSearchSort.defaultOrder) count++;
    return count;
  }

  ZlibSearchFilter copyWith({
    Set<String>? languages,
    Set<String>? extensions,
    int? yearFrom,
    bool clearYearFrom = false,
    int? yearTo,
    bool clearYearTo = false,
    bool? exact,
    ZlibSearchSort? sort,
  }) {
    return ZlibSearchFilter(
      languages: languages ?? this.languages,
      extensions: extensions ?? this.extensions,
      yearFrom: clearYearFrom ? null : (yearFrom ?? this.yearFrom),
      yearTo: clearYearTo ? null : (yearTo ?? this.yearTo),
      exact: exact ?? this.exact,
      sort: sort ?? this.sort,
    );
  }
}

class ZlibSession {
  static const String userIdCookie = 'remix_userid';
  static const String userKeyCookie = 'remix_userkey';
  static const String userKeyCookieAlt = 'remix_user_key';

  final String remixUserId;
  final String remixUserKey;
  final String domain;
  final String name;
  final String email;
  final bool? isPremium;
  final int? downloadsToday;
  final int? downloadsLimit;
  final List<String> personalDomains;

  const ZlibSession({
    required this.remixUserId,
    required this.remixUserKey,
    required this.domain,
    this.name = '',
    this.email = '',
    this.isPremium,
    this.downloadsToday,
    this.downloadsLimit,
    this.personalDomains = const [],
  });

  bool get isValid =>
      isCredentialValue(remixUserId) &&
      isCredentialValue(remixUserKey) &&
      domain.trim().isNotEmpty;

  String get cookieHeader =>
      '$userIdCookie=$remixUserId; $userKeyCookie=$remixUserKey';

  int? get dailyRemaining {
    final limit = downloadsLimit;
    final used = downloadsToday;
    if (limit == null || used == null) return null;
    final rem = limit - used;
    return rem < 0 ? 0 : rem;
  }

  bool get quotaKnown => downloadsLimit != null && downloadsToday != null;

  String get displayName {
    if (name.trim().isNotEmpty) return name.trim();
    if (email.trim().isNotEmpty) return email.trim();
    return 'ID $remixUserId';
  }

  static bool isCredentialValue(String raw) {
    final v = raw.trim();
    if (v.isEmpty || v.length > 256) return false;
    return !RegExp(r'[\r\n;\s]').hasMatch(v);
  }

  ZlibSession copyWith({
    String? remixUserId,
    String? remixUserKey,
    String? domain,
    String? name,
    String? email,
    bool? isPremium,
    int? downloadsToday,
    int? downloadsLimit,
    List<String>? personalDomains,
  }) {
    return ZlibSession(
      remixUserId: remixUserId ?? this.remixUserId,
      remixUserKey: remixUserKey ?? this.remixUserKey,
      domain: domain ?? this.domain,
      name: name ?? this.name,
      email: email ?? this.email,
      isPremium: isPremium ?? this.isPremium,
      downloadsToday: downloadsToday ?? this.downloadsToday,
      downloadsLimit: downloadsLimit ?? this.downloadsLimit,
      personalDomains: personalDomains ?? this.personalDomains,
    );
  }

  factory ZlibSession.fromJson(Map<String, dynamic> json) {
    final rawPersonal = json['personalDomains'];
    final personal = rawPersonal is List
        ? rawPersonal
            .map((e) => e.toString().trim().toLowerCase())
            .where((e) => e.isNotEmpty)
            .toSet()
            .toList()
        : const <String>[];
    return ZlibSession(
      remixUserId: (json['remixUserId'] ?? '').toString(),
      remixUserKey: (json['remixUserKey'] ?? '').toString(),
      domain: (json['domain'] ?? '').toString(),
      name: (json['name'] ?? '').toString(),
      email: (json['email'] ?? '').toString(),
      isPremium: json['isPremium'] is bool ? json['isPremium'] as bool : null,
      downloadsToday: (json['downloadsToday'] as num?)?.toInt(),
      downloadsLimit: (json['downloadsLimit'] as num?)?.toInt(),
      personalDomains: personal,
    );
  }

  Map<String, dynamic> toJson() => {
        'remixUserId': remixUserId,
        'remixUserKey': remixUserKey,
        'domain': domain,
        'name': name,
        'email': email,
        if (isPremium != null) 'isPremium': isPremium,
        if (downloadsToday != null) 'downloadsToday': downloadsToday,
        if (downloadsLimit != null) 'downloadsLimit': downloadsLimit,
        if (personalDomains.isNotEmpty) 'personalDomains': personalDomains,
      };
}

class ZlibBook {
  final String id;
  final String hash;
  final String title;
  final String subtitle;
  final String authors;
  final String publisher;
  final String year;
  final String language;
  final String extension;
  final int? sizeBytes;
  final String sizeText;
  final String isbn10;
  final String isbn13;
  final String coverUrl;
  final String description;
  final List<String> categories;
  final String edition;
  final int? pages;
  final double? interestScore;
  final double? qualityScore;
  final String href;
  final bool downloadable;
  final String? historyDate;

  const ZlibBook({
    required this.id,
    required this.hash,
    required this.title,
    this.subtitle = '',
    this.authors = '',
    this.publisher = '',
    this.year = '',
    this.language = '',
    this.extension = '',
    this.sizeBytes,
    this.sizeText = '',
    this.isbn10 = '',
    this.isbn13 = '',
    this.coverUrl = '',
    this.description = '',
    this.categories = const [],
    this.edition = '',
    this.pages,
    this.interestScore,
    this.qualityScore,
    this.href = '',
    this.downloadable = true,
    this.historyDate,
  });

  String get ref => '$id:$hash';

  String get displaySize {
    if (sizeText.trim().isNotEmpty) return sizeText.trim();
    final b = sizeBytes;
    if (b == null || b <= 0) return '';
    return formatBytes(b);
  }

  String get validYear {
    final trimmed = year.trim();
    if (trimmed.isEmpty || trimmed == '0') return '';
    final n = int.tryParse(trimmed);
    if (n != null && n <= 0) return '';
    return trimmed;
  }

  String get displayLanguage => localizedLanguageName(language);

  bool get isNasReadableFormat => isNasReadableExtension(extension);

  static const Set<String> nasReadableExtensions = {
    'epub',
    'txt',
    'cbz',
    'zip',
  };

  static bool isNasReadableExtension(String ext) {
    return nasReadableExtensions.contains(ext.trim().toLowerCase());
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) {
      return '${(bytes / 1024).toStringAsFixed(1)} KB';
    }
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }

  static String localizedLanguageName(String raw) {
    final lower = raw.trim().toLowerCase();
    if (lower.isEmpty) return '';
    const map = <String, String>{
      'chinese': '中文',
      'english': '英语',
      'japanese': '日语',
      'korean': '韩语',
      'french': '法语',
      'german': '德语',
      'russian': '俄语',
      'spanish': '西班牙语',
      'italian': '意大利语',
      'portuguese': '葡萄牙语',
      'arabic': '阿拉伯语',
      'dutch': '荷兰语',
      'polish': '波兰语',
      'turkish': '土耳其语',
      'vietnamese': '越南语',
      'thai': '泰语',
      'indonesian': '印尼语',
      'ukrainian': '乌克兰语',
      'czech': '捷克语',
      'greek': '希腊语',
      'latin': '拉丁语',
    };
    return map[lower] ?? raw.trim();
  }

  ZlibBook copyWith({
    String? title,
    String? subtitle,
    String? authors,
    String? publisher,
    String? year,
    String? language,
    String? extension,
    int? sizeBytes,
    String? sizeText,
    String? isbn10,
    String? isbn13,
    String? coverUrl,
    String? description,
    List<String>? categories,
    String? edition,
    int? pages,
    double? interestScore,
    double? qualityScore,
    String? href,
    bool? downloadable,
    String? historyDate,
  }) {
    return ZlibBook(
      id: id,
      hash: hash,
      title: title ?? this.title,
      subtitle: subtitle ?? this.subtitle,
      authors: authors ?? this.authors,
      publisher: publisher ?? this.publisher,
      year: year ?? this.year,
      language: language ?? this.language,
      extension: extension ?? this.extension,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sizeText: sizeText ?? this.sizeText,
      isbn10: isbn10 ?? this.isbn10,
      isbn13: isbn13 ?? this.isbn13,
      coverUrl: coverUrl ?? this.coverUrl,
      description: description ?? this.description,
      categories: categories ?? this.categories,
      edition: edition ?? this.edition,
      pages: pages ?? this.pages,
      interestScore: interestScore ?? this.interestScore,
      qualityScore: qualityScore ?? this.qualityScore,
      href: href ?? this.href,
      downloadable: downloadable ?? this.downloadable,
      historyDate: historyDate ?? this.historyDate,
    );
  }
}

class ZlibBookPage {
  final List<ZlibBook> books;
  final int page;
  final int totalPages;

  const ZlibBookPage({
    required this.books,
    required this.page,
    required this.totalPages,
  });

  bool get hasNext => page < totalPages;
}

class ZlibBookFormat {
  final String id;
  final String hash;
  final String extension;
  final int? sizeBytes;
  final String sizeText;

  const ZlibBookFormat({
    required this.id,
    required this.hash,
    required this.extension,
    this.sizeBytes,
    this.sizeText = '',
  });

  String get ref => '$id:$hash';

  String get displaySize {
    if (sizeText.trim().isNotEmpty) return sizeText.trim();
    if (sizeBytes != null && sizeBytes! > 0) {
      return ZlibBook.formatBytes(sizeBytes!);
    }
    return '';
  }

  bool get isNasReadable => ZlibBook.isNasReadableExtension(extension);
}

enum ZlibDomainStatus {
  unknown('未检测'),
  probing('检测中'),
  healthy('可用'),
  challenged('需人机验证'),
  diamwall('防壁垒拦截'),
  redirectLoop('重定向循环'),
  httpError('接口异常'),
  networkError('连接失败'),
  invalid('无效域名');

  final String label;
  const ZlibDomainStatus(this.label);
}

class ZlibDomainCheck {
  final String host;
  final ZlibDomainStatus status;
  final String detail;
  final String? respondingHost;
  final int? latencyMs;
  final List<String> discoveredHosts;
  final DateTime checkedAt;

  const ZlibDomainCheck({
    required this.host,
    required this.status,
    this.detail = '',
    this.respondingHost,
    this.latencyMs,
    this.discoveredHosts = const [],
    required this.checkedAt,
  });

  bool get isHealthy => status == ZlibDomainStatus.healthy;
}

enum ZlibDownloadDestination {
  nasLibrary,
  localDevice,
}

enum ZlibDownloadStatus {
  resolving,
  downloading,
  uploadingToNas,
  completed,
  failed,
  cancelled,
}

class ZlibDownloadTask {
  final String taskId;
  final String bookId;
  final String hash;
  final String title;
  final String authors;
  final String coverUrl;
  final String extension;
  final ZlibDownloadDestination destination;
  final ZlibDownloadStatus status;
  final int bytesReceived;
  final int? totalBytes;
  final int? bytesPerSecond;
  final String phaseText;
  final String? error;
  final String? savedFileName;
  final String? nasBookUrl;
  final String? nasPath;
  final String? localSavedPath;
  final DateTime createdAt;

  const ZlibDownloadTask({
    required this.taskId,
    required this.bookId,
    required this.hash,
    required this.title,
    this.authors = '',
    this.coverUrl = '',
    this.extension = '',
    required this.destination,
    required this.status,
    this.bytesReceived = 0,
    this.totalBytes,
    this.bytesPerSecond,
    this.phaseText = '',
    this.error,
    this.savedFileName,
    this.nasBookUrl,
    this.nasPath,
    this.localSavedPath,
    required this.createdAt,
  });

  String get ref => '$bookId:$hash';

  bool get isActive =>
      status == ZlibDownloadStatus.resolving ||
      status == ZlibDownloadStatus.downloading ||
      status == ZlibDownloadStatus.uploadingToNas;

  double? get progress {
    if (status == ZlibDownloadStatus.completed) return 1.0;
    if (status == ZlibDownloadStatus.uploadingToNas) return null;
    final total = totalBytes;
    if (total == null || total <= 0) return null;
    return (bytesReceived / total).clamp(0.0, 1.0);
  }

  String get speedLabel {
    final bps = bytesPerSecond;
    if (bps == null || bps <= 0) return '';
    if (bps < 1024 * 1024) {
      return '${(bps / 1024).toStringAsFixed(1)} KB/s';
    }
    return '${(bps / (1024 * 1024)).toStringAsFixed(1)} MB/s';
  }

  ZlibDownloadTask copyWith({
    ZlibDownloadStatus? status,
    int? bytesReceived,
    int? totalBytes,
    int? bytesPerSecond,
    bool clearSpeed = false,
    String? phaseText,
    String? error,
    bool clearError = false,
    String? savedFileName,
    String? nasBookUrl,
    String? nasPath,
    String? localSavedPath,
  }) {
    return ZlibDownloadTask(
      taskId: taskId,
      bookId: bookId,
      hash: hash,
      title: title,
      authors: authors,
      coverUrl: coverUrl,
      extension: extension,
      destination: destination,
      status: status ?? this.status,
      bytesReceived: bytesReceived ?? this.bytesReceived,
      totalBytes: totalBytes ?? this.totalBytes,
      bytesPerSecond:
          clearSpeed ? null : (bytesPerSecond ?? this.bytesPerSecond),
      phaseText: phaseText ?? this.phaseText,
      error: clearError ? null : (error ?? this.error),
      savedFileName: savedFileName ?? this.savedFileName,
      nasBookUrl: nasBookUrl ?? this.nasBookUrl,
      nasPath: nasPath ?? this.nasPath,
      localSavedPath: localSavedPath ?? this.localSavedPath,
      createdAt: createdAt,
    );
  }
}

class ZlibApiException implements Exception {
  final String message;
  final ZlibErrorKind kind;
  final int? httpStatus;

  const ZlibApiException(
    this.message, {
    this.kind = ZlibErrorKind.server,
    this.httpStatus,
  });

  @override
  String toString() => message;
}

enum ZlibErrorKind {
  notLoggedIn,
  sessionExpired,
  authFailed,
  quotaExceeded,
  searchRefused,
  domainBlocked,
  noDomain,
  network,
  parse,
  unsupported,
  server,
}

String encodeZlibSessionsJson(List<ZlibSession> list) =>
    jsonEncode(list.map((e) => e.toJson()).toList());

List<ZlibSession> decodeZlibSessionsJson(String? raw) {
  if (raw == null || raw.trim().isEmpty) return [];
  try {
    final decoded = jsonDecode(raw);
    if (decoded is! List) return [];
    return decoded
        .whereType<Map>()
        .map((e) => ZlibSession.fromJson(Map<String, dynamic>.from(e)))
        .where((s) => s.isValid)
        .toList();
  } catch (_) {
    return [];
  }
}
