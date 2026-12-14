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

/// 大纲工作台：左侧三个模块「大纲 / 设定 / 人物卡」。
///
/// 大纲是真正的父子层级：大纲 → 卷纲 → 章纲；中间是可展开的树，
/// 右侧编辑选中条目。窄屏退化为「模块标签 + 列表 + 底部编辑抽屉」。
class OutlineBoardScreen extends ConsumerStatefulWidget {
  const OutlineBoardScreen({super.key, this.book});

  final Book? book;

  @override
  ConsumerState<OutlineBoardScreen> createState() => _OutlineBoardScreenState();
}

enum _WorkspaceModule { outline, settings, characters }

extension on _WorkspaceModule {
  String get label => switch (this) {
        _WorkspaceModule.outline => '大纲',
        _WorkspaceModule.settings => '设定',
        _WorkspaceModule.characters => '人物卡',
      };

  IconData get icon => switch (this) {
        _WorkspaceModule.outline => Icons.account_tree_outlined,
        _WorkspaceModule.settings => Icons.auto_awesome_outlined,
        _WorkspaceModule.characters => Icons.people_outline,
      };

  String get hint => switch (this) {
        _WorkspaceModule.outline => '大纲 → 卷纲 → 章纲，逐层拆解',
        _WorkspaceModule.settings => '世界观、势力、功法与命名',
        _WorkspaceModule.characters => '角色名、背景、性格与关系',
      };
}

class _OutlineBoardScreenState extends ConsumerState<OutlineBoardScreen> {
  static const List<SettingCategory> _characterCategories = [
    SettingCategory.characterName,
    SettingCategory.characterBackground,
    SettingCategory.characterPersonality,
    SettingCategory.characterRelationship,
  ];

  Book? _book;
  List<OutlineNode> _nodes = const [];
  List<SettingEntry> _settings = const [];
  _WorkspaceModule _module = _WorkspaceModule.outline;
  String? _selectedId;
  String? _selectedCharacter;
  bool _characterDraft = false;
  final Set<String> _expanded = {};
  bool _loading = true;
  bool _busy = false;

