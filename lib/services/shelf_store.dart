import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_repository.dart';
import '../domain/shelf/shelf_models.dart';

/// 书架的本地存储。
///
/// 书架是「读者的收藏」，和作者的作品库分开：元数据落在
/// SharedPreferences，导入的正文写到应用目录下，避免把几十万字塞进偏好设置。
class ShelfStore {
  static const String _booksPrefix = 'shelf_books_v2_';
  static const String _accountsPrefix = 'shelf_accounts_v2_';

  /// 升级前的全局 key：只允许最早使用本机的一个账号继承。
  static const String _legacyBooksKey = 'shelf_books_v1';
  static const String _legacyAccountsKey = 'shelf_accounts_v1';
  static const String _scopeMarker = 'shelf_scope_owner_v1';

  /// 第一个调用者继承旧版全局书架，之后其他账号从空书架开始。
  Future<String?> _legacyOwner(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    final marker = prefs.getString(_scopeMarker);
    if (marker != null) return marker;
    final legacy =
        prefs.getString(_legacyBooksKey) ?? prefs.getString(_legacyAccountsKey);
    if (legacy == null || legacy.isEmpty) return null;
    await prefs.setString(_scopeMarker, userId);
    return userId;
  }

  String _booksKey(String userId) => '$_booksPrefix$userId';
  String _accountsKey(String userId) => '$_accountsPrefix$userId';

  Future<List<ShelfBook>> loadBooks(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getString(_booksKey(userId));

    // 旧版全局书架：迁移给第一个使用新版的账号。
    if (raw == null) {
      final owner = await _legacyOwner(userId);
      if (owner == userId) {
        raw = prefs.getString(_legacyBooksKey);
        if (raw != null) await prefs.setString(_booksKey(userId), raw);
      }
    }
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      final books = [
        for (final item in decoded)
          if (item is Map) ShelfBook.fromMap(item.cast<String, dynamic>()),
      ];
      books.sort((a, b) => b.addedAt.compareTo(a.addedAt));
      return books;
    } catch (_) {
      return [];
    }
  }

  Future<void> saveBooks(String userId, List<ShelfBook> books,
      {bool enqueue = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _booksKey(userId),
      jsonEncode([for (final b in books) b.toMap()]),
    );
    if (!enqueue) return;
    final repo = AppRepository();
    for (final b in books) {
      try {
        await repo.enqueueEntity('shelf_books', {'userId': userId, ...b.toMap()});
      } catch (_) {
        // 入队失败不影响本地保存；下次同步会重新扫描到。
      }
    }
  }

  Future<List<ShelfAccount>> loadAccounts(String userId) async {
    final prefs = await SharedPreferences.getInstance();
    var raw = prefs.getString(_accountsKey(userId));
    if (raw == null) {
      final owner = await _legacyOwner(userId);
      if (owner == userId) {
        raw = prefs.getString(_legacyAccountsKey);
        if (raw != null) await prefs.setString(_accountsKey(userId), raw);
      }
    }
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return [
        for (final item in decoded)
          if (item is Map) ShelfAccount.fromMap(item.cast<String, dynamic>()),
      ];
    } catch (_) {
      return [];
    }
  }

  Future<void> saveAccounts(String userId, List<ShelfAccount> accounts,
      {bool enqueue = true}) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _accountsKey(userId),
      jsonEncode([for (final a in accounts) a.toMap()]),
    );
    if (!enqueue) return;
    final repo = AppRepository();
    for (final a in accounts) {
      try {
        await repo.enqueueEntity(
            'shelf_accounts', {'userId': userId, ...a.toMap()});
      } catch (_) {}
    }
  }

  /// 把导入的正文写到应用目录，返回文件路径；写不了时返回 null。
  Future<String?> saveText(String id, String text) async {
    try {
      final dir = await getApplicationSupportDirectory();
      final target = Directory(p.join(dir.path, 'shelf'));
      if (!await target.exists()) await target.create(recursive: true);
      final file = File(p.join(target.path, '$id.txt'));
      await file.writeAsString(text, flush: true);
      return file.path;
    } catch (_) {
      return null;
    }
  }

  Future<String?> readText(ShelfBook book) async {
    final path = book.textPath;
    if (path == null || path.isEmpty) return null;
    try {
      final file = File(path);
      if (!await file.exists()) return null;
      return await file.readAsString();
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteText(ShelfBook book) async {
    final path = book.textPath;
    if (path == null || path.isEmpty) return;
    try {
      final file = File(path);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // 删不掉正文文件不影响移出书架。
    }
  }
}
