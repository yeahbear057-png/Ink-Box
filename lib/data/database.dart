import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';

/// SQLite 数据库单例，负责建表、升级与首次启动初始化。
class AppDatabase {
  static final AppDatabase _instance = AppDatabase._internal();
  factory AppDatabase() => _instance;
  AppDatabase._internal();

  Database? _db;

  Future<Database> get database async {
    _db ??= await _open();
    return _db!;
  }

  Future<Database> _open() async {
    final dir = await getDatabasesPath();
    final path = p.join(dir, AppConstants.dbName);
    return openDatabase(
      path,
      version: AppConstants.dbVersion,
      onCreate: _onCreate,
      onUpgrade: _onUpgrade,
    );
  }

  /// 版本迁移：逐版累加，必须保持幂等。
  ///
  /// v2：books 增加 tags 列（标签体系）。
  /// v3：移除内置的 admin 初始账号；首次启动改为由用户创建管理员。
  /// v4：书籍与 AI 配置增加 userId，按账号隔离；历史数据归入最早创建的账号。
  /// v5：users 增加 cloudUid 与 cloudToken，用于把本地账号绑定到云端同一身份，
  ///     实现手机与 PC 之间按「同一个人」同步数据。
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final columns = await db.rawQuery('PRAGMA table_info(books)');
      final hasTags = columns.any((c) => c['name'] == 'tags');
      if (!hasTags) {
        await db.execute(
            "ALTER TABLE books ADD COLUMN tags TEXT NOT NULL DEFAULT ''");
      }
    }
    if (oldVersion < 3) {
      // 早期版本会写入 admin / 默认密码的初始账号，这里彻底清掉。
      await db.delete('users', where: 'username = ?', whereArgs: ['admin']);
    }
    if (oldVersion < 4) {
      // 有些设备停在 v3 时仍带着 admin，这里再兜一次底。
      await db.delete('users', where: 'username = ?', whereArgs: ['admin']);
      await _addUserScopeColumn(db, 'books');
      await _addUserScopeColumn(db, 'ai_configs');
      // 老数据是多人共享的：统一归到最早创建的账号，避免升级后凭空消失。
      final owners =
          await db.query('users', orderBy: 'createdAt ASC', limit: 1);
      if (owners.isNotEmpty) {
        final ownerId = owners.first['id'] as String;
        await db.update('books', {'userId': ownerId}, where: "userId = ''");
        await db.update('ai_configs', {'userId': ownerId},
            where: "userId = ''");
      }
    }
    if (oldVersion < 5) {
      await _addCloudColumns(db, 'users');
    }
  }

  /// 给 users 增加云端绑定所需的列（cloudUid / cloudToken）。
  Future<void> _addCloudColumns(Database db, String table) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final names = columns.map((c) => c['name']).toSet();
    if (!names.contains('cloudUid')) {
      await db.execute(
        "ALTER TABLE $table ADD COLUMN cloudUid TEXT NOT NULL DEFAULT ''",
      );
    }
    if (!names.contains('cloudToken')) {
      await db.execute(
        "ALTER TABLE $table ADD COLUMN cloudToken TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  Future<void> _addUserScopeColumn(Database db, String table) async {
    final columns = await db.rawQuery('PRAGMA table_info($table)');
    final has = columns.any((c) => c['name'] == 'userId');
    if (!has) {
      await db.execute(
        "ALTER TABLE $table ADD COLUMN userId TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE books (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL DEFAULT '',
        title TEXT NOT NULL,
        author TEXT NOT NULL,
        genre TEXT NOT NULL,
        tags TEXT NOT NULL DEFAULT '',
        description TEXT NOT NULL,
        coverPath TEXT,
        status INTEGER NOT NULL DEFAULT 0,
        createdAt INTEGER NOT NULL,
        updatedAt INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE chapters (
        id TEXT PRIMARY KEY,
        bookId TEXT NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        orderIndex INTEGER NOT NULL,
        updatedAt INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_chapters_book ON chapters(bookId)');
    batch.execute('''
      CREATE TABLE outline_nodes (
        id TEXT PRIMARY KEY,
        bookId TEXT NOT NULL,
        parentId TEXT,
        level INTEGER NOT NULL,
        title TEXT NOT NULL,
        content TEXT NOT NULL,
        orderIndex INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_outline_book ON outline_nodes(bookId)');
    batch.execute('''
      CREATE TABLE settings (
        id TEXT PRIMARY KEY,
        bookId TEXT NOT NULL,
        category INTEGER NOT NULL,
        name TEXT NOT NULL,
        content TEXT NOT NULL,
        createdAt INTEGER NOT NULL
      )
    ''');
    batch.execute('CREATE INDEX idx_settings_book ON settings(bookId)');
    batch.execute('''
      CREATE TABLE ai_configs (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL,
        baseUrl TEXT NOT NULL,
        apiKey TEXT NOT NULL,
        model TEXT NOT NULL,
        maxTokens INTEGER NOT NULL,
        temperature REAL NOT NULL,
        isDefault INTEGER NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE users (
        id TEXT PRIMARY KEY,
        username TEXT NOT NULL UNIQUE,
        displayName TEXT NOT NULL,
        passwordHash TEXT NOT NULL,
        role INTEGER NOT NULL,
        createdAt INTEGER NOT NULL,
        cloudUid TEXT NOT NULL DEFAULT '',
        cloudToken TEXT NOT NULL DEFAULT ''
      )
    ''');
    batch.execute('''
      CREATE TABLE usage_records (
        id TEXT PRIMARY KEY,
        userId TEXT NOT NULL,
        date TEXT NOT NULL,
        promptTokens INTEGER NOT NULL,
        completionTokens INTEGER NOT NULL,
        model TEXT NOT NULL
      )
    ''');
    batch.execute('''
      CREATE TABLE sync_queue (
        id TEXT PRIMARY KEY,
        entity TEXT NOT NULL,
        entityId TEXT NOT NULL,
        operation TEXT NOT NULL,
        payload TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        synced INTEGER NOT NULL
      )
    ''');
    await batch.commit(noResult: true);
    // 不再创建默认账号：首次启动由用户自己设置管理员（AuthGate → 初始化界面）。
  }
}
