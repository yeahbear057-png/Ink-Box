import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../data/models/deconstruction_source.dart';
import '../../domain/deconstruct/deconstruction_toc.dart';
import '../../domain/shelf/reader_text.dart';
import '../../domain/shelf/shelf_bookmark.dart';
import '../../domain/shelf/shelf_models.dart';
import '../../providers/app_providers.dart';
import '../../providers/shelf_provider.dart';
import '../../services/shelf_reader_store.dart';
import '../deconstruct/deconstruction_screen.dart';

DeconstructToc _detectTocSync(String text) => const TocDetector().detect(text);

/// 书架阅读器：按目录分章，只渲染当前章，支持书签与阅读进度。
///
/// 之前是「一次把整本书塞进一个 Text」，854 万字的导入书一打开就把
/// Windows 主线程卡死。现在正文按章切分、章内再按段落分块，
/// 由 ListView.builder 按需渲染，目录识别放到后台 isolate。
class ShelfReaderScreen extends ConsumerStatefulWidget {
  const ShelfReaderScreen({super.key, required this.book, this.initialText});

  final ShelfBook book;

  /// 测试或已拿到正文时直接传入，省一次文件读取。
  final String? initialText;

  @override
  ConsumerState<ShelfReaderScreen> createState() => _ShelfReaderScreenState();
}

class _ShelfReaderScreenState extends ConsumerState<ShelfReaderScreen> {
  final ShelfReaderStore _store = ShelfReaderStore();
  final ScrollController _contentScroll = ScrollController();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Uuid _uuid = const Uuid();

  String? _text;
  String? _error;
  bool _loading = true;

  String _userId = 'anonymous';
  DeconstructToc? _toc;
  int _chapter = 0;
  List<String> _segments = const [];
  List<ShelfBookmark> _bookmarks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _contentScroll.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final text = widget.initialText ??
          await ref.read(shelfProvider.notifier).readText(widget.book);
      if (!mounted) return;
      if (text == null || text.trim().isEmpty) {
        setState(() {
          _loading = false;
          _error = '这本书的正文没有保存下来（可能导入时写入失败），可以重新导入。';
        });
        return;
      }
      setState(() {
        _text = text;
        _loading = false;
      });

      final toc = await _detectToc(text);
      try {
        final user = await ref.read(currentUserProvider.future);
        _userId = user?.id ?? 'anonymous';
      } catch (_) {
        _userId = 'anonymous';
      }
      final progress = await _store.loadProgress(_userId, widget.book.id);
      final bookmarks = await _store.loadBookmarks(_userId, widget.book.id);
      if (!mounted) return;

