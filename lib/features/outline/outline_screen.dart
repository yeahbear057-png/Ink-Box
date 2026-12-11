import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/outline_node.dart';
import '../../domain/kernel/creation_kernel.dart';
import '../../providers/app_providers.dart';
import '../common/page_header.dart';
import '../../services/ai_service.dart';
import 'outline_exporter.dart';

class OutlineScreen extends ConsumerStatefulWidget {
  const OutlineScreen({super.key, this.book, this.onlyLevel});

  /// 从作品工作台进入时锁定这本书；为空则默认取第一本并可切换。
  final Book? book;

  /// 只看某一层（大纲 / 卷纲 / 章纲）；为空则三层都显示。
  final OutlineLevel? onlyLevel;

  @override
  ConsumerState<OutlineScreen> createState() => _OutlineScreenState();
}

class _OutlineScreenState extends ConsumerState<OutlineScreen> {
  Book? _book;
  List<OutlineNode> _nodes = [];
  bool _mindMap = false;
  bool _busy = false;
  OutlineLevel _genLevel = OutlineLevel.outline;
  final _premiseController = TextEditingController();

  @override
  void initState() {
    super.initState();
    _genLevel = widget.onlyLevel ?? OutlineLevel.outline;
    _initBook();
  }

  @override
  void dispose() {
    _premiseController.dispose();
    super.dispose();
  }

  Future<void> _initBook() async {
    if (widget.book != null) {
      if (!mounted) return;
      setState(() => _book = widget.book);
      await _loadNodes();
      return;
    }
    final books = await ref.read(booksProvider.future);
    if (!mounted || books.isEmpty) return;
    setState(() => _book = books.first);
    await _loadNodes();
  }

  Future<void> _loadNodes() async {
    if (_book == null) return;
    final nodes = await ref.read(repositoryProvider).getOutlineNodes(_book!.id);
    if (!mounted) return;
    setState(() => _nodes = nodes);
  }

