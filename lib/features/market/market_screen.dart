import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../domain/market/market_models.dart';
import '../../providers/market_provider.dart';
import '../../providers/shelf_provider.dart';
import '../common/page_header.dart';
import '../shelf/shelf_actions.dart';

/// 市场：各平台公开榜单 + 跨平台搜索 + 一键收进书架。
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key});

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  String _platformId = MarketCatalog.platforms.first.id;
  String _rankId = MarketCatalog.defaultRank.id;

  final _searchController = TextEditingController();
  Timer? _debounce;
  String _query = '';

  MarketPlatform get _platform =>
      MarketCatalog.platforms.firstWhere((p) => p.id == _platformId);

  @override
  void dispose() {
    _debounce?.cancel();
    _searchController.dispose();
    super.dispose();
  }

  void _selectPlatform(MarketPlatform platform) {
    if (platform.id == _platformId) return;
    setState(() {
      _platformId = platform.id;
      if (platform.ranks.isNotEmpty) _rankId = platform.ranks.first.id;
    });
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    final text = value.trim();
    if (text.isEmpty) {
      setState(() => _query = '');
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 550), () {
      if (!mounted) return;
      setState(() => _query = text);
    });
  }

  void _clearQuery() {
    _debounce?.cancel();
    _searchController.clear();
    setState(() => _query = '');
  }

  Future<void> _open(String url) async {
    final uri = Uri.tryParse(url);
    if (uri == null || url.isEmpty) return;
    var ok = false;
    try {
      ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      ok = false;
    }
    if (!ok && mounted) {
      await Clipboard.setData(ClipboardData(text: url));
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('未能打开浏览器，链接已复制到剪贴板')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final searching = _query.isNotEmpty;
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
                constraints: const BoxConstraints(maxWidth: 1000),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    PageHeader(
                      wide: wide,
                      title: '市场',
                      subtitle: '各大平台榜单与跨平台搜索，看看读者现在在追什么',
                      actions: [
                        OutlinedButton.icon(
                          onPressed: searching
                              ? null
                              : () => _open(_platform.officialUrl),
                          icon: const Icon(Icons.open_in_new, size: 16),
                          label: Text(
                            searching ? '检索中' : '打开${_platform.name}',
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 18),
                    _SearchBar(
                      controller: _searchController,
                      onChanged: _onQueryChanged,
                      onClear: _clearQuery,
                      hint: '搜索书名、作者或题材，例如「玄鉴仙族」「无限流」',
                    ),
                    const SizedBox(height: 16),
                    if (searching)
                      _SearchView(
                        query: _query,
                        onOpen: _open,
                        onBack: _clearQuery,
                      )
                    else ...[
                      _PlatformBar(
                          current: _platformId, onSelect: _selectPlatform),
                      const SizedBox(height: 14),
                      if (_platform.crawlable) ...[
                        _RankBar(
                          platform: _platform,
                          current: _rankId,
                          onSelect: (id) => setState(() => _rankId = id),
                        ),
                        const SizedBox(height: 14),
                        _RankBoard(rankId: _rankId, onOpen: _open),
                      ] else
                        _PlatformEntry(platform: _platform, onOpen: _open),
                      const SizedBox(height: 20),
                      Text(
                        '榜单数据来自各平台公开页面，应用只做整理与展示；'
                        '排名与作品版权归原平台所有。平台改版可能导致抓取失败，'
                        '此时可打开官方榜单查看。',
                        style: MoxiapTheme.caption(
                          size: 11,
                          spacing: .4,
                          color: MoxiapTheme.inkFaint,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ 搜索
class _SearchBar extends StatelessWidget {
  const _SearchBar({
    required this.controller,
    required this.onChanged,
    required this.onClear,
    required this.hint,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final VoidCallback onClear;
  final String hint;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: MoxiapTheme.paperCardSoft,
        border: Border.all(color: MoxiapTheme.paperLine),
        borderRadius: BorderRadius.circular(3),
      ),
      child: TextField(
        controller: controller,
        onChanged: onChanged,
        textInputAction: TextInputAction.search,
        cursorColor: MoxiapTheme.cinnabar,
        cursorWidth: 1.2,
        style: const TextStyle(
            fontSize: 13, color: MoxiapTheme.ink, letterSpacing: .3),
        decoration: InputDecoration(
          isDense: true,
          filled: false,
          border: InputBorder.none,
          enabledBorder: InputBorder.none,
          focusedBorder: InputBorder.none,
          hintText: hint,
          hintStyle: const TextStyle(
            fontSize: 12.5,
            color: MoxiapTheme.inkFaint,
            letterSpacing: .3,
          ),
          prefixIcon:
              const Icon(Icons.search, size: 18, color: MoxiapTheme.inkMuted),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 38, minHeight: 38),
          suffixIcon: ValueListenableBuilder<TextEditingValue>(
            valueListenable: controller,
            builder: (context, value, _) => value.text.isEmpty
                ? const SizedBox.shrink()
                : IconButton(
                    onPressed: onClear,
                    tooltip: '清空',
                    icon: const Icon(Icons.close,
                        size: 16, color: MoxiapTheme.inkFaint),
                    splashRadius: 16,
                  ),
          ),
          contentPadding: const EdgeInsets.symmetric(vertical: 14),
        ),
      ),
    );
  }
}

class _SearchView extends ConsumerWidget {
  const _SearchView({
    required this.query,
    required this.onOpen,
    required this.onBack,
  });

  final String query;
  final Future<void> Function(String url) onOpen;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(marketSearchProvider(query));
    final shelf = ref.watch(shelfProvider);

    return async.when(
      loading: () => Padding(
        padding: const EdgeInsets.symmetric(vertical: 46),
        child: Column(
          children: [
            const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(strokeWidth: 1.6),
            ),
            const SizedBox(height: 14),
            Text(
              '正在检索 ${MarketCatalog.searchRanks.length} 个榜单，并翻查本地缓存…',
              style: MoxiapTheme.caption(size: 11.5, spacing: .4),
            ),
          ],
        ),
      ),
      error: (e, _) => _ErrorNote(
        message: '检索失败：$e',
        onRetry: () => ref.invalidate(marketSearchProvider(query)),
        onOpen: null,
      ),
      data: (result) {
        if (!result.hasHits) {
          return Padding(
            padding: const EdgeInsets.symmetric(vertical: 44),
            child: Column(
              children: [
                Text(
                  '未 找 到 相 关 作 品',
                  style: MoxiapTheme.serif(
                    size: 15,
                    color: MoxiapTheme.inkFaint,
                    letterSpacing: 4,
                  ),
                ),
                const SizedBox(height: 10),
                Text(
                  '换一个书名、作者或题材试试；也可以先去对应榜单里翻一翻。',
                  textAlign: TextAlign.center,
                  style: MoxiapTheme.caption(size: 11.5, spacing: .3),
                ),
                const SizedBox(height: 18),
                OutlinedButton(onPressed: onBack, child: const Text('返回榜单')),
              ],
            ),
          );
        }

        final failed = result.groups.where((g) => g.error != null).length;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Wrap(
              spacing: 10,
              runSpacing: 2,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                Text(
                  '「${result.query}」找到 ${result.total} 本',
                  style: MoxiapTheme.serif(size: 15, letterSpacing: 1.2),
                ),
                Text(
                  '检索了 ${result.rankCount} 个榜单'
                  '${failed > 0 ? ' · $failed 个平台未返回' : ''}',
                  style: MoxiapTheme.caption(size: 11, spacing: .3),
                ),
                TextButton(
                  onPressed: onBack,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 30),
                  ),
                  child: const Text('返回榜单'),
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final group in result.groups)
              _SearchGroupCard(
                group: group,
                onOpen: onOpen,
                inShelf: (book) => shelf.contains(book.title, group.platformId),
                onAdd: (book) {
                  final platform = MarketCatalog.platformById(group.platformId);
                  if (platform == null) return;
                  addMarketBookToShelf(context, ref, book, platform);
                },
              ),
          ],
        );
      },
    );
  }
}

class _SearchGroupCard extends StatelessWidget {
  const _SearchGroupCard({
    required this.group,
    required this.onOpen,
    required this.inShelf,
    required this.onAdd,
  });

  final MarketSearchGroup group;
  final Future<void> Function(String url) onOpen;
  final bool Function(MarketBook book) inShelf;
  final ValueChanged<MarketBook> onAdd;

  @override
  Widget build(BuildContext context) {
    final platform = MarketCatalog.platformById(group.platformId);
    final accent =
        platform == null ? MoxiapTheme.cinnabar : Color(platform.accent);

    return Container(
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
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
              Container(
                width: 6,
                height: 6,
                decoration:
                    BoxDecoration(color: accent, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(
                group.platformName,
                style: MoxiapTheme.serif(size: 13.5, letterSpacing: 1),
              ),
              const SizedBox(width: 6),
              Text(
                '${group.books.length} 本',
                style: MoxiapTheme.caption(size: 10.5, spacing: .2),
              ),
              if (group.fromCache) ...[
                const SizedBox(width: 6),
                Text(
                  '含缓存',
                  style: MoxiapTheme.caption(
                    size: 10,
                    spacing: .2,
                    color: MoxiapTheme.inkFaint,
                  ),
                ),
              ],
            ],
          ),
          if (group.error != null && group.books.isEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                group.error!,
                style: const TextStyle(
                  fontSize: 11.5,
                  height: 1.6,
                  color: MoxiapTheme.cinnabarDeep,
                ),
              ),
            ),
          for (final book in group.books.take(12))
            _BookRow(
              book: book,
              onTap: () => onOpen(book.url),
              inShelf: inShelf(book),
              onAdd: () => onAdd(book),
            ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 平台 / 榜单
class _PlatformBar extends StatelessWidget {
  const _PlatformBar({required this.current, required this.onSelect});

  final String current;
  final ValueChanged<MarketPlatform> onSelect;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: [
          for (final platform in MarketCatalog.platforms)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: _PlatformPill(
                platform: platform,
                selected: platform.id == current,
                onTap: () => onSelect(platform),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlatformPill extends StatelessWidget {
  const _PlatformPill({
    required this.platform,
    required this.selected,
    required this.onTap,
  });

  final MarketPlatform platform;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Color(platform.accent);
    return Material(
      color: selected ? MoxiapTheme.paperCard : Colors.transparent,
      borderRadius: BorderRadius.circular(3),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(3),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          decoration: BoxDecoration(
            border: Border.all(
              color: selected
                  ? color.withValues(alpha: .55)
                  : MoxiapTheme.paperLine,
            ),
            borderRadius: BorderRadius.circular(3),
          ),
          child: Row(
            children: [
              Container(
                width: 6,
                height: 6,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 7),
              Text(
                platform.name,
                style: TextStyle(
                  fontSize: 12.5,
                  letterSpacing: .6,
                  color: selected ? MoxiapTheme.ink : MoxiapTheme.inkMuted,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
              if (!platform.crawlable) ...[
                const SizedBox(width: 4),
                Icon(Icons.open_in_new, size: 11, color: MoxiapTheme.inkFaint),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RankBar extends StatelessWidget {
  const _RankBar({
    required this.platform,
    required this.current,
    required this.onSelect,
  });

  final MarketPlatform platform;
  final String current;
  final ValueChanged<String> onSelect;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        for (final rank in platform.ranks)
          ChoiceChip(
            label: Text(rank.name),
            selected: rank.id == current,
            visualDensity: VisualDensity.compact,
            onSelected: (_) => onSelect(rank.id),
          ),
      ],
    );
  }
}

// ------------------------------------------------------------------ 榜单主体
class _RankBoard extends ConsumerWidget {
  const _RankBoard({required this.rankId, required this.onOpen});

  final String rankId;
  final Future<void> Function(String url) onOpen;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(marketRankProvider(rankId));
    final controller = ref.read(marketRankProvider(rankId).notifier);
    final rank = MarketCatalog.rankById(rankId);
    final platform =
        rank == null ? null : MarketCatalog.platformById(rank.platformId);
    final shelf = ref.watch(shelfProvider);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _StatusBar(
          state: state,
          rankName: rank?.name ?? '榜单',
          onRefresh: controller.refresh,
        ),
        if (state.error != null) ...[
          const SizedBox(height: 10),
          _ErrorNote(
            message: state.error!,
            onRetry: controller.refresh,
            onOpen: rank == null ? null : () => onOpen(rank.officialUrl),
          ),
        ],
        if (state.hasBooks) ...[
          const SizedBox(height: 14),
          _InsightCard(books: state.books),
          const SizedBox(height: 18),
          Row(
            children: [
              Text(
                '完整榜单',
                style: MoxiapTheme.serif(size: 15, letterSpacing: 2),
              ),
              const SizedBox(width: 8),
              Text(
                '${state.books.length} 本',
                style: MoxiapTheme.caption(
                  size: 11,
                  spacing: .4,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          for (final book in state.books)
            _BookRow(
              book: book,
              onTap: () => onOpen(book.url),
              inShelf:
                  platform != null && shelf.contains(book.title, platform.id),
              onAdd: platform == null
                  ? null
                  : () => addMarketBookToShelf(context, ref, book, platform),
            ),
        ] else if (state.loading) ...[
          const SizedBox(height: 40),
          const Center(child: CircularProgressIndicator(strokeWidth: 2)),
          const SizedBox(height: 12),
          Center(
            child: Text(
              '正在抓取榜单…',
              style: MoxiapTheme.caption(size: 12, spacing: .6),
            ),
          ),
        ] else if (state.error == null) ...[
          const SizedBox(height: 40),
          Center(
            child: Text(
              '这个榜单暂时没有数据。',
              style: MoxiapTheme.caption(size: 12, spacing: .6),
            ),
          ),
        ],
      ],
    );
  }
}

class _StatusBar extends StatelessWidget {
  const _StatusBar({
    required this.state,
    required this.rankName,
    required this.onRefresh,
  });

  final MarketRankState state;
  final String rankName;
  final VoidCallback onRefresh;

  static String _time(DateTime? time) {
    if (time == null) return '尚未抓取';
    final now = DateTime.now();
    final sameDay =
        now.year == time.year && now.month == time.month && now.day == time.day;
    final hm =
        '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    if (sameDay) return '今天 $hm';
    return '${time.month} 月 ${time.day} 日 $hm';
  }

  @override
  Widget build(BuildContext context) {
    final bits = <String>[
      if (state.fetchedAt != null) '更新于 ${_time(state.fetchedAt)}',
      if (state.fromCache) '缓存',
    ];
    return Row(
      children: [
        Icon(Icons.insights_outlined, size: 15, color: MoxiapTheme.inkMuted),
        const SizedBox(width: 6),
        Text(
          '$rankName · ${bits.isEmpty ? '尚未抓取' : bits.join(' · ')}',
          style: MoxiapTheme.caption(
            size: 11.5,
            spacing: .4,
            color: MoxiapTheme.inkMuted,
          ),
        ),
        const Spacer(),
        TextButton.icon(
          onPressed: state.loading ? null : onRefresh,
          icon: state.loading
              ? const SizedBox(
                  width: 13,
                  height: 13,
                  child: CircularProgressIndicator(strokeWidth: 1.6),
                )
              : const Icon(Icons.refresh, size: 16),
          label: Text(state.loading ? '抓取中' : '刷新'),
        ),
      ],
    );
  }
}

class _ErrorNote extends StatelessWidget {
  const _ErrorNote({
    required this.message,
    required this.onRetry,
    required this.onOpen,
  });

  final String message;
  final VoidCallback onRetry;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: MoxiapTheme.cinnabarTint.withValues(alpha: .6),
        border: Border.all(color: const Color(0xFFDCC9A9)),
        borderRadius: BorderRadius.circular(3),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            message,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.6,
              color: MoxiapTheme.cinnabarDeep,
            ),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 4,
            children: [
              TextButton(
                onPressed: onRetry,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  minimumSize: const Size(0, 32),
                ),
                child: const Text('重试'),
              ),
              if (onOpen != null)
                TextButton(
                  onPressed: onOpen,
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    minimumSize: const Size(0, 32),
                  ),
                  child: const Text('打开官方榜单'),
                ),
            ],
          ),
        ],
      ),
    );
  }
}

// ------------------------------------------------------------------ 洞察
class _InsightCard extends StatelessWidget {
  const _InsightCard({required this.books});

  final List<MarketBook> books;

  static String _words(int count) {
    if (count >= 10000) return '${(count / 10000).toStringAsFixed(0)} 万字';
    return '$count 字';
  }

  @override
  Widget build(BuildContext context) {
    final insight = MarketInsight.from(books);
    final max = insight.categories.isEmpty
        ? 1
        : insight.categories.first.count.clamp(1, 999);
    final shortRatio = insight.total == 0
        ? 0
        : (insight.shortBooks / insight.total * 100).round();

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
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
              Text(
                '榜单洞察',
                style: MoxiapTheme.serif(size: 14, letterSpacing: 2),
              ),
              const SizedBox(width: 8),
              Text(
                '按本榜 ${insight.total} 本统计',
                style: MoxiapTheme.caption(
                  size: 10.5,
                  spacing: .4,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 22,
            runSpacing: 8,
            children: [
              _Metric(label: '平均字数', value: _words(insight.averageWords)),
              _Metric(label: '60 万字以下', value: '$shortRatio%'),
              _Metric(
                label: '题材数',
                value: '${insight.categories.length}',
              ),
            ],
          ),
          if (insight.categories.isNotEmpty) ...[
            const SizedBox(height: 14),
            for (final item in insight.categories)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    SizedBox(
                      width: 72,
                      child: Text(
                        item.label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          color: MoxiapTheme.inkSoft,
                        ),
                      ),
                    ),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: LinearProgressIndicator(
                          value: item.count / max,
                          minHeight: 6,
                          backgroundColor: MoxiapTheme.paperLineSoft,
                          valueColor: AlwaysStoppedAnimation(
                            MoxiapTheme.cinnabar.withValues(alpha: .62),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 22,
                      child: Text(
                        '${item.count}',
                        textAlign: TextAlign.right,
                        style: MoxiapTheme.caption(
                          size: 11,
                          spacing: 0,
                          color: MoxiapTheme.inkMuted,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ],
      ),
    );
  }
}

class _Metric extends StatelessWidget {
  const _Metric({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: MoxiapTheme.caption(
            size: 10.5,
            spacing: .6,
            color: MoxiapTheme.inkFaint,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          style: MoxiapTheme.serif(size: 15, color: MoxiapTheme.ink),
        ),
      ],
    );
  }
}

// ------------------------------------------------------------------ 书籍行
class _BookRow extends StatelessWidget {
  const _BookRow({
    required this.book,
    required this.onTap,
    this.inShelf = false,
    this.onAdd,
  });

  final MarketBook book;
  final VoidCallback onTap;
  final bool inShelf;
  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final meta = [
      if (book.author.isNotEmpty) book.author,
      if (book.category.isNotEmpty) book.category,
      if (book.subCategory.isNotEmpty) book.subCategory,
      if (book.words.isNotEmpty) book.words,
      if (book.status.isNotEmpty) book.status,
    ].join(' · ');

    return InkWell(
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 11),
        decoration: const BoxDecoration(
          border: Border(bottom: BorderSide(color: MoxiapTheme.paperLineSoft)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _RankBadge(rank: book.rank),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    book.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: MoxiapTheme.serif(
                      size: 14.5,
                      letterSpacing: .5,
                      color: MoxiapTheme.ink,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Text(
                    meta,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11.5,
                      color: MoxiapTheme.inkMuted,
                    ),
                  ),
                  if (book.intro.isNotEmpty) ...[
                    const SizedBox(height: 4),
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
            const SizedBox(width: 8),
            Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                if (book.heat.isNotEmpty)
                  Text(
                    book.heat,
                    style: MoxiapTheme.caption(
                      size: 11,
                      spacing: 0,
                      color: MoxiapTheme.cinnabar,
                    ),
                  ),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onAdd != null)
                      IconButton(
                        onPressed: inShelf ? null : onAdd,
                        tooltip: inShelf ? '已在书架' : '加入书架',
                        icon: Icon(
                          inShelf
                              ? Icons.bookmark_added
                              : Icons.bookmark_add_outlined,
                          size: 16,
                          color: inShelf
                              ? MoxiapTheme.cinnabar
                              : MoxiapTheme.inkFaint,
                        ),
                        splashRadius: 16,
                        visualDensity: VisualDensity.compact,
                      ),
                    const Icon(
                      Icons.open_in_new,
                      size: 13,
                      color: MoxiapTheme.inkFaint,
                    ),
                  ],
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _RankBadge extends StatelessWidget {
  const _RankBadge({required this.rank});

  final int rank;

  @override
  Widget build(BuildContext context) {
    final top = rank <= 3;
    return Container(
      width: 24,
      height: 24,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: top ? MoxiapTheme.cinnabarTint : Colors.transparent,
        border: Border.all(
          color: top ? const Color(0xFFD3BE9C) : MoxiapTheme.paperLine,
        ),
        borderRadius: BorderRadius.circular(2),
      ),
      child: Text(
        '$rank',
        style: MoxiapTheme.serif(
          size: 12,
          color: top ? MoxiapTheme.cinnabarDeep : MoxiapTheme.inkMuted,
          letterSpacing: 0,
        ),
      ),
    );
  }
}

// ------------------------------------------------------------------ 不可抓取平台
class _PlatformEntry extends StatelessWidget {
  const _PlatformEntry({required this.platform, required this.onOpen});

  final MarketPlatform platform;
  final Future<void> Function(String url) onOpen;

  @override
  Widget build(BuildContext context) {
    final color = Color(platform.accent);
    return Container(
      padding: const EdgeInsets.all(18),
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
              Container(
                width: 8,
                height: 8,
                decoration: BoxDecoration(color: color, shape: BoxShape.circle),
              ),
              const SizedBox(width: 8),
              Text(
                platform.name,
                style: MoxiapTheme.serif(size: 16, letterSpacing: 2),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            platform.tagline,
            style: const TextStyle(fontSize: 12.5, color: MoxiapTheme.inkMuted),
          ),
          const SizedBox(height: 12),
          Text(
            platform.note,
            style: const TextStyle(
              fontSize: 12.5,
              height: 1.7,
              color: MoxiapTheme.inkSoft,
            ),
          ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: () => onOpen(platform.officialUrl),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: const Text('打开官方榜单'),
          ),
        ],
      ),
    );
  }
}
