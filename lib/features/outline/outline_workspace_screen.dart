import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/outline_node.dart';
import '../../data/models/setting_entry.dart';
import '../../domain/kernel/creation_kernel.dart';
import '../../providers/app_providers.dart';
import '../../services/ai_service.dart';
import 'outline_exporter.dart';

/// 大纲工作台：把「大纲 / 卷纲 / 章纲 / 设定」收进一个模块。
///
/// 参考码字软件的三栏结构：左栏切模块，中栏是节点树，右栏编辑当前条目；
/// 窄屏自动退化为「模块标签 + 列表 + 底部编辑抽屉」。
class OutlineWorkspaceScreen extends ConsumerStatefulWidget {
  const OutlineWorkspaceScreen({super.key, this.book});

  /// 从作品进入时锁定这本书；为空则默认第一本，可在顶栏切换。
  final Book? book;

  @override
  ConsumerState<OutlineWorkspaceScreen> createState() =>
      _OutlineWorkspaceScreenState();
}

enum _OutlineSection { outline, volume, chapter, settings }

extension on _OutlineSection {
  String get label => switch (this) {
        _OutlineSection.outline => '大纲',
        _OutlineSection.volume => '卷纲',
        _OutlineSection.chapter => '章纲',
        _OutlineSection.settings => '设定',
      };

  IconData get icon => switch (this) {
        _OutlineSection.outline => Icons.account_tree_outlined,
        _OutlineSection.volume => Icons.layers_outlined,
        _OutlineSection.chapter => Icons.view_list_outlined,
        _OutlineSection.settings => Icons.auto_awesome_outlined,
      };

  String get hint => switch (this) {
        _OutlineSection.outline => '全书主线、分阶段目标与核心冲突',
        _OutlineSection.volume => '分卷结构，每卷推进什么',
        _OutlineSection.chapter => '逐章细纲与情节节拍',
        _OutlineSection.settings => '世界观、势力、功法与命名设定',
      };

  OutlineLevel? get level => switch (this) {
        _OutlineSection.outline => OutlineLevel.outline,
        _OutlineSection.volume => OutlineLevel.detail,
        _OutlineSection.chapter => OutlineLevel.chapter,
        _OutlineSection.settings => null,
      };
}