      final last = toc.chapters.isEmpty ? 0 : toc.chapters.length - 1;
      final index = (progress ?? 0).clamp(0, last);
      setState(() {
        _toc = toc;
        _bookmarks = bookmarks;
        _chapter = index;
        _segments = _segmentsOf(toc, index, text);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '打开这本书失败：$e';
      });
    }
  }

  /// 大文本放到 isolate 里识别，避免大文件把界面顶住。
  Future<DeconstructToc> _detectToc(String text) async {
    if (text.length <= 200000) {
      return _detectTocSync(text);
    }
    try {
      return await compute(_detectTocSync, text);
    } catch (_) {
      return _detectTocSync(text);
    }
  }

  List<String> _segmentsOf(DeconstructToc toc, int index, String text) {
    if (toc.chapters.isEmpty) return splitForReading(text);
    final chapter = toc.chapters[index];
    return splitForReading(text.substring(chapter.start, chapter.end));
  }

  void _goToChapter(int index) {
    final toc = _toc;
    final text = _text;
    if (toc == null || text == null || toc.chapters.isEmpty) return;
    final target = index.clamp(0, toc.chapters.length - 1);
    if (target == _chapter && _segments.isNotEmpty) return;

    setState(() {
      _chapter = target;
      _segments = _segmentsOf(toc, target, text);
    });
    if (_contentScroll.hasClients) _contentScroll.jumpTo(0);
    _store.saveProgress(_userId, widget.book.id, target);
  }

  ShelfBookmark? get _bookmarkOfChapter {
    for (final bookmark in _bookmarks) {
      if (bookmark.chapterIndex == _chapter) return bookmark;
    }
    return null;
  }

  Future<void> _toggleBookmark() async {
    final toc = _toc;
    if (toc == null || toc.chapters.isEmpty) return;
    final chapter = toc.chapters[_chapter];
    final existing = _bookmarkOfChapter;

    final next = [..._bookmarks];
    if (existing != null) {
      next.removeWhere((b) => b.chapterIndex == _chapter);
    } else {
      next.add(ShelfBookmark(
        id: _uuid.v4(),
        bookId: widget.book.id,
        chapterIndex: _chapter,
        chapterTitle: chapter.title,
        excerpt: _excerptOf(_segments),
        createdAt: DateTime.now().millisecondsSinceEpoch,
      ));
    }
    await _store.saveBookmarks(_userId, widget.book.id, next);
    if (!mounted) return;
    setState(() => _bookmarks = next);
    _snack(existing != null ? '已移除本章书签' : '已加书签：${chapter.title}');
  }

  Future<void> _removeBookmark(ShelfBookmark bookmark) async {
    final next = _bookmarks.where((b) => b.id != bookmark.id).toList();
    await _store.saveBookmarks(_userId, widget.book.id, next);
    if (!mounted) return;
    setState(() => _bookmarks = next);
    _snack('已删除书签');
  }

  static String _excerptOf(List<String> segments) {
    for (final segment in segments) {
      final line = segment.trim().split('\n').first.trim();
      if (line.isEmpty) continue;
      return line.length <= 42 ? line : '${line.substring(0, 42)}…';
    }
    return '';
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  Future<void> _openBookmarks() async {
    final toc = _toc;
    if (toc == null) return;
    await showDialog<void>(
      context: context,
      builder: (ctx) => _BookmarkSheet(
        bookmarks: _bookmarks,
        chapters: toc.chapters,
        onOpen: (bookmark) {
          Navigator.pop(ctx);
          _goToChapter(bookmark.chapterIndex);
        },
        onDelete: (bookmark) async {
          await _removeBookmark(bookmark);
          if (ctx.mounted) Navigator.pop(ctx);
          if (mounted) _openBookmarks();
        },
      ),
    );
  }

  Future<void> _deconstruct() async {
    final text = _text;
    if (text == null) return;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeconstructionScreen(
          initialSource: ExtractedText(
            text: text,
            sourceName: widget.book.title,
            format: 'TXT',
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 900;
    final toc = _toc;
    final chapterTitle = toc != null && toc.chapters.isNotEmpty
        ? toc.chapters[_chapter].title
        : '';

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: MoxiapTheme.paper,
      drawer: wide
          ? null
          : Drawer(
              width: 300,
              backgroundColor: MoxiapTheme.paperRail,
              child: SafeArea(
                child: toc == null
                    ? const Center(
                        child: CircularProgressIndicator(strokeWidth: 1.6))
                    : _TocPanel(
                        bookTitle: widget.book.title,
                        chapters: toc.chapters,
                        current: _chapter,
                        bookmarks: _bookmarks,
                        onSelect: (index) {
                          Navigator.pop(context);
                          _goToChapter(index);
                        },
                      ),
              ),
            ),
      appBar: AppBar(
        backgroundColor: MoxiapTheme.paper,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 64,
        titleSpacing: 0,
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              widget.book.title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoxiapTheme.serif(size: 16, letterSpacing: 1.2),
            ),
            const SizedBox(height: 2),
            Text(
              chapterTitle.isEmpty ? widget.book.platformName : chapterTitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: MoxiapTheme.caption(
                size: 11,
                spacing: .2,
                color: MoxiapTheme.inkMuted,
              ),
            ),
          ],
        ),
        actions: [
          if (!wide)
            IconButton(
              tooltip: '目录',
              icon: const Icon(Icons.list_alt, size: 19),
              onPressed: _toc == null
                  ? null
                  : () => _scaffoldKey.currentState?.openDrawer(),
            ),
          IconButton(
            tooltip: _bookmarkOfChapter == null ? '加书签' : '移除本章书签',
            icon: Icon(
              _bookmarkOfChapter == null
                  ? Icons.bookmark_add_outlined
                  : Icons.bookmark_added,
              size: 19,
              color: _bookmarkOfChapter == null
                  ? MoxiapTheme.inkMuted
                  : MoxiapTheme.cinnabar,
            ),
            onPressed: _toc == null ? null : _toggleBookmark,
          ),
          PopupMenuButton<String>(
            tooltip: '更多',
            icon: const Icon(Icons.more_horiz, size: 19),
            onSelected: (value) {
              if (value == 'bookmarks') _openBookmarks();
              if (value == 'deconstruct') _deconstruct();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'bookmarks',
                child: Text('书签（${_bookmarks.length}）'),
              ),
              const PopupMenuItem(value: 'deconstruct', child: Text('拆解此书')),
            ],
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _body(wide),
    );
  }

  Widget _body(bool wide) {
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 1.8),
            ),
            const SizedBox(height: 14),
            Text(
              '正在打开《${widget.book.title}》…',
              style: MoxiapTheme.caption(size: 12, spacing: .4),
            ),
          ],
        ),
      );
    }
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.menu_book_outlined,
                  size: 30, color: MoxiapTheme.inkFaint),
              const SizedBox(height: 12),
              Text(
                _error!,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.maybePop(context),
                child: const Text('返回书架'),
              ),
            ],
          ),
        ),
      );
    }

    final toc = _toc;
    if (toc == null) {
      return const Center(child: CircularProgressIndicator(strokeWidth: 1.6));
    }

    final content = _ContentPane(
      segments: _segments,
      controller: _contentScroll,
      chapterTitle: toc.chapters.isEmpty ? '' : toc.chapters[_chapter].title,
      index: _chapter,
      total: toc.chapters.length,
      onPrev: _chapter > 0 ? () => _goToChapter(_chapter - 1) : null,
      onNext: _chapter + 1 < toc.chapters.length
          ? () => _goToChapter(_chapter + 1)
          : null,
    );

    if (!wide) return content;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          width: 300,
          child: _TocPanel(
            bookTitle: widget.book.title,
            chapters: toc.chapters,
            current: _chapter,
            bookmarks: _bookmarks,
            onSelect: _goToChapter,
          ),
        ),
        const VerticalDivider(
            width: 1, thickness: 1, color: MoxiapTheme.paperLine),
        Expanded(child: content),
      ],
    );
  }
}

