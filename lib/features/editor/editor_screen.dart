import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/chapter.dart';
import '../../domain/kernel/creation_kernel.dart';
import '../../providers/app_providers.dart';
import '../../services/ai_service.dart';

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
      title: _titleController.text.trim().isEmpty ? '未命名章节' : _titleController.text.trim(),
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('已保存')));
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
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('至少保留一个章节')));
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除章节'),
        content: Text('确定删除「${chapter.title}」？'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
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
    if (config == null || config.apiKey.trim().isEmpty || config.baseUrl.trim().isEmpty) {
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
    final recent = text.length > 1500 ? text.substring(text.length - 1500) : text;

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
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('AI 续写失败：$e')));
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
            child: Icon(Icons.auto_stories, size: 48, color: MoxiapTheme.cinnabar),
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
                title: Text(chapter.title, maxLines: 1, overflow: TextOverflow.ellipsis),
                subtitle: Text('${chapter.wordCount} 字'),
                onTap: () {
                  if (!embedded && Navigator.canPop(context)) Navigator.pop(context);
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
                  style: TextStyle(fontWeight: FontWeight.bold, color: MoxiapTheme.cinnabar)),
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

    final editor = Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _titleController,
            style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold),
            decoration: const InputDecoration(labelText: '章节标题', border: InputBorder.none, filled: false),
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
              decoration: const InputDecoration(
                hintText: '在此落笔…',
                border: InputBorder.none,
                filled: false,
              ),
              style: const TextStyle(height: 1.7, fontSize: 15),
            ),
          ),
        ),
        if (_showPreview) _previewPanel(),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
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
      appBar: AppBar(title: Text(widget.book.title)),
      drawer: _isDesktop ? null : Drawer(child: _chapterList()),
      body: _isDesktop
          ? Row(
              children: [
                SizedBox(width: 220, child: _chapterList(embedded: true)),
                const VerticalDivider(width: 1),
                Expanded(child: editor),
              ],
            )
          : editor,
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
