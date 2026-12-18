import 'dart:convert';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../data/models/deconstruction_source.dart';
import '../../domain/shelf/shelf_models.dart';
import '../../providers/shelf_provider.dart';
import '../../services/text_extract.dart';
import '../common/page_header.dart';
import '../deconstruct/deconstruction_screen.dart';
import 'shelf_reader_screen.dart';

/// 书架：把各大平台看到的书与本地导入的书收在一处，标记来源、随时开读或拆解。
///
/// 与「作品」分开：作品是作者自己写的书，书架是读者视角的收藏。
class ShelfScreen extends ConsumerStatefulWidget {
  const ShelfScreen({super.key});

  @override
  ConsumerState<ShelfScreen> createState() => _ShelfScreenState();
}

class _ShelfScreenState extends ConsumerState<ShelfScreen> {
  bool _importing = false;
  String? _downloadingId;

  Future<void> _importBook() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      List<PlatformFile> files;
      try {
        files = await FilePicker.pickFiles(
          dialogTitle: '导入书到书架',
          type: FileType.custom,
          allowedExtensions: TextExtractor.supportedExtensions,
        );
      } catch (e) {
        _snack('无法打开文件选择器：$e');
        return;
      }
      if (files.isEmpty) return;
      final file = files.first;

      ExtractedText extracted;
      try {
        if (file.path != null) {
          extracted = await TextExtractor.fromPath(file.path!, name: file.name);
        } else {
          extracted =
              TextExtractor.fromBytes(await file.readAsBytes(), file.name);
        }
      } catch (e) {
        _snack('读取文件失败：$e');
        return;
      }
      if (!extracted.ok) {
        _snack(extracted.error ?? '这个文件没有可解析的正文。');
        return;
      }
      if (extracted.charCount < 200) {
        _snack('正文太短（不足 200 字），不像一本完整的书。');
        return;
      }

