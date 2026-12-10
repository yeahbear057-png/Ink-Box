import 'package:flutter/material.dart';

import '../../core/novel_catalog.dart';
import '../../core/theme.dart';

/// 新建书籍时提交的数据。
class BookDraft {
  final String title;
  final String author;
  final String genre;
  final List<String> tags;
  final String description;

  const BookDraft({
    required this.title,
    required this.author,
    required this.genre,
    required this.tags,
    required this.description,
  });
}

/// 新建书籍弹窗：类型改为下拉选择，支持按分类挑选标签。
Future<BookDraft?> showNewBookDialog(BuildContext context) {
  return showDialog<BookDraft>(
    context: context,
    builder: (_) => const _NewBookDialog(),
  );
}

class _NewBookDialog extends StatefulWidget {
  const _NewBookDialog();

  @override
  State<_NewBookDialog> createState() => _NewBookDialogState();
}

class _NewBookDialogState extends State<_NewBookDialog> {
  final _titleCtrl = TextEditingController();
  final _authorCtrl = TextEditingController();
  final _descCtrl = TextEditingController();
  String _genre = NovelCatalog.genres.first;
  final List<String> _tags = [];
  String? _error;

  @override
  void dispose() {
    _titleCtrl.dispose();
    _authorCtrl.dispose();
    _descCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickTags() async {
    final picked = await showModalBottomSheet<List<String>>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MoxiapTheme.paperCardSoft,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
      ),
      builder: (_) => _TagPickerSheet(initial: List.of(_tags)),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _tags
        ..clear()
        ..addAll(picked);
    });
  }

  void _submit() {
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      setState(() => _error = '书名不能为空');
      return;
    }
    Navigator.pop(
      context,
      BookDraft(
        title: title,
        author: _authorCtrl.text.trim(),
        genre: _genre,
        tags: List.unmodifiable(_tags),
        description: _descCtrl.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('新建书籍'),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: _titleCtrl,
                autofocus: true,
                textInputAction: TextInputAction.next,
                decoration: const InputDecoration(
                  labelText: '书名 *',
                  hintText: '例如：星海之墟',
                ),
                onChanged: (_) {
                  if (_error != null) setState(() => _error = null);
                },
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _authorCtrl,
                textInputAction: TextInputAction.next,
                decoration:
                    const InputDecoration(labelText: '作者', hintText: '笔名'),
              ),
              const SizedBox(height: 14),
              DropdownButtonFormField<String>(
                initialValue: _genre,
                isExpanded: true,
                decoration: const InputDecoration(labelText: '小说类型'),
                borderRadius: BorderRadius.circular(4),
                dropdownColor: MoxiapTheme.paperCardSoft,
                style: const TextStyle(fontSize: 13.5, color: MoxiapTheme.ink),
                items: NovelCatalog.genres
                    .map(
                      (g) => DropdownMenuItem(
                        value: g,
                        child: Row(
                          children: [
                            Text(g),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(
                                NovelCatalog.genreHints[g] ?? '',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: MoxiapTheme.caption(
                                  size: 10.5,
                                  spacing: .4,
                                  color: MoxiapTheme.inkFaint,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (v) {
                  if (v != null) setState(() => _genre = v);
                },
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Text(
                    '标 签',
                    style: MoxiapTheme.caption(
                      size: 11.5,
                      spacing: 1.6,
                      color: MoxiapTheme.inkMuted,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Text(
                    '${_tags.length}/${NovelCatalog.maxTags}',
                    style: MoxiapTheme.caption(
                      size: 10.5,
                      spacing: .5,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  TextButton.icon(
                    onPressed: _pickTags,
                    icon: const Icon(Icons.add, size: 16),
                    label: const Text('选择标签'),
                    style: TextButton.styleFrom(
                      foregroundColor: MoxiapTheme.cinnabar,
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      minimumSize: const Size(0, 32),
                      textStyle:
                          const TextStyle(fontSize: 12, letterSpacing: .8),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Container(
                width: double.infinity,
                constraints: const BoxConstraints(minHeight: 44),
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: MoxiapTheme.paperCard,
                  border: Border.all(color: MoxiapTheme.paperLine),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: _tags.isEmpty
                    ? Text(
                        '可选，便于书架检索与同类推荐',
                        style: MoxiapTheme.caption(
                          size: 11,
                          spacing: .6,
                          color: MoxiapTheme.inkFaint,
                        ),
                      )
                    : Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: _tags
                            .map(
                              (t) => _MiniTag(
                                label: t,
                                onRemove: () => setState(() => _tags.remove(t)),
                              ),
                            )
                            .toList(),
                      ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _descCtrl,
                maxLines: 3,
                decoration:
                    const InputDecoration(labelText: '简介', hintText: '一句话梗概'),
              ),
              if (_error != null) ...[
                const SizedBox(height: 10),
                Text(
                  _error!,
                  style: const TextStyle(
                      fontSize: 12, color: MoxiapTheme.cinnabar),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('取消')),
        FilledButton(onPressed: _submit, child: const Text('创 建')),
      ],
    );
  }
}

class _MiniTag extends StatelessWidget {
  const _MiniTag({required this.label, this.onRemove});

  final String label;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: EdgeInsets.fromLTRB(8, 4, onRemove == null ? 8 : 4, 4),
      decoration: BoxDecoration(
        color: MoxiapTheme.cinnabarTint,
        borderRadius: BorderRadius.circular(2),
        border: Border.all(color: const Color(0xFFDCC7A8)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11.5,
              color: MoxiapTheme.cinnabarDeep,
              letterSpacing: .5,
            ),
          ),
          if (onRemove != null)
            GestureDetector(
              onTap: onRemove,
              child: const Padding(
                padding: EdgeInsets.only(left: 2),
                child: Icon(Icons.close, size: 13, color: MoxiapTheme.cinnabar),
              ),
            ),
        ],
      ),
    );
  }
}

/// 标签选择面板：搜索 + 分组多选，最多 [NovelCatalog.maxTags] 个。
class _TagPickerSheet extends StatefulWidget {
  const _TagPickerSheet({required this.initial});

  final List<String> initial;

  @override
  State<_TagPickerSheet> createState() => _TagPickerSheetState();
}

class _TagPickerSheetState extends State<_TagPickerSheet> {
  final _searchCtrl = TextEditingController();
  late final List<String> _selected = List.of(widget.initial);
  String _keyword = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _toggle(String tag) {
    setState(() {
      if (_selected.contains(tag)) {
        _selected.remove(tag);
      } else if (_selected.length >= NovelCatalog.maxTags) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('最多选择 ${NovelCatalog.maxTags} 个标签')),
        );
      } else {
        _selected.add(tag);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final groups = NovelCatalog.search(_keyword);
    final maxHeight = MediaQuery.of(context).size.height * .78;

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
              child: Row(
                children: [
                  Text('选择标签',
                      style: MoxiapTheme.serif(size: 17, letterSpacing: 3)),
                  const SizedBox(width: 12),
                  Text(
                    '已选 ${_selected.length}/${NovelCatalog.maxTags}',
                    style: MoxiapTheme.caption(
                      size: 11,
                      spacing: .6,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ),
                  const Spacer(),
                  TextButton(
                    onPressed: _selected.isEmpty
                        ? null
                        : () => setState(_selected.clear),
                    child: const Text('清空'),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: TextField(
                controller: _searchCtrl,
                onChanged: (v) => setState(() => _keyword = v),
                decoration: const InputDecoration(
                  isDense: true,
                  hintText: '搜索标签，如「重生」「群像」',
                  prefixIcon: Icon(Icons.search, size: 17),
                  prefixIconConstraints:
                      BoxConstraints(minWidth: 36, minHeight: 36),
                ),
              ),
            ),
            const SizedBox(height: 6),
            Flexible(
              child: groups.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Text(
                        '没有匹配的标签',
                        style: MoxiapTheme.caption(color: MoxiapTheme.inkFaint),
                      ),
                    )
                  : ListView.builder(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
                      itemCount: groups.length,
                      itemBuilder: (context, i) {
                        final group = groups[i];
                        return Padding(
                          padding: const EdgeInsets.only(bottom: 14),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                group.title,
                                style: MoxiapTheme.caption(
                                  size: 10.5,
                                  spacing: 2.4,
                                  color: MoxiapTheme.inkFaint,
                                ),
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 7,
                                runSpacing: 7,
                                children: group.tags.map((tag) {
                                  final on = _selected.contains(tag);
                                  return _TagChip(
                                    label: tag,
                                    selected: on,
                                    onTap: () => _toggle(tag),
                                  );
                                }).toList(),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
            Container(
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: MoxiapTheme.paperLine)),
              ),
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _selected.isEmpty ? '未选择标签' : _selected.join(' · '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11, spacing: .5),
                    ),
                  ),
                  const SizedBox(width: 12),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, _selected),
                    child: const Text('确 定'),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TagChip extends StatelessWidget {
  const _TagChip(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? MoxiapTheme.cinnabarTint : MoxiapTheme.paperCard,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(2),
        side: BorderSide(
          color: selected ? MoxiapTheme.cinnabar : MoxiapTheme.paperLine,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(2),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              letterSpacing: .4,
              color: selected ? MoxiapTheme.cinnabarDeep : MoxiapTheme.inkSoft,
            ),
          ),
        ),
      ),
    );
  }
}
