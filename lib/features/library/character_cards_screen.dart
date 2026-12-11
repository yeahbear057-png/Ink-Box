import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/setting_entry.dart';
import '../../providers/app_providers.dart';

/// 人物卡：按角色名把「取名 / 背景 / 性格 / 关系」四类设定聚成一张卡。
class CharacterCardsScreen extends ConsumerStatefulWidget {
  const CharacterCardsScreen({super.key, required this.book});

  final Book book;

  @override
  ConsumerState<CharacterCardsScreen> createState() =>
      _CharacterCardsScreenState();
}

class _CharacterCardsScreenState extends ConsumerState<CharacterCardsScreen> {
  static const List<SettingCategory> _fields = [
    SettingCategory.characterName,
    SettingCategory.characterBackground,
    SettingCategory.characterPersonality,
    SettingCategory.characterRelationship,
  ];

  List<SettingEntry> _entries = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final all = await ref.read(repositoryProvider).getSettings(widget.book.id);
    if (!mounted) return;
    setState(() {
      _entries = all.where((e) => _fields.contains(e.category)).toList()
        ..sort((a, b) => a.createdAt.compareTo(b.createdAt));
      _loading = false;
    });
  }

  /// 角色名 → 四类内容。
  Map<String, Map<SettingCategory, String>> _grouped() {
    final map = <String, Map<SettingCategory, String>>{};
    for (final entry in _entries) {
      final name = entry.name.trim();
      if (name.isEmpty) continue;
      final bucket = map.putIfAbsent(name, () => {});
      final existing = bucket[entry.category];
      final value = entry.content.trim();
      if (value.isEmpty) {
        bucket.putIfAbsent(entry.category, () => '');
        continue;
      }
      bucket[entry.category] =
          (existing == null || existing.isEmpty) ? value : '$existing\n$value';
    }
    return map;
  }

  Future<void> _edit(String name,
      Map<SettingCategory, String> values, {bool isNew = false}) async {
    final controllers = {
      for (final category in _fields)
        category: TextEditingController(text: values[category] ?? ''),
    };
    final nameController = TextEditingController(text: isNew ? '' : name);

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(isNew ? '新增人物卡' : '编辑人物卡'),
        content: SizedBox(
          width: 520,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: nameController,
                  decoration: const InputDecoration(labelText: '角色名'),
                ),
                const SizedBox(height: 10),
                for (final category in _fields.skip(1)) ...[
                  TextField(
                    controller: controllers[category],
                    maxLines: 3,
                    decoration: InputDecoration(
                      labelText: category.label,
                      alignLabelWithHint: true,
                    ),
                  ),
                  const SizedBox(height: 10),
                ],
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
              child: const Text('保存')),
        ],
      ),
    );

    final newName = nameController.text.trim();
    final newValues = {
      for (final category in _fields) category: controllers[category]!.text,
    };
    for (final controller in controllers.values) {
      controller.dispose();
    }
    nameController.dispose();

    if (saved != true || !mounted) return;
    if (newName.isEmpty) {
      _snack('角色名不能为空');
      return;
    }
    await _persist(newName, newValues, oldName: isNew ? null : name);
    await _load();
  }

  /// 把一张卡写回设定表：先清掉同名同类的旧条目，再按需重建。
  Future<void> _persist(String name, Map<SettingCategory, String> values,
      {String? oldName}) async {
    final repo = ref.read(repositoryProvider);
    final names = {if (oldName != null && oldName.isNotEmpty) oldName, name};

    final existing = _entries
        .where((e) => names.contains(e.name) && _fields.contains(e.category))
        .toList();
    for (final entry in existing) {
      await repo.deleteSetting(entry.id);
    }

    final now = DateTime.now();
    for (final category in _fields) {
      final content = (values[category] ?? '').trim();
      if (category != SettingCategory.characterName && content.isEmpty) continue;
      await repo.saveSetting(SettingEntry(
        id: repo.newId(),
        bookId: widget.book.id,
        category: category,
        name: name,
        content: content,
        createdAt: now,
      ));
    }
  }

  Future<void> _delete(String name) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除人物卡'),
        content: Text('删除「$name」的所有设定？'),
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
    if (ok != true) return;
    final repo = ref.read(repositoryProvider);
    for (final entry in _entries.where((e) => e.name == name)) {
      await repo.deleteSetting(entry.id);
    }
    await _load();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  @override
  Widget build(BuildContext context) {
    final grouped = _grouped();
    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      appBar: AppBar(
        title: Text('人物卡 · ${widget.book.title}'),
        actions: [
          TextButton.icon(
            onPressed: () => _edit('', const {}, isNew: true),
            icon: const Icon(Icons.add, size: 18),
            label: const Text('新增'),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : grouped.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.people_outline,
                          size: 30, color: MoxiapTheme.inkFaint),
                      const SizedBox(height: 10),
                      Text(
                        '还没有人物卡。点右上角「新增」，把角色、背景、性格与关系收在一张卡里。',
                        textAlign: TextAlign.center,
                        style: MoxiapTheme.caption(size: 12, spacing: .2),
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: grouped.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final name = grouped.keys.elementAt(index);
                    final values = grouped[name]!;
                    return Card(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(16, 14, 8, 14),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            CircleAvatar(
                              radius: 18,
                              backgroundColor:
                                  MoxiapTheme.cinnabarTint.withValues(alpha: .6),
                              child: Text(
                                name.substring(0, 1),
                                style: MoxiapTheme.serif(
                                    size: 16, color: MoxiapTheme.cinnabarDeep),
                              ),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(name,
                                      style: MoxiapTheme.serif(
                                          size: 16, letterSpacing: 1)),
                                  const SizedBox(height: 6),
                                  for (final category in _fields.skip(1))
                                    if ((values[category] ?? '').trim().isNotEmpty)
                                      Padding(
                                        padding: const EdgeInsets.only(bottom: 4),
                                        child: Text.rich(
                                          TextSpan(children: [
                                            TextSpan(
                                              text: '${category.label}：',
                                              style: MoxiapTheme.caption(
                                                size: 11,
                                                spacing: .3,
                                                color: MoxiapTheme.inkFaint,
                                              ),
                                            ),
                                            TextSpan(
                                              text: values[category],
                                              style: const TextStyle(
                                                fontSize: 12.5,
                                                height: 1.6,
                                                color: MoxiapTheme.inkSoft,
                                              ),
                                            ),
                                          ]),
                                        ),
                                      ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: '编辑',
                              icon: const Icon(Icons.edit_outlined, size: 18),
                              onPressed: () => _edit(name, values),
                            ),
                            IconButton(
                              tooltip: '删除',
                              icon: const Icon(Icons.delete_outline, size: 18),
                              onPressed: () => _delete(name),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
    );
  }
}
