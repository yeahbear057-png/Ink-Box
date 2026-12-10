import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/chapter.dart';
import '../../domain/kernel/creation_kernel.dart';
import '../../providers/app_providers.dart';
import '../../providers/editor_prefs.dart';
import '../../services/ai_service.dart';
import 'first_line_indent.dart';

class _AiRequest {
  final int maxTokens;
  final String instruction;
  _AiRequest({required this.maxTokens, required this.instruction});
}

class EditorScreen extends ConsumerStatefulWidget {
  final Book book;
  const EditorScreen({super.key, required this.book});

  @override
  ConsumerState<EditorScreen> createState() => _EditorScreenState();
}

class _EditorScreenState extends ConsumerState<EditorScreen> {
  final _titleController = TextEditingController();
  final _contentController = TextEditingController();
  List<Chapter> _chapters = [];
  Chapter? _current;
  bool _loading = true;
  bool _aiBusy = false;
  bool _showPreview = false;
  String _aiPreview = '';

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _titleController.dispose();
    _contentController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final repo = ref.read(repositoryProvider);
    var chapters = await repo.getChapters(widget.book.id);
    if (chapters.isEmpty) {
      final chapter = Chapter(
        id: repo.newId(),
        bookId: widget.book.id,
        title: '第一章',
        orderIndex: 0,
        updatedAt: DateTime.now(),
      );
      await repo.saveChapter(chapter);
      chapters = [chapter];
    }
    if (!mounted) return;
    setState(() {
      _chapters = chapters;
      _current = chapters.first;
      _titleController.text = chapters.first.title;
      _contentController.text = chapters.first.content;
      _loading = false;
    });
  }

  Future<void> _save({bool silent = false}) async {
    if (_current == null) return;
    final updated = _current!.copyWith(
      title: _titleController.text.trim().isEmpty
          ? '未命名章节'
          : _titleController.text.trim(),
      content: _contentController.text,
      updatedAt: DateTime.now(),
    );
    await ref.read(repositoryProvider).saveChapter(updated);
    final index = _chapters.indexWhere((c) => c.id == updated.id);
    if (!mounted) return;
    setState(() {
      if (index >= 0) _chapters[index] = updated;
      _current = updated;
    });
    ref.invalidate(booksProvider);
    if (!silent) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存')));
    }
  }

  Future<void> _switchChapter(Chapter chapter) async {
    await _save(silent: true);
    if (!mounted) return;
    setState(() {
      _current = chapter;
      _titleController.text = chapter.title;
      _contentController.text = chapter.content;
      _showPreview = false;
      _aiPreview = '';
    });
  }

  Future<void> _addChapter() async {
    final repo = ref.read(repositoryProvider);
    final chapter = Chapter(
      id: repo.newId(),
      bookId: widget.book.id,
      title: '第${_chapters.length + 1}章',
      orderIndex: _chapters.length,
      updatedAt: DateTime.now(),
    );
    await repo.saveChapter(chapter);
    if (!mounted) return;
    setState(() => _chapters.add(chapter));
    await _switchChapter(chapter);
  }

  Future<void> _deleteChapter(Chapter chapter) async {
    if (_chapters.length <= 1) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('至少保留一个章节')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除章节'),
        content: Text('确定删除「${chapter.title}」？'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: Colors.red),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(repositoryProvider).deleteChapter(chapter.id);
    if (!mounted) return;
    setState(() => _chapters.removeWhere((c) => c.id == chapter.id));
    if (_current?.id == chapter.id) {
      await _switchChapter(_chapters.first);
    }
  }

  Future<void> _aiContinue() async {
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null ||
        config.apiKey.trim().isEmpty ||
        config.baseUrl.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('请先在「设置 → AI 模型配置」中添加模型与 API Key')),
        );
      }
      return;
    }
    final request = await showModalBottomSheet<_AiRequest>(
      context: context,
      isScrollControlled: true,
      builder: (_) => const _AiContinueSheet(),
    );
    if (request == null) return;

    final user = await ref.read(currentUserProvider.future);
    final kernel = CreationKernel(widget.book);
    final text = _contentController.text;
    final recent =
        text.length > 1500 ? text.substring(text.length - 1500) : text;

    if (!mounted) return;
    setState(() {
      _aiBusy = true;
      _aiPreview = '';
      _showPreview = true;
    });

    final buffer = StringBuffer();
    try {
      await for (final chunk in ref.read(aiServiceProvider).chatStream(
            config: config,
            messages: [
              ChatMessage.system(kernel.systemPrompt),
              ChatMessage.user(kernel.continuationPrompt(
                recentText: recent,
                instruction: request.instruction,
                targetWords: request.maxTokens,
              )),
            ],
            userId: user?.id ?? 'anonymous',
            maxTokens: request.maxTokens,
          )) {
        buffer.write(chunk);
        if (!mounted) return;
        setState(() => _aiPreview = buffer.toString());
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('AI 续写失败：$e')));
      }
    }
    if (mounted) setState(() => _aiBusy = false);
  }

  void _insertAiText() {
    final existing = _contentController.text;
    final separator = existing.isEmpty ? '' : '\n\n';
    _contentController.text = existing + separator + _aiPreview.trim();
    setState(() {
      _showPreview = false;
      _aiPreview = '';
    });
    _save(silent: true);
  }

  /// 「应用到本章」：给当前章节的每一段补首行缩进。
  Future<void> _applyIndent() async {
    final before = _contentController.text;
    final after = applyFirstLineIndent(before);
    if (after == before) {
      _snack('本章段落已经都有缩进了');
      return;
    }
    final selection = _contentController.selection;
    _contentController.value = TextEditingValue(
      text: after,
      selection: selection.isValid
          ? TextSelection.collapsed(
              offset: selection.baseOffset.clamp(0, after.length))
          : const TextSelection.collapsed(offset: 0),
    );
    await _save(silent: true);
    if (mounted) _snack('已为本章每一段加上首行缩进');
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  Future<void> _openEditorSettings() async {
    final current = ref.read(editorPrefsProvider);
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (_) => _EditorSettingsSheet(
        initial: current,
        onChanged: (value) =>
            ref.read(editorPrefsProvider.notifier).update(value),
        onApplyIndent: _applyIndent,
      ),
    );
  }

  Widget _chapterList({bool embedded = false}) {
    return Column(
      children: [
        if (embedded)
          Container(
            padding: const EdgeInsets.all(12),
            alignment: Alignment.centerLeft,
            child: Text('章节', style: Theme.of(context).textTheme.titleMedium),
          )
        else
          const DrawerHeader(
            child:
                Icon(Icons.auto_stories, size: 48, color: MoxiapTheme.cinnabar),
          ),
        Expanded(
          child: ListView.builder(
            itemCount: _chapters.length,
            itemBuilder: (context, index) {
              final chapter = _chapters[index];
              final selected = chapter.id == _current?.id;
              return ListTile(
                selected: selected,
                selectedTileColor: MoxiapTheme.cinnabar.withOpacity(0.08),
                title: Text(chapter.title,
                    maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${chapter.wordCount} 字'),
                onTap: () {
                  if (!embedded && Navigator.canPop(context))
                    Navigator.pop(context);
                  _switchChapter(chapter);
                },
                onLongPress: () => _deleteChapter(chapter),
              );
            },
          ),
        ),
        ListTile(
          leading: const Icon(Icons.add),
          title: const Text('新增章节'),
          onTap: () {
            if (!embedded && Navigator.canPop(context)) Navigator.pop(context);
            _addChapter();
          },
        ),
      ],
    );
  }

  Widget _previewPanel() {
    return Container(
      margin: const EdgeInsets.fromLTRB(12, 0, 12, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MoxiapTheme.cinnabar.withOpacity(0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MoxiapTheme.cinnabar.withOpacity(0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              Icon(Icons.auto_awesome, size: 18, color: MoxiapTheme.cinnabar),
              const SizedBox(width: 6),
              Text('AI 续写预览',
                  style: TextStyle(
                      fontWeight: FontWeight.bold,
                      color: MoxiapTheme.cinnabar)),
              const Spacer(),
              if (_aiBusy)
                const SizedBox(
                  height: 16,
                  width: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              IconButton(
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => setState(() => _showPreview = false),
              ),
            ],
          ),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180, minHeight: 40),
            child: SingleChildScrollView(
              child: Text(_aiPreview.isEmpty ? '正在生成…' : _aiPreview),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              TextButton(
                onPressed: () => setState(() => _aiPreview = ''),
                child: const Text('重新生成'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _aiBusy || _aiPreview.isEmpty ? null : _insertAiText,
                icon: const Icon(Icons.add),
                label: const Text('插入正文'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: Text(widget.book.title)),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final prefs = ref.watch(editorPrefsProvider);
    final paperBg = Color(prefs.paper.background);
    final paperFg = Color(prefs.paper.foreground);
    final writingFont =
        prefs.serif ? MoxiapTheme.serifFamily : MoxiapTheme.serifFallback.last;

    final editor = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _titleController,
            style: TextStyle(
              fontFamily: writingFont,
              fontSize: prefs.fontSize + 4,
              color: paperFg,
              fontWeight: FontWeight.w600,
              letterSpacing: 1,
            ),
            decoration: InputDecoration(
              labelText: '章节标题',
              labelStyle: TextStyle(color: paperFg.withValues(alpha: .45)),
              border: InputBorder.none,
              filled: false,
            ),
          ),
        ),
        Expanded(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: TextField(
              controller: _contentController,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              cursorColor: MoxiapTheme.cinnabar,
              inputFormatters:
                  prefs.indent ? [FirstLineIndentFormatter()] : null,
              decoration: InputDecoration(
                hintText: '在此落笔…',
                hintStyle: TextStyle(
                  color: paperFg.withValues(alpha: .35),
                  fontSize: prefs.fontSize,
                ),
                border: InputBorder.none,
                filled: false,
              ),
              style: TextStyle(
                height: prefs.lineHeight,
                fontSize: prefs.fontSize,
                color: paperFg,
                fontFamily: writingFont,
                letterSpacing: .2,
              ),
            ),
          ),
        ),
        if (_showPreview) _previewPanel(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border:
                Border(top: BorderSide(color: Theme.of(context).dividerColor)),
          ),
          child: Row(
            children: [
              Text('${_current?.wordCount ?? 0} 字'),
              const Spacer(),
              TextButton.icon(
                onPressed: _save,
                icon: const Icon(Icons.save_outlined),
                label: const Text('保存'),
              ),
              const SizedBox(width: 8),
              FilledButton.icon(
                onPressed: _aiBusy ? null : _aiContinue,
                icon: const Icon(Icons.auto_awesome),
                label: const Text('AI 续写'),
              ),
            ],
          ),
        ),
      ],
    );

    return Scaffold(
      appBar: AppBar(
        title: Text(widget.book.title),
        actions: [
          IconButton(
            tooltip: '码字设置',
            icon: const Icon(Icons.tune, size: 20),
            onPressed: _openEditorSettings,
          ),
        ],
      ),
      drawer: _isDesktop ? null : Drawer(child: _chapterList()),
      body: ColoredBox(
        color: paperBg,
        child: _isDesktop
            ? Row(
                children: [
                  Container(
                    color: Theme.of(context).colorScheme.surface,
                    child: SizedBox(
                        width: 220, child: _chapterList(embedded: true)),
                  ),
                  const VerticalDivider(width: 1),
                  Expanded(child: editor),
                ],
              )
            : editor,
      ),
    );
  }
}