  Future<void> _showNodeDialog({
    OutlineNode? existing,
    OutlineLevel? presetLevel,
    String? presetParent,
  }) async {
    final titleCtrl = TextEditingController(text: existing?.title ?? '');
    final contentCtrl = TextEditingController(text: existing?.content ?? '');
    OutlineLevel level = existing?.level ?? presetLevel ?? OutlineLevel.outline;
    String? parentId = existing?.parentId ?? presetParent;

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) {
          final parents = _nodes
              .where((n) => n.level.value == level.value - 1)
              .toList()
            ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
          return AlertDialog(
            title: Text(existing == null ? '新增节点' : '编辑节点'),
            content: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  DropdownButtonFormField<OutlineLevel>(
                    initialValue: level,
                    decoration: const InputDecoration(labelText: '层级'),
                    items: OutlineLevel.values
                        .map((l) =>
                            DropdownMenuItem(value: l, child: Text(l.label)))
                        .toList(),
                    onChanged: (v) {
                      setDialogState(() {
                        level = v ?? OutlineLevel.outline;
                        parentId = null;
                      });
                    },
                  ),
                  const SizedBox(height: 12),
                  if (parents.isNotEmpty)
                    DropdownButtonFormField<String?>(
                      initialValue: parentId,
                      decoration: const InputDecoration(labelText: '所属上级（可选）'),
                      items: [
                        const DropdownMenuItem<String?>(
                            value: null, child: Text('无')),
                        ...parents.map(
                          (p) => DropdownMenuItem<String?>(
                            value: p.id,
                            child:
                                Text(p.title, overflow: TextOverflow.ellipsis),
                          ),
                        ),
                      ],
                      onChanged: (v) => setDialogState(() => parentId = v),
                    ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: titleCtrl,
                    decoration: const InputDecoration(labelText: '标题 *'),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: contentCtrl,
                    maxLines: 3,
                    decoration: const InputDecoration(labelText: '要点'),
                  ),
                ],
              ),
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx, false),
                  child: const Text('取消')),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('保存')),
            ],
          );
        },
      ),
    );
    if (ok != true || _book == null) return;
    final repo = ref.read(repositoryProvider);
    final node = existing?.copyWith(
          title: titleCtrl.text.trim(),
          content: contentCtrl.text.trim(),
          parentId: parentId,
        ) ??
        OutlineNode(
          id: repo.newId(),
          bookId: _book!.id,
          parentId: parentId,
          level: level,
          title: titleCtrl.text.trim(),
          content: contentCtrl.text.trim(),
          orderIndex: _nodes.length,
        );
    await repo.saveOutlineNode(node);
    await _loadNodes();
  }

  Future<void> _deleteNode(OutlineNode node) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除节点'),
        content: Text('确定删除「${node.title}」及其子节点？'),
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
    await ref.read(repositoryProvider).deleteOutlineNode(node.id);
    await _loadNodes();
  }

  Future<void> _aiGenerate() async {
    if (_book == null) return;
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请先配置 AI 模型')));
      }
      return;
    }
    final kernel = CreationKernel(_book!);
    final prompt = kernel.outlinePrompt(
      premise: _premiseController.text.trim(),
      level: _genLevel,
      count: 8,
    );
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      final user = await ref.read(currentUserProvider.future);
      final result = await ref.read(aiServiceProvider).chat(
            config: config,
            messages: [
              ChatMessage.system(kernel.systemPrompt),
              ChatMessage.user(prompt),
            ],
            userId: user?.id ?? 'anonymous',
          );
      final lines = CreationKernel.parseOutlineLines(result.content);
      final repo = ref.read(repositoryProvider);
      for (var i = 0; i < lines.length; i++) {
        await repo.saveOutlineNode(
          OutlineNode(
            id: repo.newId(),
            bookId: _book!.id,
            level: _genLevel,
            title: lines[i].$1,
            content: lines[i].$2,
            orderIndex: _nodes.length + i,
          ),
        );
      }
      await _loadNodes();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('已生成 ${lines.length} 条${_genLevel.label}')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('生成失败：$e')));
      }
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _export(String format) async {
    if (_book == null) return;
    try {
      final path = switch (format) {
        'xmind' => await OutlineExporter.exportXmind(_book!, _nodes),
        'md' => await OutlineExporter.exportMarkdown(_book!, _nodes),
        _ => await OutlineExporter.exportOpml(_book!, _nodes),
      };
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('已导出：$path')));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('导出失败：$e')));
      }
    }
  }

  Widget _nodeTile(OutlineNode node) {
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: MoxiapTheme.cinnabar.withOpacity(0.1),
          child: Text('${node.level.value + 1}',
              style: const TextStyle(color: MoxiapTheme.cinnabar)),
        ),
        title: Text(node.title,
            style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: node.content.isEmpty ? null : Text(node.content, maxLines: 2),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              icon: const Icon(Icons.edit_outlined, size: 18),
              onPressed: () => _showNodeDialog(existing: node),
              tooltip: '编辑',
            ),
            IconButton(
              icon: const Icon(Icons.delete_outline, size: 18),
              onPressed: () => _deleteNode(node),
              tooltip: '删除',
            ),
          ],
        ),
      ),
    );
  }

  Widget _treeView() {
    final levels =
        widget.onlyLevel == null ? OutlineLevel.values : [widget.onlyLevel!];
    return ListView(
      padding: const EdgeInsets.all(16),
      children: levels.map((level) {
        final list = _nodes.where((n) => n.level == level).toList()
          ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Text('${level.label}（${list.length}）',
                    style: Theme.of(context).textTheme.titleMedium),
                const Spacer(),
                TextButton.icon(
                  onPressed: () => _showNodeDialog(presetLevel: level),
                  icon: const Icon(Icons.add),
                  label: const Text('新增'),
                ),
              ],
            ),
            if (list.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text('暂无${level.label}',
                    style: const TextStyle(color: Colors.grey)),
              )
            else
              ...list.map(_nodeTile),
            const SizedBox(height: 12),
          ],
        );
      }).toList(),
    );
  }

  Widget _mindMapView() {
    return InteractiveViewer(
      minScale: 0.5,
      maxScale: 2.5,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final level in OutlineLevel.values) ...[
              SizedBox(
                width: 250,
                child: Column(
                  children: [
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: MoxiapTheme.cinnabar.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Text(level.label,
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: MoxiapTheme.cinnabar)),
                    ),
                    const SizedBox(height: 10),
                    ..._nodes.where((n) => n.level == level).map((n) => Card(
                          child: ListTile(
                            title: Text(n.title, maxLines: 2),
                            subtitle: n.content.isEmpty
                                ? null
                                : Text(n.content, maxLines: 3),
                            onTap: () => _showNodeDialog(existing: n),
                          ),
                        )),
                  ],
                ),
              ),
              if (level != OutlineLevel.chapter)
                const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 8, vertical: 120),
                  child: Icon(Icons.arrow_forward, color: MoxiapTheme.cinnabar),
                ),
            ],
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final booksAsync = ref.watch(booksProvider);
    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final hPad = wide ? 52.0 : 18.0;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: EdgeInsets.fromLTRB(hPad, wide ? 38 : 22, hPad, 10),
                child: PageHeader(
                  wide: wide,
                  title: '大纲',
                  subtitle: '大纲 → 细纲 → 章节纲，可导出 Xmind / Markdown / OPML',
                  actions: [
                    IconButton(
                      icon: Icon(
                          _mindMap ? Icons.list : Icons.account_tree_outlined),
                      tooltip: _mindMap ? '列表视图' : '导图视图',
                      onPressed: () => setState(() => _mindMap = !_mindMap),
                    ),
                    PopupMenuButton<String>(
                      onSelected: _export,
                      itemBuilder: (_) => const [
                        PopupMenuItem(value: 'xmind', child: Text('导出 Xmind')),
                        PopupMenuItem(value: 'md', child: Text('导出 Markdown')),
                        PopupMenuItem(value: 'opml', child: Text('导出 OPML')),
                      ],
                    ),
                  ],
                ),
              ),
              Expanded(
                child: booksAsync.when(
                  loading: () =>
                      const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('加载失败：$e')),
                  data: (books) {
                    if (books.isEmpty) {
                      return const Center(child: Text('请先在「作品」里创建一本书'));
                    }
                    _book ??= books.first;
                    return Column(
                      children: [
                        Card(
                          margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              children: [
                                DropdownButtonFormField<String>(
                                  initialValue: _book!.id,
                                  decoration:
                                      const InputDecoration(labelText: '目标书籍'),
                                  items: books
                                      .map((b) => DropdownMenuItem(
                                          value: b.id, child: Text(b.title)))
                                      .toList(),
                                  onChanged: (id) async {
                                    setState(() => _book =
                                        books.firstWhere((b) => b.id == id));
                                    await _loadNodes();
                                  },
                                ),
                                const SizedBox(height: 12),
                                TextField(
                                  controller: _premiseController,
                                  maxLines: 2,
                                  decoration: const InputDecoration(
                                    labelText: '故事梗概（用于 AI 生成）',
                                    hintText: '例如：一名废弃皇子获得星图传承，踏上复仇之路',
                                  ),
                                ),
                                const SizedBox(height: 12),
                                Row(
                                  children: [
                                    DropdownButton<OutlineLevel>(
                                      value: _genLevel,
                                      items: OutlineLevel.values
                                          .map((l) => DropdownMenuItem(
                                              value: l, child: Text(l.label)))
                                          .toList(),
                                      onChanged: (v) => setState(() =>
                                          _genLevel =
                                              v ?? OutlineLevel.outline),
                                    ),
                                    const Spacer(),
                                    FilledButton.icon(
                                      onPressed: _busy ? null : _aiGenerate,
                                      icon: _busy
                                          ? const SizedBox(
                                              height: 16,
                                              width: 16,
                                              child: CircularProgressIndicator(
                                                  strokeWidth: 2),
                                            )
                                          : const Icon(Icons.auto_awesome),
                                      label: const Text('AI 生成'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                        Expanded(
                          child: _mindMap ? _mindMapView() : _treeView(),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
