import 'dart:convert';

import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';

import '../core/constants.dart';
import '../core/crypto_utils.dart';
import '../core/sync_scheduler.dart';
import 'database.dart';
import 'models/ai_config.dart';
import 'models/app_user.dart';
import 'models/book.dart';
import 'models/chapter.dart';
import 'models/outline_node.dart';
import 'models/setting_entry.dart';
import 'models/sync_queue_item.dart';
import 'models/usage_record.dart';
import 'models/writing_stats.dart';

/// 统一数据访问层：本地 CRUD + 变更队列记录。
class AppRepository {
  final AppDatabase _database = AppDatabase();
  final Uuid _uuid = const Uuid();

  Future<Database> get _db => _database.database;

  String newId() => _uuid.v4();

  // ---------------------------------------------------------------- 书籍
  /// 只返回当前账号自己的作品；不同账号之间互不可见。
  Future<List<Book>> getBooks(String userId) async {
    final rows = await (await _db).query(
      'books',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'updatedAt DESC',
    );
    return rows.map(Book.fromMap).toList();
  }

  Future<Book?> getBook(String id, {String? userId}) async {
    final rows = await (await _db).query(
      'books',
      where: userId == null ? 'id = ?' : 'id = ? AND userId = ?',
      whereArgs: userId == null ? [id] : [id, userId],
      limit: 1,
    );
    return rows.isEmpty ? null : Book.fromMap(rows.first);
  }

