import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/domain/shelf/shelf_models.dart';
import 'package:moxiap/features/shelf/shelf_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

ShelfBook _book({String id = 's1', String title = '山河入墨'}) => ShelfBook(
      id: id,
      title: title,
      author: '叶知秋',
      platformId: 'qidian',
      platformName: '起点中文网',
      origin: 'market',
      category: '仙侠',
      words: '120万字',
      intro: '一柄断剑，半卷残经。',
      url: 'https://m.qidian.com/book/1/',
      addedAt: DateTime(2026, 12, 4).millisecondsSinceEpoch,
    );

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  testWidgets('书架空状态给出导入入口，不再要求平台授权', (tester) async {
    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: MoxiapTheme.light, home: const ShelfScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('书架'), findsOneWidget);
    expect(find.text('平台授权'), findsNothing);
    expect(find.textContaining('还 空 着'), findsOneWidget);
    expect(find.widgetWithText(OutlinedButton, '导入书'), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏书架不溢出', (tester) async {
    SharedPreferences.setMockInitialValues({
      'shelf_books_v1': jsonEncode([_book().toMap()]),
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: MoxiapTheme.light, home: const ShelfScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('书架'), findsOneWidget);
    expect(find.text('山河入墨'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已收藏的书展示来源标记，不再展示授权状态', (tester) async {
    SharedPreferences.setMockInitialValues({
      'shelf_books_v1': jsonEncode([_book().toMap()]),
    });

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: MoxiapTheme.light, home: const ShelfScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('山河入墨'), findsOneWidget);
    expect(find.text('平台收藏'), findsOneWidget);
    expect(find.textContaining('已授权'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入的书有下载按钮，平台收藏没有', (tester) async {
    final local = ShelfBook(
      id: 'local_1',
      title: '本地导入的书',
      platformId: 'local',
      platformName: '本机导入',
      origin: 'import',
      textPath: '/tmp/local_1.txt',
      chars: 123456,
      addedAt: DateTime(2026, 12, 18).millisecondsSinceEpoch,
    );
    SharedPreferences.setMockInitialValues({
      'shelf_books_v1': jsonEncode([local.toMap(), _book().toMap()]),
    });

    tester.view.physicalSize = const Size(1200, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(
      ProviderScope(
        child: MaterialApp(theme: MoxiapTheme.light, home: const ShelfScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('本地导入的书'), findsOneWidget);
    // 只有导入且可读的书显示下载按钮。
    expect(find.byIcon(Icons.file_download_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
