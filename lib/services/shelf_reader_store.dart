import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_repository.dart';
import '../domain/shelf/shelf_bookmark.dart';

/// 阅读器的本地状态：书签与「读到第几章」。
///
/// 与书架分开存：书架保存书的元数据，这里保存阅读痕迹；
/// 一本书一个 key，删书时不用扫描整张表。
class ShelfReaderStore {
  static const String _bookmarkPrefix = 'shelf_bookmarks_v2_';
  static const String _progressPrefix = 'shelf_progress_v2_';

  // 升级前的 key 没有账号前缀，只允许最早打开这本书的账号继承。
  static const String _legacyBookmarkPrefix = 'shelf_bookmarks_v1_';
  static const String _legacyProgressPrefix = 'shelf_progress_v1_';
  static const String _legacyOwnerPrefix = 'shelf_reader_owner_v1_';

  String _bookmarkKey(String userId, String bookId) =>
      '$_bookmarkPrefix${userId}_$bookId';
  String _progressKey(String userId, String bookId) =>
      '$_progressPrefix${userId}_$bookId';

  Future<bool> _claimLegacy(String userId, String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    final markerKey = '$_legacyOwnerPrefix$bookId';
    final marker = prefs.getString(markerKey);
    if (marker != null) return marker == userId;
    final legacy = prefs.getString('$_legacyBookmarkPrefix$bookId') ??
        prefs.getInt('$_legacyProgressPrefix$bookId');
    if (legacy == null) return false;
    await prefs.setString(markerKey, userId);
    return true;
  }

  Future<List<ShelfBookmark>> loadBookmarks(
      String userId, String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getString(_bookmarkKey(userId, bookId));
    if (raw == null && await _claimLegacy(userId, bookId)) {
      raw = prefs.getString('$_legacyBookmarkPrefix$bookId');
      if (raw != null) {
        await prefs.setString(_bookmarkKey(userId, bookId), raw);
      }
    }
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
    String userId,
    String bookId,
    List<ShelfBookmark> bookmarks, {
    bool enqueue = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _bookmarkKey(userId, bookId),
      jsonEncode([for (final b in bookmarks) b.toMap()]),
    );
    if (!enqueue) return;
    final repo = AppRepository();
    for (final b in bookmarks) {
      try {
        await repo.enqueueEntity(
            'shelf_bookmarks', {'userId': userId, ...b.toMap()});
      } catch (_) {}
    }
  }

  Future<int?> loadProgress(String userId, String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    var value = prefs.getInt(_progressKey(userId, bookId));
    if (value == null && await _claimLegacy(userId, bookId)) {
      value = prefs.getInt('$_legacyProgressPrefix$bookId');
      if (value != null) {
        await prefs.setInt(_progressKey(userId, bookId), value);
      }
    }
    return value;
  }

  Future<void> saveProgress(
    String userId,
    String bookId,
    int chapterIndex, {
    bool enqueue = true,
  }) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_progressKey(userId, bookId), chapterIndex);
    if (!enqueue) return;
    try {
      await AppRepository().enqueueEntity('shelf_progress', {
        'id': '$userId::$bookId',
        'userId': userId,
        'bookId': bookId,
        'chapterIndex': chapterIndex,
      });
    } catch (_) {}
  }

  Future<void> clear(String userId, String bookId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_bookmarkKey(userId, bookId));
    await prefs.remove(_progressKey(userId, bookId));
    if (prefs.getString('$_legacyOwnerPrefix$bookId') == userId) {
      await prefs.remove('$_legacyBookmarkPrefix$bookId');
      await prefs.remove('$_legacyProgressPrefix$bookId');
    }
  }
}
