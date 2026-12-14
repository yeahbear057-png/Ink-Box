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
import 'package:moxiap/providers/editor_prefs.dart' show EditorPaper;
import 'package:moxiap/providers/reader_prefs.dart';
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
    // 桌面端目录默认收起，点底部「目录」唤出。
    expect(find.textContaining('3 章'), findsNothing);
    await tester.tap(find.text('目录'));
    await tester.pumpAndSettle();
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
    expect(find.byIcon(Icons.list_alt), findsWidgets);
    expect(tester.takeException(), isNull);

    await tester.tap(find.byIcon(Icons.list_alt).first);
    await tester.pumpAndSettle();
    expect(find.text('目录'), findsWidgets);

    // 抽屉里选章：切到第 2 章并关掉抽屉，而不是把整个页面 pop 掉。
    await tester.tap(find.text('第2章 夜行 2').first);
    await tester.pumpAndSettle();
    expect(find.textContaining('这是第2章的正文'), findsWidgets);
    expect(find.text('长夜行'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('阅读偏好可持久化：背景、字号与段落间距', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = ReaderPrefsNotifier();
    await notifier.update(
      const ReaderPrefs().copyWith(
        paper: EditorPaper.night,
        fontSize: 19,
        paragraphSpacing: 1.4,
      ),
    );
    expect(notifier.state.paper, EditorPaper.night);
    expect(notifier.state.fontSize, 19);
    expect(notifier.state.paragraphGap, closeTo(19 * 1.4, 0.01));

    final restored = ReaderPrefsNotifier();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(restored.state.paper, EditorPaper.night);
    expect(restored.state.fontSize, 19);
    expect(restored.state.paragraphSpacing, closeTo(1.4, 0.01));
  });


  testWidgets('逐页翻完不丢字：超长段落会被切到下一页', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final longParagraph = '少年提剑出门，风雪扑面而来。' * 40;
    final text = '第一章 雪夜\n$longParagraph\n第二段：他回头看了一眼。';

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
            book: _shelfBook(),
            initialText: text,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    const chrome = {'目录', '自动阅读', '停止', '设置', '长夜行', '第一章 雪夜'};
    bool isChrome(String s) =>
        chrome.contains(s) || RegExp(r'^\d+ / \d+$').hasMatch(s);

    String collectBody() {
      final parts = tester
          .widgetList<Text>(find.byType(Text))
          .map((t) => t.data ?? '')
          .where((s) => s.isNotEmpty && !isChrome(s))
          .toList();
      return parts.join();
    }

    final seen = StringBuffer()..write(collectBody());
    final size = tester.getSize(find.byType(ShelfReaderScreen));
    for (var i = 0; i < 30; i++) {
      await tester.tapAt(Offset(size.width * 0.9, size.height * 0.45));
      await tester.pumpAndSettle();
      seen.write(collectBody());
      if (find.textContaining('已经是最后一章').evaluate().isNotEmpty) break;
    }

    final normalized = seen.toString().replaceAll(RegExp(r'\s'), '');
    final plain = longParagraph.replaceAll(RegExp(r'\s'), '');
    // 每一段都必须出现过（翻页瞬间两页并存，纯拼接顺序不可靠，按段验证）。
    final quarter = plain.length ~/ 4;
    for (var i = 0; i < 4; i++) {
      final seg = plain.substring(i * quarter, i == 3 ? plain.length : (i + 1) * quarter);
      expect(normalized.contains(seg), isTrue, reason: '第 $i 段正文缺失');
    }
    expect(normalized.contains('第二段：他回头看了一眼。'), isTrue);
    expect(tester.takeException(), isNull);
  });


  test('翻页方式可持久化', () async {
    SharedPreferences.setMockInitialValues({});
    final notifier = ReaderPrefsNotifier();
    await notifier.update(
      const ReaderPrefs().copyWith(turnMode: ReaderTurnMode.flip),
    );
    expect(notifier.state.turnMode, ReaderTurnMode.flip);

    final restored = ReaderPrefsNotifier();
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(restored.state.turnMode, ReaderTurnMode.flip);
  });

  for (final mode in ReaderTurnMode.values) {
    testWidgets('翻页方式「${mode.label}」可以正常翻页', (tester) async {
      SharedPreferences.setMockInitialValues({
        'reader_turn_mode': mode.name,
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);

      await tester.pumpWidget(
        ProviderScope(
          child: MaterialApp(
            theme: MoxiapTheme.light,
            home: ShelfReaderScreen(
                book: _shelfBook(),
                initialText: _book(chapters: 2, charsPerChapter: 2400)),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.textContaining('1 / '), findsOneWidget);
      final size = tester.getSize(find.byType(ShelfReaderScreen));
      await tester.tapAt(Offset(size.width * 0.9, size.height * 0.45));
      await tester.pumpAndSettle();
      expect(find.textContaining('2 / '), findsOneWidget,
          reason: '${mode.label} 未翻到第 2 页');
      expect(tester.takeException(), isNull);
    });
  }


  testWidgets('仿真卷页：拖拽超过一半松手会翻页', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_turn_mode': 'curl'});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / '), findsOneWidget);

    // 向左拖 240px（宽 390，约 61%），松手后应完成翻页。
    await tester.drag(find.byType(ShelfReaderScreen), const Offset(-240, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('仿真卷页：拖一点点松手会弹回原页', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_turn_mode': 'curl'});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.drag(find.byType(ShelfReaderScreen), const Offset(-60, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('自动阅读：点击后立即翻页并显示停止', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_auto_seconds': 2.0});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / '), findsOneWidget);

    await tester.tap(find.text('自动阅读'));
    await tester.pumpAndSettle();

    // 立即翻页：不再等一个完整间隔。
    expect(find.textContaining('2 / '), findsOneWidget);
    expect(find.text('停止'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('自动阅读：点停止后不再继续翻页', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_auto_seconds': 2.0});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('自动阅读'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / '), findsOneWidget);

    await tester.tap(find.text('停止'));
    await tester.pumpAndSettle();
    expect(find.text('自动阅读'), findsOneWidget);

    // 间隔已过，但已暂停，不应再翻。
    await tester.pump(const Duration(seconds: 4));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });


  testWidgets('自动阅读：连续按间隔上移翻页', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_auto_seconds': 2.0});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 4000)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('自动阅读'));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / '), findsOneWidget);

    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.textContaining('3 / '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手动翻页会停止自动阅读', (tester) async {
    SharedPreferences.setMockInitialValues({'reader_auto_seconds': 2.0});
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(),
              initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('自动阅读'));
    await tester.pumpAndSettle();
    expect(find.text('停止'), findsOneWidget);

    final size = tester.getSize(find.byType(ShelfReaderScreen));
    await tester.tapAt(Offset(size.width * 0.9, size.height * 0.45));
    await tester.pumpAndSettle();
    expect(find.text('自动阅读'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏分页阅读：可翻到下一页，底部不再有操作栏', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: ShelfReaderScreen(
              book: _shelfBook(), initialText: _book(chapters: 2, charsPerChapter: 2400)),
        ),
      ),
    );
    await tester.pumpAndSettle();

    // 底部按钮已隐藏，只保留页内页码。
    expect(find.text('上一章'), findsNothing);
    expect(find.text('下一章'), findsNothing);
    expect(find.textContaining('左右滑动或点两侧翻页'), findsNothing);
    expect(find.textContaining('1 / '), findsOneWidget);

    // 点右侧 30% 区域翻到第 2 页。
    final size = tester.getSize(find.byType(ShelfReaderScreen));
    await tester.tapAt(Offset(size.width * 0.9, size.height * 0.5));
    await tester.pumpAndSettle();
    expect(find.textContaining('2 / '), findsOneWidget);

    // 往回点左侧回到第 1 页。
    await tester.tapAt(Offset(size.width * 0.08, size.height * 0.5));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 / '), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