/// 码字设置：字号、行距、背景、字体与首行缩进。
class _EditorSettingsSheet extends StatefulWidget {
  const _EditorSettingsSheet({
    required this.initial,
    required this.onChanged,
    required this.onApplyIndent,
  });

  final EditorPrefs initial;
  final ValueChanged<EditorPrefs> onChanged;
  final Future<void> Function() onApplyIndent;

  @override
  State<_EditorSettingsSheet> createState() => _EditorSettingsSheetState();
}

class _EditorSettingsSheetState extends State<_EditorSettingsSheet> {
  late EditorPrefs _prefs = widget.initial;

  void _update(EditorPrefs value) {
    setState(() => _prefs = value);
    widget.onChanged(value);
  }

  @override
  Widget build(BuildContext context) {
    final bg = Color(_prefs.paper.background);
    final fg = Color(_prefs.paper.foreground);
    final font =
        _prefs.serif ? MoxiapTheme.serifFamily : MoxiapTheme.serifFallback.last;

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
                  Text('码字设置',
                      style: MoxiapTheme.serif(size: 17, letterSpacing: 2)),
                  const Spacer(),
                  TextButton(
                    onPressed: () => _update(const EditorPrefs()),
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
                  '夜色像一层薄墨，慢慢浸过窗纸。\n他提笔，写下今天的第一句话。',
                  style: TextStyle(
                    fontFamily: font,
                    fontSize: _prefs.fontSize,
                    height: _prefs.lineHeight,
                    color: fg,
                    letterSpacing: .2,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              _SettingRow(
                label: '字号',
                value: _prefs.fontSize.toStringAsFixed(0),
                child: Slider(
                  value: _prefs.fontSize,
                  min: EditorPrefs.minFontSize,
                  max: EditorPrefs.maxFontSize,
                  divisions: 13,
                  label: _prefs.fontSize.toStringAsFixed(0),
                  onChanged: (v) => _update(_prefs.copyWith(fontSize: v)),
                ),
              ),
              _SettingRow(
                label: '行距',
                value: _prefs.lineHeight.toStringAsFixed(1),
                child: Slider(
                  value: _prefs.lineHeight,
                  min: EditorPrefs.minLineHeight,
                  max: EditorPrefs.maxLineHeight,
                  divisions: 12,
                  label: _prefs.lineHeight.toStringAsFixed(1),
                  onChanged: (v) => _update(_prefs.copyWith(lineHeight: v)),
                ),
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
                      onTap: () => _update(_prefs.copyWith(paper: paper)),
                      borderRadius: BorderRadius.circular(3),
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        decoration: BoxDecoration(
                          color: Color(paper.background),
                          border: Border.all(
                            color: _prefs.paper == paper
                                ? MoxiapTheme.cinnabar
                                : MoxiapTheme.paperLine,
                            width: _prefs.paper == paper ? 1.4 : 1,
                          ),
                          borderRadius: BorderRadius.circular(3),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (_prefs.paper == paper) ...[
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
              const SizedBox(height: 14),
              Row(
                children: [
                  Text(
                    '字体',
                    style: MoxiapTheme.caption(
                      size: 11.5,
                      spacing: .6,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const SizedBox(width: 10),
                  ChoiceChip(
                    label: const Text('宋体'),
                    selected: _prefs.serif,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _update(_prefs.copyWith(serif: true)),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: const Text('黑体'),
                    selected: !_prefs.serif,
                    visualDensity: VisualDensity.compact,
                    onSelected: (_) => _update(_prefs.copyWith(serif: false)),
                  ),
                ],
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('首行缩进'),
                subtitle: const Text('回车后自动补两个全角空格；粘贴的旧段落可用下面的按钮统一处理'),
                value: _prefs.indent,
                onChanged: (v) => _update(_prefs.copyWith(indent: v)),
              ),
              OutlinedButton.icon(
                onPressed: () async {
                  await widget.onApplyIndent();
                },
                icon: const Icon(Icons.format_indent_increase, size: 17),
                label: const Text('应用到本章所有段落'),
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

class _SettingRow extends StatelessWidget {
  const _SettingRow(
      {required this.label, required this.value, required this.child});

  final String label;
  final String value;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text(
              label,
              style: MoxiapTheme.caption(
                size: 11.5,
                spacing: .6,
                color: MoxiapTheme.inkFaint,
              ),
            ),
            const Spacer(),
            Text(value, style: const TextStyle(fontSize: 12)),
          ],
        ),
        child,
      ],
    );
  }
}

class _AiContinueSheet extends StatefulWidget {
  const _AiContinueSheet();

  @override
  State<_AiContinueSheet> createState() => _AiContinueSheetState();
}

class _AiContinueSheetState extends State<_AiContinueSheet> {
  final _instructionController = TextEditingController();
  int _tokens = 800;

  @override
  void dispose() {
    _instructionController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(
        left: 20,
        right: 20,
        top: 20,
        bottom: MediaQuery.of(context).viewInsets.bottom + 20,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('AI 续写', style: Theme.of(context).textTheme.titleLarge),
          const SizedBox(height: 16),
          TextField(
            controller: _instructionController,
            maxLines: 3,
            decoration: const InputDecoration(
              labelText: '续写要求（可选）',
              hintText: '例如：主角突破境界，引入一位新的对手',
            ),
          ),
          const SizedBox(height: 16),
          Text('目标篇幅：约 $_tokens tokens'),
          Slider(
            value: _tokens.toDouble(),
            min: 200,
            max: 4000,
            divisions: 19,
            label: '$_tokens',
            onChanged: (v) => setState(() => _tokens = v.round()),
          ),
          const SizedBox(height: 8),
          FilledButton.icon(
            icon: const Icon(Icons.auto_awesome),
            label: const Text('开始续写'),
            onPressed: () => Navigator.pop(
              context,
              _AiRequest(
                maxTokens: _tokens,
                instruction: _instructionController.text.trim(),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