// ------------------------------------------------------------------ 目录
class _TocPanel extends StatelessWidget {
  const _TocPanel({
    required this.bookTitle,
    required this.chapters,
    required this.current,
    required this.bookmarks,
    required this.onSelect,
  });

  final String bookTitle;
  final List<TocChapter> chapters;
  final int current;
  final List<ShelfBookmark> bookmarks;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final marked = {for (final b in bookmarks) b.chapterIndex};
    return Container(
      color: MoxiapTheme.paperRail,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Text('目录',
                    style: MoxiapTheme.serif(size: 14, letterSpacing: 2)),
                const SizedBox(width: 8),
                Text(
                  '${chapters.length} 章',
                  style: MoxiapTheme.caption(size: 10.5, spacing: .2),
                ),
                const Spacer(),
                if (marked.isNotEmpty)
                  Text(
                    '书签 ${marked.length}',
                    style: MoxiapTheme.caption(
                      size: 10.5,
                      spacing: .2,
                      color: MoxiapTheme.cinnabar,
                    ),
                  ),
              ],
            ),
          ),
          const Divider(height: 1, color: MoxiapTheme.paperLine),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(vertical: 6),
              itemCount: chapters.length,
              itemBuilder: (context, index) {
                final chapter = chapters[index];
                final selected = index == current;
                return InkWell(
                  onTap: () => onSelect(index),
                  child: Container(
                    color: selected
                        ? MoxiapTheme.cinnabarTint.withValues(alpha: .55)
                        : Colors.transparent,
                    padding: const EdgeInsets.fromLTRB(14, 8, 10, 8),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            chapter.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12,
                              height: 1.5,
                              color: selected
                                  ? MoxiapTheme.cinnabarDeep
                                  : MoxiapTheme.inkSoft,
                              fontWeight:
                                  selected ? FontWeight.w600 : FontWeight.w400,
                            ),
                          ),
                        ),
                        if (marked.contains(index))
                          const Padding(
                            padding: EdgeInsets.only(left: 4),
                            child: Icon(
                              Icons.bookmark,
                              size: 12,
                              color: MoxiapTheme.cinnabar,
                            ),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 正文
class _ContentPane extends StatelessWidget {
  const _ContentPane({
    required this.segments,
    required this.controller,
    required this.chapterTitle,
    required this.index,
    required this.total,
    required this.onPrev,
    required this.onNext,
  });

  final List<String> segments;
  final ScrollController controller;
  final String chapterTitle;
  final int index;
  final int total;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;

  @override
  Widget build(BuildContext context) {
    if (segments.isEmpty) {
      return Center(
        child: Text(
          '这一章没有正文。',
          style: MoxiapTheme.caption(size: 12, spacing: .4),
        ),
      );
    }

    return SelectionArea(
      child: ListView.builder(
        controller: controller,
        padding: const EdgeInsets.fromLTRB(28, 22, 28, 40),
        itemCount: segments.length + 1,
        itemBuilder: (context, i) {
          if (i == segments.length) {
            return Column(
              children: [
                const SizedBox(height: 26),
                const Divider(color: MoxiapTheme.paperLine),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextButton.icon(
                        onPressed: onPrev,
                        icon: const Icon(Icons.chevron_left, size: 18),
                        label: const Text('上一章'),
                      ),
                    ),
                    Text(
                      '${index + 1} / $total',
                      style: MoxiapTheme.caption(size: 11, spacing: .2),
                    ),
                    Expanded(
                      child: TextButton(
                        onPressed: onNext,
                        child: const Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text('下一章'),
                            Icon(Icons.chevron_right, size: 18),
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ],
            );
          }
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Text(
              segments[i],
              style: const TextStyle(
                fontSize: 15,
                height: 2.0,
                letterSpacing: .2,
                color: MoxiapTheme.inkSoft,
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ 书签列表
class _BookmarkSheet extends StatelessWidget {
  const _BookmarkSheet({
    required this.bookmarks,
    required this.chapters,
    required this.onOpen,
    required this.onDelete,
  });

  final List<ShelfBookmark> bookmarks;
  final List<TocChapter> chapters;
  final ValueChanged<ShelfBookmark> onOpen;
  final ValueChanged<ShelfBookmark> onDelete;

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return AlertDialog(
      title: const Text('书签'),
      content: SizedBox(
        width: width < 600 ? width * .86 : 460,
        child: bookmarks.isEmpty
            ? const Padding(
                padding: EdgeInsets.symmetric(vertical: 20),
                child: Text(
                  '还没有书签。读到想记住的地方，点右上角的书签图标即可。',
                  style: TextStyle(fontSize: 12.5, height: 1.7),
                ),
              )
            : ConstrainedBox(
                constraints: const BoxConstraints(maxHeight: 360),
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: bookmarks.length,
                  separatorBuilder: (_, __) => const Divider(
                    height: 1,
                    color: MoxiapTheme.paperLineSoft,
                  ),
                  itemBuilder: (context, i) {
                    final bookmark = bookmarks[i];
                    return ListTile(
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        bookmark.chapterTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 13),
                      ),
                      subtitle: Text(
                        [
                          if (bookmark.excerpt.isNotEmpty) bookmark.excerpt,
                          formatBookmarkTime(bookmark.createdAt),
                        ].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 11),
                      ),
                      trailing: IconButton(
                        tooltip: '删除书签',
                        icon: const Icon(Icons.delete_outline, size: 17),
                        onPressed: () => onDelete(bookmark),
                      ),
                      onTap: () => onOpen(bookmark),
                    );
                  },
                ),
              ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}
