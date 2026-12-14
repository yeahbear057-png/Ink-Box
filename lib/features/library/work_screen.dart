import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../providers/app_providers.dart';
import '../editor/editor_screen.dart';
import '../outline/outline_board_screen.dart';

/// 作品工作台：先给作者一个「这本书现在怎么样、下一步做什么」的概览，
/// 再进入码字或大纲。不再堆一排同等权重的卡片。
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
    final chapters = stats?.chapters ?? 0;
    final words = stats?.words ?? 0;

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      appBar: AppBar(
        backgroundColor: MoxiapTheme.paper,
        surfaceTintColor: Colors.transparent,
        leading: BackButton(color: MoxiapTheme.ink),
        title: Text(book.title,
            style: MoxiapTheme.serif(size: 16, letterSpacing: 1.2)),
        actions: [
          IconButton(
            tooltip: '刷新',
            onPressed: () => ref.invalidate(bookStatsProvider),
            icon: const Icon(Icons.refresh, size: 18),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(wide ? 56 : 20, 22, wide ? 56 : 20, 44),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 900),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _BookHero(
                  book: book,
                  chapters: chapters,
                  words: words,
                  onWrite: () => _open(context, EditorScreen(book: book)),
                  onOutline: () =>
                      _open(context, OutlineBoardScreen(book: book)),
                ),
                const SizedBox(height: 22),
                Text(
                  '创 作 模 块',
                  style: MoxiapTheme.caption(
                    size: 10.5,
                    spacing: 3,
                    color: MoxiapTheme.inkFaint,
                  ),
                ),
                const SizedBox(height: 10),
                LayoutBuilder(
                  builder: (context, constraints) {
                    final twoColumns = constraints.maxWidth >= 560;
                    const gap = 12.0;
                    final width = twoColumns
                        ? (constraints.maxWidth - gap) / 2
                        : constraints.maxWidth;
                    final items = [
                      _ModuleCard(
                        title: '正文码字',
                        subtitle: '逐章写正文，AI 续写与排版设置',
                        icon: Icons.edit_note,
                        accent: MoxiapTheme.cinnabar,
                        onTap: () => _open(context, EditorScreen(book: book)),
                      ),
                      _ModuleCard(
                        title: '大纲',
                        subtitle: '大纲 → 卷纲 → 章纲，另有设定与人物卡',
                        icon: Icons.account_tree_outlined,
                        accent: const Color(0xFF5A6B52),
                        onTap: () =>
                            _open(context, OutlineBoardScreen(book: book)),
                      ),
                    ];
                    return Wrap(
                      spacing: gap,
                      runSpacing: gap,
                      children: [
                        for (final item in items)
                          SizedBox(width: width, child: item),
                      ],
                    );
                  },
                ),
                const SizedBox(height: 22),
                Row(
                  children: [
                    Expanded(
                      child: _StatTile(
                        label: '章 节',
                        value: '$chapters',
                        unit: '章',
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatTile(
                        label: '总 字 数',
                        value: _formatCount(words),
                        unit: '字',
                        accent: true,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: _StatTile(
                        label: '状 态',
                        value: _statusText(book.status),
                        unit: '',
                      ),
                    ),
                  ],
                ),
                if (book.description.trim().isNotEmpty) ...[
                  const SizedBox(height: 20),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: MoxiapTheme.paperCard,
                      border: Border.all(color: MoxiapTheme.paperLine),
                      borderRadius: BorderRadius.circular(3),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '简 介',
                          style: MoxiapTheme.caption(
                            size: 10,
                            spacing: 2,
                            color: MoxiapTheme.inkFaint,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          book.description,
                          style: const TextStyle(
                            fontSize: 12.5,
                            height: 1.8,
                            color: MoxiapTheme.inkSoft,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  static String _statusText(int status) => switch (status) {
        1 => '连载中',
        2 => '已完结',
        _ => '草稿',
      };
}

/// 顶部主卡：封面 + 书名 + 进度 + 两个主操作。
class _BookHero extends StatelessWidget {
  const _BookHero({
    required this.book,
    required this.chapters,
    required this.words,
    required this.onWrite,
    required this.onOutline,
  });

  final Book book;
  final int chapters;
  final int words;
  final VoidCallback onWrite;
  final VoidCallback onOutline;

  static const List<List<Color>> _palette = [
    [Color(0xFFA83B29), Color(0xFF6E2418)],
    [Color(0xFF5A6B52), Color(0xFF35402F)],
    [Color(0xFF3F5268), Color(0xFF243040)],
    [Color(0xFF8A6A3B), Color(0xFF564021)],
  ];

  List<Color> get _spine {
    final hash = book.id.codeUnits.fold<int>(0, (a, b) => a + b);
    return _palette[hash % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final target =
        chapters == 0 ? 0.02 : (chapters / 100).clamp(0.02, 1.0).toDouble();
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 62,
                height: 86,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _spine,
                  ),
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x226E2418), offset: Offset(2, 2)),
                  ],
                ),
                child: Text(
                  book.title.isEmpty ? '墨' : book.title.substring(0, 1),
                  style: MoxiapTheme.serif(
                    size: 26,
                    color: const Color(0xFFF5E8D2),
                    letterSpacing: 2,
                  ),
                ),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.serif(size: 20, letterSpacing: 1.6),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      [
                        book.genre.isEmpty ? '未分类' : book.genre,
                        book.author.isEmpty ? '佚名' : book.author,
                        '${(book.tags).take(2).join(' · ')}',
                      ].where((e) => e.trim().isNotEmpty).join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11.5, spacing: .6),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(2),
                            child: LinearProgressIndicator(
                              minHeight: 4,
                              value: target,
                              backgroundColor: MoxiapTheme.paperLineSoft,
                              valueColor:
                                  AlwaysStoppedAnimation(_spine.first),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '$chapters 章',
                          style: MoxiapTheme.caption(
                              size: 10.5, spacing: .2),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: FilledButton.icon(
                  onPressed: onWrite,
                  icon: const Icon(Icons.edit_note, size: 18),
                  label: Text(chapters == 0 ? '开始写第一章' : '继续码字'),
                  style: FilledButton.styleFrom(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: onOutline,
                icon: const Icon(Icons.account_tree_outlined, size: 16),
                label: const Text('写大纲'),
                style: OutlinedButton.styleFrom(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _ModuleCard extends StatelessWidget {
  const _ModuleCard({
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
        onTap: onTap,
        hoverColor: MoxiapTheme.paperCardSoft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 12, 14),
          child: Row(
            children: [
              Container(
                width: 38,
                height: 38,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: accent.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Icon(icon, size: 19, color: accent),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title,
                        style: MoxiapTheme.serif(size: 15, letterSpacing: 1)),
                    const SizedBox(height: 3),
                    Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 10.5, spacing: .2),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right,
                  size: 17, color: MoxiapTheme.inkFaint),
            ],
          ),
        ),
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.unit,
    this.accent = false,
  });

  final String label;
  final String value;
  final String unit;
  final bool accent;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 13),
      decoration: BoxDecoration(
        color: accent ? const Color(0xFFFAEEDA) : MoxiapTheme.paperCard,
        border: Border.all(
          color: accent ? const Color(0xFFDCC7A8) : MoxiapTheme.paperLine,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: MoxiapTheme.caption(
              size: 9.5,
              spacing: 1.6,
              color: MoxiapTheme.inkMuted,
            ),
          ),
          const SizedBox(height: 7),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    maxLines: 1,
                    style: MoxiapTheme.serif(
                      size: 20,
                      letterSpacing: .5,
                      color: accent ? MoxiapTheme.cinnabar : MoxiapTheme.ink,
                    ),
                  ),
                ),
              ),
              if (unit.isNotEmpty) ...[
                const SizedBox(width: 3),
                Padding(
                  padding: const EdgeInsets.only(bottom: 2),
                  child: Text(unit,
                      style: const TextStyle(
                          fontSize: 10.5, color: MoxiapTheme.inkMuted)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

String _formatCount(int value) {
  final text = value.toString();
  if (text.length <= 3) return text;
  final buffer = StringBuffer();
  for (var i = 0; i < text.length; i++) {
    if (i > 0 && (text.length - i) % 3 == 0) buffer.write(',');
    buffer.write(text[i]);
  }
  return buffer.toString();
}
