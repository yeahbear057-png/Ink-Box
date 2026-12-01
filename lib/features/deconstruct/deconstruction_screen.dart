import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/deconstruction_source.dart';
import '../../domain/deconstruct/deconstruction_models.dart';
import '../../providers/app_providers.dart';
import '../../services/ai_service.dart';
import '../../services/deconstruction_service.dart';
import '../../services/deconstruction_store.dart';
import '../../services/text_extract.dart';
import 'deconstruction_exporter.dart';

/// 拆书：导入全文 → AI 拆解人物/主线/暗线/时间线/设定/大纲 → 导出通用格式。
class DeconstructionScreen extends ConsumerStatefulWidget {
  const DeconstructionScreen({super.key});

  @override
  ConsumerState<DeconstructionScreen> createState() => _DeconstructionScreenState();
}

class _DeconstructionScreenState extends ConsumerState<DeconstructionScreen> {
  final _store = DeconstructionStore();

  bool _busy = false;
  double _progress = 0;
  String _status = '';
  String? _error;
  DeconstructionResult? _result;
  List<DeconstructionResult> _history = const [];
  int _tab = 0;
  ExtractedText? _lastSource;

  @override
  void initState() {
    super.initState();
    _loadHistory();
  }

  Future<void> _loadHistory() async {
    final list = await _store.list();
    if (!mounted) return;
    setState(() => _history = list);
  }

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
        extracted = TextExtractor.fromBytes(await file.readAsBytes(), file.name);
      }
    } catch (e) {
      _snack('读取文件失败：$e');
      return;
    }

    if (!extracted.ok) {
      _snack(extracted.error ?? '这个文件没有可解析的正文。');
      return;
    }
    _lastSource = extracted;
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
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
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
    _lastSource = extracted;
    await _confirmAndAnalyze(extracted);
  }

  Future<void> _confirmAndAnalyze(ExtractedText source) async {
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      _snack('请先在「设置 → AI 模型配置」中配置模型与 API Key。');
      return;
    }

    if (!mounted) return;
    final chars = source.text.replaceAll(RegExp(r'\s'), '').length;
    final proceed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('开始拆解'),
        content: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('来源：${source.sourceName}（${source.format}）'),
            const SizedBox(height: 6),
            Text('正文约 $chars 字，将按章节均匀抽样分段提炼，再汇总为结构化拆解。'),
            const SizedBox(height: 10),
            Text(
              '提示：原文越长调用越多，单次可能在几分钟内完成；请确认当前模型支持长输出。',
              style: MoxiapTheme.caption(size: 11.5, spacing: .4, color: MoxiapTheme.inkFaint),
            ),
            if ((source.warning ?? '').isNotEmpty) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: MoxiapTheme.cinnabarTint,
                  borderRadius: BorderRadius.circular(3),
                ),
                child: Text(
                  source.warning!,
                  style: const TextStyle(fontSize: 12, color: MoxiapTheme.cinnabarDeep, height: 1.5),
                ),
              ),
            ],
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('开始')),
        ],
      ),
    );
    if (proceed != true) return;

    await _analyze(source, config.model);
  }

  Future<void> _analyze(ExtractedText source, String modelName) async {
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null) {
      _snack('AI 配置已失效，请重新配置模型。');
      return;
    }
    final user = await ref.read(currentUserProvider.future);
    if (!mounted) return;

    setState(() {
      _busy = true;
      _progress = 0;
      _status = '准备中（$modelName）';
      _error = null;
      _result = null;
    });

    try {
      final service = DeconstructionService(ref.read(aiServiceProvider));
      final result = await service.analyze(
        text: source.text,
        sourceName: source.sourceName,
        config: config,
        userId: user?.id ?? 'anonymous',
        onProgress: (status, progress) {
          if (!mounted) return;
          setState(() {
            _status = status;
            _progress = progress.clamp(0, 1);
          });
        },
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        _tab = 0;
        _busy = false;
        _progress = 1;
        _status = '完成';
      });
      await _loadHistory();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = e is AiException ? e.message : e.toString();
      });
    }
  }

  Future<void> _openHistory(DeconstructionResult r) async {
    setState(() {
      _result = r;
      _tab = 0;
      _error = null;
    });
  }

  Future<void> _deleteHistory(DeconstructionResult r) async {
    await _store.delete(r.id);
    if (!mounted) return;
    if (_result?.id == r.id) setState(() => _result = null);
    await _loadHistory();
  }

  // ---------------------------------------------------------------- 导出
  Future<void> _export(String format) async {
    final r = _result;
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
    final r = _result;
    if (r == null) return;
    Clipboard.setData(ClipboardData(text: DeconstructionExporter.buildMarkdown(r)));
    _snack('拆解报告（Markdown）已复制');
  }

  void _snack(String message, {bool long = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, maxLines: long ? 3 : 2, overflow: TextOverflow.ellipsis),
        duration: Duration(seconds: long ? 6 : 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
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
                _Header(
                  wide: wide,
                  onImport: _busy ? null : _importFile,
                  onPaste: _busy ? null : _pasteText,
                  onReset: _result == null
                      ? null
                      : () => setState(() {
                            _result = null;
                            _error = null;
                          }),
                ),
                const SizedBox(height: 26),
                if (_busy) _ProgressCard(status: _status, progress: _progress),
                if (!_busy && _error != null)
                  _ErrorCard(
                    message: _error!,
                    onRetry: _lastSource == null
                        ? null
                        : () => _analyze(_lastSource!, '上次配置'),
                  ),
                if (!_busy && _result != null) ...[
                  _ResultHeader(
                    result: _result!,
                    wide: wide,
                    onExport: _export,
                    onCopy: _copyMarkdown,
                  ),
                  const SizedBox(height: 18),
                  _SectionTabs(
                    index: _tab,
                    onChanged: (i) => setState(() => _tab = i),
                    labels: const ['概览', '人物', '主线', '暗线', '时间线', '设定', '大纲', '伏笔', '风险'],
                  ),
                  const SizedBox(height: 18),
                  _ResultBody(result: _result!, tab: _tab),
                ],
                if (!_busy && _result == null) ...[
                  _IntroCard(wide: wide, onImport: _importFile, onPaste: _pasteText),
                  if (_history.isNotEmpty) ...[
                    const SizedBox(height: 30),
                    _HistoryList(
                      items: _history,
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

// ------------------------------------------------------------------ 顶部
class _Header extends StatelessWidget {
  const _Header({
    required this.wide,
    required this.onImport,
    required this.onPaste,
    required this.onReset,
  });

  final bool wide;
  final VoidCallback? onImport;
  final VoidCallback? onPaste;
  final VoidCallback? onReset;

  @override
  Widget build(BuildContext context) {
    final title = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('拆书', style: MoxiapTheme.serif(size: wide ? 34 : 27, letterSpacing: wide ? 10 : 6)),
        const SizedBox(height: 10),
        Text(
          '导 入 全 文 · A I 拆 解 人 物 / 主 线 / 暗 线 / 时 间 线 · 导 出 通 用 大 纲',
          style: MoxiapTheme.caption(size: 11, spacing: 1.2, color: MoxiapTheme.inkFaint),
        ),
      ],
    );

    final actions = Wrap(
      spacing: 10,
      runSpacing: 8,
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
        if (onReset != null)
          TextButton(onPressed: onReset, child: const Text('重新拆解')),
      ],
    );

    return wide
        ? Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [title, const Spacer(), actions],
          )
        : Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [title, const SizedBox(height: 16), actions],
          );
  }
}

