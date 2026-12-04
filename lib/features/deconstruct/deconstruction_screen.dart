import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/deconstruction_source.dart';
import '../../domain/deconstruct/deconstruction_models.dart';
import '../../domain/deconstruct/deconstruction_options.dart';
import '../../domain/deconstruct/deconstruction_planner.dart';
import '../../domain/deconstruct/deconstruction_toc.dart';
import '../../providers/app_providers.dart';
import '../../providers/deconstruction_controller.dart';
import '../../services/text_extract.dart';
import '../common/page_header.dart';
import 'deconstruction_exporter.dart';

/// 拆书：导入全文 → AI 拆解人物/主线/暗线/时间线/设定/大纲 → 导出通用格式。
class DeconstructionScreen extends ConsumerStatefulWidget {
  const DeconstructionScreen(
      {super.key, this.initialResult, this.initialSource});

  /// 直接打开一份已有拆解结果（用于测试与后续的「从档案打开」）。
  final DeconstructionResult? initialResult;

  /// 带着一本书进来（例如从书架点「拆解」），落地即弹出拆分设置。
  final ExtractedText? initialSource;

  @override
  ConsumerState<DeconstructionScreen> createState() =>
      _DeconstructionScreenState();
}

class _DeconstructionScreenState extends ConsumerState<DeconstructionScreen> {
  int _tab = 0;

