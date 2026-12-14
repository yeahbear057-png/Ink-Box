import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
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

/// 一页里的排版单元：text 是一段（或长段被切开的一截），
/// newParagraph 表示它是新段落的开头，需要额外留白。
class _PageUnit {
  const _PageUnit(this.text, this.newParagraph);
  final String text;
  final bool newParagraph;
}

class _ShelfReaderScreenState extends ConsumerState<ShelfReaderScreen>
    with TickerProviderStateMixin {
  final ShelfReaderStore _store = ShelfReaderStore();
  final GlobalKey<ScaffoldState> _scaffoldKey = GlobalKey<ScaffoldState>();
  final Uuid _uuid = const Uuid();

  String? _text;
  String? _error;
  bool _loading = true;

  String _userId = 'anonymous';
  DeconstructToc? _toc;
  int _chapter = 0;

  String _chapterText = '';
  List<String> _paragraphs = const [];

  /// 按真实排版测量的分页结果：每页是一组段落，避免估算导致丢字。
  List<List<_PageUnit>> _pages = const [];
  String _pageKey = '';
  int _pageIndex = 0;

  List<ShelfBookmark> _bookmarks = const [];

  /// 桌面端目录默认收起，由按钮唤出。
  bool _showToc = false;

  /// 顶部/底部工具栏是否显示，点正文中间切换。
  bool _chrome = true;

  late final AnimationController _flip;
  int? _pendingPage;
  int? _pendingChapter;
  bool _pendingToLast = false;
  int _flipDir = 1;

  bool _autoReading = false;
  final ScrollController _autoScroll = ScrollController();
  late final Ticker _autoTicker;
  Duration _autoLast = Duration.zero;

  @override
  void initState() {
    super.initState();
    _flip = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 300),
    );
    _autoTicker = createTicker(_onAutoTick);
    _load();
  }

  @override
  void dispose() {
    _autoTicker.dispose();
    _autoScroll.dispose();
    _flip.dispose();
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
        _paragraphs = _paragraphsOf(_chapterText,
            dropFirstIf:
                toc.chapters.isEmpty ? null : toc.chapters[index].title);
        _pageKey = '';
        _pageIndex = 0;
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

  /// 只处理换行与行尾空白，保留段首的全角缩进。
  /// [dropFirstIf] 用于去掉与章标题重复的首行（标题已在页眉显示）。
  List<String> _paragraphsOf(String text, {String? dropFirstIf}) {
    final list = text
        .split(RegExp(r'\n+'))
        .map((e) => e.replaceAll('\r', '').trimRight())
        .where((e) => e.trim().isNotEmpty)
        .toList();
    if (list.isNotEmpty &&
        dropFirstIf != null &&
        list.first.trim() == dropFirstIf.trim()) {
      list.removeAt(0);
    }
    return list;
  }

  void _goToChapter(int index,
      {bool toLastPage = false, bool autoScrollStart = false}) {
    final toc = _toc;
    final text = _text;
    if (toc == null || text == null || toc.chapters.isEmpty) return;
    final target = index.clamp(0, toc.chapters.length - 1);

    setState(() {
      _chapter = target;
      _chapterText = _chapterTextOf(toc, target, text);
      _paragraphs = _paragraphsOf(_chapterText,
          dropFirstIf:
              toc.chapters.isEmpty ? null : toc.chapters[target].title);
      _pageKey = '';
      _pageIndex = 0;
      _pendingToLast = toLastPage;
    });
    _store.saveProgress(_userId, widget.book.id, target);

    if (autoScrollStart) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && _autoScroll.hasClients) _autoScroll.jumpTo(0);
      });
    }
  }

  // ---------------------------------------------------------------- 分页
  /// 把一段测高；若超过一页高度，按字符二分切成多截，保证每截都放得下。
  List<(String, double)> _fitParagraph(
      String paragraph, TextStyle style, double width, double height) {
    final out = <(String, double)>[];
    var rest = paragraph;
    while (rest.isNotEmpty) {
      final painter = TextPainter(
        text: TextSpan(text: rest, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      if (painter.height <= height) {
        out.add((rest, painter.height));
        break;
      }
      var lo = 1;
      var hi = rest.length;
      var best = 1;
      while (lo <= hi) {
        final mid = (lo + hi) ~/ 2;
        final probe = TextPainter(
          text: TextSpan(text: rest.substring(0, mid), style: style),
          textDirection: TextDirection.ltr,
        )..layout(maxWidth: width);
        if (probe.height <= height) {
          best = mid;
          lo = mid + 1;
        } else {
          hi = mid - 1;
        }
      }
      var cut = best;
      // 尽量不要把一句话拦腰截断：回退到最近的句末标点。
      final window = rest.substring(0, cut);
      final idx = window.lastIndexOf(RegExp(r'[。！？…”\n]'));
      if (idx > cut * 0.6) cut = idx + 1;
      final piece = rest.substring(0, cut);
      final piecePainter = TextPainter(
        text: TextSpan(text: piece, style: style),
        textDirection: TextDirection.ltr,
      )..layout(maxWidth: width);
      out.add((piece, piecePainter.height));
      rest = rest.substring(cut);
    }
    return out;
  }

  List<List<_PageUnit>> _layoutPages(List<String> paragraphs, double width,
      double height, double fontSize, double lineHeight, double gap) {
    if (paragraphs.isEmpty) return const [];
    final style = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      letterSpacing: .2,
    );
    final pages = <List<_PageUnit>>[];
    var current = <_PageUnit>[];
    var used = 0.0;

    void flush() {
      if (current.isNotEmpty) {
        pages.add(current);
        current = <_PageUnit>[];
        used = 0;
      }
    }

    for (final paragraph in paragraphs) {
      final pieces = _fitParagraph(paragraph, style, width, height);
      for (var i = 0; i < pieces.length; i++) {
        final unit = _PageUnit(pieces[i].$1, i == 0);
        final needed =
            (current.isEmpty ? 0.0 : (unit.newParagraph ? gap : 0.0)) +
                pieces[i].$2;
        if (current.isNotEmpty && used + needed > height) {
          flush();
        }
        current.add(unit);
        used += (current.length == 1 ? 0.0 : (unit.newParagraph ? gap : 0.0)) +
            pieces[i].$2;
      }
    }
    flush();
    return pages;
  }

  /// 为跨章翻页渲染「将要出现的那一页」：预排版相邻章节。
  List<List<_PageUnit>> _previewChapter(
      int chapterIndex, double width, double height, ReaderPrefs prefs) {
    final toc = _toc;
    final text = _text;
    if (toc == null || text == null || toc.chapters.isEmpty) return const [];
    final target = chapterIndex.clamp(0, toc.chapters.length - 1);
    final chapterText = _chapterTextOf(toc, target, text);
    final paragraphs =
        _paragraphsOf(chapterText, dropFirstIf: toc.chapters[target].title);
    return _layoutPages(paragraphs, width, height, prefs.fontSize,
        prefs.lineHeight, prefs.paragraphGap);
  }

  void _ensurePages(double width, double height, ReaderPrefs prefs) {
    final key = '$_chapter|${width.round()}|${height.round()}|'
        '${prefs.fontSize}|${prefs.lineHeight}|${prefs.paragraphSpacing}';
    if (key == _pageKey && _pages.isNotEmpty) return;
    final pages = _layoutPages(
      _paragraphs,
      width,
      height,
      prefs.fontSize,
      prefs.lineHeight,
      prefs.paragraphGap,
    );
    _pages = pages.isEmpty ? const [<_PageUnit>[]] : pages;
    _pageKey = key;
    if (_pendingToLast) {
      _pageIndex = _pages.length - 1;
      _pendingToLast = false;
    }
    _pageIndex = _pageIndex.clamp(0, _pages.length - 1);
  }

  // ---------------------------------------------------------------- 翻页
  /// 准备目标页（不启动动画）。成功返回 true。
  bool _prepareTurn(int direction) {
    final total = _toc?.chapters.length ?? 0;
    if (direction > 0) {
      if (_pageIndex + 1 < _pages.length) {
        _pendingPage = _pageIndex + 1;
      } else if (_chapter + 1 < total) {
        _pendingChapter = _chapter + 1;
        _pendingToLast = false;
      } else {
        _snack('已经是最后一章了');
        return false;
      }
    } else {
      if (_pageIndex > 0) {
        _pendingPage = _pageIndex - 1;
      } else if (_chapter > 0) {
        _pendingChapter = _chapter - 1;
        _pendingToLast = true;
      } else {
        _snack('已经是第一章了');
        return false;
      }
    }
    _flipDir = direction;
    return true;
  }

  void _turn(int direction) {
    if (_flip.isAnimating) return;
    if (_autoReading) _stopAutoScroll(silent: true);
    final mode = ref.read(readerPrefsProvider).turnMode;

    // 无动画模式直接切页，不走动画控制器。
    if (mode == ReaderTurnMode.none) {
      if (_prepareTurn(direction)) {
        final page = _pendingPage;
        final chapter = _pendingChapter;
        final toLast = _pendingToLast;
        _pendingPage = null;
        _pendingChapter = null;
        if (chapter != null) {
          _goToChapter(chapter, toLastPage: toLast);
        } else if (page != null) {
          setState(() => _pageIndex = page);
        }
      }
      return;
    }

    if (!_prepareTurn(direction)) return;
    setState(() {});
    _flip.duration = const Duration(milliseconds: 300);
    _flip.forward(from: 0).whenComplete(() {
      if (!mounted) return;
      if (_flip.value >= 0.999) _commitFlip();
    });
  }

  // ------------------------------------------------------- 仿真卷页的拖拽
  void _curlDragStart() {
    if (_autoReading) _stopAutoScroll(silent: true);
    if (ref.read(readerPrefsProvider).turnMode != ReaderTurnMode.curl) return;
    if (_flip.isAnimating) return;
  }

  void _curlDragUpdate(double dx, double width, int direction) {
    if (ref.read(readerPrefsProvider).turnMode != ReaderTurnMode.curl) return;
    if (_flip.isAnimating) return;
    if (_pendingPage == null && _pendingChapter == null) {
      if (!_prepareTurn(direction)) return;
      setState(() {});
      _flip.value = 0;
    }
    final delta = (dx / width) * (direction > 0 ? -1 : 1);
    _flip.value = (_flip.value + delta).clamp(0.0, 0.99);
  }

  void _curlDragEnd() {
    if (ref.read(readerPrefsProvider).turnMode != ReaderTurnMode.curl) return;
    if (_flip.isAnimating) return;
    if (_pendingPage == null && _pendingChapter == null) return;
    if (_flip.value >= 0.35) {
      _flip
          .animateTo(1, duration: const Duration(milliseconds: 220))
          .whenComplete(() {
        if (mounted && _flip.value >= 0.999) _commitFlip();
      });
    } else {
      _flip
          .animateTo(0, duration: const Duration(milliseconds: 180))
          .whenComplete(() {
        if (!mounted) return;
        setState(() {
          _pendingPage = null;
          _pendingChapter = null;
        });
      });
    }
  }

  void _commitFlip() {
    final page = _pendingPage;
    final chapter = _pendingChapter;
    _pendingPage = null;
    _pendingChapter = null;
    _flip.reset();

    if (chapter != null) {
      _goToChapter(chapter, toLastPage: _pendingToLast);
    } else if (page != null && mounted) {
      setState(() => _pageIndex = page);
    }
  }

  // ------------------------------------------------------------ 自动阅读
  /// 自动滚屏：按“每秒多少行”推进，一行一行往上走。
  void _onAutoTick(Duration elapsed) {
    if (!_autoReading || !mounted) return;
    final dt = (elapsed - _autoLast).inMicroseconds / 1e6;
    _autoLast = elapsed;
    if (dt <= 0 || dt > 1) return;
    if (!_autoScroll.hasClients) return;

    final prefs = ref.read(readerPrefsProvider);
    final lineHeightPx = prefs.fontSize * prefs.lineHeight;
    final pxPerSecond = lineHeightPx * prefs.autoSpeed;
    final position = _autoScroll.position;
    final next = position.pixels + pxPerSecond * dt;

    if (next >= position.maxScrollExtent - 0.5) {
      final chapters = _toc?.chapters.length ?? 0;
      if (_chapter + 1 < chapters) {
        _goToChapter(_chapter + 1, autoScrollStart: true);
      } else {
        _stopAutoScroll();
        _snack('已经是全书最后一页了');
      }
      return;
    }
    _autoScroll.jumpTo(next.clamp(0.0, position.maxScrollExtent));
  }

  void _startAutoScroll() {
    if (_paragraphs.isEmpty) {
      _snack('这一章没有正文');
      return;
    }
    final prefs = ref.read(readerPrefsProvider);
    setState(() => _autoReading = true);
    _autoLast = Duration.zero;

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (_autoScroll.hasClients && _pages.isNotEmpty) {
        final max = _autoScroll.position.maxScrollExtent;
        if (max > 0) {
          // 从当前页附近接着往下滚。
          final fraction = (_pageIndex / _pages.length).clamp(0.0, 1.0);
          _autoScroll.jumpTo((max * fraction).clamp(0.0, max));
        }
      }
      if (!_autoTicker.isTicking) _autoTicker.start();
    });

    _snack(
        '自动滚屏已开启：每秒 ${prefs.autoSpeed.toStringAsFixed(1)} 行，点屏幕暂停');
  }

  void _stopAutoScroll({bool silent = false}) {
    _autoTicker.stop();
    if (!_autoReading) return;

    // 退出滚屏时把页码同步到当前位置，接着手动翻页不会跳回去。
    if (_autoScroll.hasClients && _pages.isNotEmpty) {
      final max = _autoScroll.position.maxScrollExtent;
      if (max > 0) {
        final fraction = (_autoScroll.offset / max).clamp(0.0, 1.0);
        _pageIndex = ((_pages.length - 1) * fraction).round();
      }
    }
    if (!mounted) {
      _autoReading = false;
      return;
    }
    setState(() => _autoReading = false);
    if (!silent) _snack('已暂停自动滚屏');
  }

  void _toggleAutoRead() {
    if (_autoReading) {
      _stopAutoScroll();
    } else {
      _startAutoScroll();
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
    final prefs = ref.watch(readerPrefsProvider);
    final bg = Color(prefs.paper.background);
    final fg = Color(prefs.paper.foreground);

    return Scaffold(
      key: _scaffoldKey,
      backgroundColor: bg,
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
      appBar: !_chrome
          ? null
          : AppBar(
              backgroundColor: bg,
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
                if (wide)
                  IconButton(
                    tooltip: _showToc ? '隐藏目录' : '显示目录',
                    icon: Icon(
                      _showToc ? Icons.menu_open : Icons.menu_book_outlined,
                      size: 19,
                    ),
                    onPressed: () => setState(() => _showToc = !_showToc),
                  ),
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
                    if (value == 'prev') {
                      if (_chapter > 0) {
                        _goToChapter(_chapter - 1, toLastPage: true);
                      }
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
                      enabled:
                          _toc != null && _chapter + 1 < _toc!.chapters.length,
                      child: const Text('下一章'),
                    ),
                    const PopupMenuDivider(),
                    PopupMenuItem(
                      value: 'bookmarks',
                      child: Text('书签（${_bookmarks.length}）'),
                    ),
                    const PopupMenuItem(
                        value: 'deconstruct', child: Text('拆解此书')),
                  ],
                ),
                const SizedBox(width: 4),
              ],
            ),
      body: SafeArea(top: !_chrome, child: _body(wide, prefs, bg, fg)),
      bottomNavigationBar: !_chrome
          ? null
          : _ReaderBottomBar(
              background: bg,
              foreground: fg,
              autoReading: _autoReading,
              onToc: wide
                  ? () => setState(() => _showToc = !_showToc)
                  : () => _scaffoldKey.currentState?.openDrawer(),
              onToggleAuto: _toggleAutoRead,
              onSettings: _openReaderSettings,
            ),
    );
  }

  Widget _body(bool wide, ReaderPrefs prefs, Color bg, Color fg) {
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

    if (_autoReading) {
      final scrolling = _autoScrollView(wide, prefs, bg, fg, toc);
      if (!wide || !_showToc) return scrolling;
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
          Expanded(child: scrolling),
        ],
      );
    }

    final content = ColoredBox(
      color: bg,
      child: LayoutBuilder(
        builder: (_, constraints) {
          final hPad = wide ? 56.0 : 24.0;
          final textWidth = constraints.maxWidth - hPad * 2;
          final textHeight = constraints.maxHeight - 56;
          _ensurePages(textWidth, textHeight, prefs);

          final index = _pageIndex;
          final outgoing = _pageView(index, prefs, fg, hPad);

          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTapUp: (details) {
              final x = details.localPosition.dx;
              final w = constraints.maxWidth;
              if (x < w * 0.28) {
                _turn(-1);
              } else if (x > w * 0.72) {
                _turn(1);
              } else {
                setState(() => _chrome = !_chrome);
              }
            },
            onHorizontalDragStart: (_) => _curlDragStart(),
            onHorizontalDragUpdate: (details) {
              final dx = details.primaryDelta ?? 0;
              if (dx == 0) return;
              _curlDragUpdate(dx, constraints.maxWidth, dx > 0 ? -1 : 1);
            },
            onHorizontalDragEnd: (details) {
              if (ref.read(readerPrefsProvider).turnMode ==
                  ReaderTurnMode.curl) {
                _curlDragEnd();
                return;
              }
              final v = details.primaryVelocity ?? 0;
              if (v < -140) {
                _turn(1);
              } else if (v > 140) {
                _turn(-1);
              }
            },
            child: _turnLayer(
              prefs: prefs,
              fg: fg,
              hPad: hPad,
              width: constraints.maxWidth,
              height: constraints.maxHeight,
              textWidth: textWidth,
              textHeight: textHeight,
              outgoing: outgoing,
            ),
          );
        },
      ),
    );

    if (!wide || !_showToc) return content;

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

  /// 自动滚屏视图：整章连续排版，由 Ticker 一点一点往上推。
  Widget _autoScrollView(bool wide, ReaderPrefs prefs, Color bg, Color fg,
      DeconstructToc toc) {
    final hPad = wide ? 56.0 : 24.0;
    final style = TextStyle(
      fontSize: prefs.fontSize,
      height: prefs.lineHeight,
      letterSpacing: .2,
      color: fg,
    );
    final title =
        toc.chapters.isEmpty ? widget.book.title : toc.chapters[_chapter].title;

    return ColoredBox(
      color: bg,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _stopAutoScroll(),
        child: ListView(
          controller: _autoScroll,
          padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 160),
          children: [
            Text(
              title,
              style: TextStyle(
                fontSize: 12,
                letterSpacing: .6,
                color: fg.withValues(alpha: .55),
              ),
            ),
            const SizedBox(height: 10),
            for (var i = 0; i < _paragraphs.length; i++) ...[
              if (i > 0) SizedBox(height: prefs.paragraphGap),
              Text(_paragraphs[i], style: style),
            ],
            const SizedBox(height: 44),
            Text(
              '— 本章完 —',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 12,
                color: fg.withValues(alpha: .35),
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// 根据设置里的翻页方式，把「当前页 / 下一页」组合成动画图层。
  Widget _turnLayer({
    required ReaderPrefs prefs,
    required Color fg,
    required double hPad,
    required double width,
    required double height,
    required double textWidth,
    required double textHeight,
    required Widget outgoing,
  }) {
    final pending = _pendingPage != null || _pendingChapter != null;
    if (!pending) return outgoing;

    Widget? incoming;
    if (_pendingPage != null && _pendingPage! < _pages.length) {
      incoming = _pageView(_pendingPage!, prefs, fg, hPad);
    } else if (_pendingChapter != null) {
      final preview =
          _previewChapter(_pendingChapter!, textWidth, textHeight, prefs);
      if (preview.isNotEmpty) {
        final index = _pendingToLast ? preview.length - 1 : 0;
        incoming = _pageView(
          index,
          prefs,
          fg,
          hPad,
          pages: preview,
          chapterIndex: _pendingChapter,
        );
      }
    }

    final sign = _flipDir >= 0 ? 1.0 : -1.0;

    switch (prefs.turnMode) {
      case ReaderTurnMode.curl:
        final turning = _flipDir >= 0 ? outgoing : (incoming ?? outgoing);
        return Stack(
          fit: StackFit.expand,
          children: [
            if (incoming != null && _flipDir >= 0) incoming,
            if (_flipDir < 0) outgoing,
            AnimatedBuilder(
              animation: _flip,
              builder: (context, child) {
                final t = _flip.value;
                final reveal = _flipDir >= 0 ? 1 - t : t;
                if (reveal <= 0.001) return const SizedBox.shrink();
                if (reveal >= 0.999) return child!;
                return ClipPath(
                  clipper: _CurlClipper(progress: reveal),
                  child: child,
                );
              },
              child: turning,
            ),
            AnimatedBuilder(
              animation: _flip,
              builder: (context, _) {
                final t = _flip.value;
                final reveal = _flipDir >= 0 ? 1 - t : t;
                if (reveal <= 0.02 || reveal >= 0.995) {
                  return const SizedBox.shrink();
                }
                return IgnorePointer(
                  child: CustomPaint(
                    painter: _CurlShadowPainter(progress: reveal),
                    size: Size.infinite,
                  ),
                );
              },
            ),
          ],
        );

      case ReaderTurnMode.none:
        return outgoing;

      case ReaderTurnMode.fade:
        return Stack(
          fit: StackFit.expand,
          children: [
            outgoing,
            if (incoming != null)
              AnimatedBuilder(
                animation: _flip,
                builder: (context, child) => Opacity(
                  opacity: Curves.easeInOut.transform(_flip.value),
                  child: child,
                ),
                child: incoming,
              ),
          ],
        );

      case ReaderTurnMode.cover:
        return Stack(
          fit: StackFit.expand,
          children: [
            outgoing,
            if (incoming != null)
              AnimatedBuilder(
                animation: _flip,
                builder: (context, child) {
                  final t = Curves.easeOutCubic.transform(_flip.value);
                  final dx = sign * width * (1 - t);
                  return Transform.translate(
                    offset: Offset(dx, 0),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child!,
                        // 新页左缘的投影，让「盖上来」有厚度。
                        Align(
                          alignment: sign > 0
                              ? Alignment.centerLeft
                              : Alignment.centerRight,
                          child: Container(
                            width: 22,
                            decoration: BoxDecoration(
                              gradient: LinearGradient(
                                begin: sign > 0
                                    ? Alignment.centerLeft
                                    : Alignment.centerRight,
                                end: sign > 0
                                    ? Alignment.centerRight
                                    : Alignment.centerLeft,
                                colors: [
                                  Colors.black.withValues(alpha: .20),
                                  Colors.transparent,
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  );
                },
                child: incoming,
              ),
          ],
        );

      case ReaderTurnMode.slide:
        return Stack(
          fit: StackFit.expand,
          children: [
            AnimatedBuilder(
              animation: _flip,
              builder: (context, child) {
                final t = Curves.easeInOutCubic.transform(_flip.value);
                return Transform.translate(
                  offset: Offset(-sign * width * t, 0),
                  child: child,
                );
              },
              child: outgoing,
            ),
            if (incoming != null)
              AnimatedBuilder(
                animation: _flip,
                builder: (context, child) {
                  final t = Curves.easeInOutCubic.transform(_flip.value);
                  return Transform.translate(
                    offset: Offset(sign * width * (1 - t), 0),
                    child: child,
                  );
                },
                child: incoming,
              ),
          ],
        );

      case ReaderTurnMode.flip:
        // 书页绕书脊方向转出：旧页在前旋转淡出，新页在下方淡入，
        // 不复用镜像，避免文字反着翻。
        final rotateOut = _flipDir >= 0;
        final rotating = rotateOut ? outgoing : (incoming ?? outgoing);
        final beneath = rotateOut ? incoming : outgoing;
        return Stack(
          fit: StackFit.expand,
          children: [
            beneath ?? const SizedBox.shrink(),
            AnimatedBuilder(
              animation: _flip,
              builder: (context, child) {
                final t = Curves.easeInOutCubic.transform(_flip.value);
                final angle = rotateOut
                    ? -(math.pi / 2.4) * t
                    : (math.pi / 2.4) * (1 - t);
                return Opacity(
                  opacity: rotateOut ? (1 - t * 0.75) : t.clamp(0.2, 1.0),
                  child: Transform(
                    alignment: rotateOut
                        ? Alignment.centerLeft
                        : Alignment.centerRight,
                    transform: Matrix4.identity()
                      ..setEntry(3, 2, 0.0012)
                      ..rotateY(angle),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        child!,
                        DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: rotateOut
                                  ? Alignment.centerLeft
                                  : Alignment.centerRight,
                              end: rotateOut
                                  ? Alignment.centerRight
                                  : Alignment.centerLeft,
                              colors: [
                                Colors.black.withValues(alpha: t * 0.28),
                                Colors.transparent,
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
              child: rotating,
            ),
          ],
        );
    }
  }

  Widget _pageView(
    int index,
    ReaderPrefs prefs,
    Color fg,
    double hPad, {
    List<List<_PageUnit>>? pages,
    int? chapterIndex,
  }) {
    final list = pages ?? _pages;
    final chapter = chapterIndex ?? _chapter;
    final safeIndex = index.clamp(0, list.length - 1);
    final toc = _toc;
    return _ReaderPage(
      units: list[safeIndex],
      chapterTitle: (toc == null || toc.chapters.isEmpty)
          ? widget.book.title
          : toc.chapters[chapter].title,
      page: safeIndex + 1,
      pages: list.length,
      fontSize: prefs.fontSize,
      lineHeight: prefs.lineHeight,
      paragraphGap: prefs.paragraphGap,
      hPad: hPad,
      foreground: fg,
    );
  }
}

/// 底部工具条：目录 / 自动阅读 / 设置，点正文中间可整条隐藏。
class _ReaderBottomBar extends StatelessWidget {
  const _ReaderBottomBar({
    required this.background,
    required this.foreground,
    required this.autoReading,
    required this.onToc,
    required this.onToggleAuto,
    required this.onSettings,
  });

  final Color background;
  final Color foreground;
  final bool autoReading;
  final VoidCallback onToc;
  final VoidCallback onToggleAuto;
  final VoidCallback onSettings;

  @override
  Widget build(BuildContext context) {
    final tint = foreground.withValues(alpha: .75);
    Widget item(IconData icon, String label, VoidCallback onTap,
        {bool active = false}) {
      final color = active ? MoxiapTheme.cinnabar : tint;
      return Expanded(
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: color),
                const SizedBox(height: 3),
                Text(label, style: TextStyle(fontSize: 10.5, color: color)),
              ],
            ),
          ),
        ),
      );
    }

    return Material(
      color: background,
      child: Container(
        decoration: BoxDecoration(
          color: background,
          border:
              Border(top: BorderSide(color: foreground.withValues(alpha: .12))),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              item(Icons.list_alt, '目录', onToc),
              item(
                autoReading
                    ? Icons.pause_circle_outline
                    : Icons.play_circle_outline,
                autoReading ? '停止' : '自动阅读',
                onToggleAuto,
                active: autoReading,
              ),
              item(Icons.tune, '设置', onSettings),
            ],
          ),
        ),
      ),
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
    required this.units,
    required this.chapterTitle,
    required this.page,
    required this.pages,
    required this.fontSize,
    required this.lineHeight,
    required this.paragraphGap,
    required this.hPad,
    required this.foreground,
  });

  final List<_PageUnit> units;
  final String chapterTitle;
  final int page;
  final int pages;
  final double fontSize;
  final double lineHeight;
  final double paragraphGap;
  final double hPad;
  final Color foreground;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontSize: fontSize,
      height: lineHeight,
      letterSpacing: .2,
      color: foreground,
    );

    return Padding(
      padding: EdgeInsets.fromLTRB(hPad, 4, hPad, 6),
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
            child: ClipRect(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var i = 0; i < units.length; i++) ...[
                      if (i > 0 && units[i].newParagraph)
                        SizedBox(height: paragraphGap),
                      Text(units[i].text, style: style),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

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
              Row(
                children: [
                  Text(
                    '自动滚屏速度',
                    style: MoxiapTheme.caption(
                      size: 11.5,
                      spacing: .6,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  Text('${prefs.autoSpeed.toStringAsFixed(1)} 行/秒',
                      style: const TextStyle(fontSize: 12)),
                ],
              ),
              Slider(
                value: prefs.autoSpeed,
                min: 0.2,
                max: 5.0,
                divisions: 48,
                label: prefs.autoSpeed.toStringAsFixed(1),
                onChanged: (v) =>
                    controller.update(prefs.copyWith(autoSpeed: v)),
              ),
              const SizedBox(height: 4),
              Text(
                '翻页方式',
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
                  for (final mode in ReaderTurnMode.values)
                    ChoiceChip(
                      label: Text(mode.label),
                      selected: prefs.turnMode == mode,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) =>
                          controller.update(prefs.copyWith(turnMode: mode)),
                    ),
                ],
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

// ------------------------------------------------------------------ 仿真卷页
/// 卷页裁剪：只保留左侧可见部分，右边界沿折线鼓出一段弧，模拟纸页卷边。
class _CurlClipper extends CustomClipper<Path> {
  _CurlClipper({required this.progress});

  /// 可见比例 0（全部卷走）… 1（完整一页）。
  final double progress;

  static double _bulge(double p, double width) =>
      math.sin(math.pi * p) * math.min(width * 0.14, 90);

  @override
  Path getClip(Size size) {
    final p = progress.clamp(0.0, 1.0);
    final edge = size.width * p;
    final bulge = _bulge(p, size.width);
    return Path()
      ..moveTo(0, 0)
      ..lineTo(edge, 0)
      ..quadraticBezierTo(edge + bulge, size.height * .5, edge, size.height)
      ..lineTo(0, size.height)
      ..close();
  }

  @override
  bool shouldReclip(_CurlClipper oldClipper) => oldClipper.progress != progress;
}

/// 卷边投影与高光：让纸页看起来有厚度，而不是硬边裁剪。
class _CurlShadowPainter extends CustomPainter {
  _CurlShadowPainter({required this.progress});

  final double progress;

  @override
  void paint(Canvas canvas, Size size) {
    final p = progress.clamp(0.0, 1.0);
    final edge = size.width * p;
    final bulge = _CurlClipper._bulge(p, size.width);
    final fold = Path()
      ..moveTo(edge, 0)
      ..quadraticBezierTo(edge + bulge, size.height * .5, edge, size.height);

    // 外层柔光投影（落在已经翻走的那一侧）。
    canvas.drawPath(
      fold,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 30
        ..color = const Color(0x33000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14),
    );
    // 内层加深，贴近折痕。
    canvas.drawPath(
      fold,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 14
        ..color = const Color(0x26000000)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6),
    );
    // 纸边高光。
    canvas.drawPath(
      fold,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 1.6
        ..color = const Color(0x59FFFFFF),
    );
  }

  @override
  bool shouldRepaint(_CurlShadowPainter oldDelegate) =>
      oldDelegate.progress != progress;
}