// ------------------------------------------------------------------ 进度
class _ProgressCard extends StatelessWidget {
  const _ProgressCard({required this.status, required this.progress});

  final String status;
  final double progress;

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
              Text('正在拆解', style: MoxiapTheme.serif(size: 16, letterSpacing: 3)),
              const Spacer(),
              Text(
                '${(progress * 100).round()}%',
                style: MoxiapTheme.caption(size: 11.5, spacing: .6, color: MoxiapTheme.inkMuted),
              ),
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
            style: MoxiapTheme.caption(size: 11.5, spacing: .6, color: MoxiapTheme.inkSoft),
          ),
          const SizedBox(height: 6),
          Text(
            '长文会抽样分段提炼后汇总，请勿关闭页面。',
            style: MoxiapTheme.caption(size: 10.5, spacing: .4, color: MoxiapTheme.inkFaint),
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
              const Icon(Icons.error_outline, size: 16, color: MoxiapTheme.cinnabar),
              const SizedBox(width: 8),
              Text(
                '拆解失败',
                style: MoxiapTheme.serif(size: 14, color: MoxiapTheme.cinnabarDeep, letterSpacing: 2),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Text(message, style: const TextStyle(fontSize: 12.5, height: 1.6, color: MoxiapTheme.inkSoft)),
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
  const _IntroCard({required this.wide, required this.onImport, required this.onPaste});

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
            style: MoxiapTheme.caption(size: 12, spacing: .4, color: MoxiapTheme.inkMuted)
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
            style: MoxiapTheme.caption(size: 10.5, spacing: .3, color: MoxiapTheme.inkFaint),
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
            style: MoxiapTheme.caption(size: 10.5, spacing: 2.6, color: MoxiapTheme.inkFaint),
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
        style: const TextStyle(fontSize: 10.5, color: MoxiapTheme.inkMuted, letterSpacing: .6),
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
            style: MoxiapTheme.caption(size: 10.5, spacing: .2, color: MoxiapTheme.inkFaint),
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 历史
class _HistoryList extends StatelessWidget {
  const _HistoryList({required this.items, required this.onOpen, required this.onDelete});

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
          style: MoxiapTheme.caption(size: 10.5, spacing: 2.6, color: MoxiapTheme.inkFaint),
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
                              style: MoxiapTheme.serif(size: 15, letterSpacing: 1.2),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              meta,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: MoxiapTheme.caption(size: 10.5, spacing: .5),
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: '删除档案',
                        onPressed: () => onDelete(r),
                        icon: const Icon(Icons.delete_outline, size: 17, color: MoxiapTheme.inkFaint),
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
        Text(meta, style: MoxiapTheme.caption(size: 11, spacing: .8, color: MoxiapTheme.inkMuted)),
        if (result.oneLiner.isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            result.oneLiner,
            style: MoxiapTheme.caption(size: 12, spacing: .3, color: MoxiapTheme.inkSoft)
                .copyWith(height: 1.7),
          ),
        ],
      ],
    );

    final actions = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        OutlinedButton(onPressed: () => onExport('xmind'), child: const Text('Xmind')),
        OutlinedButton(onPressed: () => onExport('md'), child: const Text('Markdown')),
        OutlinedButton(onPressed: () => onExport('opml'), child: const Text('OPML')),
        OutlinedButton(onPressed: () => onExport('json'), child: const Text('JSON')),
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
              children: [Expanded(child: info), const SizedBox(width: 16), actions],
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
  const _SectionTabs({required this.index, required this.onChanged, required this.labels});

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
                          color: index == i ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
                          fontWeight: index == i ? FontWeight.w600 : FontWeight.w400,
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
      8 => _RisksSection(risks: result.risks, style: result.style, themes: result.themes),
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
              Text(title, style: MoxiapTheme.serif(size: 15, letterSpacing: 2.2)),
              if (hint != null) ...[
                const SizedBox(width: 10),
                Text(
                  hint!,
                  style: MoxiapTheme.caption(size: 10.5, spacing: .4, color: MoxiapTheme.inkFaint),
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
      style: MoxiapTheme.caption(size: 12, spacing: .4, color: MoxiapTheme.inkFaint),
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
                  style: MoxiapTheme.serif(size: 16, letterSpacing: 1, height: 1.9),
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
              style: const TextStyle(fontSize: 13, height: 1.9, color: MoxiapTheme.inkSoft),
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
                        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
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
            style: MoxiapTheme.caption(size: 10, spacing: 2, color: MoxiapTheme.inkFaint),
          ),
          const SizedBox(height: 5),
          Text(
            value.trim().isEmpty ? '原文未明确' : value,
            style: const TextStyle(fontSize: 12.5, color: MoxiapTheme.inkSoft, height: 1.6),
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
              style: const TextStyle(fontSize: 12.5, height: 1.75, color: MoxiapTheme.inkSoft),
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

    return Container(
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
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
              Text(c.name, style: MoxiapTheme.serif(size: 16, letterSpacing: 1.6)),
              if (c.role.isNotEmpty) ...[
                const SizedBox(width: 8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                  decoration: BoxDecoration(
                    border: Border.all(color: roleColor.withValues(alpha: .5)),
                    borderRadius: BorderRadius.circular(2),
                  ),
                  child: Text(
                    c.role,
                    style: TextStyle(fontSize: 10, color: roleColor, letterSpacing: .5),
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
            if (c.firstAppear.isNotEmpty) _Kv(label: '首次出场', value: c.firstAppear),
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
              style: MoxiapTheme.caption(size: 10.5, spacing: 1.2, color: MoxiapTheme.inkFaint),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12.5, height: 1.8, color: MoxiapTheme.inkSoft),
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
                      style: MoxiapTheme.serif(size: 12, color: MoxiapTheme.cinnabar),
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
                                style: MoxiapTheme.serif(size: 15, letterSpacing: 1.2),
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
              style: const TextStyle(fontSize: 12.5, height: 1.85, color: MoxiapTheme.inkSoft),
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
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SizedBox(
                    width: 46,
                    child: Column(
                      children: [
                        Text(
                          '${items[i].order > 0 ? items[i].order : i + 1}'.padLeft(2, '0'),
                          style: MoxiapTheme.serif(
                            size: 13,
                            color: MoxiapTheme.cinnabar,
                            letterSpacing: 1,
                          ),
                        ),
                        if (i != items.length - 1)
                          Expanded(
                            child: Container(
                              width: 1,
                              margin: const EdgeInsets.symmetric(vertical: 6),
                              color: MoxiapTheme.paperLine,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Padding(
                      padding: EdgeInsets.only(bottom: i == items.length - 1 ? 0 : 18),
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
                            style: MoxiapTheme.serif(size: 14, letterSpacing: .8, height: 1.7),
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
      grouped.putIfAbsent(s.category.isEmpty ? '其他' : s.category, () => []).add(s);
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
                      Text(s.name, style: MoxiapTheme.serif(size: 14, letterSpacing: 1.2)),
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
                    text: b.summary.isEmpty ? b.title : '${b.title}：${b.summary}',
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
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: f.status.contains('未')
                                        ? MoxiapTheme.cinnabarTint
                                        : MoxiapTheme.jadeTint,
                                    borderRadius: BorderRadius.circular(2),
                                  ),
                                  child: Text(
                                    f.status,
                                    style: TextStyle(
                                      fontSize: 9.5,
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
                  children: hooks.map((h) => _Bullet(text: h)).toList(growable: false),
                ),
        ),
      ],
    );
  }
}

class _RisksSection extends StatelessWidget {
  const _RisksSection({required this.risks, required this.style, required this.themes});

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
              style: const TextStyle(fontSize: 12.5, height: 1.85, color: MoxiapTheme.inkSoft),
            ),
          ),
        ],
        if (themes.isNotEmpty) ...[
          const SizedBox(height: 12),
          _Panel(
            title: '可 复 用 的 主 题',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: themes.map((t) => _Bullet(text: t)).toList(growable: false),
            ),
          ),
        ],
      ],
    );
  }
}

String _dateText(DateTime d) =>
    '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