  @override
  void initState() {
    super.initState();
    final initial = widget.initialResult;
    final source = widget.initialSource;
    if (initial != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        ref.read(deconstructionControllerProvider.notifier).open(initial);
      });
    } else if (source != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _confirmAndAnalyze(source);
      });
    }
  }

  DeconstructionController get _controller =>
      ref.read(deconstructionControllerProvider.notifier);

  // ---------------------------------------------------------------- 导入
  Future<void> _importFile() async {
    List<PlatformFile> files;
    try {
      files = await FilePicker.pickFiles(
        dialogTitle: '导入小说原文',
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
    await _confirmAndAnalyze(extracted);
  }

  Future<void> _pasteText() async {
    final titleCtrl = TextEditingController();
    final textCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('粘贴原文'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: titleCtrl,
                  decoration: const InputDecoration(
                    labelText: '书名 / 标记',
                    hintText: '用于命名拆解档案，可留空',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: textCtrl,
                  maxLines: 10,
                  minLines: 6,
                  decoration: const InputDecoration(
                    labelText: '正文',
                    hintText: '粘贴章节内容，建议至少 2000 字，越多越准',
                    alignLabelWithHint: true,
                  ),
                ),
              ],
            ),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('开始拆解'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;

    final text = textCtrl.text.trim();
    if (text.replaceAll(RegExp(r'\s'), '').length < 200) {
      _snack('正文太短，至少需要 200 字。');
      return;
    }
    final name = titleCtrl.text.trim().isEmpty ? '粘贴文本' : titleCtrl.text.trim();
    final extracted = ExtractedText(
      text: text,
      sourceName: name,
      format: 'TXT',
    );
    await _confirmAndAnalyze(extracted);
  }

  Future<void> _confirmAndAnalyze(ExtractedText source) async {
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      _snack('请先在「设置 → AI 模型配置」中配置模型与 API Key。');
      return;
    }

    if (!mounted) return;
    final options = await showDialog<DeconstructOptions>(
      context: context,
      builder: (_) => _StartDeconstructDialog(source: source),
    );
    if (options == null) return;

    await _controller.start(source, config: config, options: options);
  }

  Future<void> _openHistory(DeconstructionResult r) async {
    _controller.open(r);
    if (mounted) setState(() => _tab = 0);
  }

  Future<void> _deleteHistory(DeconstructionResult r) async {
    await ref.read(deconstructionStoreProvider).delete(r.id);
    if (!mounted) return;
    if (ref.read(deconstructionControllerProvider).result?.id == r.id) {
      _controller.clearResult();
    }
    ref.invalidate(deconstructionHistoryProvider);
  }

  // ---------------------------------------------------------------- 导出
  Future<void> _export(String format) async {
    final r = ref.read(deconstructionControllerProvider).result;
    if (r == null) return;
    try {
      late final String path;
      switch (format) {
        case 'xmind':
          path = await DeconstructionExporter.exportXmind(r);
        case 'md':
          path = await DeconstructionExporter.exportMarkdown(r);
        case 'opml':
          path = await DeconstructionExporter.exportOpml(r);
        default:
          path = await DeconstructionExporter.exportJson(r);
      }
      _snack('已导出：$path', long: true);
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  void _copyMarkdown() {
    final r = ref.read(deconstructionControllerProvider).result;
    if (r == null) return;
    Clipboard.setData(
        ClipboardData(text: DeconstructionExporter.buildMarkdown(r)));
    _snack('拆解报告（Markdown）已复制');
  }

  void _snack(String message, {bool long = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message,
            maxLines: long ? 3 : 2, overflow: TextOverflow.ellipsis),
        duration: Duration(seconds: long ? 6 : 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final task = ref.watch(deconstructionControllerProvider);
    final history =
        ref.watch(deconstructionHistoryProvider).valueOrNull ?? const [];
    final busy = task.running;
    final result = task.result;
    final error = task.error;

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 900;
          final hPad = wide ? 52.0 : 18.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, wide ? 40 : 22, hPad, 48),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PageHeader(
                  wide: wide,
                  title: '拆书',
                  subtitle: '导入全文 · 自动识别目录 · AI 拆解人物 / 主线 / 暗线 / 时间线',
                  leading: Navigator.of(context).canPop()
                      ? IconButton(
                          onPressed: () => Navigator.of(context).maybePop(),
                          tooltip: '返回',
                          icon: const Icon(Icons.arrow_back, size: 18),
                          splashRadius: 18,
                        )
                      : null,
                  actions: [
                    OutlinedButton.icon(
                      onPressed: busy ? null : _pasteText,
                      icon: const Icon(Icons.content_paste, size: 17),
                      label: const Text('粘贴文本'),
                    ),
                    FilledButton.icon(
                      onPressed: busy ? null : _importFile,
                      icon: const Icon(Icons.file_upload_outlined, size: 17),
                      label: const Text('导入文件'),
                    ),
                    if (result != null)
                      TextButton(
                        onPressed: _controller.clearResult,
                        child: const Text('重新拆解'),
                      ),
                  ],
                ),
                const SizedBox(height: 26),
                if (busy)
                  _ProgressCard(
                    status: task.status,
                    progress: task.progress,
                    scope: task.options.selectionLabel,
                    onCancel: _controller.cancel,
                  ),
                if (!busy && error != null)
                  _ErrorCard(
                    message: error,
                    onRetry: task.source == null ? null : _controller.retry,
                  ),
                if (!busy && result != null) ...[
                  _ResultHeader(
                    result: result,
                    wide: wide,
                    onExport: _export,
                    onCopy: _copyMarkdown,
                  ),
                  const SizedBox(height: 18),
                  _SectionTabs(
                    index: _tab,
                    onChanged: (i) => setState(() => _tab = i),
                    labels: const [
                      '概览',
                      '人物',
                      '主线',
                      '暗线',
                      '时间线',
                      '设定',
                      '大纲',
                      '伏笔',
                      '风险'
                    ],
                  ),
                  const SizedBox(height: 18),
                  _ResultBody(result: result, tab: _tab),
                ],
                if (!busy && result == null) ...[
                  _IntroCard(
                      wide: wide, onImport: _importFile, onPaste: _pasteText),
                  if (history.isNotEmpty) ...[
                    const SizedBox(height: 30),
                    _HistoryList(
                      items: history,
                      onOpen: _openHistory,
                      onDelete: _deleteHistory,
                    ),
                  ],
                ],
              ],
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ 开始拆解
/// 开始前的拆分设置：目录勾选 + 自动 / 自定义段数 / 按卷。
///
/// 导进来先识别目录（卷 → 章），用户可以在目录里挑要分析的章节；
/// 大文件不再只取头尾——选中的正文会沿段落边界连续切成 ≤3600 字的块，
/// 段数给足就能逐段分析；段数不够时界面会明确写出「只覆盖多少」。
class _StartDeconstructDialog extends StatefulWidget {
  const _StartDeconstructDialog({required this.source});

  final ExtractedText source;

  @override
  State<_StartDeconstructDialog> createState() =>
      _StartDeconstructDialogState();
}

/// 目录列表里的一行：卷头或章节。
class _TocRow {
  final TocVolume? volume;
  final TocChapter? chapter;
  const _TocRow.volume(this.volume) : chapter = null;
  const _TocRow.chapter(this.chapter) : volume = null;
}

class _StartDeconstructDialogState extends State<_StartDeconstructDialog> {
  static const DeconstructPlanner _planner = DeconstructPlanner();
  static const TocDetector _detector = TocDetector();

  late final DeconstructToc _toc;
  late final List<_TocRow> _rows;
  late Set<int> _selected;
  DeconstructSplitMode _mode = DeconstructSplitMode.auto;
  int _chunks = 12;
  bool _showAllChapters = false;

  @override
  void initState() {
    super.initState();
    _toc = _detector.detect(widget.source.text);
    _selected = {for (final c in _toc.chapters) c.index};
    _rows = _buildRows();
    _chunks = _initialChunks(_summary);
  }

  List<_TocRow> _buildRows() {
    final rows = <_TocRow>[];
    for (final volume in _toc.volumes) {
      if (volume.title.isNotEmpty) rows.add(_TocRow.volume(volume));
      for (var i = volume.first;
          i <= volume.last && i < _toc.chapters.length;
          i++) {
        rows.add(_TocRow.chapter(_toc.chapters[i]));
      }
    }
    return rows;
  }

  /// 全选时传 null，让「全书」语义保持干净（也避免存一份巨大的下标表）。
  Set<int>? get _selectionForPlan =>
      _selected.length == _toc.chapters.length ? null : _selected;

  PlanSummary get _summary =>
      _planner.summarizeToc(_toc, selected: _selectionForPlan);

  static int _initialChunks(PlanSummary summary) {
    if (summary.suggestedChunks <= 12) return 12;
    for (final preset in DeconstructOptions.presets) {
      if (preset >= summary.suggestedChunks) return preset;
    }
    return DeconstructOptions.maxChunks;
  }

  int get _target => switch (_mode) {
        DeconstructSplitMode.auto =>
          _summary.blocks.clamp(1, DeconstructPlanner.autoChunks),
        _ => _chunks.clamp(
            DeconstructOptions.minChunks, DeconstructOptions.maxChunks),
      };

  bool get _allSelected => _selected.length == _toc.chapters.length;

  bool _volumeSelected(TocVolume volume) {
    for (var i = volume.first;
        i <= volume.last && i < _toc.chapters.length;
        i++) {
      if (!_selected.contains(i)) return false;
    }
    return true;
  }

  void _toggleChapter(int index) {
    setState(() {
      if (!_selected.remove(index)) _selected.add(index);
    });
  }

  void _toggleVolume(TocVolume volume) {
    final all = _volumeSelected(volume);
    setState(() {
      for (var i = volume.first;
          i <= volume.last && i < _toc.chapters.length;
          i++) {
        if (all) {
          _selected.remove(i);
        } else {
          _selected.add(i);
        }
      }
    });
  }

  void _selectAll(bool all) {
    setState(() {
      _selected = all ? {for (final c in _toc.chapters) c.index} : <int>{};
    });
  }

  void _selectFirst(int count) {
    setState(() {
      _selected = {
        for (final c in _toc.chapters.take(count)) c.index,
        ..._selected,
      };
    });
  }

  String get _hint {
    final blocks = _summary.blocks;
    final target = _target;
    final scope = _allSelected ? '' : '在已选的 ${_selected.length} 章里，';
    final body = _allSelected ? '全文' : '所选 ${_selected.length} 章';
    switch (_mode) {
      case DeconstructSplitMode.auto:
        return '$scope按章节均匀抽样，最多 ${DeconstructPlanner.autoChunks} 段；'
            '适合先快速摸清结构。原文越长，抽到的比例越低。';
      case DeconstructSplitMode.byVolume:
        if (_summary.volumes <= 1) {
          return '$scope没有识别到「第X卷 / 第X部 / 上卷」这类卷标题，'
              '会退化为按段数均匀抽取。';
        }
        return '$scope识别到 ${_summary.volumes} 卷，段数按各卷字数分配、每卷至少 1 段，'
            '保证每一卷都被分析到。';
      case DeconstructSplitMode.byCount:
        if (blocks > target) {
          return '$body按 ${DeconstructPlanner.blockSize} 字连续切成 $blocks 段，'
              '当前取 $target 段（约 ${_amount(target * DeconstructPlanner.blockSize)}，'
              '占所选内容 ${(target / blocks * 100).round()}%）。'
              '把段数调到 $blocks 即可逐段覆盖。';
        }
        return '$body按 ${DeconstructPlanner.blockSize} 字连续切成 $blocks 段，'
            '本次全部覆盖，每一段都会单独提炼。';
    }
  }

  static String _amount(int chars) {
    if (chars >= 10000) return '${(chars / 10000).toStringAsFixed(1)} 万字';
    return '$chars 字';
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final dialogWidth = width < 600 ? width * .86 : 580.0;
    final blocks = _summary.blocks;
    final showToc = _toc.detected && _toc.chapters.length > 1;
    final visibleRows = _showAllChapters ? _rows : _rows.take(80).toList();

    return AlertDialog(
      title: const Text('开始拆解'),
      content: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('来源：${widget.source.sourceName}（${widget.source.format}）'),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  _FactChip('全文 ${_amount(_toc.chars)}'),
                  _FactChip('${_toc.chapters.length} 章'),
                  if (_toc.volumes.where((v) => v.title.isNotEmpty).isNotEmpty)
                    _FactChip(
                        '${_toc.volumes.where((v) => v.title.isNotEmpty).length} 卷'),
                  _FactChip('可切 $blocks 段'),
                ],
              ),
              if (showToc) ...[
                const SizedBox(height: 18),
                Row(
                  children: [
                    Text(
                      '目录',
                      style: MoxiapTheme.caption(
                        size: 11.5,
                        spacing: 1.2,
                        color: MoxiapTheme.inkFaint,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        '已选 ${_selected.length} / ${_toc.chapters.length} 章 · '
                        '${_amount(_summary.chars)}',
                        style: MoxiapTheme.caption(
                          size: 11,
                          spacing: .3,
                          color: MoxiapTheme.inkMuted,
                        ),
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 4,
                  runSpacing: 2,
                  children: [
                    _MiniAction(
                      label: '全选',
                      active: _allSelected,
                      onTap: () => _selectAll(true),
                    ),
                    _MiniAction(
                      label: '全不选',
                      active: _selected.isEmpty,
                      onTap: () => _selectAll(false),
                    ),
                    _MiniAction(label: '前 10 章', onTap: () => _selectFirst(10)),
                    _MiniAction(label: '前 30 章', onTap: () => _selectFirst(30)),
                  ],
                ),
                const SizedBox(height: 6),
                Container(
                  height: _showAllChapters ? 260 : 188,
                  decoration: BoxDecoration(
                    color: MoxiapTheme.paperCardSoft,
                    border: Border.all(color: MoxiapTheme.paperLine),
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: ListView.builder(
                    padding: EdgeInsets.zero,
                    itemCount: visibleRows.length,
                    itemBuilder: (context, i) {
                      final row = visibleRows[i];
                      final volume = row.volume;
                      if (volume != null) {
                        final all = _volumeSelected(volume);
                        return InkWell(
                          onTap: () => _toggleVolume(volume),
                          child: Container(
                            padding: const EdgeInsets.fromLTRB(8, 7, 10, 6),
                            color: MoxiapTheme.paperLineSoft
                                .withValues(alpha: .55),
                            child: Row(
                              children: [
                                Icon(
                                  all
                                      ? Icons.check_box
                                      : Icons.check_box_outline_blank,
                                  size: 15,
                                  color: all
                                      ? MoxiapTheme.cinnabar
                                      : MoxiapTheme.inkFaint,
                                ),
                                const SizedBox(width: 6),
                                Expanded(
                                  child: Text(
                                    volume.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: MoxiapTheme.serif(
                                        size: 12.5, letterSpacing: .8),
                                  ),
                                ),
                                Text(
                                  '${volume.count} 章 · ${_amount(volume.chars)}',
                                  style: MoxiapTheme.caption(
                                    size: 10,
                                    spacing: 0,
                                    color: MoxiapTheme.inkFaint,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        );
                      }

                      final chapter = row.chapter!;
                      final checked = _selected.contains(chapter.index);
                      return InkWell(
                        onTap: () => _toggleChapter(chapter.index),
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(8, 3, 10, 3),
                          child: Row(
                            children: [
                              Icon(
                                checked
                                    ? Icons.check_box
                                    : Icons.check_box_outline_blank,
                                size: 15,
                                color: checked
                                    ? MoxiapTheme.cinnabar
                                    : MoxiapTheme.inkFaint,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  chapter.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 12,
                                    height: 1.5,
                                    color: checked
                                        ? MoxiapTheme.ink
                                        : MoxiapTheme.inkMuted,
                                  ),
                                ),
                              ),
                              Text(
                                '${chapter.chars} 字',
                                style: MoxiapTheme.caption(
                                  size: 10,
                                  spacing: 0,
                                  color: MoxiapTheme.inkFaint,
                                ),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ),
                if (_rows.length > 80)
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton(
                      onPressed: () =>
                          setState(() => _showAllChapters = !_showAllChapters),
                      style: TextButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 6),
                        minimumSize: const Size(0, 30),
                      ),
                      child: Text(
                        _showAllChapters
                            ? '收起（仅显示前 80 行）'
                            : '展开全部 ${_rows.length} 行',
                      ),
                    ),
                  ),
                if (_selected.isEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(
                      '还没有选择章节：请至少勾选一章，或点「全选」。',
                      style: MoxiapTheme.caption(
                        size: 11,
                        spacing: .2,
                        color: MoxiapTheme.cinnabarDeep,
                      ),
                    ),
                  ),
              ] else if (_toc.chapters.isNotEmpty) ...[
                const SizedBox(height: 12),
                Text(
                  '没有识别到稳定的章节标题，将按字数自动切块分析；'
                  '若原文里有「第X章 / 第X卷」，请确认标题单独成行。',
                  style: MoxiapTheme.caption(
                    size: 11,
                    spacing: .2,
                    color: MoxiapTheme.inkMuted,
                  ),
                ),
              ],
              const SizedBox(height: 18),
              Text(
                '拆分方式',
                style: MoxiapTheme.caption(
                    size: 11.5, spacing: 1.2, color: MoxiapTheme.inkFaint),
              ),
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final mode in DeconstructSplitMode.values)
                    ChoiceChip(
                      label: Text(mode.label),
                      selected: _mode == mode,
                      onSelected: (_) => setState(() => _mode = mode),
                    ),
                ],
              ),
              if (_mode != DeconstructSplitMode.auto) ...[
                const SizedBox(height: 16),
                Text(
                  '分段数',
                  style: MoxiapTheme.caption(
                    size: 11.5,
                    spacing: 1.2,
                    color: MoxiapTheme.inkFaint,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final preset in DeconstructOptions.presets)
                      ChoiceChip(
                        label: Text('$preset'),
                        selected: _chunks == preset,
                        visualDensity: VisualDensity.compact,
                        onSelected: (_) => setState(() => _chunks = preset),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 14),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: MoxiapTheme.cinnabarTint.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  _hint,
                  style: const TextStyle(
                    fontSize: 12,
                    height: 1.55,
                    color: MoxiapTheme.inkSoft,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Text(
                '本次约调用模型 ${_target + 1} 次（分段 $_target 次 + 汇总 1 次），'
                '段数越多耗时越长。',
                style: MoxiapTheme.caption(
                  size: 11.5,
                  spacing: .4,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
              if ((widget.source.warning ?? '').isNotEmpty) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: MoxiapTheme.cinnabarTint,
                    borderRadius: BorderRadius.circular(3),
                  ),
                  child: Text(
                    widget.source.warning!,
                    style: const TextStyle(
                      fontSize: 12,
                      color: MoxiapTheme.cinnabarDeep,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: _selected.isEmpty
              ? null
              : () => Navigator.pop(
                    context,
                    DeconstructOptions(
                      mode: _mode,
                      chunks: _mode == DeconstructSplitMode.auto ? 12 : _chunks,
                      selectedChapters:
                          _allSelected ? const {} : Set.of(_selected),
                      selectionLabel: _toc.describeSelection(
                        _allSelected ? const {} : _selected,
                      ),
                    ),
                  ),
          child: const Text('开始拆解'),
        ),
      ],
    );
  }
}

/// 目录上方的轻量操作：全选 / 全不选 / 前 N 章。
class _MiniAction extends StatelessWidget {
  const _MiniAction(
      {required this.label, this.active = false, required this.onTap});

  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onTap,
      style: TextButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 8),
        minimumSize: const Size(0, 28),
        foregroundColor: active ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
        textStyle: const TextStyle(fontSize: 11.5, letterSpacing: .5),
      ),
      child: Text(label),
    );
  }
}

class _FactChip extends StatelessWidget {
  const _FactChip(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCardSoft,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        label,
        style: const TextStyle(fontSize: 11.5, color: MoxiapTheme.inkMuted),
      ),
    );
  }
}

// ------------------------------------------------------------------ 进度
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({
    required this.status,
    required this.progress,
    this.scope = '全部章节',
    this.onCancel,
  });

  final String status;
  final double progress;
  final String scope;
  final VoidCallback? onCancel;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(22, 22, 22, 20),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const SizedBox(
                width: 15,
                height: 15,
                child: CircularProgressIndicator(strokeWidth: 1.6),
              ),
              const SizedBox(width: 12),
              Text('正在拆解',
                  style: MoxiapTheme.serif(size: 16, letterSpacing: 3)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  scope,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoxiapTheme.caption(
                    size: 11,
                    spacing: .2,
                    color: MoxiapTheme.inkMuted,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                '${(progress * 100).round()}%',
                style: MoxiapTheme.caption(
                    size: 11.5, spacing: .6, color: MoxiapTheme.inkMuted),
              ),
              if (onCancel != null) ...[
                const SizedBox(width: 8),
                TextButton(
                  onPressed: onCancel,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    minimumSize: const Size(0, 30),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  child: const Text('停止', style: TextStyle(fontSize: 12)),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          ClipRRect(
            borderRadius: BorderRadius.circular(1),
            child: LinearProgressIndicator(
              value: progress == 0 ? null : progress,
              minHeight: 3,
              backgroundColor: MoxiapTheme.paperLineSoft,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            status,
            style: MoxiapTheme.caption(
                size: 11.5, spacing: .6, color: MoxiapTheme.inkSoft),
          ),
          const SizedBox(height: 6),
          Text(
            '可以切到其他板块，拆解会继续在后台进行，回来即可看到进度与结果。',
            style: MoxiapTheme.caption(
                size: 10.5, spacing: .4, color: MoxiapTheme.inkFaint),
          ),
        ],
      ),
    );
  }
}

class _ErrorCard extends StatelessWidget {
  const _ErrorCard({required this.message, required this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFFFAEDE9),
        border: Border.all(color: const Color(0xFFE2C3B9)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.error_outline,
                  size: 16, color: MoxiapTheme.cinnabar),
              const SizedBox(width: 8),
              Text(
                '拆解失败',
                style: MoxiapTheme.serif(
                    size: 14,
                    color: MoxiapTheme.cinnabarDeep,
                    letterSpacing: 2),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(message,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.6, color: MoxiapTheme.inkSoft)),
          if (onRetry != null) ...[
            const SizedBox(height: 12),
            OutlinedButton(onPressed: onRetry, child: const Text('用同一份原文重试')),
          ],
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 空白引导
class _IntroCard extends StatelessWidget {
  const _IntroCard(
      {required this.wide, required this.onImport, required this.onPaste});

  final bool wide;
  final VoidCallback onImport;
  final VoidCallback onPaste;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.symmetric(horizontal: wide ? 34 : 20, vertical: 34),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '拆 他 人 之 书 ， 长 自 己 之 功',
            style: MoxiapTheme.serif(
              size: wide ? 19 : 16,
              letterSpacing: 4,
              color: MoxiapTheme.inkSoft,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '导入一本小说的全文（或粘贴章节），AI 会还原它的人物设计、主线与暗线、'
            '时间线、世界观、分卷节奏与伏笔回收，并可直接导出 Xmind、Markdown、OPML。',
            style: MoxiapTheme.caption(
                    size: 12, spacing: .4, color: MoxiapTheme.inkMuted)
                .copyWith(height: 1.8),
          ),
          const SizedBox(height: 22),
          const Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _FormatChip('TXT'),
              _FormatChip('Markdown'),
              _FormatChip('DOCX'),
              _FormatChip('EPUB'),
              _FormatChip('HTML'),
              _FormatChip('粘贴文本'),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            'PDF 请先用阅读器另存为 TXT；纯图片扫描件需要 OCR，暂不支持。',
            style: MoxiapTheme.caption(
                size: 10.5, spacing: .3, color: MoxiapTheme.inkFaint),
          ),
          const SizedBox(height: 22),
          Wrap(
            spacing: 12,
            runSpacing: 10,
            children: [
              OutlinedButton.icon(
                onPressed: onPaste,
                icon: const Icon(Icons.content_paste, size: 17),
                label: const Text('粘贴文本'),
              ),
              FilledButton.icon(
                onPressed: onImport,
                icon: const Icon(Icons.file_upload_outlined, size: 17),
                label: const Text('导入文件'),
              ),
            ],
          ),
          const SizedBox(height: 26),
          const Divider(color: MoxiapTheme.paperLineSoft),
          const SizedBox(height: 18),
          Text(
            '拆 解 产 出',
            style: MoxiapTheme.caption(
                size: 10.5, spacing: 2.6, color: MoxiapTheme.inkFaint),
          ),
          const SizedBox(height: 12),
          const Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _OutputChip('人物档案', '性格 · 背景 · 经历 · 关系 · 结局'),
              _OutputChip('主线阶段', '起承转合与关键转折'),
              _OutputChip('暗线', '感情线 · 身世线 · 势力线'),
              _OutputChip('时间线', '事件 · 起因 · 影响'),
              _OutputChip('世界观', '力量体系 · 地理 · 势力 · 规则'),
              _OutputChip('分卷大纲', '卷目标与章节节拍'),
              _OutputChip('伏笔回收', '埋设位置与是否弃坑'),
              _OutputChip('文风诊断', '视角 · 句式 · 爽点钩子'),
              _OutputChip('结构风险', '节奏与人设的隐患'),
            ],
          ),
        ],
      ),
    );
  }
}

