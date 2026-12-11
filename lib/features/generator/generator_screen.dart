import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../data/models/setting_entry.dart';
import '../../domain/kernel/creation_kernel.dart';
import '../../providers/app_providers.dart';
import '../common/page_header.dart';
import '../../services/ai_service.dart';

enum _GenMode { naming, background, personality, relationship }

class GeneratorScreen extends ConsumerStatefulWidget {
  const GeneratorScreen({super.key, this.book});

  /// 从作品工作台进入时锁定这本书；为空则默认取第一本并可切换。
  final Book? book;

  @override
  ConsumerState<GeneratorScreen> createState() => _GeneratorScreenState();
}

class _GeneratorScreenState extends ConsumerState<GeneratorScreen> {
  Book? _book;
  SettingCategory _category = SettingCategory.characterName;
  final _primaryController = TextEditingController();
  final _extraController = TextEditingController();
  int _count = 10;
  bool _busy = false;
  List<String> _results = [];
  String? _error;
  List<SettingEntry> _history = [];

  _GenMode get _mode {
    if (_category == SettingCategory.characterBackground)
      return _GenMode.background;
    if (_category == SettingCategory.characterPersonality)
      return _GenMode.personality;
    if (_category == SettingCategory.characterRelationship)
      return _GenMode.relationship;
    return _GenMode.naming;
  }

  @override
  void initState() {
    super.initState();
    _initBook();
  }

  @override
  void dispose() {
    _primaryController.dispose();
    _extraController.dispose();
    super.dispose();
  }

  Future<void> _initBook() async {
    if (widget.book != null) {
      if (!mounted) return;
      setState(() => _book = widget.book);
      await _loadHistory();
      return;
    }
    final books = await ref.read(booksProvider.future);
    if (!mounted || books.isEmpty) return;
    setState(() => _book = books.first);
    await _loadHistory();
  }

  Future<void> _loadHistory() async {
    if (_book == null) return;
    final entries = await ref
        .read(repositoryProvider)
        .getSettings(_book!.id, category: _category);
    if (!mounted) return;
    setState(() => _history = entries);
  }

