import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/writing_stats.dart';
import '../../providers/app_providers.dart';
import '../editor/editor_screen.dart';
import 'new_book_dialog.dart';

/// 书籍库（方案 A · 宣纸书阁）：宋体标题、朱砂书脊、细线分隔、统计条。
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _refresh() {
    ref.invalidate(booksProvider);
    ref.invalidate(writingStatsProvider);
    ref.invalidate(bookStatsProvider);
  }

  Future<void> _openEditor(Book book) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EditorScreen(book: book)),
    );
    if (!mounted) return;
    _refresh();
  }

  Future<void> _createBook() async {
    final draft = await showNewBookDialog(context);
    if (draft == null || !mounted) return;

    final now = DateTime.now();
    final book = Book(
      id: const Uuid().v4(),
      title: draft.title,
      author: draft.author,
      genre: draft.genre,
      tags: draft.tags,
      description: draft.description,
      createdAt: now,
      updatedAt: now,
    );
    await ref.read(repositoryProvider).saveBook(book);
    _refresh();
    if (!mounted) return;
    await _openEditor(book);
  }

  Future<void> _deleteBook(Book book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除书籍'),
        content: Text('确定删除《${book.title}》？该书籍的章节、大纲与设定将一并删除，此操作不可恢复。'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MoxiapTheme.cinnabarDeep),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删 除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider).deleteBook(book.id);
    _refresh();
  }

  @override
  Widget build(BuildContext context) {
    final booksAsync = ref.watch(booksProvider);
    final stats = ref.watch(writingStatsProvider).valueOrNull ?? WritingStats.empty;
    final bookStats = ref.watch(bookStatsProvider).valueOrNull ?? const <String, BookStat>{};
    final books = booksAsync.valueOrNull ?? const <Book>[];

    final query = _query;
    final visible = books.where((b) {
      if (query.isEmpty) return true;
      return b.title.toLowerCase().contains(query) ||
          b.genre.toLowerCase().contains(query) ||
          b.tags.any((t) => t.toLowerCase().contains(query)) ||
          b.description.toLowerCase().contains(query);
    }).toList();

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 820;
          final hPad = wide ? 56.0 : 20.0;
          return CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: _Header(
                  wide: wide,
                  hPad: hPad,
                  bookCount: books.length,
                  totalWords: stats.totalWords,
                  searchController: _searchController,
                  onQuery: (v) => setState(() => _query = v.trim().toLowerCase()),
                  onNew: _createBook,
                  onRefresh: _refresh,
                ),
              ),
              SliverToBoxAdapter(
                child: _StatsStrip(stats: stats, wide: wide, hPad: hPad),
              ),
              if (booksAsync.isLoading)
                const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(vertical: 80),
                    child: Center(
                      child: SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(strokeWidth: 1.6),
                      ),
                    ),
                  ),
                )
              else if (visible.isEmpty)
                SliverToBoxAdapter(
                  child: _EmptyShelf(
                    hPad: hPad,
                    searching: query.isNotEmpty,
                    onNew: _createBook,
                    onClear: () {
                      _searchController.clear();
                      setState(() => _query = '');
                    },
                  ),
                )
              else
                SliverPadding(
                  padding: EdgeInsets.fromLTRB(hPad, 34, hPad, 0),
                  sliver: SliverList(
                    delegate: SliverChildBuilderDelegate(
                      (context, index) {
                        final book = visible[index];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: _BookRow(
                            book: book,
                            stat: bookStats[book.id],
                            wide: wide,
                            onTap: () => _openEditor(book),
                            onDelete: () => _deleteBook(book),
                          ),
                        );
                      },
                      childCount: visible.length,
                    ),
                  ),
                ),
              const SliverToBoxAdapter(child: SizedBox(height: 48)),
            ],
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ 顶部
class _Header extends StatelessWidget {
  const _Header({
    required this.wide,
    required this.hPad,
    required this.bookCount,
    required this.totalWords,
    required this.searchController,
    required this.onQuery,
    required this.onNew,
    required this.onRefresh,
  });

  final bool wide;
  final double hPad;
  final int bookCount;
  final int totalWords;
  final TextEditingController searchController;
  final ValueChanged<String> onQuery;
  final VoidCallback onNew;
  final VoidCallback onRefresh;

  @override
  Widget build(BuildContext context) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '书籍库',
          style: MoxiapTheme.serif(size: wide ? 34 : 27, letterSpacing: wide ? 10 : 6),
        ),
        const SizedBox(height: 10),
        Text(
          '$bookCount 部 作 品 · 累 计 $totalWords 字',
          style: MoxiapTheme.caption(size: 11.5, spacing: 1.4, color: MoxiapTheme.inkFaint),
        ),
      ],
    );

    final search = _UnderlineSearch(controller: searchController, onChanged: onQuery);
    final newButton = OutlinedButton(onPressed: onNew, child: const Text('＋ 新建书籍'));
    final refresh = IconButton(
      onPressed: onRefresh,
      tooltip: '刷新',
      icon: const Icon(Icons.refresh, size: 18, color: MoxiapTheme.inkFaint),
      splashRadius: 18,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, wide ? 40 : 22, hPad, 0),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                title,
                const Spacer(),
                SizedBox(width: 260, child: search),
                const SizedBox(width: 22),
                newButton,
                const SizedBox(width: 6),
                refresh,
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                title,
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: search),
                    const SizedBox(width: 12),
                    newButton,
                    refresh,
                  ],
                ),
              ],
            ),
    );
  }
}