class _FormatChip extends StatelessWidget {
  const _FormatChip(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCardSoft,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        label,
        style: const TextStyle(
            fontSize: 11, color: MoxiapTheme.inkMuted, letterSpacing: .6),
      ),
    );
  }
}

class _OutputChip extends StatelessWidget {
  const _OutputChip(this.title, this.detail);
  final String title;
  final String detail;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 214,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 11),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCardSoft,
        border: Border.all(color: MoxiapTheme.paperLineSoft),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: MoxiapTheme.serif(size: 13, letterSpacing: 1.6)),
          const SizedBox(height: 5),
          Text(
            detail,
            style: MoxiapTheme.caption(
                size: 10.5, spacing: .2, color: MoxiapTheme.inkFaint),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 历史
class _HistoryList extends StatelessWidget {
  const _HistoryList(
      {required this.items, required this.onOpen, required this.onDelete});

  final List<DeconstructionResult> items;
  final ValueChanged<DeconstructionResult> onOpen;
  final ValueChanged<DeconstructionResult> onDelete;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          '拆 书 档 案',
          style: MoxiapTheme.caption(
              size: 10.5, spacing: 2.6, color: MoxiapTheme.inkFaint),
        ),
        const SizedBox(height: 12),
        ...items.map((r) {
          final meta = [
            if (r.genre.isNotEmpty) r.genre,
            '${r.characters.length} 人',
            '${r.timeline.length} 事件',
            '${r.sourceChars} 字',
            _dateText(r.createdAt),
          ].join(' · ');
          return Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: MoxiapTheme.paperCard,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(3),
                side: const BorderSide(color: MoxiapTheme.paperLine),
              ),
              child: InkWell(
                onTap: () => onOpen(r),
                hoverColor: MoxiapTheme.paperCardSoft,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 13, 8, 13),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              r.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MoxiapTheme.serif(
                                  size: 15, letterSpacing: 1.2),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style:
                                  MoxiapTheme.caption(size: 10.5, spacing: .5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '删除档案',
                        onPressed: () => onDelete(r),
                        icon: const Icon(Icons.delete_outline,
                            size: 17, color: MoxiapTheme.inkFaint),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          );
        }),
      ],
    );
  }
}