class _OutlineWorkspaceScreenState
    extends ConsumerState<OutlineWorkspaceScreen> {
  Book? _book;
  List<OutlineNode> _nodes = const [];
  List<SettingEntry> _settings = const [];
  _OutlineSection _section = _OutlineSection.outline;
  String? _selectedId;
  bool _loading = true;
  bool _busy = false;

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _premiseCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _contentCtrl.dispose();
    _premiseCtrl.dispose();
    super.dispose();
  }

  Future<void> _init() async {
    Book? book = widget.book;
    if (book == null) {
      final books = await ref.read(booksProvider.future);
      if (books.isNotEmpty) book = books.first;
    }
    if (!mounted) return;
    setState(() => _book = book);
    await _loadAll();
  }

  Future<void> _loadAll() async {
    final book = _book;
    if (book == null) {
      if (mounted) setState(() => _loading = false);
      return;
    }
    final repo = ref.read(repositoryProvider);
    final nodes = await repo.getOutlineNodes(book.id);
    final settings = await repo.getSettings(book.id);
    if (!mounted) return;
    setState(() {
      _nodes = nodes;
      _settings = settings;
      _loading = false;
    });
    _syncSelection(reset: _selectedId == null);
  }

  List<OutlineNode> get _visibleNodes {
    final level = _section.level;
    if (level == null) return const [];
    final list = _nodes.where((n) => n.level == level).toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    return list;
  }

  OutlineNode? get _selectedNode {
    final id = _selectedId;
    if (id == null) return null;
    for (final node in _nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  SettingEntry? get _selectedSetting {
    final id = _selectedId;
    if (id == null) return null;
    for (final entry in _settings) {
      if (entry.id == id) return entry;
    }
    return null;
  }

  void _syncSelection({bool reset = false}) {
    final level = _section.level;
    if (reset) {
      _selectedId = level == null
          ? (_settings.isNotEmpty ? _settings.first.id : null)
          : (_visibleNodes.isNotEmpty ? _visibleNodes.first.id : null);
    }
    if (level == null) {
      final current = _selectedSetting;
      _titleCtrl.text = current == null ? '' : current.name;
      _contentCtrl.text = current == null ? '' : current.content;
    } else {
      final current = _selectedNode;
      _titleCtrl.text = current == null ? '' : current.title;
      _contentCtrl.text = current == null ? '' : current.content;
    }
  }

  void _switchSection(_OutlineSection section) {
    if (section == _section) return;
    setState(() {
      _section = section;
      _selectedId = null;
    });
    _syncSelection(reset: true);
  }

  void _select(String id) {
    setState(() => _selectedId = id);
    _syncSelection();
  }

  // ---------------------------------------------------------------- 节点
  Future<void> _addNode() async {
    final book = _book;
    final level = _section.level;
    if (book == null || level == null) return;
    final repo = ref.read(repositoryProvider);
    final node = OutlineNode(
      id: repo.newId(),
      bookId: book.id,
      level: level,
      title: '${_section.label} ${_visibleNodes.length + 1}',
      content: '',
      orderIndex: _visibleNodes.length,
    );
    await repo.saveOutlineNode(node);
    await _loadAll();
    if (!mounted) return;
    _select(node.id);
  }

  Future<void> _saveNode() async {
    final node = _selectedNode;
    if (node == null) return;
    final title = _titleCtrl.text.trim();
    await ref.read(repositoryProvider).saveOutlineNode(node.copyWith(
          title: title.isEmpty ? node.title : title,
          content: _contentCtrl.text.trim(),
        ));
    await _loadAll();
    if (mounted) _snack('已保存');
  }

  Future<void> _deleteNode(OutlineNode node) async {
    final ok = await _confirm('删除条目', '确定删除「${node.title}」？');
    if (!ok) return;
    await ref.read(repositoryProvider).deleteOutlineNode(node.id);
    if (!mounted) return;
    if (_selectedId == node.id) setState(() => _selectedId = null);
    await _loadAll();
    _syncSelection(reset: true);
  }

  // ---------------------------------------------------------------- 设定
  Future<void> _addSetting() async {
    final book = _book;
    if (book == null) return;
    final repo = ref.read(repositoryProvider);
    final entry = SettingEntry(
      id: repo.newId(),
      bookId: book.id,
      category: SettingCategory.other,
      name: '新设定',
      content: '',
      createdAt: DateTime.now(),
    );
    await repo.saveSetting(entry);
    await _loadAll();
    if (!mounted) return;
    _select(entry.id);
  }

  Future<void> _saveSetting() async {
    final entry = _selectedSetting;
    if (entry == null) return;
    final name = _titleCtrl.text.trim();
    await ref.read(repositoryProvider).saveSetting(SettingEntry(
      id: entry.id,
      bookId: entry.bookId,
      category: entry.category,
      name: name.isEmpty ? entry.name : name,
      content: _contentCtrl.text.trim(),
      createdAt: entry.createdAt,
    ));
    await _loadAll();
    if (mounted) _snack('已保存');
  }

  Future<void> _deleteSetting(SettingEntry entry) async {
    final ok = await _confirm('删除设定', '确定删除「${entry.name}」？');
    if (!ok) return;
    await ref.read(repositoryProvider).deleteSetting(entry.id);
    if (!mounted) return;
    if (_selectedId == entry.id) setState(() => _selectedId = null);
    await _loadAll();
    _syncSelection(reset: true);
  }

  // ---------------------------------------------------------------- AI
  Future<void> _aiGenerate() async {
    final book = _book;
    final level = _section.level;
    if (book == null || level == null) return;

    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      _snack('请先在「设置 → AI 模型配置」中添加模型与 API Key');
      return;
    }

    final count = await showDialog<int>(
      context: context,
      builder: (ctx) {
        var value = 8.0;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('AI 生成${_section.label}'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: _premiseCtrl,
                  maxLines: 3,
                  decoration: const InputDecoration(
                    labelText: '本书立意 / 关键词（可选）',
                    hintText: '例如：废柴少年觉醒古剑，宗门争斗与家国大义',
                  ),
                ),
                const SizedBox(height: 14),
                Text('生成 ${value.round()} 条'),
                Slider(
                  value: value,
                  min: 3,
                  max: 20,
                  divisions: 17,
                  onChanged: (v) => setDialogState(() => value = v),
                ),
              ],
            ),
            actions: [
              TextButton(
                  onPressed: () => Navigator.pop(ctx), child: const Text('取消')),
              FilledButton(
                onPressed: () => Navigator.pop(ctx, value.round()),
                child: const Text('开始生成'),
              ),
            ],
          ),
        );
      },
    );
    if (count == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final kernel = CreationKernel(book);
      final prompt = kernel.outlinePrompt(
        premise: _premiseCtrl.text.trim(),
        level: level,
        count: count,
      );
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
      var order = _visibleNodes.length;
      for (final line in lines) {
        await repo.saveOutlineNode(OutlineNode(
          id: repo.newId(),
          bookId: book.id,
          level: level,
          title: line.$1,
          content: line.$2,
          orderIndex: order++,
        ));
      }
      await _loadAll();
      _syncSelection(reset: true);
      _snack('已生成 ${lines.length} 条${_section.label}');
    } catch (e) {
      _snack('生成失败：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _export() async {
    final book = _book;
    if (book == null) return;
    try {
      final path = await OutlineExporter.exportMarkdown(book, _nodes);
      _snack('已导出：$path');
    } catch (e) {
      _snack('导出失败：$e');
    }
  }

  Future<bool> _confirm(String title, String message) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: Text(message),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: MoxiapTheme.cinnabarDeep),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('删除'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
    );
  }

  bool get _isSettings => _section == _OutlineSection.settings;

  // ---------------------------------------------------------------- UI
  @override
  Widget build(BuildContext context) {
    final book = _book;
    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      appBar: AppBar(
        backgroundColor: MoxiapTheme.paper,
        surfaceTintColor: Colors.transparent,
        leading: BackButton(
          color: MoxiapTheme.ink,
          onPressed: () => Navigator.maybePop(context),
        ),
        title: Text(
          book == null ? '大纲' : '${book.title} · 大纲',
          style: MoxiapTheme.serif(size: 16, letterSpacing: 1.2),
        ),
        actions: [
          if (_section.level != null)
            TextButton.icon(
              onPressed: _busy ? null : _aiGenerate,
              icon: _busy
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 1.6),
                    )
                  : const Icon(Icons.auto_awesome, size: 16),
              label: const Text('AI 生成'),
            ),
          IconButton(
            tooltip: '导出 Markdown',
            onPressed: _nodes.isEmpty ? null : _export,
            icon: const Icon(Icons.ios_share, size: 18),
          ),
          const SizedBox(width: 4),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : book == null
              ? const Center(child: Text('还没有作品，请先在「作品」里新建'))
              : LayoutBuilder(
                  builder: (context, constraints) {
                    final wide = constraints.maxWidth >= 900;
                    return wide ? _wideLayout() : _narrowLayout();
                  },
                ),
    );
  }

  Widget _wideLayout() {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionRail(selected: _section, onSelect: _switchSection),
        const VerticalDivider(width: 1, color: MoxiapTheme.paperLine),
        SizedBox(width: 320, child: _listPanel()),
        const VerticalDivider(width: 1, color: MoxiapTheme.paperLine),
        Expanded(child: _editorPanel(compact: false)),
      ],
    );
  }

  Widget _narrowLayout() {
    return Column(
      children: [
        Container(
          width: double.infinity,
          padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
          child: SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final section in _OutlineSection.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(section.label),
                      avatar: Icon(section.icon, size: 15),
                      selected: _section == section,
                      onSelected: (_) => _switchSection(section),
                    ),
                  ),
              ],
            ),
          ),
        ),
        Expanded(child: _listPanel()),
      ],
    );
  }

  Widget _listPanel() {
    final items = _isSettings ? _settings : _visibleNodes;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_section.label,
                        style:
                            MoxiapTheme.serif(size: 15, letterSpacing: 1.6)),
                    const SizedBox(height: 4),
                    Text(
                      '${items.length} 条 · ${_section.hint}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 10.5, spacing: .2),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: _isSettings ? '新增设定' : '新增条目',
                onPressed: _isSettings ? _addSetting : _addNode,
                icon: const Icon(Icons.add_circle_outline, size: 20),
              ),
            ],
          ),
        ),
        const Divider(height: 1, color: MoxiapTheme.paperLine),
        Expanded(
          child: items.isEmpty
              ? _emptyList()
              : ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  itemCount: items.length,
                  itemBuilder: (context, index) {
                    final item = items[index];
                    final id = _isSettings
                        ? (item as SettingEntry).id
                        : (item as OutlineNode).id;
                    final title = _isSettings
                        ? ((item as SettingEntry).name.isEmpty
                            ? item.category.label
                            : item.name)
                        : (item as OutlineNode).title;
                    final body = _isSettings
                        ? (item as SettingEntry).content
                        : (item as OutlineNode).content;
                    final selected = id == _selectedId;
                    return InkWell(
                      onTap: () {
                        _select(id);
                        if (MediaQuery.sizeOf(context).width < 900) {
                          _openEditorSheet();
                        }
                      },
                      child: Container(
                        color: selected
                            ? MoxiapTheme.cinnabarTint.withValues(alpha: .45)
                            : Colors.transparent,
                        padding: const EdgeInsets.fromLTRB(16, 10, 8, 10),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 24,
                              child: Text(
                                '${index + 1}',
                                style: MoxiapTheme.caption(
                                  size: 11,
                                  spacing: 0,
                                  color: selected
                                      ? MoxiapTheme.cinnabarDeep
                                      : MoxiapTheme.inkFaint,
                                ),
                              ),
                            ),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      fontSize: 13,
                                      fontWeight: selected
                                          ? FontWeight.w600
                                          : FontWeight.w400,
                                      color: selected
                                          ? MoxiapTheme.cinnabarDeep
                                          : MoxiapTheme.ink,
                                    ),
                                  ),
                                  if (body.trim().isNotEmpty) ...[
                                    const SizedBox(height: 3),
                                    Text(
                                      body,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                        fontSize: 11.5,
                                        height: 1.5,
                                        color: MoxiapTheme.inkMuted,
                                      ),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '删除',
                              icon: const Icon(Icons.delete_outline, size: 16),
                              onPressed: () => _isSettings
                                  ? _deleteSetting(item as SettingEntry)
                                  : _deleteNode(item as OutlineNode),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _emptyList() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_section.icon, size: 28, color: MoxiapTheme.inkFaint),
            const SizedBox(height: 10),
            Text(
              '还没有${_section.label}',
              style: MoxiapTheme.serif(size: 14, color: MoxiapTheme.inkMuted),
            ),
            const SizedBox(height: 6),
            Text(
              _section.hint,
              textAlign: TextAlign.center,
              style: MoxiapTheme.caption(size: 11, spacing: .2),
            ),
            const SizedBox(height: 16),
            if (!_isSettings && _section.level != null)
              OutlinedButton.icon(
                onPressed: _busy ? null : _aiGenerate,
                icon: const Icon(Icons.auto_awesome, size: 16),
                label: const Text('用 AI 先生成一批'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _editorPanel({required bool compact}) {
    final hasSelection =
        _isSettings ? _selectedSetting != null : _selectedNode != null;

    if (!hasSelection) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.edit_note, size: 30, color: MoxiapTheme.inkFaint),
            const SizedBox(height: 10),
            Text(
              _isSettings ? '选择或新增一条设定' : '选择或新增一条${_section.label}',
              style: MoxiapTheme.caption(size: 12, spacing: .3),
            ),
          ],
        ),
      );
    }

    final tooltip = _isSettings ? '设定名称' : '条目标题';
    return Padding(
      padding: EdgeInsets.fromLTRB(compact ? 16 : 22, 14, compact ? 16 : 22, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(_section.label,
                  style: MoxiapTheme.caption(
                      size: 11,
                      spacing: 1.2,
                      color: MoxiapTheme.cinnabarDeep)),
              const Spacer(),
              TextButton.icon(
                onPressed: _isSettings ? _saveSetting : _saveNode,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('保存'),
              ),
            ],
          ),
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: tooltip,
              border: const OutlineInputBorder(),
              isDense: true,
            ),
            style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),
          Expanded(
            child: TextField(
              controller: _contentCtrl,
              maxLines: null,
              expands: true,
              textAlignVertical: TextAlignVertical.top,
              decoration: const InputDecoration(
                hintText: '写下这一条的内容：目标、冲突、关键事件…',
                border: OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              style: const TextStyle(fontSize: 13.5, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Future<void> _openEditorSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding:
            EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: FractionallySizedBox(
          heightFactor: .92,
          child: SafeArea(
            child: _editorPanel(compact: true),
          ),
        ),
      ),
    );
  }
}

class _SectionRail extends StatelessWidget {
  const _SectionRail({required this.selected, required this.onSelect});

  final _OutlineSection selected;
  final ValueChanged<_OutlineSection> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      color: MoxiapTheme.paperRail,
      child: Column(
        children: [
          const SizedBox(height: 12),
          for (final section in _OutlineSection.values)
            InkWell(
              onTap: () => onSelect(section),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                color: selected == section
                    ? MoxiapTheme.cinnabarTint.withValues(alpha: .55)
                    : Colors.transparent,
                child: Column(
                  children: [
                    Icon(
                      section.icon,
                      size: 20,
                      color: selected == section
                          ? MoxiapTheme.cinnabarDeep
                          : MoxiapTheme.inkMuted,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      section.label,
                      style: TextStyle(
                        fontSize: 12,
                        letterSpacing: .5,
                        color: selected == section
                            ? MoxiapTheme.cinnabarDeep
                            : MoxiapTheme.inkMuted,
                        fontWeight: selected == section
                            ? FontWeight.w600
                            : FontWeight.w400,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
