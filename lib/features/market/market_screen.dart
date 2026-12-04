import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/theme.dart';
import '../../domain/market/market_models.dart';
import '../../providers/market_provider.dart';

/// 市场：各平台公开榜单 + 题材分布，给作者看「现在什么在榜上」。
class MarketScreen extends ConsumerStatefulWidget {
  const MarketScreen({super.key});

  @override
  ConsumerState<MarketScreen> createState() => _MarketScreenState();
}

class _MarketScreenState extends ConsumerState<MarketScreen> {
  String _platformId = MarketCatalog.platforms.first.id;
  String _rankId = MarketCatalog.defaultRank.id;

  MarketPlatform get _platform =>
      MarketCatalog.platforms.firstWhere((p) => p.id == _platformId);

  void _selectPlatform(MarketPlatform platform) {
    if (platform.id == _platformId) return;
    setState(() {
      _platformId = platform.id;
      if (platform.ranks.isNotEmpty) _rankId = platform.ranks.first.id;
    });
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
                    _Header(
                      wide: wide,
                      platform: _platform,
                      onOpenPlatform: () => _open(_platform.officialUrl),
                    ),
                    const SizedBox(height: 18),
                    _PlatformBar(
                      current: _platformId,
                      onSelect: _selectPlatform,
                    ),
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
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

// ------------------------------------------------------------------ 顶部
class _Header extends StatelessWidget {
  const _Header({
    required this.wide,
    required this.platform,
    required this.onOpenPlatform,
  });

  final bool wide;
  final MarketPlatform platform;
  final VoidCallback onOpenPlatform;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '市场',
                style: MoxiapTheme.serif(
                  size: wide ? 30 : 25,
                  letterSpacing: 6,
                  color: MoxiapTheme.ink,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                '各大平台的畅销与热门榜单，看看读者现在在追什么',
                style: MoxiapTheme.caption(
                  size: 12,
                  spacing: .6,
                  color: MoxiapTheme.inkMuted,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton.icon(
          onPressed: onOpenPlatform,
          icon: const Icon(Icons.open_in_new, size: 16),
          label: Text('打开${platform.name}'),
        ),
      ],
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
              color: selected ? color.withValues(alpha: .55) : MoxiapTheme.paperLine,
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
            _BookRow(book: book, onTap: () => onOpen(book.url)),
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
    final sameDay = now.year == time.year &&
        now.month == time.month &&
        now.day == time.day;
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
    final shortRatio =
        insight.total == 0 ? 0 : (insight.shortBooks / insight.total * 100).round();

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
  const _BookRow({required this.book, required this.onTap});

  final MarketBook book;
  final VoidCallback onTap;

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
            const SizedBox(width: 10),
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
                const SizedBox(height: 4),
                const Icon(
                  Icons.open_in_new,
                  size: 13,
                  color: MoxiapTheme.inkFaint,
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