// ------------------------------------------------------------------ 结果头
class _ResultHeader extends StatelessWidget {
  const _ResultHeader({
    required this.result,
    required this.wide,
    required this.onExport,
    required this.onCopy,
  });

  final DeconstructionResult result;
  final bool wide;
  final ValueChanged<String> onExport;
  final VoidCallback onCopy;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (result.genre.isNotEmpty) result.genre,
      '约 ${result.sourceChars} 字',
      '${result.characters.length} 位人物',
      '${result.mainPlot.length} 个主线阶段',
      '${result.timeline.length} 个事件',
    ].join(' · ');

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          '《${result.title}》',
          style: MoxiapTheme.serif(size: wide ? 24 : 19, letterSpacing: 2),
        ),
        const SizedBox(height: 8),
        Text(meta,
            style: MoxiapTheme.caption(
                size: 11, spacing: .8, color: MoxiapTheme.inkMuted)),
        if (result.oneLiner.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            result.oneLiner,
            style: MoxiapTheme.caption(
                    size: 12, spacing: .3, color: MoxiapTheme.inkSoft)
                .copyWith(height: 1.7),
          ),
        ],
      ],
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton(
            onPressed: () => onExport('xmind'), child: const Text('Xmind')),
        OutlinedButton(
            onPressed: () => onExport('md'), child: const Text('Markdown')),
        OutlinedButton(
            onPressed: () => onExport('opml'), child: const Text('OPML')),
        OutlinedButton(
            onPressed: () => onExport('json'), child: const Text('JSON')),
        TextButton.icon(
          onPressed: onCopy,
          icon: const Icon(Icons.copy, size: 15),
          label: const Text('复制'),
        ),
      ],
    );

    return Container(
      padding: const EdgeInsets.fromLTRB(22, 20, 22, 20),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: wide
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                Expanded(child: info),
                const SizedBox(width: 20),
                Flexible(child: actions),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [info, const SizedBox(height: 16), actions],
            ),
    );
  }
}

