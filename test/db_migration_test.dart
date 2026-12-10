import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/constants.dart';
import 'package:moxiap/data/database.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// 模拟 v3 数据库（没有 userId 列、仍带默认 admin），验证升级到 v4 的行为。
void main() {
  late Directory tempDir;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('moxiap_migrate_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
    final path = p.join(tempDir.path, AppConstants.dbName);
    if (await File(path).exists()) await File(path).delete();

    final db = await databaseFactory.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 3,
        onCreate: (db, _) async {
          await db.execute('''
            CREATE TABLE users (
              id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE,
              displayName TEXT NOT NULL, passwordHash TEXT NOT NULL,
              role INTEGER NOT NULL, createdAt INTEGER NOT NULL)
          ''');
          await db.execute('''
            CREATE TABLE books (
              id TEXT PRIMARY KEY, title TEXT NOT NULL, author TEXT NOT NULL,
              genre TEXT NOT NULL, tags TEXT NOT NULL DEFAULT '',
              description TEXT NOT NULL, coverPath TEXT, status INTEGER NOT NULL,
              createdAt INTEGER NOT NULL, updatedAt INTEGER NOT NULL)
          ''');
          await db.execute('''
            CREATE TABLE ai_configs (
              id TEXT PRIMARY KEY, name TEXT NOT NULL, baseUrl TEXT NOT NULL,
              apiKey TEXT NOT NULL, model TEXT NOT NULL, maxTokens INTEGER NOT NULL,
              temperature REAL NOT NULL, isDefault INTEGER NOT NULL)
          ''');
          await db.insert('users', {
            'id': 'legacy_admin',
            'username': 'admin',
            'displayName': '超级管理员',
            'passwordHash': 'x',
            'role': 0,
            'createdAt': 1,
          });
          await db.insert('users', {
            'id': 'owner',
            'username': '张君山',
            'displayName': '张君山',
            'passwordHash': 'y',
            'role': 0,
            'createdAt': 2,
          });
          await db.insert('books', {
            'id': 'old_book',
            'title': '旧作品',
            'author': '张君山',
            'genre': '仙侠',
            'tags': '[]',
            'description': '',
            'coverPath': null,
            'status': 0,
            'createdAt': 2,
            'updatedAt': 2,
          });
          await db.insert('ai_configs', {
            'id': 'old_key',
            'name': '旧配置',
            'baseUrl': 'https://old.example/v1',
            'apiKey': 'sk-old',
            'model': 'old',
            'maxTokens': 1024,
            'temperature': 0.8,
            'isDefault': 1,
          });
        },
      ),
    );
    await db.close();
  });

  tearDownAll(() async {
    try {
      await AppDatabase().database.then((db) => db.close());
    } catch (_) {}
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('升级后旧数据归到最早账号，admin 被清理', () async {
    final db = await AppDatabase().database;

    final bookCols = await db.rawQuery('PRAGMA table_info(books)');
    expect(bookCols.any((c) => c['name'] == 'userId'), isTrue);
    final aiCols = await db.rawQuery('PRAGMA table_info(ai_configs)');
    expect(aiCols.any((c) => c['name'] == 'userId'), isTrue);

    final users = await db.query('users');
    expect(users.map((u) => u['username']), ['张君山']);

    final book =
        (await db.query('books', where: 'id = ?', whereArgs: ['old_book']))
            .first;
    expect(book['userId'], 'owner');
    final config =
        (await db.query('ai_configs', where: 'id = ?', whereArgs: ['old_key']))
            .first;
    expect(config['userId'], 'owner');
  });

  test('升级后 users 增加云端绑定列', () async {
    final db = await AppDatabase().database;
    final cols = await db.rawQuery('PRAGMA table_info(users)');
    expect(cols.any((c) => c['name'] == 'cloudUid'), isTrue);
    expect(cols.any((c) => c['name'] == 'cloudToken'), isTrue);
  });
}
