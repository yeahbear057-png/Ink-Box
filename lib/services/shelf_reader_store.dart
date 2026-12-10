import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../domain/shelf/shelf_bookmark.dart';

/// 阅读器的本地状态：书签与「读到第几章」。
///
/// 与书架分开存：书架保存书的元数据，这里保存阅读痕迹；
/// 一本书一个 key，删书时不用扫描整张表。
class ShelfReaderStore {
  static const String _bookmarkPrefix = 'shelf_bookmarks_v1_';
  static const String _progressPrefix = 'shelf_progress_v1_';

  Future<List<ShelfBookmark>> loadBookmarks(String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_bookmarkPrefix$bookId');
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final list = [
        for (final item in decoded)
          if (item is Map) ShelfBookmark.fromMap(item.cast<String, dynamic>()),
      ];
      list.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return list;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBookmarks(
      String bookId, List<ShelfBookmark> bookmarks) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      '$_bookmarkPrefix$bookId',
      jsonEncode([for (final b in bookmarks) b.toMap()]),
    );
  }

  Future<int?> loadProgress(String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getInt('$_progressPrefix$bookId');
  }

  Future<void> saveProgress(String bookId, int chapterIndex) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('$_progressPrefix$bookId', chapterIndex);
  }

  Future<void> clear(String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('$_bookmarkPrefix$bookId');
    await prefs.remove('$_progressPrefix$bookId');
  }
}