/// 下划线式搜索框：去掉填充色与圆角，只留一条发丝线。
class _UnderlineSearch extends StatelessWidget {
  const _UnderlineSearch({required this.controller, required this.onChanged});

  final TextEditingController controller;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    const line = UnderlineInputBorder(borderSide: BorderSide(color: MoxiapTheme.paperLine));
    const focused = UnderlineInputBorder(borderSide: BorderSide(color: MoxiapTheme.cinnabar));
    return TextField(
      controller: controller,
      onChanged: onChanged,
      cursorColor: MoxiapTheme.cinnabar,
      cursorWidth: 1.2,
      style: const TextStyle(fontSize: 12.5, color: MoxiapTheme.ink, letterSpacing: .6),
      decoration: const InputDecoration(
        isDense: true,
        filled: false,
        hintText: '搜索书名、类型、简介',
        hintStyle: TextStyle(fontSize: 12.5, color: MoxiapTheme.inkFaint, letterSpacing: .6),
        prefixIcon: Icon(Icons.search, size: 16, color: MoxiapTheme.inkFaint),
        prefixIconConstraints: BoxConstraints(minWidth: 24, minHeight: 24),
        contentPadding: EdgeInsets.only(bottom: 9),
        border: line,
        enabledBorder: line,
        focusedBorder: focused,
      ),
    );
  }
}

// ------------------------------------------------------------------ 统计条
class _StatsStrip extends StatelessWidget {
  const _StatsStrip({required this.stats, required this.wide, required this.hPad});

