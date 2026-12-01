import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'core/constants.dart';
import 'core/theme.dart';
import 'data/models/app_user.dart';
import 'data/models/book.dart';
import 'data/models/writing_stats.dart';
import 'features/shell/adaptive_shell.dart';
import 'providers/app_providers.dart';

/// 仅供本地视觉验收：用假数据渲染主框架 + 书籍库，不触达数据库。
/// 运行：flutter run -d chrome -t lib/preview_main.dart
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
    Book(
      id: 'b3',
      title: '长夜将明',
      author: '叶知秋',
      genre: '科幻',
      description: '轨道站断电的第七天，人类听见了自己的回声。',
      createdAt: now,
      updatedAt: now,
    ),
  ];

  final stats = <String, BookStat>{
    'b1': BookStat(chapters: 12, words: 38620, lastUpdated: now),
    'b2': const BookStat(),
    'b3': BookStat(chapters: 3, words: 8420, lastUpdated: now),
  };

  runApp(
    ProviderScope(
      overrides: [
        booksProvider.overrideWith((ref) async => books),
        writingStatsProvider.overrideWith(
          (ref) async => const WritingStats(
            books: 3,
            chapters: 15,
            totalWords: 47040,
            todayWords: 1280,
            streakDays: 6,
          ),
        ),
        bookStatsProvider.overrideWith((ref) async => stats),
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
      child: const _PreviewApp(),
    ),
  );
}

class _PreviewApp extends StatelessWidget {
  const _PreviewApp();

  @override
  Widget build(BuildContext context) => MaterialApp(
        debugShowCheckedModeBanner: false,
        title: '墨匣 · 视觉预览',
        theme: MoxiapTheme.light,
        home: const AdaptiveShell(),
      );
}
