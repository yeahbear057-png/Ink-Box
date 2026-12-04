import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../providers/app_providers.dart';
import '../../providers/deconstruction_controller.dart';
import '../../providers/nav_order_provider.dart';
import '../deconstruct/deconstruction_screen.dart';
import '../generator/generator_screen.dart';
import '../library/library_screen.dart';
import '../market/market_screen.dart';
import '../outline/outline_screen.dart';
import '../settings/settings_screen.dart';
import '../shelf/shelf_screen.dart';

class _NavItem {
  final String id;
  final IconData icon;
  final String label;
  const _NavItem(this.id, this.icon, this.label);
}

/// 入口目录。顺序不写死，由 [navOrderProvider] 决定。
const List<_NavItem> _navItems = [
  _NavItem('works', Icons.menu_book_outlined, '作品'),
  _NavItem('settings_book', Icons.person_search_outlined, '设定'),
  _NavItem('outline', Icons.account_tree_outlined, '大纲'),
  _NavItem('deconstruct', Icons.auto_stories_outlined, '拆书'),
  _NavItem('market', Icons.storefront_outlined, '市场'),
  _NavItem('shelf', Icons.bookmarks_outlined, '书架'),
  _NavItem('settings', Icons.settings_outlined, '设置'),
];

_NavItem _itemOf(String id) =>
    _navItems.firstWhere((e) => e.id == id, orElse: () => _navItems.first);

/// 自适应主框架：桌面端功能栏位置可自定义，移动端固定底部。
///
/// 侧栏按钮长按 5 秒进入排序模式，拖动即可调整入口顺序，顺序会保存到本地。
class AdaptiveShell extends ConsumerStatefulWidget {
  const AdaptiveShell({super.key});

  @override
  ConsumerState<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends ConsumerState<AdaptiveShell> {
  String _currentId = 'works';
  bool _reordering = false;

  bool get _isDesktop => switch (defaultTargetPlatform) {
        TargetPlatform.windows ||
        TargetPlatform.macOS ||
        TargetPlatform.linux =>
          true,
        _ => false,
      };

  Widget _pageOf(String id) => switch (id) {
        'works' => const LibraryScreen(),
        'settings_book' => const GeneratorScreen(),
        'outline' => const OutlineScreen(),
        'deconstruct' => const DeconstructionScreen(),
        'market' => const MarketScreen(),
        'shelf' => const ShelfScreen(),
        _ => const SettingsScreen(),
      };

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPrefsProvider);
    final order = ref.watch(navOrderProvider);
    final position = _isDesktop ? prefs.navPosition : NavPosition.bottom;
    final items = [for (final id in order) _itemOf(id)];

    // 拆书在后台跑完时，用户可能已经切到别的板块：给一条可点击的提示。
    ref.listen(deconstructionControllerProvider, (prev, next) {
      if (_currentId == 'deconstruct' || !mounted) return;
      if (prev?.running != true) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      if (next.phase == DeconstructionPhase.done) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('拆书完成：${next.result?.title ?? '未命名'}'),
            action: SnackBarAction(
              label: '查看',
              onPressed: () => setState(() => _currentId = 'deconstruct'),
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      } else if (next.phase == DeconstructionPhase.failed) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('拆书失败：${next.error ?? '未知原因'}'),
            action: SnackBarAction(
              label: '查看',
              onPressed: () => setState(() => _currentId = 'deconstruct'),
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    });

    final page = _pageOf(_currentId);

    if (position == NavPosition.left) {
      return Scaffold(
        backgroundColor: MoxiapTheme.paper,
        body: Row(
          children: [
            _PaperRail(
              items: items,
              currentId: _currentId,
              reordering: _reordering,
              onTap: (id) => setState(() => _currentId = id),
              onReorder: (oldIndex, newIndex) =>
                  ref.read(navOrderProvider.notifier).move(oldIndex, newIndex),
              onEnterReorder: () => _enterReorder(context),
              onExitReorder: () => setState(() => _reordering = false),
            ),
            Expanded(child: page),
          ],
        ),
      );
    }

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: Column(
        children: [
          Expanded(child: page),
          NavigationBar(
            selectedIndex: () {
              final index = items.indexWhere((e) => e.id == _currentId);
              return index < 0 ? 0 : index;
            }(),
            onDestinationSelected: (i) =>
                setState(() => _currentId = items[i].id),
            destinations: [
              for (final item in items)
                NavigationDestination(icon: Icon(item.icon), label: item.label),
            ],
          ),
        ],
      ),
    );
  }

  void _enterReorder(BuildContext context) {
    setState(() => _reordering = true);
    HapticFeedback.mediumImpact();
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('已进入排序模式：拖动图标调整位置，点「完成」保存'),
        duration: Duration(seconds: 4),
      ),
    );
  }
}

/// 宣纸侧栏：竖排图标 + 宋体标签，选中用朱砂淡底。
class _PaperRail extends ConsumerWidget {
  const _PaperRail({
    required this.items,
    required this.currentId,
    required this.reordering,
    required this.onTap,
    required this.onReorder,
    required this.onEnterReorder,
    required this.onExitReorder,
  });