// ------------------------------------------------------------------ 分栏
class _SectionTabs extends StatelessWidget {
  const _SectionTabs(
      {required this.index, required this.onChanged, required this.labels});

  final int index;
  final ValueChanged<int> onChanged;
  final List<String> labels;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Padding(
              padding: const EdgeInsets.only(right: 22),
              child: InkWell(
                onTap: () => onChanged(i),
                child: Padding(
                  padding: const EdgeInsets.only(bottom: 6, top: 2),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        labels[i],
                        style: TextStyle(
                          fontSize: 13.5,
                          letterSpacing: 1.6,
                          color: index == i
                              ? MoxiapTheme.cinnabar
                              : MoxiapTheme.inkMuted,
                          fontWeight:
                              index == i ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                      const SizedBox(height: 5),
                      Container(
                        height: 2,
                        width: index == i ? 22 : 0,
                        color: MoxiapTheme.cinnabar,
                      ),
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

class _ResultBody extends StatelessWidget {
  const _ResultBody({required this.result, required this.tab});

  final DeconstructionResult result;
  final int tab;

  @override
  Widget build(BuildContext context) {
    return switch (tab) {
      1 => _CharactersSection(characters: result.characters),
      2 => _MainPlotSection(items: result.mainPlot),
      3 => _SubThreadsSection(items: result.subThreads),
      4 => _TimelineSection(items: result.timeline),
      5 => _SettingsSection(items: result.settings),
      6 => _ArcsSection(items: result.arcs),
      7 => _ForeshadowSection(
          foreshadows: result.foreshadows,
          hooks: result.hooks,
        ),
      8 => _RisksSection(
          risks: result.risks, style: result.style, themes: result.themes),
      _ => _OverviewSection(result: result),
    };
  }
}

// ------------------------------------------------------------------ 各分栏
class _Panel extends StatelessWidget {
  const _Panel({required this.title, required this.child, this.hint});

  final String title;
  final Widget child;
  final String? hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text(title,
                  style: MoxiapTheme.serif(size: 15, letterSpacing: 2.2)),
              if (hint != null) ...[
                const SizedBox(width: 10),
                Flexible(
                  child: Text(
                    hint!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoxiapTheme.caption(
                        size: 10.5, spacing: .4, color: MoxiapTheme.inkFaint),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 14),
          const Divider(color: MoxiapTheme.paperLineSoft),
          const SizedBox(height: 14),
          child,
        ],
      ),
    );
  }
}

class _EmptyHint extends StatelessWidget {
  const _EmptyHint(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    return Text(
      text,
      style: MoxiapTheme.caption(
          size: 12, spacing: .4, color: MoxiapTheme.inkFaint),
    );
  }
}

class _OverviewSection extends StatelessWidget {
  const _OverviewSection({required this.result});
  final DeconstructionResult result;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          title: '一句 话 故 事',
          child: result.oneLiner.isEmpty
              ? const _EmptyHint('原文未明确')
              : Text(
                  result.oneLiner,
                  style: MoxiapTheme.serif(
                      size: 16, letterSpacing: 1, height: 1.9),
                ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: '作 品 坐 标',
          child: Wrap(
            spacing: 26,
            runSpacing: 14,
            children: [
              _Field('题材', result.genre),
              _Field('基调', result.tone),
              _Field('叙事视角', result.pov),
              _Field('目标读者', result.audience),
            ],
          ),
        ),
        if (result.sellingPoints.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '核 心 卖 点',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: result.sellingPoints
                  .map((e) => _Bullet(text: e))
                  .toList(growable: false),
            ),
          ),
        ],
        if (result.style.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '文 风 诊 断',
            child: Text(
              result.style,
              style: const TextStyle(
                  fontSize: 13, height: 1.9, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
        if (result.themes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '主 题 母 题',
            child: Wrap(
              spacing: 8,
              runSpacing: 8,
              children: result.themes
                  .map((t) => Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 9, vertical: 5),
                        decoration: BoxDecoration(
                          color: MoxiapTheme.cinnabarTint,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Text(
                          t,
                          style: const TextStyle(
                            fontSize: 11.5,
                            color: MoxiapTheme.cinnabarDeep,
                            letterSpacing: .5,
                          ),
                        ),
                      ))
                  .toList(growable: false),
            ),
          ),
        ],
      ],
    );
  }
}

