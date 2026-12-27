import 'dart:async';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../models/models.dart';
import '../pages/edit_book_info_page.dart';
import '../state/app_state.dart';

class NasUploadOutcome {
  final int successCount;
  final List<BookItem> uploadedBooks;
  final int lastChaptersCount;

  const NasUploadOutcome({
    required this.successCount,
    required this.uploadedBooks,
    required this.lastChaptersCount,
  });
}

class BookUploadHelper {
  static const List<String> allowedExtensions = ['epub', 'txt', 'cbz', 'zip'];

  /// Returns true when the uploaded book already has cover, author, and intro,
  /// so no online metadata/cover search is needed.
  static bool hasCompleteMetadata(BookItem book) {
    final cover = book.coverUrl.trim();
    final author = book.author.trim();
    final intro = book.intro.trim();
    final validAuthor =
        author.isNotEmpty && author != '未知' && author != '未知作者';
    return cover.isNotEmpty && validAuthor && intro.isNotEmpty;
  }

  /// Unified upload flow for both Bookshelf and NAS Warehouse pages.
  /// Always saves files into the NAS library (`/vol4/1000/阅读/<targetDir>`),
  /// adds them to the bookshelf when [addToShelf] is true, and only opens
  /// [EditBookInfoPage] (with online metadata supplement) if a newly uploaded
  /// book is missing cover, author, or intro.
  static Future<NasUploadOutcome?> pickAndUploadToNas({
    required BuildContext context,
    required AppState appState,
    String targetDir = '',
    bool addToShelf = true,
    VoidCallback? onUploadStarted,
    VoidCallback? onUploadFinished,
  }) async {
    final s = appState.server;
    if (!s.isValid) return null;

    final picked = await FilePicker.platform.pickFiles(
      allowMultiple: true,
      type: FileType.custom,
      allowedExtensions: allowedExtensions,
    );
    if (picked == null || picked.files.isEmpty) return null;

    onUploadStarted?.call();
    var okCount = 0;
    var lastChaptersCount = 0;
    final uploadedBooks = <BookItem>[];

    try {
      for (final f in picked.files) {
        final hasPath = f.path != null && f.path!.isNotEmpty;
        final hasBytes = f.bytes != null && f.bytes!.isNotEmpty;
        if (!hasPath && !hasBytes) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('无法读取文件 ${f.name}')),
            );
          }
          continue;
        }
        try {
          final data = await appState.api.uploadToNasLibrary(
            baseUrl: s.baseUrl,
            accessToken: s.accessToken,
            targetDir: targetDir,
            filePath: hasPath ? f.path : null,
            bytes: hasPath ? null : f.bytes,
            fileName: f.name,
            addToShelf: addToShelf,
          );
          okCount++;
          final opened = data['opened'];
          if (opened is Map) {
            if (opened['chapters'] is List) {
              lastChaptersCount = (opened['chapters'] as List).length;
            }
            if (opened['book'] is Map) {
              uploadedBooks.add(
                BookItem.fromJson(
                  Map<String, dynamic>.from(opened['book'] as Map),
                ),
              );
            }
          }
        } catch (e) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text('上传 ${f.name} 失败：$e')),
            );
          }
        }
      }

      if (okCount > 0) {
        await appState.refreshAll();
        unawaited(appState.refreshNasWarehouseRecursive());
      }
    } finally {
      onUploadFinished?.call();
    }

    if (okCount == 0 || !context.mounted) {
      return NasUploadOutcome(
        successCount: okCount,
        uploadedBooks: uploadedBooks,
        lastChaptersCount: lastChaptersCount,
      );
    }

    // Resolve the freshest BookItem instances from refreshed bookshelf.
    final resolvedBooks = uploadedBooks.map((raw) {
      return appState.bookshelf.firstWhere(
        (b) => b.bookUrl == raw.bookUrl,
        orElse: () => raw,
      );
    }).toList();

    final singleBook = resolvedBooks.length == 1 ? resolvedBooks.first : null;
    final dirHint = targetDir.trim().isEmpty ? 'NAS 书库' : 'NAS「$targetDir」';
    final msg = singleBook != null
        ? (lastChaptersCount > 0
            ? '已上传《${singleBook.name}》到 $dirHint 并加入书架（共 $lastChaptersCount 章）'
            : '已上传《${singleBook.name}》到 $dirHint 并加入书架')
        : (addToShelf
            ? '已上传 $okCount 个文件到 $dirHint 并加入书架'
            : '已上传 $okCount 个文件到 $dirHint');

    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));

    // Only open metadata editor / trigger online search when cover, author, or
    // intro is missing. Books with complete metadata keep their embedded info.
    if (singleBook != null && !hasCompleteMetadata(singleBook)) {
      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => EditBookInfoPage(
            appState: appState,
            book: singleBook,
            autoSearchMissingInfo: true,
          ),
        ),
      );
    }

    return NasUploadOutcome(
      successCount: okCount,
      uploadedBooks: resolvedBooks,
      lastChaptersCount: lastChaptersCount,
    );
  }
}
