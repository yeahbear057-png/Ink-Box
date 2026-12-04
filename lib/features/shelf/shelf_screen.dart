import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../data/models/deconstruction_source.dart';
import '../../domain/market/market_models.dart';
import '../../domain/shelf/shelf_models.dart';
import '../../providers/shelf_provider.dart';
import '../../services/text_extract.dart';
import '../common/page_header.dart';
import '../deconstruct/deconstruction_screen.dart';
import 'shelf_auth_dialog.dart';

/// 书架：把各大平台看到的书与本地导入的书收在一处，标记来源、随时开读或拆解。
///
/// 与「作品」分开：作品是作者自己写的书，书架是读者视角的收藏。
class ShelfScreen extends ConsumerStatefulWidget {
  const ShelfScreen({super.key});

  @override
  ConsumerState<ShelfScreen> createState() => _ShelfScreenState();
}

enum _ShelfFilter { all, market, local }

class _ShelfScreenState extends ConsumerState<ShelfScreen> {
  _ShelfFilter _filter = _ShelfFilter.all;
  bool _importing = false;

  Future<void> _importBook() async {
    if (_importing) return;
    setState(() => _importing = true);
    try {
      List<PlatformFile> files;
      try {
        files = await FilePicker.pickFiles(
          dialogTitle: '导入书到书架',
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
          extracted =
              TextExtractor.fromBytes(await file.readAsBytes(), file.name);
        }
      } catch (e) {
        _snack('读取文件失败：$e');
        return;
      }
      if (!extracted.ok) {
        _snack(extracted.error ?? '这个文件没有可解析的正文。');
        return;
      }
      if (extracted.charCount < 200) {
        _snack('正文太短（不足 200 字），不像一本完整的书。');
        return;
      }

      final title = extracted.sourceName.replaceFirst(RegExp(r'\.[^.]+$'), '');
      final book = await ref
          .read(shelfProvider.notifier)
          .addImported(extracted, title: title);
      if (!mounted) return;
      _snack(
        '已导入书架：${book.title}（${extracted.format} · ${extracted.charCount} 字）' +
            ((extracted.warning ?? '').isEmpty ? '' : '；${extracted.warning}'),
        long: true,
      );
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _managePlatform(MarketPlatform platform) async {
    final state = ref.read(shelfProvider);
    final account = state.accountOf(platform.id);
    if (account != null) {
      final action = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('${platform.name} · 已授权'),
          content: Text(
            '账号：${account.maskedAccount}\n'
            '授权时间：${_dateText(account.authorizedAt)}\n\n'
            '书架里来自${platform.name}的书会保留来源标记。'
            '墨匣不保存你的密码；如需更换账号可重新授权。',
            style: const TextStyle(fontSize: 13, height: 1.7),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, 'revoke'),
              child: const Text('解除授权'),
            ),
            TextButton(
                onPressed: () => Navigator.pop(ctx), child: const Text('关闭')),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, 'reauth'),
              child: const Text('换账号'),
            ),
          ],
        ),
      );
      if (action == 'revoke') {
        await ref.read(shelfProvider.notifier).revoke(platform.id);
        if (!mounted) return;
        _snack('已解除${platform.name}授权，书架里的书记录仍然保留。');
      } else if (action == 'reauth') {
        if (!mounted) return;
        final name = await showShelfAuthDialog(
          context,
          platformName: platform.name,
          initialAccount: account.account,
        );
        if (name == null || name.trim().isEmpty) return;
        await ref.read(shelfProvider.notifier).authorize(
              platformId: platform.id,
              platformName: platform.name,
              account: name,
            );
        if (mounted) _snack('已更新${platform.name}的授权账号');
      }
      return;
    }

    final name =
        await showShelfAuthDialog(context, platformName: platform.name);
    if (name == null || name.trim().isEmpty) return;
    await ref.read(shelfProvider.notifier).authorize(
          platformId: platform.id,
          platformName: platform.name,
          account: name,
        );
    if (mounted) _snack('已授权${platform.name}，市场里可以一键加入书架了。');
  }

  Future<void> _openBook(ShelfBook book) async {
    if (book.fromMarket) {
      await _openUrl(book.url);
      return;
    }
    final text = await ref.read(shelfProvider.notifier).readText(book);
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      _snack('这本书的正文没有保存下来（可能导入时写入失败），可以重新导入。');
      return;
    }
    await showDialog(
      context: context,
      builder: (_) => _ShelfReader(book: book, text: text),
    );
  }

  Future<void> _openUrl(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) {
      _snack('这本书没有可打开的原书链接。');
      return;
    }
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) _snack('未能打开浏览器，链接：$url', long: true);
  }

  Future<void> _remove(ShelfBook book) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('移出书架'),
        content: Text(
          book.fromMarket
              ? '把《${book.title}》移出书架？原平台的收藏不受影响。'
              : '把《${book.title}》移出书架？导入的正文副本会一并删除。',
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('取消')),
          FilledButton(
            style: FilledButton.styleFrom(
                backgroundColor: MoxiapTheme.cinnabarDeep),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('移 出'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    await ref.read(shelfProvider.notifier).remove(book);
    if (mounted) _snack('已移出书架：${book.title}');
  }

  Future<void> _deconstruct(ShelfBook book) async {
    final text = book.fromMarket
        ? ''
        : await ref.read(shelfProvider.notifier).readText(book);
    if (!mounted) return;
    if (text == null || text.isEmpty) {
      _snack('需要先打开这本书的正文，才能拆解。');
      return;
    }
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => DeconstructionScreen(
          initialSource:
              ExtractedText(text: text, sourceName: book.title, format: 'TXT'),
        ),
      ),
    );
  }

  void _snack(String message, {bool long = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(message, maxLines: 3, overflow: TextOverflow.ellipsis),
        duration: Duration(seconds: long ? 6 : 3),
      ),
    );
  }

  static String _dateText(int millis) {
    if (millis <= 0) return '未知';
    final time = DateTime.fromMillisecondsSinceEpoch(millis);
    return '${time.year}-${time.month.toString().padLeft(2, '0')}-'
        '${time.day.toString().padLeft(2, '0')}';
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(shelfProvider);

    final visible = switch (_filter) {
      _ShelfFilter.all => state.books,
      _ShelfFilter.market => state.marketBooks,
      _ShelfFilter.local => state.localBooks,
    };

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: LayoutBuilder(
        builder: (context, constraints) {
          final wide = constraints.maxWidth >= 860;
          final hPad = wide ? 56.0 : 20.0;
          return SingleChildScrollView(
            padding: EdgeInsets.fromLTRB(hPad, wide ? 38 : 22, hPad, 48),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 980),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      wide: wide,
                      title: '书架',
                      subtitle: '各大平台收藏与本机导入，统一在这里读、拆、追更',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: _importing ? null : _importBook,
                          icon: _importing
                              ? const SizedBox(
                                  width: 15,
                                  height: 15,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 1.6),
                                )
                              : const Icon(Icons.file_upload_outlined,
                                  size: 17),
                          label: Text(_importing ? '导入中' : '导入书'),
                        ),
                        FilledButton.icon(
                          onPressed: () => _showPlatformSheet(),
                          icon: const Icon(Icons.verified_user_outlined,
                              size: 17),
                          label: const Text('平台授权'),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _AccountStrip(
                      accounts: state.accounts,
                      onManage: _managePlatform,
                    ),
                    const SizedBox(height: 18),
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          for (final filter in _ShelfFilter.values)
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: _FilterChip(
                                label: switch (filter) {
                                  _ShelfFilter.all =>
                                    '全部 ${state.books.length}',
                                  _ShelfFilter.market =>
                                    '平台收藏 ${state.marketBooks.length}',
                                  _ShelfFilter.local =>
                                    '本机导入 ${state.localBooks.length}',
                                },
                                selected: _filter == filter,
                                onTap: () => setState(() => _filter = filter),
                              ),
                            ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 10),
                    if (state.loading)
                      const Padding(
                        padding: EdgeInsets.symmetric(vertical: 70),
                        child: Center(
                          child: SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 1.6),
                          ),
                        ),
                      )
                    else if (visible.isEmpty)
                      _EmptyShelf(
                        filter: _filter,
                        onImport: _importBook,
                        onAuthorize: _showPlatformSheet,
                      )
                    else
                      for (final book in visible)
                        _ShelfRow(
                          book: book,
                          onOpen: () => _openBook(book),
                          onDeconstruct:
                              book.fromMarket ? null : () => _deconstruct(book),
                          onRemove: () => _remove(book),
                        ),
                    const SizedBox(height: 18),
                    Text(
                      '书架是读者视角的收藏，和「作品」分开：作品里是你自己写的书。'
                      '平台收藏需要先授权平台账号，授权只在本机记录，不会保存密码；'
                      '正文与阅读记录都留在本机。',
                      style: MoxiapTheme.caption(
                        size: 11,
                        spacing: .4,
                        color: MoxiapTheme.inkFaint,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Future<void> _showPlatformSheet() async {
    await showDialog(
      context: context,
      builder: (_) => _PlatformSheet(onSelect: _managePlatform),
    );
  }
}

// ------------------------------------------------------------------ 平台授权
ShelfAccount? _accountFor(List<ShelfAccount> accounts, String platformId) {
  for (final account in accounts) {
    if (account.platformId == platformId) return account;
  }
  return null;
}

class _AccountStrip extends StatelessWidget {
  const _AccountStrip({required this.accounts, required this.onManage});

  final List<ShelfAccount> accounts;
  final ValueChanged<MarketPlatform> onManage;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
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
              const Icon(Icons.verified_user_outlined,
                  size: 15, color: MoxiapTheme.inkMuted),
              const SizedBox(width: 6),
              Text(
                '平台账号',
                style: MoxiapTheme.caption(
                  size: 11.5,
                  spacing: 1,
                  color: MoxiapTheme.inkMuted,
                ),
              ),
              const SizedBox(width: 8),
              Text(
                accounts.isEmpty ? '尚未授权' : '已授权 ${accounts.length} 个平台',
                style: MoxiapTheme.caption(
                  size: 11,
                  spacing: .2,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final platform in MarketCatalog.platforms)
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: _AuthChip(
                      platform: platform,
                      account: _accountFor(accounts, platform.id),
                      onTap: () => onManage(platform),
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

class _AuthChip extends StatelessWidget {
  const _AuthChip(
      {required this.platform, required this.account, required this.onTap});

  final MarketPlatform platform;
  final ShelfAccount? account;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final authorized = account != null;
    return Material(
      color: authorized
          ? MoxiapTheme.cinnabarTint.withValues(alpha: .5)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          decoration: BoxDecoration(
            border: Border.all(
              color:
                  authorized ? const Color(0xFFD3BE9C) : MoxiapTheme.paperLine,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            children: [
              Icon(
                authorized ? Icons.check_circle : Icons.add_circle_outline,
                size: 13,
                color: authorized ? MoxiapTheme.cinnabar : MoxiapTheme.inkFaint,
              ),
              const SizedBox(width: 5),
              Text(
                platform.name,
                style: TextStyle(
                  fontSize: 11.5,
                  letterSpacing: .3,
                  color: authorized ? MoxiapTheme.ink : MoxiapTheme.inkMuted,
                ),
              ),
              if (authorized) ...[
                const SizedBox(width: 5),
                Text(
                  account!.maskedAccount,
                  style: MoxiapTheme.caption(
                      size: 10, spacing: 0, color: MoxiapTheme.inkFaint),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _PlatformSheet extends StatelessWidget {
  const _PlatformSheet({required this.onSelect});

  final ValueChanged<MarketPlatform> onSelect;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('平台授权'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                '选择要关联的平台。授权后可把该平台的书一键加入书架；'
                '墨匣不保存密码，只在本机记录授权状态。',
                style: TextStyle(fontSize: 12.5, height: 1.7),
              ),
              const SizedBox(height: 12),
              for (final platform in MarketCatalog.platforms)
                ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    Icons.menu_book_outlined,
                    size: 18,
                    color: Color(platform.accent),
                  ),
                  title: Text(platform.name,
                      style: const TextStyle(fontSize: 13.5)),
                  subtitle: Text(
                    platform.tagline,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11),
                  ),
                  trailing: const Icon(Icons.chevron_right, size: 16),
                  onTap: () {
                    Navigator.pop(context);
                    onSelect(platform);
                  },
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('关闭')),
      ],
    );
  }
}

// ------------------------------------------------------------------ 过滤与列表
class _FilterChip extends StatelessWidget {
  const _FilterChip(
      {required this.label, required this.selected, required this.onTap});

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ChoiceChip(
      label: Text(label),
      selected: selected,
      visualDensity: VisualDensity.compact,
      onSelected: (_) => onTap(),
    );
  }
}

class _ShelfRow extends StatelessWidget {
  const _ShelfRow({
    required this.book,
    required this.onOpen,
    required this.onDeconstruct,
    required this.onRemove,
  });

  final ShelfBook book;
  final VoidCallback onOpen;
  final VoidCallback? onDeconstruct;
  final VoidCallback onRemove;

  static const List<List<Color>> _palette = [
    [Color(0xFFA83B29), Color(0xFF6E2418)],
    [Color(0xFF5A6B52), Color(0xFF35402F)],
    [Color(0xFF3F5268), Color(0xFF243040)],
    [Color(0xFF8A6A3B), Color(0xFF564021)],
  ];

  List<Color> get _spine {
    final hash = book.id.codeUnits.fold<int>(0, (a, b) => a + b);
    return _palette[hash % _palette.length];
  }

  @override
  Widget build(BuildContext context) {
    final meta = [
      book.platformName,
      if (book.author.isNotEmpty) book.author,
      if (book.category.isNotEmpty) book.category,
      if (book.words.isNotEmpty) book.words,
      if (book.status.isNotEmpty) book.status,
      if (!book.fromMarket && book.chars > 0) '${book.chars} 字',
    ].join(' · ');

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCard,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: InkWell(
        onTap: onOpen,
        hoverColor: MoxiapTheme.paperCardSoft,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 13, 8, 13),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 44,
                height: 60,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: _spine,
                  ),
                  borderRadius: BorderRadius.circular(2),
                ),
                child: Text(
                  book.title.isEmpty ? '书' : book.title.substring(0, 1),
                  style: MoxiapTheme.serif(
                    size: 20,
                    color: const Color(0xFFF5E8D2),
                    letterSpacing: 2,
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                MoxiapTheme.serif(size: 16, letterSpacing: 1.2),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _OriginBadge(fromMarket: book.fromMarket),
                      ],
                    ),
                    const SizedBox(height: 5),
                    Text(
                      meta,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: MoxiapTheme.caption(size: 11, spacing: .3),
                    ),
                    if (book.intro.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        book.intro,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          height: 1.55,
                          color: MoxiapTheme.inkSoft,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    onPressed: book.fromMarket ? onOpen : null,
                    tooltip: book.fromMarket ? '打开原书页' : '本机导入',
                    icon: Icon(
                      book.fromMarket
                          ? Icons.open_in_new
                          : Icons.description_outlined,
                      size: 16,
                      color: book.fromMarket
                          ? MoxiapTheme.cinnabar
                          : MoxiapTheme.inkFaint,
                    ),
                    splashRadius: 16,
                  ),
                  if (onDeconstruct != null)
                    IconButton(
                      onPressed: onDeconstruct,
                      tooltip: '拆解这本书',
                      icon: const Icon(
                        Icons.auto_stories_outlined,
                        size: 16,
                        color: MoxiapTheme.inkMuted,
                      ),
                      splashRadius: 16,
                    ),
                  IconButton(
                    onPressed: onRemove,
                    tooltip: '移出书架',
                    icon: const Icon(
                      Icons.bookmark_remove_outlined,
                      size: 16,
                      color: MoxiapTheme.inkFaint,
                    ),
                    splashRadius: 16,
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _OriginBadge extends StatelessWidget {
  const _OriginBadge({required this.fromMarket});

  final bool fromMarket;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: fromMarket ? MoxiapTheme.cinnabarTint : MoxiapTheme.jadeTint,
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        fromMarket ? '平台收藏' : '本机导入',
        style: TextStyle(
          fontSize: 11,
          letterSpacing: .2,
          color: fromMarket ? MoxiapTheme.cinnabarDeep : MoxiapTheme.jade,
        ),
      ),
    );
  }
}

class _EmptyShelf extends StatelessWidget {
  const _EmptyShelf({
    required this.filter,
    required this.onImport,
    required this.onAuthorize,
  });

  final _ShelfFilter filter;
  final VoidCallback onImport;
  final VoidCallback onAuthorize;

  @override
  Widget build(BuildContext context) {
    final text = switch (filter) {
      _ShelfFilter.all => '书 架 还 空 着',
      _ShelfFilter.market => '还 没 有 平 台 收 藏',
      _ShelfFilter.local => '还 没 有 导 入 的 书',
    };
    final hint = switch (filter) {
      _ShelfFilter.all => '去市场挑一本，或把本机的 txt / epub 导进来',
      _ShelfFilter.market => '在「市场」里点书签图标即可加入，加入前需要授权平台账号',
      _ShelfFilter.local => '支持 TXT / Markdown / DOCX / EPUB，导入后可直接拆解',
    };

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 44),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: MoxiapTheme.paperLine)),
      ),
      child: Column(
        children: [
          Text(
            text,
            style: MoxiapTheme.serif(
              size: 15,
              color: MoxiapTheme.inkFaint,
              letterSpacing: 4,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            hint,
            textAlign: TextAlign.center,
            style: MoxiapTheme.caption(size: 11.5, spacing: .3),
          ),
          const SizedBox(height: 20),
          Wrap(
            spacing: 10,
            children: [
              OutlinedButton(onPressed: onImport, child: const Text('导入书')),
              FilledButton(onPressed: onAuthorize, child: const Text('授权平台')),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 阅读
class _ShelfReader extends StatelessWidget {
  const _ShelfReader({required this.book, required this.text});

  final ShelfBook book;
  final String text;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.of(context).size;
    final width = size.width < 700 ? size.width * .9 : 680.0;
    final height = size.height * .62;

    return AlertDialog(
      title: Row(
        children: [
          Expanded(
            child:
                Text(book.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          Text(
            '${book.chars} 字',
            style: MoxiapTheme.caption(size: 11, spacing: .2),
          ),
        ],
      ),
      content: SizedBox(
        width: width,
        height: height,
        child: SingleChildScrollView(
          child: SelectableText(
            text,
            style: const TextStyle(
              fontSize: 13.5,
              height: 1.9,
              color: MoxiapTheme.inkSoft,
              letterSpacing: .2,
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
            onPressed: () => Navigator.pop(context), child: const Text('关闭')),
        FilledButton.icon(
          onPressed: () async {
            final navigator = Navigator.of(context);
            navigator.pop();
            await navigator.push(
              MaterialPageRoute(
                builder: (_) => DeconstructionScreen(
                  initialSource: ExtractedText(
                    text: text,
                    sourceName: book.title,
                    format: 'TXT',
                  ),
                ),
              ),
            );
          },
          icon: const Icon(Icons.auto_stories_outlined, size: 16),
          label: const Text('拆解此书'),
        ),
      ],
    );
  }
}