  final WritingStats stats;
  final bool wide;
  final double hPad;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 34, hPad, 0),
      child: Row(
        children: [
          _StatTile(
            label: '今 日 码 字',
            value: stats.todayWords,
            unit: '字',
            wide: wide,
            accent: true,
            tooltip: '当天修改过的章节字数合计',
          ),
          const SizedBox(width: 12),
          _StatTile(
            label: '连 续 创 作',
            value: stats.streakDays,
            unit: '天',
            wide: wide,
            tooltip: '至今连续有写作记录的天数',
          ),
          const SizedBox(width: 12),
          _StatTile(
            label: '累 计 字 数',
            value: stats.totalWords,
            unit: '字',
            wide: wide,
            tooltip: '全部章节的正文字数合计',
          ),
        ],
      ),
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({
    required this.label,
    required this.value,
    required this.unit,
    required this.wide,
    this.accent = false,
    this.tooltip,
  });

  final String label;
  final int value;
  final String unit;
  final bool wide;
  final bool accent;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final tile = Container(
      padding: EdgeInsets.fromLTRB(wide ? 18 : 13, 14, wide ? 18 : 13, 15),
      decoration: BoxDecoration(
        color: accent ? const Color(0xFFFAEEDA) : MoxiapTheme.paperCard,
        border: Border.all(
          color: accent ? const Color(0xFFDCC7A8) : MoxiapTheme.paperLineSoft,
        ),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: MoxiapTheme.caption(
              size: wide ? 10.5 : 9,
              spacing: wide ? 3 : 1.6,
              color: MoxiapTheme.inkMuted,
            ),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 9),
          Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    _formatCount(value),
                    maxLines: 1,
                    style: MoxiapTheme.serif(
                      size: wide ? 24 : 20,
                      letterSpacing: .5,
                      color: accent ? MoxiapTheme.cinnabar : MoxiapTheme.ink,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 3),
              Padding(
                padding: const EdgeInsets.only(bottom: 3),
                child: Text(
                  unit,
                  style: const TextStyle(fontSize: 11, color: MoxiapTheme.inkMuted),
                ),
              ),
            ],
          ),
        ],
      ),
    );

    return Expanded(
      child: tooltip == null ? tile : Tooltip(message: tooltip!, child: tile),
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

// ------------------------------------------------------------------ 书籍条目
class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.book,
    required this.stat,
    required this.wide,
    required this.onTap,
    required this.onDelete,
  });

  final Book book;
  final BookStat? stat;
  final bool wide;
  final VoidCallback onTap;
  final VoidCallback onDelete;

  static const List<List<Color>> _spinePalette = [
    [Color(0xFFA83B29), Color(0xFF6E2418)], // 朱砂
    [Color(0xFF5A6B52), Color(0xFF35402F)], // 竹青
    [Color(0xFF3F5268), Color(0xFF243040)], // 墨蓝
    [Color(0xFF8A6A3B), Color(0xFF564021)], // 赭石
  ];

  List<Color> get _spineColors {
    final hash = book.id.codeUnits.fold<int>(0, (a, b) => a + b);
    return _spinePalette[hash % _spinePalette.length];
  }

  @override
  Widget build(BuildContext context) {
    final words = stat?.words ?? 0;
    final chapters = stat?.chapters ?? 0;
    final initial = book.title.isEmpty ? '墨' : book.title.substring(0, 1);
    final meta = [
      book.genre.isEmpty ? '未分类' : book.genre,
      book.author.isEmpty ? '佚名' : book.author,
      book.description.isEmpty ? '暂无简介' : book.description,
    ].join(' · ');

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
          padding: EdgeInsets.symmetric(horizontal: wide ? 20 : 14, vertical: wide ? 18 : 14),
          child: Row(
            children: [
              Container(
                width: wide ? 54 : 44,
                height: wide ? 74 : 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _spineColors,
                  ),
                  borderRadius: BorderRadius.circular(2),
                  boxShadow: const [
                    BoxShadow(color: Color(0x226E2418), offset: Offset(2, 2)),
                  ],
                ),
                child: Text(
                  initial,
                  style: MoxiapTheme.serif(
                    size: 23,
                    color: const Color(0xFFF5E8D2),
                    letterSpacing: 2,
                  ),
                ),
              ),
              const SizedBox(width: 22),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      book.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.serif(size: 19, letterSpacing: 1.6),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11.5, spacing: .8),
                    ),
                    if (book.tags.isNotEmpty) ...[
                      const SizedBox(height: 9),
                      Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: <Widget>[
                          ...book.tags.take(4).map(
                                (t) => Container(
                                  padding:
                                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    border: Border.all(color: MoxiapTheme.paperLine),
                                    borderRadius: BorderRadius.circular(2),
                                    color: MoxiapTheme.paperCardSoft,
                                  ),
                                  child: Text(
                                    t,
                                    style: const TextStyle(
                                      fontSize: 10.5,
                                      color: MoxiapTheme.inkMuted,
                                      letterSpacing: .4,
                                    ),
                                  ),
                                ),
                              ),
                          if (book.tags.length > 4)
                            Padding(
                              padding: const EdgeInsets.only(top: 3),
                              child: Text(
                                '+${book.tags.length - 4}',
                                style: const TextStyle(
                                  fontSize: 10.5,
                                  color: MoxiapTheme.inkFaint,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                    if (words > 0) ...[
                      const SizedBox(height: 13),
                      Container(
                        height: 2,
                        width: wide ? 300 : 160,
                        color: MoxiapTheme.paperLineSoft,
                        alignment: Alignment.centerLeft,
                        child: FractionallySizedBox(
                          widthFactor: (words / 100000).clamp(0.02, 1.0),
                          child: Container(color: _spineColors.first),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 16),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    '$words 字',
                    style: const TextStyle(fontSize: 13, color: MoxiapTheme.inkSoft),
                  ),
                  if (wide) ...[
                    const SizedBox(height: 6),
                    Text(
                      chapters == 0 ? '未开始' : '$chapters 章 · ${_statusText(book.status)}',
                      style: MoxiapTheme.caption(size: 11, spacing: .6, color: MoxiapTheme.inkFaint),
                    ),
                  ],
                ],
              ),
              if (wide) const SizedBox(width: 6),
              PopupMenuButton<String>(
                tooltip: '更多',
                splashRadius: 18,
                icon: const Icon(Icons.more_vert, size: 18, color: MoxiapTheme.inkFaint),
                onSelected: (v) {
                  if (v == 'delete') onDelete();
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'delete', child: Text('删除书籍')),
                ],
              ),
            ],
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

// ------------------------------------------------------------------ 空状态
class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({
    required this.hPad,
    required this.searching,
    required this.onNew,
    required this.onClear,
  });

  final double hPad;
  final bool searching;
  final VoidCallback onNew;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 38, hPad, 0),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 46),
        decoration: const BoxDecoration(
          border: Border(top: BorderSide(color: MoxiapTheme.paperLine, style: BorderStyle.solid)),
        ),
        child: Column(
          children: [
            Text(
              searching ? '未 寻 得 此 卷' : '架 上 尚 空 ， 落 笔 成 书',
              textAlign: TextAlign.center,
              style: MoxiapTheme.serif(
                size: 15,
                color: MoxiapTheme.inkFaint,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              searching ? '换个书名或类型再试' : '新建一本，或从大纲开始搭建世界',
              style: MoxiapTheme.caption(size: 11.5, color: MoxiapTheme.inkFaint),
            ),
            const SizedBox(height: 24),
            if (searching)
              TextButton(onPressed: onClear, child: const Text('清 空 搜 索'))
            else
              OutlinedButton(onPressed: onNew, child: const Text('＋ 新建书籍')),
          ],
        ),
      ),
    );
  }
}
