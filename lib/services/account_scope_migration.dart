import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../data/app_repository.dart';

/// 升级到「账号隔离」时的一次性迁移。
///
/// 旧版本的作品、书架、拆书档案是全局的。这里把 USB（本机共享数据）
/// 明确交给**最早创建的账号**，而不是「谁先打开谁继承」，避免别人抢先登录后
/// 拿到原账号的收藏。
class AccountScopeMigration {
  static const String _flag = 'account_scope_migrated_v1';
  static const String _shelfScopeMarker = 'shelf_scope_owner_v1';
  static const String _readerOwnerPrefix = 'shelf_reader_owner_v1_';

  Future<void> run() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_flag) == true) return;

      final users = await AppRepository().getUsers();
      if (users.isEmpty) return; // 首次安装：还没有账号，等创建后再跑。
      final owner = users.first.id;

      await _claimLegacyShelf(prefs, owner);
      await _claimLegacyReaderMarks(prefs, owner);
      await _claimLegacyDeconstructions(owner);

      await prefs.setBool(_flag, true);
    } catch (_) {
      // 数据库未就绪等情况下先跳过，下次启动再试，不能因为迁移把启动卡死。
    }
  }

  Future<void> _claimLegacyShelf(SharedPreferences prefs, String owner) async {
    if (prefs.getString(_shelfScopeMarker) != null) return;
    final legacy = prefs.getString('shelf_books_v1') ??
        prefs.getString('shelf_accounts_v1');
    if (legacy == null || legacy.isEmpty) return;
    await prefs.setString(_shelfScopeMarker, owner);
  }

  Future<void> _claimLegacyReaderMarks(
    SharedPreferences prefs,
    String owner,
  ) async {
    for (final key in prefs.getKeys()) {
      if (!key.startsWith('shelf_bookmarks_v1_') &&
          !key.startsWith('shelf_progress_v1_')) {
        continue;
      }
      final bookId = key
          .replaceFirst('shelf_bookmarks_v1_', '')
          .replaceFirst('shelf_progress_v1_', '');
      final marker = '$_readerOwnerPrefix$bookId';
      if (bookId.isEmpty || prefs.getString(marker) != null) continue;
      await prefs.setString(marker, owner);
    }
  }

  Future<void> _claimLegacyDeconstructions(String owner) async {
    try {
      final base = await getApplicationDocumentsDirectory();
      final root = Directory(p.join(base.path, 'deconstructions'));
      if (!await root.exists()) return;
      final entries = await root.list().toList();
      if (entries.whereType<Directory>().isNotEmpty) return;
      final files = entries
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      if (files.isEmpty) return;

      final safe = owner.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_');
      final target = Directory(p.join(root.path, safe));
      await target.create(recursive: true);
      for (final file in files) {
        try {
          await file.rename(p.join(target.path, p.basename(file.path)));
        } catch (_) {
          // 单个文件移动失败不影响其他档案。
        }
      }
    } catch (_) {
      // 拿不到文档目录就跳过，不让启动失败。
    }
  }
}
