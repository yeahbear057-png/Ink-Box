import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/data/models/book.dart';
import 'package:moxiap/features/library/work_screen.dart';
import 'package:moxiap/providers/app_providers.dart';

Book _book() => Book(
      id: 'b1',
      userId: 'u1',
      title: '万界仙族',
      author: '佚名',
      genre: '仙侠',
      tags: const ['家族', '修仙'],
      description: '一柄断剑，半卷残经。少年自寒门起，踏遍万界。',
      createdAt: DateTime(2026, 12, 1),
      updatedAt: DateTime(2026, 12, 10),
    );

Widget _app() => ProviderScope(
      overrides: [
        bookStatsProvider.overrideWith((ref) async => const {}),
      ],
      child: MaterialApp(
        theme: MoxiapTheme.light,
        home: WorkScreen(book: _book()),
      ),
    );

void main() {
  testWidgets('作品页展示书名、继续码字与两个模块', (tester) async {
    tester.view.physicalSize = const Size(1080, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('万界仙族'), findsWidgets);
    expect(find.text('开始写第一章'), findsOneWidget);
    expect(find.text('写大纲'), findsOneWidget);
    expect(find.text('正文码字'), findsOneWidget);
    expect(find.text('大纲'), findsOneWidget);
    // 人物卡已并入大纲工作台，不再作为外层卡片。
    expect(find.text('人物卡'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏作品页不溢出', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();

    expect(find.text('万界仙族'), findsWidgets);
    expect(tester.takeException(), isNull);
  });
}
