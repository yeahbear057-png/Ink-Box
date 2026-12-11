import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../providers/app_providers.dart';
import '../editor/editor_screen.dart';
import '../generator/generator_screen.dart';
import '../outline/outline_screen.dart';
import 'character_cards_screen.dart';

/// 作品工作台：打开一部作品后，先看到写作、大纲、卷纲、章纲、人物卡与设定，
/// 而不是直接掉进码字界面。
class WorkScreen extends ConsumerWidget {
  const WorkScreen({super.key, required this.book});

  final Book book;

  Future<void> _open(BuildContext context, Widget page) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => page));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final stats = ref.watch(bookStatsProvider).valueOrNull?[book.id];
    final wide = MediaQuery.sizeOf(context).width >= 760;

    final entries = <_WorkEntry>[
      _WorkEntry(
        title: '正文码字',
        subtitle: '章节正文 · AI 续写 · 排版',
        icon: Icons.edit_note,
        accent: MoxiapTheme.cinnabar,
        onTap: () => _open(context, EditorScreen(book: book)),
      ),
      _WorkEntry(
        title: '大纲',
        subtitle: '整本书的主线与阶段目标',
        icon: Icons.account_tree_outlined,
        accent: const Color(0xFF5A6B52),
        onTap: () => _open(
          context,
          OutlineScreen(book: book, onlyLevel: OutlineLevel.outline),
        ),
      ),
      _WorkEntry(
        title: '卷纲',
        subtitle: '分卷结构与每卷推进',
        icon: Icons.layers_outlined,
        accent: const Color(0xFF8A6A3B),
        onTap: () => _open(
          context,
          OutlineScreen(book: book, onlyLevel: OutlineLevel.detail),
        ),
      ),
      _WorkEntry(
        title: '章纲',
        subtitle: '逐章细纲与情节节拍',
        icon: Icons.view_list_outlined,
        accent: const Color(0xFF3F5268),
        onTap: () => _open(
          context,
          OutlineScreen(book: book, onlyLevel: OutlineLevel.chapter),
        ),
      ),
      _WorkEntry(
        title: '人物卡',
        subtitle: '角色 · 背景 · 性格 · 关系',
        icon: Icons.people_outline,
        accent: const Color(0xFFA83B29),
        onTap: () => _open(context, CharacterCardsScreen(book: book)),
      ),
      _WorkEntry(
        title: '设定',
        subtitle: '世界观、势力、功法与命名',
        icon: Icons.auto_awesome_outlined,
        accent: const Color(0xFF6B5B95),
        onTap: () => _open(context, GeneratorScreen(book: book)),
      ),
    ];

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      appBar: AppBar(
        backgroundColor: MoxiapTheme.paper,
        surfaceTintColor: Colors.transparent,
        title: Text(book.title,
            style: MoxiapTheme.serif(size: 17, letterSpacing: 1.4)),
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(wide ? 56 : 20, 24, wide ? 56 : 20, 40),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 980),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  [
                    book.genre.isEmpty ? '未分类' : book.genre,
                    book.author.isEmpty ? '佚名' : book.author,
                    '${stats?.chapters ?? 0} 章',
                    '${stats?.words ?? 0} 字',
                  ].join(' · '),
                  style: MoxiapTheme.caption(size: 11.5, spacing: .6),
                ),
                if (book.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    book.description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.7,
                      color: MoxiapTheme.inkSoft,
                    ),
                  ),
                ],
                const SizedBox(height: 22),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final columns = constraints.maxWidth >= 820
                        ? 3
                        : (constraints.maxWidth >= 520 ? 2 : 1);
                    const gap = 14.0;
                    final width =
                        (constraints.maxWidth - gap * (columns - 1)) / columns;
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final entry in entries)
                          SizedBox(
                            width: width,
                            child: _WorkCard(entry: entry),
                          ),
                      ],
                    );
                  },
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _WorkEntry {
  const _WorkEntry({
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.accent,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final IconData icon;
  final Color accent;
  final VoidCallback onTap;
}

class _WorkCard extends StatelessWidget {
  const _WorkCard({required this.entry});

  final _WorkEntry entry;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: MoxiapTheme.paperCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(3),
        side: const BorderSide(color: MoxiapTheme.paperLine),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: entry.onTap,
        hoverColor: MoxiapTheme.paperCardSoft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 16),
          child: Row(
            children: [
              Container(
                width: 42,
                height: 42,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: entry.accent.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(entry.icon, size: 21, color: entry.accent),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(entry.title,
                        style: MoxiapTheme.serif(size: 16, letterSpacing: 1.2)),
                    const SizedBox(height: 4),
                    Text(
                      entry.subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11, spacing: .3),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 18, color: MoxiapTheme.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}
