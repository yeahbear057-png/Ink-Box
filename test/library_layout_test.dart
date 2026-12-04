import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/constants.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/data/models/app_user.dart';
import 'package:moxiap/data/models/book.dart';
import 'package:moxiap/data/models/writing_stats.dart';
import 'package:moxiap/features/library/library_screen.dart';
import 'package:moxiap/providers/app_providers.dart';

void main() {
  final now = DateTime.now();
  final books = <Book>[
    Book(
      id: 'b1',
      title: '山河入墨',
      author: '叶知秋',
      genre: '仙侠',
      description: '一柄断剑，半卷残经，少年下山时背上了一座江湖。',
      createdAt: now,
      updatedAt: now,
    ),
    Book(
      id: 'b2',
      title: '11',
      author: '佚名',
      genre: '玄幻',
      description: '',
      createdAt: now,
      updatedAt: now,
    ),
  ];

  Widget harness(Size size) => ProviderScope(
        overrides: [
          booksProvider.overrideWith((ref) async => books),
          writingStatsProvider.overrideWith(
            (ref) async => const WritingStats(
              books: 2,
              chapters: 15,
              totalWords: 47040,
              todayWords: 1280,
              streakDays: 6,
            ),
          ),
          bookStatsProvider.overrideWith(
            (ref) async => <String, BookStat>{
              'b1': BookStat(chapters: 12, words: 38620, lastUpdated: now),
              'b2': const BookStat(),
            },
          ),
          currentUserProvider.overrideWith(
            (ref) async => AppUser(
              id: 'u1',
              username: 'admin',
              displayName: '叶知秋',
              passwordHash: '',
              role: UserRole.superAdmin,
              createdAt: now,
            ),
          ),
        ],
        child: MaterialApp(
          theme: MoxiapTheme.light,
          home: const LibraryScreen(),
        ),
      );

  Future<void> pumpAt(WidgetTester tester, Size size) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(harness(size));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
  }

  testWidgets('桌面宽屏无溢出', (tester) async {
    await pumpAt(tester, const Size(1440, 900));
    expect(find.text('作品'), findsOneWidget);
    expect(find.text('今 日 码 字'), findsOneWidget);
    expect(find.text('山河入墨'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('手机竖屏无溢出', (tester) async {
    await pumpAt(tester, const Size(390, 844));
    expect(find.text('作品'), findsOneWidget);
    expect(find.text('连 续 创 作'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('统计数字按千分位渲染', (tester) async {
    await pumpAt(tester, const Size(1280, 800));
    expect(find.text('47,040'), findsOneWidget);
    expect(find.text('1,280'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
