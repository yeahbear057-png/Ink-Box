import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/constants.dart';
import 'package:moxiap/data/app_repository.dart';
import 'package:moxiap/data/database.dart';
import 'package:moxiap/data/models/ai_config.dart';
import 'package:moxiap/data/models/app_user.dart';
import 'package:moxiap/data/models/book.dart';
import 'package:moxiap/data/models/chapter.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  late Directory tempDir;
  late AppRepository repo;
  final now = DateTime(2026, 12, 10);

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tempDir = await Directory.systemTemp.createTemp('moxiap_db_test_');
    await databaseFactory.setDatabasesPath(tempDir.path);
    final dbFile = File(p.join(tempDir.path, AppConstants.dbName));
    if (await dbFile.exists()) await dbFile.delete();
    // 触发建库（v4 schema）。
    await AppDatabase().database;
    repo = AppRepository();
  });

  tearDownAll(() async {
    await AppDatabase().database.then((db) => db.close());
    if (await tempDir.exists()) await tempDir.delete(recursive: true);
  });

  test('两个账号的作品、章节统计与 AI 配置互不可见', () async {
    final u1 = AppUser(
      id: 'u1',
      username: 'alice',
      displayName: 'Alice',
      passwordHash: 'x',
      role: UserRole.superAdmin,
      createdAt: now,
    );
    final u2 = AppUser(
      id: 'u2',
      username: 'bob',
      displayName: 'Bob',
      passwordHash: 'y',
      role: UserRole.user,
      createdAt: now.add(const Duration(minutes: 1)),
    );
    await repo.saveUser(u1);
    await repo.saveUser(u2);

    final b1 = Book(
      id: 'b1',
      userId: 'u1',
      title: 'Alice 的书',
      author: 'Alice',
      genre: '仙侠',
      createdAt: now,
      updatedAt: now,
    );
    final b2 = Book(
      id: 'b2',
      userId: 'u2',
      title: 'Bob 的书',
      author: 'Bob',
      genre: '都市',
      createdAt: now,
      updatedAt: now,
    );
    await repo.saveBook(b1);
    await repo.saveBook(b2);
    await repo.saveChapter(Chapter(
      id: 'c1',
      bookId: 'b1',
      title: '第一章',
      content: '甲' * 120,
      orderIndex: 0,
      updatedAt: now,
    ));
    await repo.saveChapter(Chapter(
      id: 'c2',
      bookId: 'b2',
      title: '第一章',
      content: '乙' * 80,
      orderIndex: 0,
      updatedAt: now,
    ));

    final aliceBooks = await repo.getBooks('u1');
    final bobBooks = await repo.getBooks('u2');
    expect(aliceBooks.map((b) => b.title), ['Alice 的书']);
    expect(bobBooks.map((b) => b.title), ['Bob 的书']);

    expect(await repo.getBook('b1', userId: 'u2'), isNull);
    expect((await repo.getBook('b1', userId: 'u1'))?.title, 'Alice 的书');

    final aliceStats = await repo.getWritingStats('u1');
    final bobStats = await repo.getWritingStats('u2');
    expect(aliceStats.totalWords, 120);
    expect(aliceStats.books, 1);
    expect(bobStats.totalWords, 80);

    final aliceBookStats = await repo.getBookStats('u1');
    expect(aliceBookStats.keys, ['b1']);
    expect(aliceBookStats['b1']?.words, 120);

    await repo.saveAiConfig(
      AiConfig(
        id: 'k1',
        userId: 'u1',
        name: 'Alice Key',
        baseUrl: 'https://a.example/v1',
        apiKey: 'sk-a',
        model: 'm-a',
        isDefault: true,
      ),
      'u1',
    );
    await repo.saveAiConfig(
      AiConfig(
        id: 'k2',
        userId: 'u2',
        name: 'Bob Key',
        baseUrl: 'https://b.example/v1',
        apiKey: 'sk-b',
        model: 'm-b',
        isDefault: true,
      ),
      'u2',
    );

    expect((await repo.getAiConfigs('u1')).map((c) => c.id), ['k1']);
    expect((await repo.getAiConfigs('u2')).map((c) => c.id), ['k2']);
    expect((await repo.getDefaultAiConfig('u1'))?.model, 'm-a');
    expect((await repo.getDefaultAiConfig('u2'))?.model, 'm-b');

    // 越权删除无效：u2 删不掉 u1 的书。
    await repo.deleteBook('b1', userId: 'u2');
    expect(await repo.getBook('b1', userId: 'u1'), isNotNull);
    expect((await repo.getChapters('b1')).length, 1);
  });

  test('删除账号会连带清理其作品与配置', () async {
    await repo.deleteUser('u2');
    expect(await repo.getBooks('u2'), isEmpty);
    expect(await repo.getAiConfigs('u2'), isEmpty);
    expect((await repo.getChapters('b2')), isEmpty);
    expect(await repo.getBooks('u1'), isNotEmpty);
  });
}