  Future<void> _generate() async {
    final book = _book;
    if (book == null) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('请先创建一本书')));
      return;
    }
    final config = await ref.read(defaultAiConfigProvider.future);
    if (config == null || config.apiKey.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('请先在「设置 → AI 模型配置」中配置模型')),
      );
      return;
    }

    final kernel = CreationKernel(book);
    late final String prompt;
    switch (_mode) {
      case _GenMode.naming:
        prompt = kernel.namingPrompt(
          category: _category,
          keyword: _primaryController.text.trim(),
          count: _count,
        );
      case _GenMode.background:
        prompt = kernel.backgroundPrompt(
          _primaryController.text.trim().isEmpty
              ? '主角'
              : _primaryController.text.trim(),
          requirement: _extraController.text.trim(),
        );
      case _GenMode.personality:
        prompt = kernel.personalityPrompt(
          _primaryController.text.trim().isEmpty
              ? '主角'
              : _primaryController.text.trim(),
        );
      case _GenMode.relationship:
        prompt = kernel.relationshipPrompt(
          CreationKernel.parseLines(
              _primaryController.text.replaceAll(RegExp(r'[,，、]'), '\n')),
          requirement: _extraController.text.trim(),
        );
    }

    if (!mounted) return;
    setState(() {
      _busy = true;
      _error = null;
      _results = [];
    });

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
      if (!mounted) return;
      setState(() => _results = CreationKernel.parseLines(result.content));
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _saveResults() async {
    if (_book == null || _results.isEmpty) return;
    final repo = ref.read(repositoryProvider);
    final now = DateTime.now();
    for (final line in _results) {
      if (_mode == _GenMode.naming) {
        await repo.saveSetting(SettingEntry(
          id: repo.newId(),
          bookId: _book!.id,
          category: _category,
          name: line,
          content: '',
          createdAt: now,
        ));
      } else {
        await repo.saveSetting(SettingEntry(
          id: repo.newId(),
          bookId: _book!.id,
          category: _category,
          name: _primaryController.text.trim().isEmpty
              ? _category.label
              : _primaryController.text.trim(),
          content: line,
          createdAt: now,
        ));
      }
    }
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('已保存到设定库')));
    await _loadHistory();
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
                  title: '设定',
                  subtitle: '角色、地名、势力、功法…按分类生成，并沉淀到设定库',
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
                    return SingleChildScrollView(
                      padding: EdgeInsets.fromLTRB(hPad, 8, hPad, 32),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Card(
                            child: Padding(
                              padding: const EdgeInsets.all(16),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.stretch,
                                children: [
                                  DropdownButtonFormField<String>(
                                    initialValue: _book!.id,
                                    decoration: const InputDecoration(
                                        labelText: '目标书籍'),
                                    items: books
                                        .map((b) => DropdownMenuItem(
                                            value: b.id, child: Text(b.title)))
                                        .toList(),
                                    onChanged: (id) async {
                                      setState(() {
                                        _book =
                                            books.firstWhere((b) => b.id == id);
                                        _results = [];
                                      });
                                      await _loadHistory();
                                    },
                                  ),
                                  const SizedBox(height: 16),
                                  SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    child: Row(
                                      children: SettingCategory.values.map((c) {
                                        return Padding(
                                          padding:
                                              const EdgeInsets.only(right: 8),
                                          child: ChoiceChip(
                                            label: Text(c.label),
                                            selected: _category == c,
                                            onSelected: (_) async {
                                              setState(() {
                                                _category = c;
                                                _results = [];
                                              });
                                              await _loadHistory();
                                            },
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                  const SizedBox(height: 16),
                                  TextField(
                                    controller: _primaryController,
                                    decoration: InputDecoration(
                                      labelText: switch (_mode) {
                                        _GenMode.naming => '参考关键词',
                                        _GenMode.background => '角色名',
                                        _GenMode.personality => '角色名',
                                        _GenMode.relationship => '角色列表（用逗号分隔）',
                                      },
                                    ),
                                  ),
                                  if (_mode != _GenMode.personality) ...[
                                    const SizedBox(height: 12),
                                    TextField(
                                      controller: _extraController,
                                      maxLines: 2,
                                      decoration: const InputDecoration(
                                          labelText: '补充要求（可选）'),
                                    ),
                                  ],
                                  if (_mode == _GenMode.naming) ...[
                                    const SizedBox(height: 12),
                                    Row(
                                      children: [
                                        const Text('生成数量'),
                                        const Spacer(),
                                        SizedBox(
                                          width: 120,
                                          child: Slider(
                                            value: _count.toDouble(),
                                            min: 3,
                                            max: 30,
                                            divisions: 27,
                                            label: '$_count',
                                            onChanged: (v) => setState(
                                                () => _count = v.round()),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                  const SizedBox(height: 16),
                                  FilledButton.icon(
                                    onPressed: _busy ? null : _generate,
                                    icon: _busy
                                        ? const SizedBox(
                                            height: 16,
                                            width: 16,
                                            child: CircularProgressIndicator(
                                                strokeWidth: 2),
                                          )
                                        : const Icon(Icons.auto_awesome),
                                    label: const Text('生成'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          if (_error != null)
                            Padding(
                              padding: const EdgeInsets.only(top: 12),
                              child: Text(_error!,
                                  style: const TextStyle(color: Colors.red)),
                            ),
                          if (_results.isNotEmpty) ...[
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Text('生成结果',
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium),
                                const Spacer(),
                                TextButton.icon(
                                  onPressed: () {
                                    Clipboard.setData(ClipboardData(
                                        text: _results.join('\n')));
                                    ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(content: Text('已复制')));
                                  },
                                  icon: const Icon(Icons.copy),
                                  label: const Text('复制'),
                                ),
                                TextButton.icon(
                                  onPressed: _saveResults,
                                  icon: const Icon(Icons.save_outlined),
                                  label: const Text('入库'),
                                ),
                              ],
                            ),
                            Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: _results
                                      .map((line) => Padding(
                                            padding: const EdgeInsets.symmetric(
                                                vertical: 4),
                                            child: Text('· $line'),
                                          ))
                                      .toList(),
                                ),
                              ),
                            ),
                          ],
                          const SizedBox(height: 20),
                          Text('已保存的${_category.label}',
                              style: Theme.of(context).textTheme.titleMedium),
                          const SizedBox(height: 8),
                          if (_history.isEmpty)
                            const Text('暂无记录',
                                style: TextStyle(color: Colors.grey))
                          else
                            ..._history.map(
                              (e) => ListTile(
                                title: Text(e.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis),
                                subtitle: e.content.isEmpty
                                    ? null
                                    : Text(e.content,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis),
                                trailing: IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () async {
                                    await ref
                                        .read(repositoryProvider)
                                        .deleteSetting(e.id);
                                    await _loadHistory();
                                  },
                                ),
                              ),
                            ),
                        ],
                      ),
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
