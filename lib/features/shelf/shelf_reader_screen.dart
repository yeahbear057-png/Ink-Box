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
import '../../providers/editor_prefs.dart' show EditorPaper;
import '../../providers/reader_prefs.dart';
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
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Uuid _uuid = const Uuid();

  String? _text;
  String? _error;
  bool _loading = true;

  String _userId = 'anonymous';
  DeconstructToc? _toc;
  int _chapter = 0;

  /// 当前章正文，按屏幕尺寸切成若干「页」左右翻。
  String _chapterText = '';
  int _pageIndex = 0;
  int _pageCount = 0;
  int _slideDirection = 1;

  /// 进入上一章时希望停在最后一页。
  bool _wantLastPage = false;

  List<ShelfBookmark> _bookmarks = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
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
        _chapterText = _chapterTextOf(toc, index, text);
        _pageIndex = 0;
        _wantLastPage = false;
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

  String _chapterTextOf(DeconstructToc toc, int index, String text) {
    if (toc.chapters.isEmpty) return text;
    final chapter = toc.chapters[index];
    return text.substring(chapter.start, chapter.end);
  }

  void _goToChapter(int index, {bool toLastPage = false}) {
    final toc = _toc;
    final text = _text;
    if (toc == null || text == null || toc.chapters.isEmpty) return;
    final target = index.clamp(0, toc.chapters.length - 1);
    if (target == _chapter) return;

    setState(() {
      _chapter = target;
      _chapterText = _chapterTextOf(toc, target, text);
      _pageIndex = 0;
      _wantLastPage = toLastPage;
      _slideDirection = 1;
    });
    _store.saveProgress(_userId, widget.book.id, target);
  }

  /// 翻一页；到本章末尾自动进入下一章的第一页。
  void _nextPage(int pageCount) {
    if (_pageIndex + 1 < pageCount) {
      setState(() {
        _slideDirection = 1;
        _pageIndex++;
      });
      return;
    }
    final toc = _toc;
    if (toc == null) return;
    if (_chapter + 1 < toc.chapters.length) {
      _goToChapter(_chapter + 1);
    } else {
      _snack('已经是最后一章了');
    }
  }

  /// 往回翻一页；在本章第一页时退回上一章最后一页。
  void _prevPage(int pageCount) {
    if (_pageIndex > 0) {
      setState(() {
        _slideDirection = -1;
        _pageIndex--;
      });
      return;
    }
    if (_chapter > 0) {
      _goToChapter(_chapter - 1, toLastPage: true);
    } else {
      _snack('已经是第一章了');
    }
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
        excerpt: _excerptOf(_chapterText),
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

  static String _excerptOf(String text) {
    for (final rawLine in text.split('\n')) {
      final line = rawLine.trim();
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

  Future<void> _openReaderSettings() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _ReaderSettingsSheet(),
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

    final readerPrefs = ref.watch(readerPrefsProvider);
    final paperBg = Color(readerPrefs.paper.background);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: paperBg,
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
        backgroundColor: paperBg,
        surfaceTintColor: Colors.transparent,
        toolbarHeight: 46,
        titleSpacing: 0,
        title: Text(
          widget.book.title,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: MoxiapTheme.serif(size: 14, letterSpacing: 1),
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
            tooltip: '阅读设置',
            icon: const Icon(Icons.tune, size: 19),
            onPressed: _openReaderSettings,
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
              if (value == 'prev') {
                if (_chapter > 0) _goToChapter(_chapter - 1, toLastPage: true);
              }
              if (value == 'next') {
                final t = _toc;
                if (t != null && _chapter + 1 < t.chapters.length) {
                  _goToChapter(_chapter + 1);
                }
              }
              if (value == 'bookmarks') _openBookmarks();
              if (value == 'deconstruct') _deconstruct();
            },
            itemBuilder: (_) => [
              PopupMenuItem(
                value: 'prev',
                enabled: _chapter > 0,
                child: const Text('上一章'),
              ),
              PopupMenuItem(
                value: 'next',
                enabled: _toc != null && _chapter + 1 < _toc!.chapters.length,
                child: const Text('下一章'),
              ),
              const PopupMenuDivider(),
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

    final prefs = ref.watch(readerPrefsProvider);
    final bg = Color(prefs.paper.background);
    final fg = Color(prefs.paper.foreground);

    Widget paged(BoxConstraints constraints) {
      final hPad = wide ? 44.0 : 22.0;
      final usableW = constraints.maxWidth - hPad * 2;
      final usableH = constraints.maxHeight - 62;
      final charsPerLine =
          (usableW / (prefs.fontSize * 1.02)).floor().clamp(8, 240);
      final lines =
          (usableH / (prefs.fontSize * prefs.lineHeight)).floor().clamp(3, 240);
      // 段落留白会吃掉一部分容量，按比例折减，避免文字被裁掉。
      final spacingFactor = 1 - (prefs.paragraphSpacing * 0.06).clamp(0.0, 0.35);
      final charsPerPage =
          (charsPerLine * lines * 0.9 * spacingFactor).floor().clamp(80, 100000);
      final pages = _paginate(_chapterText, charsPerPage);
      _pageCount = pages.length;

      if (pages.isEmpty) {
        return Center(
          child: Text(
            '这一章没有正文。',
            style: TextStyle(fontSize: 13, color: fg.withValues(alpha: .6)),
          ),
        );
      }
      if (_wantLastPage) {
        _pageIndex = pages.length - 1;
        _wantLastPage = false;
      }
      final index = _pageIndex.clamp(0, pages.length - 1);
      _pageIndex = index;

      return GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapUp: (details) {
          final x = details.localPosition.dx;
          final w = constraints.maxWidth;
          if (x < w * 0.3) {
            _prevPage(pages.length);
          } else if (x > w * 0.7) {
            _nextPage(pages.length);
          }
        },
        onHorizontalDragEnd: (details) {
          final v = details.primaryVelocity ?? 0;
          if (v < -120) {
            _nextPage(pages.length);
          } else if (v > 120) {
            _prevPage(pages.length);
          }
        },
        child: AnimatedSwitcher(
          duration: const Duration(milliseconds: 320),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            // 翻书效果：书页绕书脊方向的轴做 3D 旋转，带一点透视与阴影。
            final isForward = _slideDirection >= 0;
            return AnimatedBuilder(
              animation: animation,
              builder: (context, _) {
                final t = Curves.easeOut.transform(animation.value);
                final angle = (1 - t) * (isForward ? 1.15 : -1.15);
                return ClipRect(
                  child: Align(
                    alignment: isForward
                        ? Alignment.centerRight
                        : Alignment.centerLeft,
                    child: Transform(
                      alignment:
                          isForward ? Alignment.centerLeft : Alignment.centerRight,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0014)
                        ..rotateY(angle),
                      child: Stack(
                        fit: StackFit.passthrough,
                        children: [
                          child,
                          // 翻动时压一层很淡的阴影，模拟纸张的厚度。
                          Positioned.fill(
                            child: IgnorePointer(
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: isForward
                                        ? Alignment.centerLeft
                                        : Alignment.centerRight,
                                    end: isForward
                                        ? Alignment.centerRight
                                        : Alignment.centerLeft,
                                    colors: [
                                      Colors.black.withValues(
                                          alpha: (1 - t) * 0.16),
                                      Colors.transparent,
                                    ],
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            );
          },
          child: KeyedSubtree(
            key: ValueKey('$_chapter-$index-${pages.length}'),
            child: _ReaderPage(
              text: pages[index],
              chapterTitle: toc.chapters.isEmpty
                  ? widget.book.title
                  : toc.chapters[_chapter].title,
              chapterIndex: _chapter,
              totalChapters: toc.chapters.length,
              page: index + 1,
              pages: pages.length,
              fontSize: prefs.fontSize,
              lineHeight: prefs.lineHeight,
              paragraphGap: prefs.paragraphGap,
              maxLines: lines,
              hPad: hPad,
              background: bg,
              foreground: fg,
            ),
          ),
        ),
      );
    }

    final content = ColoredBox(
      color: bg,
      child: LayoutBuilder(builder: (_, constraints) => paged(constraints)),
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
            onSelect: (index) => _goToChapter(index),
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
List<String> _paginate(String text, int maxChars) {
  if (text.trim().isEmpty) return const [];
  return splitForReading(text, maxChars: maxChars);
}

// ------------------------------------------------------------------ 正文分页
class _ReaderPage extends StatelessWidget {
  const _ReaderPage({
    required this.text,
    required this.chapterTitle,
    required this.chapterIndex,
    required this.totalChapters,
    required this.page,
    required this.pages,
    required this.fontSize,
    required this.lineHeight,
    required this.paragraphGap,
    required this.maxLines,
    required this.hPad,
    required this.background,
    required this.foreground,
  });

  final String text;
  final String chapterTitle;
  final int chapterIndex;
  final int totalChapters;
  final int page;
  final int pages;
  final double fontSize;
  final double lineHeight;
  final double paragraphGap;
  final int maxLines;
  final double hPad;
  final Color background;
  final Color foreground;

  /// 按段落排版：段与段之间插入可配置的留白，行距仍由 lineHeight 控制。
  TextSpan _spans() {
    final lines = text.split('\n');
    final spans = <InlineSpan>[];
    for (var i = 0; i < lines.length; i++) {
      if (i > 0) {
        // 始终保留换行，避免间距设为 0 时段落粘连；
        // 间距作为「额外留白」叠加在换行之上。
        spans.add(const TextSpan(text: '\n'));
        if (paragraphGap > 0) {
          spans.add(WidgetSpan(
            alignment: PlaceholderAlignment.middle,
            child: SizedBox(height: paragraphGap, width: 0),
          ));
        }
      }
      spans.add(TextSpan(text: lines[i]));
    }
    return TextSpan(children: spans);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 6, hPad, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  chapterTitle,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 11.5,
                    letterSpacing: .6,
                    color: foreground.withValues(alpha: .5),
                  ),
                ),
              ),
              Text(
                '$page / $pages',
                style: TextStyle(
                  fontSize: 11,
                  color: foreground.withValues(alpha: .4),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Align(
              alignment: Alignment.topLeft,
              child: ClipRect(
                child: Text.rich(
                  _spans(),
                  maxLines: maxLines,
                  overflow: TextOverflow.clip,
                  style: TextStyle(
                    fontSize: fontSize,
                    height: lineHeight,
                    letterSpacing: .2,
                    color: foreground,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 阅读设置
class _ReaderSettingsSheet extends ConsumerWidget {
  const _ReaderSettingsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(readerPrefsProvider);
    final controller = ref.read(readerPrefsProvider.notifier);
    final bg = Color(prefs.paper.background);
    final fg = Color(prefs.paper.foreground);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.only(
          left: 20,
          right: 20,
          top: 18,
          bottom: MediaQuery.of(context).viewInsets.bottom + 20,
        ),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Text('阅读设置',
                      style: MoxiapTheme.serif(size: 17, letterSpacing: 2)),
                  const Spacer(),
                  TextButton(
                    onPressed: () => controller.update(const ReaderPrefs()),
                    child: const Text('恢复默认'),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: bg,
                  border: Border.all(color: MoxiapTheme.paperLine),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  '夜色像一层薄墨，慢慢浸过窗纸。\n他翻过一页，故事继续。',
                  style: TextStyle(
                    fontSize: prefs.fontSize,
                    height: prefs.lineHeight,
                    color: fg,
                    letterSpacing: .2,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(
                    '字号',
                    style: MoxiapTheme.caption(
                      size: 11.5,
                      spacing: .6,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  Text('${prefs.fontSize.toStringAsFixed(0)}',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: prefs.fontSize,
                min: ReaderPrefs.minFontSize,
                max: ReaderPrefs.maxFontSize,
                divisions: 15,
                label: prefs.fontSize.toStringAsFixed(0),
                onChanged: (v) =>
                    controller.update(prefs.copyWith(fontSize: v)),
              ),
              Row(
                children: [
                  Text(
                    '段落间距',
                    style: MoxiapTheme.caption(
                      size: 11.5,
                      spacing: .6,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  Text('${prefs.paragraphGap.toStringAsFixed(0)} px',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: prefs.paragraphSpacing,
                min: 0,
                max: ReaderPrefs.maxParagraphSpacing,
                divisions: 20,
                label: prefs.paragraphGap.toStringAsFixed(0),
                onChanged: (v) =>
                    controller.update(prefs.copyWith(paragraphSpacing: v)),
              ),
              const SizedBox(height: 6),
              Text(
                '背景',
                style: MoxiapTheme.caption(
                  size: 11.5,
                  spacing: .6,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final paper in EditorPaper.values)
                    InkWell(
                      onTap: () =>
                          controller.update(prefs.copyWith(paper: paper)),
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Color(paper.background),
                          border: Border.all(
                            color: prefs.paper == paper
                                ? MoxiapTheme.cinnabar
                                : MoxiapTheme.paperLine,
                            width: prefs.paper == paper ? 1.4 : 1,
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (prefs.paper == paper) ...[
                              Icon(Icons.check,
                                  size: 13, color: Color(paper.foreground)),
                              const SizedBox(width: 4),
                            ],
                            Text(
                              paper.label,
                              style: TextStyle(
                                fontSize: 12,
                                color: Color(paper.foreground),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 10),
            ],
          ),
        ),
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
