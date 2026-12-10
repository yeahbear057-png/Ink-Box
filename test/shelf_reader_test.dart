import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/constants.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/domain/shelf/reader_text.dart';
import 'package:moxiap/domain/shelf/shelf_bookmark.dart';
import 'package:moxiap/domain/shelf/shelf_models.dart';
import 'package:moxiap/data/models/app_user.dart';
import 'package:moxiap/features/shelf/shelf_reader_screen.dart';
import 'package:moxiap/providers/app_providers.dart';
import 'package:moxiap/services/shelf_reader_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

String _book({int chapters = 3, int charsPerChapter = 1200}) {
  final buffer = StringBuffer();
  for (var i = 0; i < chapters; i++) {
    buffer.writeln('第${i + 1}章 夜行 ${i + 1}');
    buffer.writeln();
    buffer.writeln('这是第${i + 1}章的正文。' * (charsPerChapter ~/ 10));
    buffer.writeln();
  }
  return buffer.toString();
}

ShelfBook _shelfBook() => ShelfBook(
      id: 'book_reader',
      title: '长夜行',
      author: '叶知秋',
      platformId: 'local',
      platformName: '本地导入',
      origin: 'import',
      chars: 4000,
      addedAt: DateTime(2026, 12, 10).millisecondsSinceEpoch,
    );

AppUser _readerUser() => AppUser(
      id: 'u1',
      username: 'reader',
      displayName: '读者',
      passwordHash: '',
      role: UserRole.user,
      createdAt: DateTime(2026, 12, 10),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('阅读切分不丢内容，每块不超过上限', () {
    final text =
        List.generate(40, (i) => '第 $i 段：' + ('内容。' * 80)).join('\n\n');
    final parts = splitForReading(text, maxChars: 800);

    expect(parts.length, greaterThan(1));
    for (final part in parts) {
      expect(part.length, lessThanOrEqualTo(800));
    }
    final joined = parts.join('\n\n').replaceAll(RegExp(r'\s'), '');
    expect(joined, text.replaceAll(RegExp(r'\s'), ''));
  });

  test('书签与阅读进度可持久化', () async {
    final store = ShelfReaderStore();
    expect(await store.loadBookmarks('u1', 'b1'), isEmpty);
    expect(await store.loadProgress('u1', 'b1'), isNull);

    final bookmark = ShelfBookmark(
      id: 'mark_1',
      bookId: 'b1',
      chapterIndex: 3,
      chapterTitle: '第4章 雪落',
      excerpt: '他推开门，风灌了进来。',
      createdAt: DateTime(2026, 12, 10, 9, 30).millisecondsSinceEpoch,
    );
    await store.saveBookmarks('u1', 'b1', [bookmark]);
    await store.saveProgress('u1', 'b1', 3);

    final loaded = await store.loadBookmarks('u1', 'b1');
    expect(loaded.length, 1);
    expect(loaded.first.chapterTitle, '第4章 雪落');
    expect(await store.loadProgress('u1', 'b1'), 3);

    // 另一本书互不影响。
    expect(await store.loadBookmarks('u1', 'b2'), isEmpty);

    await store.clear('u1', 'b1');
    expect(await store.loadBookmarks('u1', 'b1'), isEmpty);
    expect(await store.loadProgress('u1', 'b1'), isNull);
  });

  testWidgets('阅读器按目录打开章节，可加书签并记录进度', (tester) async {
    tester.view.physicalSize = const Size(1280, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final text = _book();
    final book = _shelfBook();

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) async => _readerUser()),
        ],
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(book: book, initialText: text),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('长夜行'), findsOneWidget);
    expect(find.text('目录'), findsOneWidget);
    expect(find.textContaining('3 章'), findsOneWidget);
    // 默认从第一章开始，只渲染当前章。
    expect(find.textContaining('这是第1章的正文'), findsWidgets);
    expect(find.textContaining('这是第3章的正文'), findsNothing);

    // 点目录切到第 2 章，正文与标题一起更新。
    await tester.tap(find.text('第2章 夜行 2').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('这是第2章的正文'), findsWidgets);
    expect(find.textContaining('这是第1章的正文'), findsNothing);

    // 加书签：图标变为已加，进度写入本地。
    await tester.tap(find.byIcon(Icons.bookmark_add_outlined));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.bookmark_added), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 200));
    final store = ShelfReaderStore();
    expect(await store.loadProgress('u1', 'book_reader'), 1);
    final bookmarks = await store.loadBookmarks('u1', 'book_reader');
    expect(bookmarks.length, 1);
    expect(bookmarks.first.chapterIndex, 1);

    // 书签列表里能看到并跳转。
    await tester.tap(find.byIcon(Icons.more_horiz));
    await tester.pumpAndSettle();
    await tester.tap(find.text('书签（1）'));
    await tester.pumpAndSettle();
    expect(find.textContaining('第2章 夜行 2'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏阅读器可用抽屉目录，不一次性渲染整本', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(), initialText: _book(chapters: 20)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('长夜行'), findsOneWidget);
    expect(find.byIcon(Icons.list_alt), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.list_alt));
    await tester.pumpAndSettle();
    expect(find.text('目录'), findsOneWidget);

    // 抽屉里选章：切到第 2 章并关掉抽屉，而不是把整个页面 pop 掉。
    await tester.tap(find.text('第2章 夜行 2').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('这是第2章的正文'), findsWidgets);
    expect(find.text('目录'), findsNothing);
    expect(find.text('长夜行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
