import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/theme.dart';
import '../../data/models/book.dart';
import '../../providers/app_providers.dart';
import '../editor/editor_screen.dart';

class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  final _searchController = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _createBook() async {
    final titleCtrl = TextEditingController();
    final authorCtrl = TextEditingController();
    final genreCtrl = TextEditingController(text: '玄幻');
    final descCtrl = TextEditingController();

    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('新建书籍'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: '书名 *', hintText: '例如：星海之墟')),
              const SizedBox(height: 12),
              TextField(controller: authorCtrl, decoration: const InputDecoration(labelText: '作者')),
              const SizedBox(height: 12),
              TextField(controller: genreCtrl, decoration: const InputDecoration(labelText: '小说类型', hintText: '玄幻 / 仙侠 / 都市 / 科幻 …')),
              const SizedBox(height: 12),
              TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: '简介')),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('取消')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('创建')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (titleCtrl.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('书名不能为空')));
      return;
    }

    final now = DateTime.now();
    final book = Book(
      id: const Uuid().v4(),
      title: titleCtrl.text.trim(),
      author: authorCtrl.text.trim(),
      genre: genreCtrl.text.trim(),
      description: descCtrl.text.trim(),
      createdAt: now,
      updatedAt: now,
    );
    await ref.read(repositoryProvider).saveBook(book);
    ref.invalidate(booksProvider);
    if (!mounted) return;
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => EditorScreen(book: book)),
    );
  }

  Future<void> _deleteBook(Book book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('删除书籍'),
        content: Text('确定删除《${book.title}》？该书籍的章节、大纲与设定将一并删除，此操作不可恢复。'),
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
    await ref.read(repositoryProvider).deleteBook(book.id);
    ref.invalidate(booksProvider);
  }

  @override
  Widget build(BuildContext context) {
    final booksAsync = ref.watch(booksProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('书籍库'),
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh),
            onPressed: () => ref.invalidate(booksProvider),
            tooltip: '刷新',
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _createBook,
        icon: const Icon(Icons.add),
        label: const Text('新建书籍'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              controller: _searchController,
              decoration: const InputDecoration(
                hintText: '搜索书名 / 类型 / 简介',
                prefixIcon: Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          Expanded(
            child: booksAsync.when(
              loading: () => const Center(child: CircularProgressIndicator()),
              error: (e, _) => Center(child: Text('加载失败：$e')),
              data: (books) {
                final visible = books.where((b) {
                  if (_query.isEmpty) return true;
                  return b.title.toLowerCase().contains(_query) ||
                      b.genre.toLowerCase().contains(_query) ||
                      b.description.toLowerCase().contains(_query);
                }).toList();
                if (visible.isEmpty) {
                  return const Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.auto_stories_outlined, size: 64, color: Colors.grey),
                        SizedBox(height: 12),
                        Text('还没有书籍，点击右下角新建一本吧'),
                      ],
                    ),
                  );
                }
                return ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 88),
                  itemCount: visible.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 10),
                  itemBuilder: (context, index) {
                    final book = visible[index];
                    return Card(
                      child: ListTile(
                        leading: CircleAvatar(
                          backgroundColor: MoxiapTheme.cinnabar.withOpacity(0.12),
                          child: Text(book.title.substring(0, 1),
                              style: const TextStyle(color: MoxiapTheme.cinnabar)),
                        ),
                        title: Text(book.title,
                            style: const TextStyle(fontWeight: FontWeight.w600)),
                        subtitle: Text(
                          '${book.genre} · ${book.author.isEmpty ? '佚名' : book.author}'
                          '\n${book.description.isEmpty ? '暂无简介' : book.description}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        isThreeLine: true,
                        trailing: PopupMenuButton<String>(
                          onSelected: (v) {
                            if (v == 'delete') _deleteBook(book);
                          },
                          itemBuilder: (_) => [
                            const PopupMenuItem(value: 'delete', child: Text('删除书籍')),
                          ],
                        ),
                        onTap: () => Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => EditorScreen(book: book)),
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
