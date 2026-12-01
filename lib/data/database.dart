import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../core/constants.dart';
import '../core/crypto_utils.dart';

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
  Future<void> _onUpgrade(Database db, int oldVersion, int newVersion) async {
    if (oldVersion < 2) {
      final columns = await db.rawQuery('PRAGMA table_info(books)');
      final hasTags = columns.any((c) => c['name'] == 'tags');
      if (!hasTags) {
        await db.execute("ALTER TABLE books ADD COLUMN tags TEXT NOT NULL DEFAULT ''");
      }
    }
  }

  Future<void> _onCreate(Database db, int version) async {
    final batch = db.batch();
    batch.execute('''
      CREATE TABLE books (
        id TEXT PRIMARY KEY,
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
        createdAt INTEGER NOT NULL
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

    // 首次启动创建超级管理员。
    await db.insert('users', {
      'id': 'user_bootstrap_admin',
      'username': AppConstants.defaultAdminUsername,
      'displayName': '超级管理员',
      'passwordHash': CryptoUtils.hashPassword(AppConstants.defaultAdminPassword),
      'role': 0,
      'createdAt': DateTime.now().millisecondsSinceEpoch,
    });
  }
}