  final TextEditingController _titleCtrl = TextEditingController();
  final TextEditingController _contentCtrl = TextEditingController();
  final TextEditingController _backgroundCtrl = TextEditingController();
  final TextEditingController _personalityCtrl = TextEditingController();
  final TextEditingController _relationCtrl = TextEditingController();
  final TextEditingController _premiseCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _init();
  }

  @override
  void dispose() {
    for (final c in [
      _titleCtrl,
      _contentCtrl,
      _backgroundCtrl,
      _personalityCtrl,
      _relationCtrl,
      _premiseCtrl,
    ]) {
      c.dispose();
    }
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
      for (final node in nodes.where((n) => n.level == OutlineLevel.outline)) {
        if (nodes.any((n) => n.parentId == node.id)) _expanded.add(node.id);
      }
    });
    _syncEditor();
  }

  // ------------------------------------------------------------ 大纲层级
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

  List<OutlineNode> _childrenOf(String? parentId, OutlineLevel level) {
    final list = _nodes
        .where((n) => n.level == level && n.parentId == parentId)
        .toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    return list;
  }

  /// 树形扁平化；parentId 为空的旧数据也会显示，避免丢内容。
  List<(OutlineNode, int)> _flattenTree() {
    final rows = <(OutlineNode, int)>[];
    final visited = <String>{};

    void walk(OutlineNode node, int depth) {
      if (!visited.add(node.id)) return;
      rows.add((node, depth));
      if (!_expanded.contains(node.id)) return;
      final childLevel = switch (node.level) {
        OutlineLevel.outline => OutlineLevel.detail,
        OutlineLevel.detail => OutlineLevel.chapter,
        OutlineLevel.chapter => null,
      };
      if (childLevel == null) return;
      for (final child in _childrenOf(node.id, childLevel)) {
        walk(child, depth + 1);
      }
    }

    for (final root in _childrenOf(null, OutlineLevel.outline)) {
      walk(root, 0);
    }
    for (final node in _nodes.where((n) => !visited.contains(n.id)).toList()
      ..sort((a, b) {
        final byLevel = a.level.index.compareTo(b.level.index);
        return byLevel != 0 ? byLevel : a.orderIndex.compareTo(b.orderIndex);
      })) {
      rows.add((node, node.level.index));
    }
    return rows;
  }

  Map<String, Map<SettingCategory, String>> _groupCharacters() {
    final map = <String, Map<SettingCategory, String>>{};
    for (final entry
        in _settings.where((e) => _characterCategories.contains(e.category))) {
      final name = entry.name.trim();
      if (name.isEmpty) continue;
      final bucket = map.putIfAbsent(name, () => {});
      final value = entry.content.trim();
      if (value.isEmpty) {
        bucket.putIfAbsent(entry.category, () => '');
      } else {
        bucket[entry.category] = value;
      }
    }
    return map;
  }

  void _syncEditor() {
    if (_module == _WorkspaceModule.outline) {
      final node = _selectedNode;
      _titleCtrl.text = node?.title ?? '';
      _contentCtrl.text = node?.content ?? '';
      return;
    }
    if (_module == _WorkspaceModule.settings) {
      final entry = _selectedSetting;
      _titleCtrl.text = entry?.name ?? '';
      _contentCtrl.text = entry?.content ?? '';
      return;
    }
    if (_characterDraft) return;
    final name = _selectedCharacter;
    final values = name == null ? null : _groupCharacters()[name];
    _titleCtrl.text = name ?? '';
    _backgroundCtrl.text = values?[SettingCategory.characterBackground] ?? '';
    _personalityCtrl.text = values?[SettingCategory.characterPersonality] ?? '';
    _relationCtrl.text = values?[SettingCategory.characterRelationship] ?? '';
  }

  void _switchModule(_WorkspaceModule module) {
    if (module == _module) return;
    setState(() {
      _module = module;
      _selectedId = null;
      _selectedCharacter = null;
      _characterDraft = false;
    });
    if (module == _WorkspaceModule.settings && _settings.isNotEmpty) {
      _selectedId = _settings.first.id;
    }
    if (module == _WorkspaceModule.characters) {
      final names = _groupCharacters().keys.toList();
      _selectedCharacter = names.isEmpty ? null : names.first;
    }
    _syncEditor();
  }

  void _selectNode(OutlineNode node) {
    setState(() {
      _selectedId = node.id;
      _characterDraft = false;
    });
    _syncEditor();
  }

  void _selectSetting(SettingEntry entry) {
    setState(() {
      _selectedId = entry.id;
      _characterDraft = false;
    });
    _syncEditor();
  }

  void _selectCharacter(String name) {
    setState(() {
      _selectedCharacter = name;
      _characterDraft = false;
    });
    _syncEditor();
  }

  // ------------------------------------------------------------ 增删改
  Future<void> _addNode({OutlineNode? parent}) async {
    final book = _book;
    if (book == null) return;
    final level = parent == null
        ? OutlineLevel.outline
        : parent.level == OutlineLevel.outline
            ? OutlineLevel.detail
            : OutlineLevel.chapter;
    final siblings = _childrenOf(parent?.id, level);
    final label = _levelLabel(level);
    final repo = ref.read(repositoryProvider);
    final node = OutlineNode(
      id: repo.newId(),
      bookId: book.id,
      parentId: parent?.id,
      level: level,
      title: '$label ${siblings.length + 1}',
      content: '',
      orderIndex: siblings.length,
    );
    await repo.saveOutlineNode(node);
    if (parent != null) _expanded.add(parent.id);
    await _loadAll();
    if (!mounted) return;
    _selectNode(node);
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
    final children = _nodes.where((n) => n.parentId == node.id).length;
    final ok = await _confirm(
      '删除${_levelLabel(node.level)}',
      children > 0
          ? '「${node.title}」下面还有 $children 条子层级，会一起删除。确定吗？'
          : '确定删除「${node.title}」？',
    );
    if (!ok) return;
    final repo = ref.read(repositoryProvider);
    Future<void> removeAll(OutlineNode target) async {
      for (final child in _nodes.where((n) => n.parentId == target.id)) {
        await removeAll(child);
      }
      await repo.deleteOutlineNode(target.id);
    }

    await removeAll(node);
    if (!mounted) return;
    if (_selectedId == node.id) setState(() => _selectedId = null);
    await _loadAll();
  }

  static String _levelLabel(OutlineLevel level) => switch (level) {
        OutlineLevel.outline => '大纲',
        OutlineLevel.detail => '卷纲',
        OutlineLevel.chapter => '章纲',
      };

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
    _selectSetting(entry);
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
  }

  void _newCharacter() {
    setState(() {
      _selectedCharacter = null;
      _characterDraft = true;
      _titleCtrl.text = '';
      _backgroundCtrl.text = '';
      _personalityCtrl.text = '';
      _relationCtrl.text = '';
    });
    if (MediaQuery.sizeOf(context).width < 900) _openEditorSheet();
  }

  Future<void> _saveCharacter() async {
    final book = _book;
    final name = _titleCtrl.text.trim();
    if (book == null) return;
    if (name.isEmpty) {
      _snack('角色名不能为空');
      return;
    }
    final repo = ref.read(repositoryProvider);
    final oldName = _selectedCharacter;

    final names = {if (oldName != null && oldName.isNotEmpty) oldName, name};
    for (final entry in _settings.where((e) =>
        names.contains(e.name) && _characterCategories.contains(e.category))) {
      await repo.deleteSetting(entry.id);
    }

    Future<void> put(SettingCategory category, String content) async {
      if (category != SettingCategory.characterName && content.trim().isEmpty) {
        return;
      }
      await repo.saveSetting(SettingEntry(
        id: repo.newId(),
        bookId: book.id,
        category: category,
        name: name,
        content: content.trim(),
        createdAt: DateTime.now(),
      ));
    }

    await put(SettingCategory.characterName, '');
    await put(SettingCategory.characterBackground, _backgroundCtrl.text);
    await put(SettingCategory.characterPersonality, _personalityCtrl.text);
    await put(SettingCategory.characterRelationship, _relationCtrl.text);

    await _loadAll();
    if (!mounted) return;
    setState(() {
      _selectedCharacter = name;
      _characterDraft = false;
    });
    _syncEditor();
    _snack('人物卡已保存');
  }

  Future<void> _deleteCharacter(String name) async {
    final ok = await _confirm('删除人物卡', '删除「$name」的所有设定？');
    if (!ok) return;
    final repo = ref.read(repositoryProvider);
    for (final entry in _settings.where((e) => e.name == name)) {
      await repo.deleteSetting(entry.id);
    }
    if (!mounted) return;
    setState(() => _selectedCharacter = null);
    await _loadAll();
  }

  // ------------------------------------------------------------ AI / 导出
  Future<void> _aiGenerate() async {
    final book = _book;
    if (book == null || _module != _WorkspaceModule.outline) return;

    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      _snack('请先在「设置 → AI 模型配置」中添加模型与 API Key');
      return;
    }

    final target = _selectedNode;
    final level = target == null
        ? OutlineLevel.outline
        : target.level == OutlineLevel.outline
            ? OutlineLevel.detail
            : OutlineLevel.chapter;
    final levelLabel = _levelLabel(level);

    final count = await showDialog<int>(
      context: context,
      builder: (ctx) {
        var value = 8.0;
        return StatefulBuilder(
          builder: (context, setDialogState) => AlertDialog(
            title: Text('AI 生成$levelLabel'),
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
                Text('生成 ${value.round()} 条$levelLabel'),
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
      var order = _childrenOf(target?.id, level).length;
      for (final line in lines) {
        await repo.saveOutlineNode(OutlineNode(
          id: repo.newId(),
          bookId: book.id,
          parentId: target?.id,
          level: level,
          title: line.$1,
          content: line.$2,
          orderIndex: order++,
        ));
      }
      if (target != null) _expanded.add(target.id);
      await _loadAll();
      _snack('已生成 ${lines.length} 条$levelLabel');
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

  // ------------------------------------------------------------ UI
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
          if (_module == _WorkspaceModule.outline)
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
          if (_module == _WorkspaceModule.outline)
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
        _ModuleRail(selected: _module, onSelect: _switchModule),
        const VerticalDivider(width: 1, color: MoxiapTheme.paperLine),
        SizedBox(width: 330, child: _listPanel()),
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
                for (final module in _WorkspaceModule.values)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(module.label),
                      avatar: Icon(module.icon, size: 15),
                      selected: _module == module,
                      onSelected: (_) => _switchModule(module),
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
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _listHeader(),
        const Divider(height: 1, color: MoxiapTheme.paperLine),
        Expanded(child: _listBody()),
      ],
    );
  }

  Widget _listHeader() {
    final count = switch (_module) {
      _WorkspaceModule.outline => _flattenTree().length,
      _WorkspaceModule.settings => _settings.length,
      _WorkspaceModule.characters => _groupCharacters().length,
    };
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 14, 10, 10),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_module.label,
                    style: MoxiapTheme.serif(size: 15, letterSpacing: 1.6)),
                const SizedBox(height: 4),
                Text(
                  '$count 条 · ${_module.hint}',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: MoxiapTheme.caption(size: 10.5, spacing: .2),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: switch (_module) {
              _WorkspaceModule.outline => '新增大纲',
              _WorkspaceModule.settings => '新增设定',
              _WorkspaceModule.characters => '新增人物卡',
            },
            onPressed: switch (_module) {
              _WorkspaceModule.outline => () => _addNode(),
              _WorkspaceModule.settings => _addSetting,
              _WorkspaceModule.characters => _newCharacter,
            },
            icon: const Icon(Icons.add_circle_outline, size: 20),
          ),
        ],
      ),
    );
  }

  Widget _listBody() {
    if (_module == _WorkspaceModule.outline) {
      final rows = _flattenTree();
      if (rows.isEmpty) return _emptyList();
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: rows.length,
        itemBuilder: (context, index) {
          final (node, depth) = rows[index];
          return _outlineRow(node, depth);
        },
      );
    }
    if (_module == _WorkspaceModule.settings) {
      if (_settings.isEmpty) return _emptyList();
      return ListView.builder(
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: _settings.length,
        itemBuilder: (context, index) {
          final entry = _settings[index];
          return _simpleRow(
            title: entry.name.isEmpty ? entry.category.label : entry.name,
            body: entry.content,
            selected: entry.id == _selectedId,
            icon: Icons.notes,
            onTap: () {
              _selectSetting(entry);
              if (MediaQuery.sizeOf(context).width < 900) _openEditorSheet();
            },
            onDelete: () => _deleteSetting(entry),
          );
        },
      );
    }
    final names = _groupCharacters();
    if (names.isEmpty) return _emptyList();
    return ListView.builder(
      padding: const EdgeInsets.symmetric(vertical: 6),
      itemCount: names.length,
      itemBuilder: (context, index) {
        final name = names.keys.elementAt(index);
        final values = names[name]!;
        final summary = [
          values[SettingCategory.characterBackground],
          values[SettingCategory.characterPersonality],
        ].whereType<String>().where((e) => e.isNotEmpty).join(' · ');
        return _simpleRow(
          title: name,
          body: summary,
          selected: name == _selectedCharacter && !_characterDraft,
          icon: Icons.person_outline,
          onTap: () {
            _selectCharacter(name);
            if (MediaQuery.sizeOf(context).width < 900) _openEditorSheet();
          },
          onDelete: () => _deleteCharacter(name),
        );
      },
    );
  }

  Widget _outlineRow(OutlineNode node, int depth) {
    final selected = node.id == _selectedId;
    final childLevel = switch (node.level) {
      OutlineLevel.outline => OutlineLevel.detail,
      OutlineLevel.detail => OutlineLevel.chapter,
      OutlineLevel.chapter => null,
    };
    final hasChildren = _nodes.any((n) => n.parentId == node.id);
    final expanded = _expanded.contains(node.id);

    return InkWell(
      onTap: () {
        _selectNode(node);
        if (MediaQuery.sizeOf(context).width < 900) _openEditorSheet();
      },
      child: Container(
        color: selected
            ? MoxiapTheme.cinnabarTint.withValues(alpha: .45)
            : Colors.transparent,
        padding: EdgeInsets.fromLTRB(8 + depth * 16, 6, 4, 6),
        child: Row(
          children: [
            SizedBox(
              width: 24,
              child: (hasChildren || childLevel != null)
                  ? IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      tooltip: hasChildren
                          ? (expanded ? '收起' : '展开')
                          : '新增${_levelLabel(childLevel!)}',
                      icon: Icon(
                        hasChildren
                            ? (expanded
                                ? Icons.keyboard_arrow_down
                                : Icons.keyboard_arrow_right)
                            : Icons.add,
                        size: 16,
                        color: MoxiapTheme.inkFaint,
                      ),
                      onPressed: () {
                        if (hasChildren) {
                          setState(() {
                            if (expanded) {
                              _expanded.remove(node.id);
                            } else {
                              _expanded.add(node.id);
                            }
                          });
                        } else {
                          _addNode(parent: node);
                        }
                      },
                    )
                  : null,
            ),
            Icon(
              switch (node.level) {
                OutlineLevel.outline => Icons.menu_book_outlined,
                OutlineLevel.detail => Icons.layers_outlined,
                OutlineLevel.chapter => Icons.view_list_outlined,
              },
              size: 15,
              color: selected ? MoxiapTheme.cinnabarDeep : MoxiapTheme.inkMuted,
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Flexible(
                        child: Text(
                          node.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 13,
                            fontWeight:
                                selected ? FontWeight.w600 : FontWeight.w400,
                            color: selected
                                ? MoxiapTheme.cinnabarDeep
                                : MoxiapTheme.ink,
                          ),
                        ),
                      ),
                      const SizedBox(width: 6),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 4, vertical: 1),
                        decoration: BoxDecoration(
                          color: MoxiapTheme.paperCardSoft,
                          borderRadius: BorderRadius.circular(2),
                        ),
                        child: Text(
                          _levelLabel(node.level),
                          style: const TextStyle(
                              fontSize: 9.5, color: MoxiapTheme.inkMuted),
                        ),
                      ),
                    ],
                  ),
                  if (node.content.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      node.content,
                      maxLines: 1,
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
              onPressed: () => _deleteNode(node),
            ),
          ],
        ),
      ),
    );
  }

  Widget _simpleRow({
    required String title,
    required String body,
    required bool selected,
    required IconData icon,
    required VoidCallback onTap,
    required VoidCallback onDelete,
  }) {
    return InkWell(
      onTap: onTap,
      child: Container(
        color: selected
            ? MoxiapTheme.cinnabarTint.withValues(alpha: .45)
            : Colors.transparent,
        padding: const EdgeInsets.fromLTRB(16, 9, 6, 9),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon,
                size: 15,
                color:
                    selected ? MoxiapTheme.cinnabarDeep : MoxiapTheme.inkMuted),
            const SizedBox(width: 8),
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
                      fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                      color:
                          selected ? MoxiapTheme.cinnabarDeep : MoxiapTheme.ink,
                    ),
                  ),
                  if (body.trim().isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      body,
                      maxLines: 1,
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
              onPressed: onDelete,
            ),
          ],
        ),
      ),
    );
  }

  Widget _emptyList() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(_module.icon, size: 28, color: MoxiapTheme.inkFaint),
            const SizedBox(height: 10),
            Text(
              '还没有${_module.label}',
              style: MoxiapTheme.serif(size: 14, color: MoxiapTheme.inkMuted),
            ),
            const SizedBox(height: 6),
            Text(_module.hint,
                textAlign: TextAlign.center,
                style: MoxiapTheme.caption(size: 11, spacing: .2)),
            const SizedBox(height: 16),
            if (_module == _WorkspaceModule.outline)
              FilledButton.icon(
                onPressed: () => _addNode(),
                icon: const Icon(Icons.add, size: 16),
                label: const Text('新建大纲'),
              ),
          ],
        ),
      ),
    );
  }

  Widget _editorPanel({required bool compact}) {
    final hasSelection = switch (_module) {
      _WorkspaceModule.outline => _selectedNode != null,
      _WorkspaceModule.settings => _selectedSetting != null,
      _WorkspaceModule.characters =>
        _characterDraft || _selectedCharacter != null,
    };

    if (!hasSelection) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.edit_note, size: 30, color: MoxiapTheme.inkFaint),
            const SizedBox(height: 10),
            Text(
              switch (_module) {
                _WorkspaceModule.outline => '选择左侧条目开始写',
                _WorkspaceModule.settings => '选择或新增一条设定',
                _WorkspaceModule.characters => '选择或新增一张人物卡',
              },
              style: MoxiapTheme.caption(size: 12, spacing: .3),
            ),
          ],
        ),
      );
    }

    if (_module == _WorkspaceModule.characters) {
      return _characterEditor(compact: compact);
    }

    final node = _selectedNode;
    final levelLabel = _module == _WorkspaceModule.outline
        ? _levelLabel(node!.level)
        : '设定';

    return Padding(
      padding:
          EdgeInsets.fromLTRB(compact ? 16 : 22, 14, compact ? 16 : 22, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: MoxiapTheme.cinnabarTint.withValues(alpha: .6),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(levelLabel,
                    style: const TextStyle(
                        fontSize: 10.5, color: MoxiapTheme.cinnabarDeep)),
              ),
              const Spacer(),
              TextButton.icon(
                onPressed: _module == _WorkspaceModule.outline
                    ? _saveNode
                    : _saveSetting,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('保存'),
              ),
            ],
          ),
          TextField(
            controller: _titleCtrl,
            decoration: InputDecoration(
              labelText: _module == _WorkspaceModule.outline ? '标题' : '设定名称',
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
              decoration: InputDecoration(
                hintText: _module == _WorkspaceModule.outline
                    ? '这一条要写什么：目标、冲突、关键事件…'
                    : '设定内容…',
                border: const OutlineInputBorder(),
                alignLabelWithHint: true,
              ),
              style: const TextStyle(fontSize: 13.5, height: 1.7),
            ),
          ),
        ],
      ),
    );
  }

  Widget _characterEditor({required bool compact}) {
    Widget field(TextEditingController c, String label, {int lines = 3}) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: TextField(
          controller: c,
          maxLines: lines,
          decoration: InputDecoration(
            labelText: label,
            border: const OutlineInputBorder(),
            alignLabelWithHint: true,
            isDense: true,
          ),
          style: const TextStyle(fontSize: 13.5, height: 1.6),
        ),
      );
    }

    return SingleChildScrollView(
      padding:
          EdgeInsets.fromLTRB(compact ? 16 : 22, 14, compact ? 16 : 22, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Text('人物卡',
                  style: TextStyle(
                      fontSize: 10.5, color: MoxiapTheme.cinnabarDeep)),
              const Spacer(),
              TextButton.icon(
                onPressed: _saveCharacter,
                icon: const Icon(Icons.save_outlined, size: 16),
                label: const Text('保存'),
              ),
            ],
          ),
          field(_titleCtrl, '角色名', lines: 1),
          field(_backgroundCtrl, '背景'),
          field(_personalityCtrl, '性格'),
          field(_relationCtrl, '关系'),
        ],
      ),
    );
  }

  Future<void> _openEditorSheet() async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.of(ctx).viewInsets.bottom),
        child: FractionallySizedBox(
          heightFactor: .92,
          child: SafeArea(child: _editorPanel(compact: true)),
        ),
      ),
    );
  }
}

class _ModuleRail extends StatelessWidget {
  const _ModuleRail({required this.selected, required this.onSelect});

  final _WorkspaceModule selected;
  final ValueChanged<_WorkspaceModule> onSelect;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 96,
      color: MoxiapTheme.paperRail,
      child: Column(
        children: [
          const SizedBox(height: 12),
          for (final module in _WorkspaceModule.values)
            InkWell(
              onTap: () => onSelect(module),
              child: Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(vertical: 14),
                color: selected == module
                    ? MoxiapTheme.cinnabarTint.withValues(alpha: .55)
                    : Colors.transparent,
                child: Column(
                  children: [
                    Icon(
                      module.icon,
                      size: 20,
                      color: selected == module
                          ? MoxiapTheme.cinnabarDeep
                          : MoxiapTheme.inkMuted,
                    ),
                    const SizedBox(height: 5),
                    Text(
                      module.label,
                      style: TextStyle(
                        fontSize: 12,
                        letterSpacing: .5,
                        color: selected == module
                            ? MoxiapTheme.cinnabarDeep
                            : MoxiapTheme.inkMuted,
                        fontWeight: selected == module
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