  final List<_NavItem> items;
  final String currentId;
  final bool reordering;
  final ValueChanged<String> onTap;
  final void Function(int oldIndex, int newIndex) onReorder;
  final VoidCallback onEnterReorder;
  final VoidCallback onExitReorder;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(currentUserProvider).valueOrNull;
    final name = user?.displayName ?? user?.username ?? '墨';
    final initial = name.isEmpty ? '墨' : name.substring(0, 1);

    return Container(
      width: 92,
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [MoxiapTheme.paperRail, MoxiapTheme.paperRailDeep],
        ),
        border: Border(right: BorderSide(color: MoxiapTheme.paperLine)),
      ),
      child: Column(
        children: [
          const SizedBox(height: 22),
          Tooltip(
            message: reordering ? '拖动图标调整顺序' : '长按任意按钮 5 秒可拖动排序',
            child: Container(
              width: 38,
              height: 38,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: MoxiapTheme.paperCardSoft,
                border: Border.all(color: const Color(0xFFC9B894)),
                borderRadius: BorderRadius.circular(4),
              ),
              child: Text(
                '墨',
                style: MoxiapTheme.serif(
                  size: 17,
                  color: MoxiapTheme.cinnabar,
                  letterSpacing: 2,
                ),
              ),
            ),
          ),
          const SizedBox(height: 20),
          if (reordering)
            Expanded(
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: EdgeInsets.zero,
                itemCount: items.length,
                onReorder: onReorder,
                proxyDecorator: (child, index, animation) => Material(
                  color: MoxiapTheme.cinnabarTint,
                  borderRadius: BorderRadius.circular(4),
                  child: child,
                ),
                itemBuilder: (context, index) {
                  final item = items[index];
                  return ReorderableDragStartListener(
                    key: ValueKey(item.id),
                    index: index,
                    child: Padding(
                      padding:
                          const EdgeInsets.only(bottom: 4, left: 14, right: 14),
                      child: _RailButton(
                        item: item,
                        selected: item.id == currentId,
                        onTap: null,
                        compact: true,
                      ),
                    ),
                  );
                },
              ),
            )
          else
            Expanded(
              child: ListView(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                children: [
                  for (final item in items)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 4),
                      child: _HoldToReorder(
                        onComplete: onEnterReorder,
                        child: _RailButton(
                          item: item,
                          selected: item.id == currentId,
                          onTap: () => onTap(item.id),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          if (reordering)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: TextButton(
                onPressed: onExitReorder,
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 30),
                  foregroundColor: MoxiapTheme.cinnabar,
                ),
                child: const Text('完成', style: TextStyle(fontSize: 12)),
              ),
            )
          else ...[
            Tooltip(
              message: name,
              child: Container(
                width: 34,
                height: 34,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  color: MoxiapTheme.cinnabarTint,
                  border: Border.all(color: const Color(0xFFD3C4A8)),
                  shape: BoxShape.circle,
                ),
                child: Text(
                  initial,
                  style:
                      MoxiapTheme.serif(size: 13, color: MoxiapTheme.inkSoft),
                ),
              ),
            ),
            const SizedBox(height: 20),
          ],
        ],
      ),
    );
  }
}

/// 长按 5 秒触发排序模式；轻点仍是切换板块（由内部 InkWell 处理）。
class _HoldToReorder extends StatefulWidget {
  const _HoldToReorder({required this.onComplete, required this.child});

  final VoidCallback onComplete;
  final Widget child;

  @override
  State<_HoldToReorder> createState() => _HoldToReorderState();
}

class _HoldToReorderState extends State<_HoldToReorder> {
  static const Duration _hold = Duration(seconds: 5);
  Timer? _timer;

  void _start() {
    _timer?.cancel();
    _timer = Timer(_hold, () {
      if (!mounted) return;
      widget.onComplete();
    });
  }

  void _cancel() {
    _timer?.cancel();
    _timer = null;
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      onPointerDown: (_) => _start(),
      onPointerUp: (_) => _cancel(),
      onPointerCancel: (_) => _cancel(),
      child: widget.child,
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({
    required this.item,
    required this.selected,
    required this.onTap,
    this.compact = false,
  });

  final _NavItem item;
  final bool selected;
  final VoidCallback? onTap;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? MoxiapTheme.cinnabarTint : Colors.transparent,
      borderRadius: BorderRadius.circular(4),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(4),
        hoverColor: MoxiapTheme.cinnabarTint.withValues(alpha: .55),
        child: SizedBox(
          width: double.infinity,
          child: Padding(
            padding: EdgeInsets.symmetric(vertical: compact ? 8 : 10),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  item.icon,
                  size: compact ? 18 : 19,
                  color: selected ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
                ),
                const SizedBox(height: 6),
                Text(
                  item.label,
                  style: TextStyle(
                    fontSize: 11,
                    letterSpacing: 2,
                    color:
                        selected ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
