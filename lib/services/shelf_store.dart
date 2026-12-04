import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/shelf/shelf_models.dart';

/// 书架的本地存储。
///
/// 书架是「读者的收藏」，和作者的作品库分开：元数据落在
/// SharedPreferences，导入的正文写到应用目录下，避免把几十万字塞进偏好设置。
class ShelfStore {
  static const String _booksKey = 'shelf_books_v1';
  static const String _accountsKey = 'shelf_accounts_v1';

  Future<List<ShelfBook>> loadBooks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_booksKey);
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

  Future<void> saveBooks(List<ShelfBook> books) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _booksKey,
      jsonEncode([for (final b in books) b.toMap()]),
    );
  }

  Future<List<ShelfAccount>> loadAccounts() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_accountsKey);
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

  Future<void> saveAccounts(List<ShelfAccount> accounts) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      _accountsKey,
      jsonEncode([for (final a in accounts) a.toMap()]),
    );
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