class _Field extends StatelessWidget {
  const _Field(this.label, this.value);
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: MoxiapTheme.caption(
                size: 10, spacing: 2, color: MoxiapTheme.inkFaint),
          ),
          const SizedBox(height: 5),
          Text(
            value.trim().isEmpty ? '原文未明确' : value,
            style: const TextStyle(
                fontSize: 12.5, color: MoxiapTheme.inkSoft, height: 1.6),
          ),
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text, this.leading});
  final String text;
  final Widget? leading;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 9),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading ??
              Container(
                margin: const EdgeInsets.only(top: 7, right: 10),
                width: 4,
                height: 4,
                decoration: const BoxDecoration(
                  color: MoxiapTheme.cinnabar,
                  shape: BoxShape.circle,
                ),
              ),
          Expanded(
            child: Text(
              text,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.75, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _CharactersSection extends StatelessWidget {
  const _CharactersSection({required this.characters});
  final List<DcCharacter> characters;

  @override
  Widget build(BuildContext context) {
    if (characters.isEmpty) {
      return const _Panel(title: '人 物 档 案', child: _EmptyHint('原文未明确'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < characters.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _CharacterCard(character: characters[i], index: i),
        ],
      ],
    );
  }
}

class _CharacterCard extends StatelessWidget {
  const _CharacterCard({required this.character, required this.index});

  final DcCharacter character;
  final int index;

  @override
  Widget build(BuildContext context) {
    final c = character;
    final roleColor = switch (c.role) {
      '主角' => MoxiapTheme.cinnabar,
      '女主' => const Color(0xFFA85A6B),
      '反派' => const Color(0xFF4C5566),
      _ => MoxiapTheme.jade,
    };

    return Material(
      color: MoxiapTheme.paperCard,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(3),
        side: const BorderSide(color: MoxiapTheme.paperLine),
      ),
      child: Theme(
        data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
        child: ExpansionTile(
          initiallyExpanded: index < 2,
          tilePadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 4),
          childrenPadding: const EdgeInsets.fromLTRB(18, 0, 18, 16),
          iconColor: MoxiapTheme.inkFaint,
          collapsedIconColor: MoxiapTheme.inkFaint,
          title: Row(
            children: [
              Text(c.name,
                  style: MoxiapTheme.serif(size: 16, letterSpacing: 1.6)),
              if (c.role.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(color: roleColor.withValues(alpha: .5)),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: Text(
                    c.role,
                    style: TextStyle(
                        fontSize: 11, color: roleColor, letterSpacing: .5),
                  ),
                ),
              ],
            ],
          ),
          subtitle: c.identity.isEmpty
              ? null
              : Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    c.identity,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoxiapTheme.caption(size: 11, spacing: .4),
                  ),
                ),
          children: [
            _Kv(label: '性格', value: c.personality),
            _Kv(label: '背景', value: c.background),
            _Kv(label: '经历与弧线', value: c.arc),
            _Kv(label: '动机与恐惧', value: c.motivation),
            if (c.firstAppear.isNotEmpty)
              _Kv(label: '首次出场', value: c.firstAppear),
            if (c.relations.isNotEmpty)
              _Kv(label: '人物关系', value: c.relations.join('\n')),
            if (c.ending.isNotEmpty) _Kv(label: '结局', value: c.ending),
          ],
        ),
      ),
    );
  }
}