  Future<void> saveBook(Book book, {bool enqueue = true}) async {
    await (await _db).insert('books', book.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    if (enqueue) await _enqueue('books', book.toMap());
  }

  Future<void> deleteBook(String id, {String? userId}) async {
    final db = await _db;
    if (userId != null) {
      final owned = await db.query(
        'books',
        columns: ['id'],
        where: 'id = ? AND userId = ?',
        whereArgs: [id, userId],
        limit: 1,
      );
      if (owned.isEmpty) return;
    }
    await db.delete('books', where: 'id = ?', whereArgs: [id]);
    await db.delete('chapters', where: 'bookId = ?', whereArgs: [id]);
    await db.delete('outline_nodes', where: 'bookId = ?', whereArgs: [id]);
    await db.delete('settings', where: 'bookId = ?', whereArgs: [id]);
    await _enqueue('books', {'id': id, 'deleted': true}, operation: 'delete');
  }

  // ---------------------------------------------------------------- 章节
  Future<List<Chapter>> getChapters(String bookId) async {
    final rows = await (await _db).query('chapters',
        where: 'bookId = ?', whereArgs: [bookId], orderBy: 'orderIndex ASC');
    return rows.map(Chapter.fromMap).toList();
  }

  Future<void> saveChapter(Chapter chapter, {bool enqueue = true}) async {
    await (await _db).insert('chapters', chapter.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    if (enqueue) await _enqueue('chapters', chapter.toMap());
  }

  Future<void> deleteChapter(String id) async {
    final db = await _db;
    final rows =
        await db.query('chapters', where: 'id = ?', whereArgs: [id], limit: 1);
    await db.delete('chapters', where: 'id = ?', whereArgs: [id]);
    if (rows.isNotEmpty) {
      await _enqueue('chapters', rows.first, operation: 'delete');
    }
  }

  // ------------------------------------------------------------ 写作统计
  /// 全局统计：累计字数、今日码字、连续创作天数。
  ///
  /// 说明：今日码字按「当天修改过的章节字数合计」统计，属于本地近似值，
  /// 不额外落库，避免为统计数据引入表结构迁移。
  Future<WritingStats> getWritingStats(String userId) async {
    final db = await _db;
    final bookRows = await db.query(
      'books',
      columns: ['id'],
      where: 'userId = ?',
      whereArgs: [userId],
    );
    final rows = await db.rawQuery(
      'SELECT c.content AS content, c.updatedAt AS updatedAt '
      'FROM chapters c JOIN books b ON b.id = c.bookId '
      'WHERE b.userId = ?',
      [userId],
    );

    final todayKey = _dayKey(DateTime.now());
    final activeDays = <String>{};
    var total = 0;
    var todayWords = 0;

    for (final row in rows) {
      final words = _wordCount(row['content'] as String?);
      if (words == 0) continue;
      total += words;
      final at =
          DateTime.fromMillisecondsSinceEpoch((row['updatedAt'] as int?) ?? 0);
      final key = _dayKey(at);
      activeDays.add(key);
      if (key == todayKey) todayWords += words;
    }

    return WritingStats(
      books: bookRows.length,
      chapters: rows.length,
      totalWords: total,
      todayWords: todayWords,
      streakDays: _streak(activeDays),
    );
  }

  /// 按书聚合：章节数、字数、最后编辑时间。
  Future<Map<String, BookStat>> getBookStats(String userId) async {
    final rows = await (await _db).rawQuery(
      'SELECT c.bookId AS bookId, c.content AS content, c.updatedAt AS updatedAt '
      'FROM chapters c JOIN books b ON b.id = c.bookId '
      'WHERE b.userId = ?',
      [userId],
    );
    final result = <String, BookStat>{};
    for (final row in rows) {
      final bookId = row['bookId'] as String;
      final words = _wordCount(row['content'] as String?);
      final at =
          DateTime.fromMillisecondsSinceEpoch((row['updatedAt'] as int?) ?? 0);
      final prev = result[bookId];
      final last = prev?.lastUpdated;
      result[bookId] = BookStat(
        chapters: (prev?.chapters ?? 0) + 1,
        words: (prev?.words ?? 0) + words,
        lastUpdated: last == null || at.isAfter(last) ? at : last,
      );
    }
    return result;
  }

  static int _wordCount(String? content) {
    if (content == null || content.isEmpty) return 0;
    return content.replaceAll(RegExp(r'\s'), '').length;
  }

  static String _dayKey(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// 连续创作天数：从今天（今天未写则从昨天）往前连续累计。
  static int _streak(Set<String> days) {
    if (days.isEmpty) return 0;
    var cursor = DateTime.now();
    if (!days.contains(_dayKey(cursor))) {
      cursor = cursor.subtract(const Duration(days: 1));
      if (!days.contains(_dayKey(cursor))) return 0;
    }
    var count = 0;
    while (days.contains(_dayKey(cursor))) {
      count++;
      cursor = cursor.subtract(const Duration(days: 1));
    }
    return count;
  }

  // ---------------------------------------------------------------- 大纲
  Future<List<OutlineNode>> getOutlineNodes(String bookId) async {
    final rows = await (await _db).query('outline_nodes',
        where: 'bookId = ?',
        whereArgs: [bookId],
        orderBy: 'level ASC, orderIndex ASC');
    return rows.map(OutlineNode.fromMap).toList();
  }

  Future<void> saveOutlineNode(OutlineNode node, {bool enqueue = true}) async {
    await (await _db).insert('outline_nodes', node.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    if (enqueue) await _enqueue('outline_nodes', node.toMap());
  }

  Future<void> deleteOutlineNode(String id) async {
    final db = await _db;
    final rows = await db.query('outline_nodes',
        where: 'id = ?', whereArgs: [id], limit: 1);
    await db.delete('outline_nodes', where: 'id = ?', whereArgs: [id]);
    await db.delete('outline_nodes', where: 'parentId = ?', whereArgs: [id]);
    if (rows.isNotEmpty) {
      await _enqueue('outline_nodes', rows.first, operation: 'delete');
    }
  }

  // ---------------------------------------------------------------- 设定
  Future<List<SettingEntry>> getSettings(String bookId,
      {SettingCategory? category}) async {
    final db = await _db;
    final rows = category == null
        ? await db.query('settings',
            where: 'bookId = ?', whereArgs: [bookId], orderBy: 'createdAt DESC')
        : await db.query('settings',
            where: 'bookId = ? AND category = ?',
            whereArgs: [bookId, category.index],
            orderBy: 'createdAt DESC');
    return rows.map(SettingEntry.fromMap).toList();
  }

  Future<void> saveSetting(SettingEntry entry, {bool enqueue = true}) async {
    await (await _db).insert('settings', entry.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    if (enqueue) await _enqueue('settings', entry.toMap());
  }

  Future<void> deleteSetting(String id) async {
    final db = await _db;
    final rows =
        await db.query('settings', where: 'id = ?', whereArgs: [id], limit: 1);
    await db.delete('settings', where: 'id = ?', whereArgs: [id]);
    if (rows.isNotEmpty)
      await _enqueue('settings', rows.first, operation: 'delete');
  }

  // ---------------------------------------------------------------- AI 配置
  /// 每个账号维护自己的模型配置与 API Key，互不可见。
  Future<List<AiConfig>> getAiConfigs(String userId) async {
    final rows = await (await _db).query(
      'ai_configs',
      where: 'userId = ?',
      whereArgs: [userId],
      orderBy: 'isDefault DESC, name ASC',
    );
    return rows.map(AiConfig.fromMap).toList();
  }

  Future<AiConfig?> getDefaultAiConfig(String userId) async {
    final db = await _db;
    final rows = await db.query(
      'ai_configs',
      where: 'userId = ? AND isDefault = 1',
      whereArgs: [userId],
      limit: 1,
    );
    if (rows.isEmpty) {
      final all = await getAiConfigs(userId);
      return all.isEmpty ? null : all.first;
    }
    return AiConfig.fromMap(rows.first);
  }

  Future<void> saveAiConfig(AiConfig config, String userId) async {
    final db = await _db;
    if (config.isDefault) {
      await db.update(
        'ai_configs',
        {'isDefault': 0},
        where: 'userId = ?',
        whereArgs: [userId],
      );
    }
    await db.insert(
      'ai_configs',
      {...config.toMap(), 'userId': userId},
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    await _enqueue('ai_configs', {...config.toMap(), 'userId': userId});
  }

  Future<void> deleteAiConfig(String id, {String? userId}) async {
    await (await _db).delete(
      'ai_configs',
      where: userId == null ? 'id = ?' : 'id = ? AND userId = ?',
      whereArgs: userId == null ? [id] : [id, userId],
    );
  }

  // ---------------------------------------------------------------- 用户
  Future<List<AppUser>> getUsers() async {
    final rows = await (await _db).query('users', orderBy: 'createdAt ASC');
    return rows.map(AppUser.fromMap).toList();
  }

  Future<AppUser?> getUserByUsername(String username) async {
    final rows = await (await _db)
        .query('users', where: 'username = ?', whereArgs: [username], limit: 1);
    return rows.isEmpty ? null : AppUser.fromMap(rows.first);
  }

  Future<AppUser?> getUserById(String id) async {
    final rows = await (await _db)
        .query('users', where: 'id = ?', whereArgs: [id], limit: 1);
    return rows.isEmpty ? null : AppUser.fromMap(rows.first);
  }

  Future<void> saveUser(AppUser user) async {
    await (await _db).insert('users', user.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// 删除账号时连带删除其作品与模型配置，避免留下没人能看到的孤儿数据。
  Future<void> deleteUser(String id) async {
    final db = await _db;
    final books = await db.query(
      'books',
      columns: ['id'],
      where: 'userId = ?',
      whereArgs: [id],
    );
    for (final row in books) {
      await deleteBook(row['id'] as String, userId: id);
    }
    await db.delete('ai_configs', where: 'userId = ?', whereArgs: [id]);
    await db.delete('users', where: 'id = ?', whereArgs: [id]);
  }

  static String hashPassword(String raw) => CryptoUtils.hashPassword(raw);

  // ---------------------------------------------------------------- 用量
  Future<void> recordUsage(UsageRecord record) async {
    await (await _db).insert('usage_records', record.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  Future<int> todayTokens(String userId) async {
    final db = await _db;
    final rows = await db.query('usage_records',
        where: 'userId = ? AND date = ?', whereArgs: [userId, _today()]);
    return rows.fold<int>(
        0,
        (sum, r) =>
            sum + (r['promptTokens'] as int) + (r['completionTokens'] as int));
  }

  Future<List<UsageRecord>> getUsage(String userId) async {
    final rows = await (await _db).query('usage_records',
        where: 'userId = ?',
        whereArgs: [userId],
        orderBy: 'date DESC',
        limit: 90);
    return rows.map(UsageRecord.fromMap).toList();
  }

  // ---------------------------------------------------------------- 同步队列
  Future<List<SyncQueueItem>> getPendingSync() async {
    final rows = await (await _db)
        .query('sync_queue', where: 'synced = 0', orderBy: 'timestamp ASC');
    return rows.map(SyncQueueItem.fromMap).toList();
  }

  Future<void> markSynced(String id) async {
    await (await _db)
        .update('sync_queue', {'synced': 1}, where: 'id = ?', whereArgs: [id]);
  }

  /// 应用远端变更，按时间戳执行 last-write-wins 冲突处理。
  ///
  /// [localUserId]：本机当前账号 id。远端记录里的 userId 是「另一台设备上
  /// 的本地账号 id」，直接写入会导致当前账号看不到，因此应用前统一改写成本机 id。
  Future<void> applyRemoteItem(Map<String, dynamic> remote,
      {String? localUserId}) async {
    final entity = remote['entity'] as String?;
    var payload = remote['payload'];
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        return;
      }
    }
    if (entity == null || payload is! Map) return;
    final map = payload.cast<String, dynamic>();
    if (localUserId != null && map.containsKey('userId')) {
      map['userId'] = localUserId;
    }
    if (!_tables.contains(entity)) return;
    final remoteTs = (remote['timestamp'] as num?)?.toInt() ?? 0;
    final id = map['id'] as String?;
    if (id == null) return;

    final db = await _db;
    final existing =
        await db.query(entity, where: 'id = ?', whereArgs: [id], limit: 1);
    if (existing.isNotEmpty) {
      final localTs = _timestampOf(existing.first);
      if (localTs > remoteTs) return;
    }
    if (map['deleted'] == true) {
      await db.delete(entity, where: 'id = ?', whereArgs: [id]);
      return;
    }
    await db.insert(entity, map, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  static const Set<String> _tables = {
    'books',
    'chapters',
    'outline_nodes',
    'settings',
    'ai_configs',
  };

  int _timestampOf(Map<String, dynamic> row) {
    for (final key in ['updatedAt', 'timestamp', 'createdAt']) {
      final v = row[key];
      if (v is int) return v;
    }
    return 0;
  }

  Future<void> _enqueue(String entity, Map<String, dynamic> payload,
      {String operation = 'update'}) async {
    final item = SyncQueueItem(
      id: newId(),
      entity: entity,
      entityId: (payload['id'] as String?) ?? '',
      operation: operation,
      payload: jsonEncode(payload),
      timestamp: DateTime.now().millisecondsSinceEpoch,
    );
    await (await _db).insert('sync_queue', item.toMap(),
        conflictAlgorithm: ConflictAlgorithm.replace);
    // 本地写入成功 → 安排一次防抖自动同步（未开启云同步时 runner 内部直接返回）。
    SyncScheduler.instance.request();
  }

  /// 公共入队接口：书架、书签、阅读进度、拆书档案等非数据库数据也走同一队列。
  Future<void> enqueueEntity(String entity, Map<String, dynamic> payload,
          {String operation = 'update'}) =>
      _enqueue(entity, payload, operation: operation);

  /// 记录远端游标，避免每次拉取全量。
  Future<void> setSyncCursor(String userId, int cursor) async {
    await (await _db).insert(
      'settings',
      {
        'id': 'sync_cursor_$userId',
        'bookId': '',
        'category': -1,
        'name': 'sync_cursor',
        'content': '$cursor',
        'createdAt': DateTime.now().millisecondsSinceEpoch,
      },
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
  }

  Future<int> getSyncCursor(String userId) async {
    final rows = await (await _db).query(
      'settings',
      where: 'id = ?',
      whereArgs: ['sync_cursor_$userId'],
      limit: 1,
    );
    if (rows.isEmpty) return 0;
    return int.tryParse((rows.first['content'] ?? '0').toString()) ?? 0;
  }

  String _today() {
    final n = DateTime.now();
    return '${n.year.toString().padLeft(4, '0')}-'
        '${n.month.toString().padLeft(2, '0')}-'
        '${n.day.toString().padLeft(2, '0')}';
  }
}