      final title = extracted.sourceName.replaceFirst(RegExp(r'\.[^.]+$'), '');
      final book = await ref
          .read(shelfProvider.notifier)
          .addImported(extracted, title: title);
      if (!mounted) return;
      _snack(
        '已导入书架：${book.title}（${extracted.format} · ${extracted.charCount} 字）' +
            ((extracted.warning ?? '').isEmpty ? '' : '；${extracted.warning}'),
        long: true,
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _openBook(ShelfBook book) async {
    if (book.fromMarket) {
      await _openUrl(book.url);
      return;
    }
    // 阅读器自己按章读取与渲染，避免一次把几百字万正文交给单个 Text。
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => ShelfReaderScreen(book: book)),
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) {
      _snack('这本书没有可打开的原书链接。');
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) _snack('未能打开浏览器，链接：$url', long: true);
  }

  /// 把导入书的正文另存到本机（PC 上弹出系统「另存为」，默认 .txt）。
  Future<void> _download(ShelfBook book) async {
    if (_downloadingId != null) return;
    final text = await ref.read(shelfProvider.notifier).readText(book);
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      _snack('这本书没有可下载的正文。');
      return;
    }
    setState(() => _downloadingId = book.id);
    try {
      final safeTitle = book.title
          .replaceAll(RegExp(r'[\\/:*?"<>|]'), '_')
          .trim();
      final fileName = (safeTitle.isEmpty ? '未命名' : safeTitle) + '.txt';
      final uri = await FilePicker.saveFile(
        dialogTitle: '下载《${book.title}》',
        fileName: fileName,
        mimeType: 'text/plain',
        bytes: Uint8List.fromList(utf8.encode(text)),
      );
      if (uri == null) return;
      final path = uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
      _snack('已下载到：$path', long: true);
    } catch (e) {
      _snack('下载失败：$e', long: true);
    } finally {
      if (mounted) setState(() => _downloadingId = null);
    }
  }

  Future<void> _remove(ShelfBook book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移出书架'),
        content: Text(
          book.fromMarket
              ? '把《${book.title}》移出书架？原平台的收藏不受影响。'
              : '把《${book.title}》移出书架？导入的正文副本会一并删除。',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: MoxiapTheme.cinnabarDeep),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移 出'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(shelfProvider.notifier).remove(book);
    if (mounted) _snack('已移出书架：${book.title}');
  }

  /// 一键改名：只改书架上显示的书名，正文、书签与阅读进度都不受影响。
  Future<void> _rename(ShelfBook book) async {
    final controller = TextEditingController(text: book.title);
    final name = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('修改书名'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: '书名',
            hintText: '例如：斗破苍穹（精校版）',
          ),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: const Text('保存'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (name == null || !mounted) return;
    final updated = await ref.read(shelfProvider.notifier).rename(book, name);
    if (!mounted) return;
    if (updated == null) {
      _snack('书名不能为空');
      return;
    }
    _snack('已改名为《${updated.title}》');
  }

  Future<void> _deconstruct(ShelfBook book) async {
    final text = book.fromMarket
        ? ''
        : await ref.read(shelfProvider.notifier).readText(book);
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      _snack('需要先打开这本书的正文，才能拆解。');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeconstructionScreen(
          initialSource:
              ExtractedText(text: text, sourceName: book.title, format: 'TXT'),
        ),
      ),
    );
  }

  void _snack(String message, {bool long = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        duration: Duration(seconds: long ? 6 : 3),
      ),
    );
  }

  static String _dateText(int millis) {
    if (millis <= 0) return '未知';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shelfProvider);

    final visible = state.books;

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final hPad = wide ? 56.0 : 20.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, wide ? 38 : 22, hPad, 48),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      wide: wide,
                      title: '书架',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _importing ? null : _importBook,
                          icon: _importing
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.6),
                                )
                              : const Icon(Icons.file_upload_outlined,
                                  size: 17),
                          label: Text(_importing ? '导入中' : '导入书'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    if (state.loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 70),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        ),
                      )
                    else if (visible.isEmpty)
                      _EmptyShelf(onImport: _importBook)
                    else
                      for (final book in visible)
                        _ShelfRow(
                          book: book,
                          onOpen: () => _openBook(book),
                          onDownload:
                              book.fromMarket || !book.readable
                                  ? null
                                  : () => _download(book),
                          downloading: _downloadingId == book.id,
                          onRename:
                              book.fromMarket ? null : () => _rename(book),
                          onDeconstruct:
                              book.fromMarket ? null : () => _deconstruct(book),
                          onRemove: () => _remove(book),
                        ),
                    const SizedBox(height: 18),
                    Text(
                      '书架是读者视角的收藏，和「作品」分开：作品里是你自己写的书。'
                      '平台收藏只记录书名与来源，不搬运平台正文；'
                      '导入的书与阅读记录都留在本机，并随账号云同步。',
                      style: MoxiapTheme.caption(
                        size: 11,
                        spacing: .4,
                        color: MoxiapTheme.inkFaint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected
          ? MoxiapTheme.cinnabarTint.withValues(alpha: .6)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected ? const Color(0xFFD3BE9C) : MoxiapTheme.paperLine,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: .3,
              color:
                  selected ? MoxiapTheme.cinnabarDeep : MoxiapTheme.inkMuted,
            ),
          ),
        ),
      ),
    );
  }
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.book,
    required this.onOpen,
    required this.onDownload,
    required this.downloading,
    required this.onRename,
    required this.onDeconstruct,
    required this.onRemove,
  });

  final ShelfBook book;
  final VoidCallback onOpen;
  final VoidCallback? onDownload;
  final bool downloading;
  final VoidCallback? onRename;
  final VoidCallback? onDeconstruct;
  final VoidCallback onRemove;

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
    final meta = [
      book.platformName,
      if (book.author.isNotEmpty) book.author,
      if (book.category.isNotEmpty) book.category,
      if (book.words.isNotEmpty) book.words,
      if (book.status.isNotEmpty) book.status,
      if (!book.fromMarket && book.chars > 0) '${book.chars} 字',
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: InkWell(
        onTap: onOpen,
        hoverColor: MoxiapTheme.paperCardSoft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _spine,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(
                  book.title.isEmpty ? '书' : book.title.substring(0, 1),
                  style: MoxiapTheme.serif(
                    size: 20,
                    color: const Color(0xFFF5E8D2),
                    letterSpacing: 2,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                MoxiapTheme.serif(size: 16, letterSpacing: 1.2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _OriginBadge(fromMarket: book.fromMarket),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11, spacing: .3),
                    ),
                    if (book.intro.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        book.intro,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.55,
                          color: MoxiapTheme.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: book.fromMarket ? onOpen : null,
                    tooltip: book.fromMarket ? '打开原书页' : '本机导入',
                    icon: Icon(
                      book.fromMarket
                          ? Icons.open_in_new
                          : Icons.description_outlined,
                      size: 16,
                      color: book.fromMarket
                          ? MoxiapTheme.cinnabar
                          : MoxiapTheme.inkFaint,
                    ),
                    splashRadius: 16,
                  ),
                  if (onDeconstruct != null)
                    IconButton(
                      onPressed: onDeconstruct,
                      tooltip: '拆解这本书',
                      icon: const Icon(
                        Icons.auto_stories_outlined,
                        size: 16,
                        color: MoxiapTheme.inkMuted,
                      ),
                      splashRadius: 16,
                    ),
                  if (onDownload != null)
                    IconButton(
                      onPressed: downloading ? null : onDownload,
                      tooltip: '下载到本机',
                      icon: downloading
                          ? const SizedBox(
                              width: 14,
                              height: 14,
                              child: CircularProgressIndicator(strokeWidth: 1.6),
                            )
                          : const Icon(
                              Icons.file_download_outlined,
                              size: 16,
                              color: MoxiapTheme.inkMuted,
                            ),
                      splashRadius: 16,
                    ),
                  if (onRename != null)
                    IconButton(
                      onPressed: onRename,
                      tooltip: '修改书名',
                      icon: const Icon(
                        Icons.drive_file_rename_outline,
                        size: 16,
                        color: MoxiapTheme.inkMuted,
                      ),
                      splashRadius: 16,
                    ),
                  IconButton(
                    onPressed: onRemove,
                    tooltip: '移出书架',
                    icon: const Icon(
                      Icons.bookmark_remove_outlined,
                      size: 16,
                      color: MoxiapTheme.inkFaint,
                    ),
                    splashRadius: 16,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OriginBadge extends StatelessWidget {
  const _OriginBadge({required this.fromMarket});

  final bool fromMarket;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: fromMarket ? MoxiapTheme.cinnabarTint : MoxiapTheme.jadeTint,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        fromMarket ? '平台收藏' : '本机导入',
        style: TextStyle(
          fontSize: 11,
          letterSpacing: .2,
          color: fromMarket ? MoxiapTheme.cinnabarDeep : MoxiapTheme.jade,
        ),
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({required this.onImport});

  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    const text = '书 架 还 空 着';
    const hint = '去市场挑一本，或把本机的 txt / epub 导进来';

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 44),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: MoxiapTheme.paperLine)),
      ),
      child: Column(
        children: [
          Text(
            text,
            style: MoxiapTheme.serif(
              size: 15,
              color: MoxiapTheme.inkFaint,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: MoxiapTheme.caption(size: 11.5, spacing: .3),
          ),
          const SizedBox(height: 20),
          OutlinedButton(onPressed: onImport, child: const Text('导入书')),
        ],
      ),
    );
  }
}