class _Kv extends StatelessWidget {
  const _Kv({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 84,
            child: Text(
              label,
              style: MoxiapTheme.caption(
                  size: 10.5, spacing: 1.2, color: MoxiapTheme.inkFaint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.8, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
      ),
    );
  }
}

class _MainPlotSection extends StatelessWidget {
  const _MainPlotSection({required this.items});
  final List<DcThread> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _Panel(title: '故 事 主 线', child: _EmptyHint('原文未明确'));
    }
    return _Panel(
      title: '故 事 主 线',
      hint: '共 ${items.length} 个阶段',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 26,
                    height: 26,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: MoxiapTheme.cinnabarTint,
                      borderRadius: BorderRadius.circular(2),
                    ),
                    child: Text(
                      '${i + 1}',
                      style: MoxiapTheme.serif(
                          size: 12, color: MoxiapTheme.cinnabar),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            if (items[i].kind.isNotEmpty) ...[
                              Text(
                                items[i].kind,
                                style: MoxiapTheme.caption(
                                  size: 10,
                                  spacing: 1.6,
                                  color: MoxiapTheme.cinnabar,
                                ),
                              ),
                              const SizedBox(width: 8),
                            ],
                            Flexible(
                              child: Text(
                                items[i].title,
                                style: MoxiapTheme.serif(
                                    size: 15, letterSpacing: 1.2),
                              ),
                            ),
                          ],
                        ),
                        if (items[i].summary.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(
                            items[i].summary,
                            style: const TextStyle(
                              fontSize: 12.5,
                              height: 1.8,
                              color: MoxiapTheme.inkSoft,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SubThreadsSection extends StatelessWidget {
  const _SubThreadsSection({required this.items});
  final List<DcThread> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _Panel(title: '暗 线', child: _EmptyHint('原文未明确'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _Panel(
            title: items[i].title.isEmpty ? '暗线 ${i + 1}' : items[i].title,
            hint: items[i].kind.isEmpty ? null : items[i].kind,
            child: Text(
              items[i].summary.isEmpty ? '原文未明确' : items[i].summary,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.85, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
      ],
    );
  }
}

class _TimelineSection extends StatelessWidget {
  const _TimelineSection({required this.items});
  final List<DcEvent> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _Panel(title: '时 间 线', child: _EmptyHint('原文未明确'));
    }
    return _Panel(
      title: '时 间 线',
      hint: '共 ${items.length} 个事件',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (var i = 0; i < items.length; i++)
            Padding(
              padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 40,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        '${items[i].order > 0 ? items[i].order : i + 1}'
                            .padLeft(2, '0'),
                        style: MoxiapTheme.serif(
                          size: 13,
                          color: MoxiapTheme.cinnabar,
                          letterSpacing: 1,
                        ),
                      ),
                    ),
                  ),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        if (items[i].when.isNotEmpty)
                          Text(
                            items[i].when,
                            style: MoxiapTheme.caption(
                              size: 10,
                              spacing: 1.2,
                              color: MoxiapTheme.inkFaint,
                            ),
                          ),
                        const SizedBox(height: 3),
                        Text(
                          items[i].event,
                          style: MoxiapTheme.serif(
                              size: 14, letterSpacing: .8, height: 1.7),
                        ),
                        if (items[i].cause.isNotEmpty) ...[
                          const SizedBox(height: 5),
                          Text(
                            '起因：${items[i].cause}',
                            style: MoxiapTheme.caption(
                              size: 11,
                              spacing: .3,
                              color: MoxiapTheme.inkMuted,
                            ).copyWith(height: 1.6),
                          ),
                        ],
                        if (items[i].effect.isNotEmpty) ...[
                          const SizedBox(height: 3),
                          Text(
                            '影响：${items[i].effect}',
                            style: MoxiapTheme.caption(
                              size: 11,
                              spacing: .3,
                              color: MoxiapTheme.inkMuted,
                            ).copyWith(height: 1.6),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.items});
  final List<DcSetting> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _Panel(title: '世 界 观 设 定', child: _EmptyHint('原文未明确'));
    }
    final grouped = <String, List<DcSetting>>{};
    for (final s in items) {
      grouped
          .putIfAbsent(s.category.isEmpty ? '其他' : s.category, () => [])
          .add(s);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: grouped.entries.map((entry) {
        return Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: _Panel(
            title: entry.key,
            hint: '${entry.value.length} 条',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: entry.value.map((s) {
                return Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(s.name,
                          style:
                              MoxiapTheme.serif(size: 14, letterSpacing: 1.2)),
                      if (s.detail.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          s.detail,
                          style: const TextStyle(
                            fontSize: 12,
                            height: 1.8,
                            color: MoxiapTheme.inkSoft,
                          ),
                        ),
                      ],
                    ],
                  ),
                );
              }).toList(growable: false),
            ),
          ),
        );
      }).toList(growable: false),
    );
  }
}

class _ArcsSection extends StatelessWidget {
  const _ArcsSection({required this.items});
  final List<DcArc> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) {
      return const _Panel(title: '分 卷 大 纲', child: _EmptyHint('原文未明确'));
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 12),
          _Panel(
            title: items[i].title,
            hint: '${items[i].beats.length} 个节拍',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (items[i].summary.isNotEmpty) ...[
                  Text(
                    items[i].summary,
                    style: const TextStyle(
                      fontSize: 12.5,
                      height: 1.85,
                      color: MoxiapTheme.inkSoft,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                ...items[i].beats.map(
                      (b) => _Bullet(
                        text: b.summary.isEmpty
                            ? b.title
                            : '${b.title}：${b.summary}',
                      ),
                    ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _ForeshadowSection extends StatelessWidget {
  const _ForeshadowSection({required this.foreshadows, required this.hooks});

  final List<DcForeshadow> foreshadows;
  final List<String> hooks;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          title: '伏 笔 与 回 收',
          hint: '${foreshadows.length} 条',
          child: foreshadows.isEmpty
              ? const _EmptyHint('原文未明确')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: foreshadows.map((f) {
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 14),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Container(
                                margin: const EdgeInsets.only(top: 7, right: 8),
                                width: 4,
                                height: 4,
                                decoration: const BoxDecoration(
                                  color: MoxiapTheme.cinnabar,
                                  shape: BoxShape.circle,
                                ),
                              ),
                              Expanded(
                                child: Text(
                                  f.setup,
                                  style: const TextStyle(
                                    fontSize: 12.5,
                                    height: 1.75,
                                    color: MoxiapTheme.ink,
                                  ),
                                ),
                              ),
                              if (f.status.isNotEmpty) ...[
                                const SizedBox(width: 8),
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: f.status.contains('未')
                                        ? MoxiapTheme.cinnabarTint
                                        : MoxiapTheme.jadeTint,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Text(
                                    f.status,
                                    style: TextStyle(
                                      fontSize: 11,
                                      color: f.status.contains('未')
                                          ? MoxiapTheme.cinnabarDeep
                                          : MoxiapTheme.jade,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          if (f.payoff.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.only(left: 12, top: 4),
                              child: Text(
                                '回收：${f.payoff}',
                                style: MoxiapTheme.caption(
                                  size: 11,
                                  spacing: .3,
                                  color: MoxiapTheme.inkMuted,
                                ).copyWith(height: 1.6),
                              ),
                            ),
                        ],
                      ),
                    );
                  }).toList(growable: false),
                ),
        ),
        const SizedBox(height: 12),
        _Panel(
          title: '钩 子 与 爽 点',
          hint: '${hooks.length} 条',
          child: hooks.isEmpty
              ? const _EmptyHint('原文未明确')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: hooks
                      .map((h) => _Bullet(text: h))
                      .toList(growable: false),
                ),
        ),
      ],
    );
  }
}

class _RisksSection extends StatelessWidget {
  const _RisksSection(
      {required this.risks, required this.style, required this.themes});

  final List<String> risks;
  final String style;
  final List<String> themes;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Panel(
          title: '结 构 与 节 奏 风 险',
          hint: '${risks.length} 条',
          child: risks.isEmpty
              ? const _EmptyHint('原文未明确')
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: risks
                      .map((r) => _Bullet(
                            text: r,
                            leading: Container(
                              margin: const EdgeInsets.only(top: 6, right: 9),
                              width: 5,
                              height: 5,
                              color: MoxiapTheme.cinnabar,
                            ),
                          ))
                      .toList(growable: false),
                ),
        ),
        if (style.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '文 风 要 点',
            child: Text(
              style,
              style: const TextStyle(
                  fontSize: 12.5, height: 1.85, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
        if (themes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '可 复 用 的 主 题',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children:
                  themes.map((t) => _Bullet(text: t)).toList(growable: false),
            ),
          ),
        ],
      ],
    );
  }
}

String _dateText(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
