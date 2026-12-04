import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../providers/app_providers.dart';
import '../../providers/deconstruction_controller.dart';
import '../deconstruct/deconstruction_screen.dart';
import '../generator/generator_screen.dart';
import '../library/library_screen.dart';
import '../market/market_screen.dart';
import '../outline/outline_screen.dart';
import '../settings/settings_screen.dart';

class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem(this.icon, this.label);
}

const List<_NavItem> _navItems = [
  _NavItem(Icons.menu_book_outlined, '书籍库'),
  _NavItem(Icons.person_search_outlined, '设定'),
  _NavItem(Icons.account_tree_outlined, '大纲'),
  _NavItem(Icons.auto_stories_outlined, '拆书'),
  _NavItem(Icons.storefront_outlined, '市场'),
  _NavItem(Icons.settings_outlined, '设置'),
];

/// 自适应主框架：桌面端功能栏位置可自定义，移动端固定底部。
class AdaptiveShell extends ConsumerStatefulWidget {
  const AdaptiveShell({super.key});

  @override
  ConsumerState<AdaptiveShell> createState() => _AdaptiveShellState();
}

class _AdaptiveShellState extends ConsumerState<AdaptiveShell> {
  int _index = 0;

  bool get _isDesktop => switch (defaultTargetPlatform) {
        TargetPlatform.windows || TargetPlatform.macOS || TargetPlatform.linux => true,
        _ => false,
      };

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPrefsProvider);
    final position = _isDesktop ? prefs.navPosition : NavPosition.bottom;

    // 拆书在后台跑完时，用户可能已经切到别的板块：给一条可点击的提示。
    ref.listen(deconstructionControllerProvider, (prev, next) {
      if (_index == 3 || !mounted) return;
      if (prev?.running != true) return;
      final messenger = ScaffoldMessenger.maybeOf(context);
      if (messenger == null) return;
      if (next.phase == DeconstructionPhase.done) {
        messenger.showSnackBar(
          SnackBar(
            content: Text('拆书完成：${next.result?.title ?? '未命名'}'),
            action: SnackBarAction(
              label: '查看',
              onPressed: () => setState(() => _index = 3),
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
              onPressed: () => setState(() => _index = 3),
            ),
            duration: const Duration(seconds: 6),
          ),
        );
      }
    });

    final page = switch (_index) {
      0 => const LibraryScreen(),
      1 => const GeneratorScreen(),
      2 => const OutlineScreen(),
      3 => const DeconstructionScreen(),
      4 => const MarketScreen(),
      _ => const SettingsScreen(),
    };

    if (position == NavPosition.left) {
      return Scaffold(
        backgroundColor: MoxiapTheme.paper,
        body: Row(
          children: [
            _PaperRail(index: _index, onTap: (i) => setState(() => _index = i)),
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
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: _navItems
                .map((e) => NavigationDestination(icon: Icon(e.icon), label: e.label))
                .toList(),
          ),
        ],
      ),
    );
  }
}

/// 宣纸侧栏：竖排图标 + 宋体标签，选中用朱砂淡底。
class _PaperRail extends ConsumerWidget {
  const _PaperRail({required this.index, required this.onTap});

  final int index;
  final ValueChanged<int> onTap;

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
          Container(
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
              style: MoxiapTheme.serif(size: 17, color: MoxiapTheme.cinnabar, letterSpacing: 2),
            ),
          ),
          const SizedBox(height: 26),
          for (var i = 0; i < _navItems.length; i++)
            _RailButton(
              item: _navItems[i],
              selected: index == i,
              onTap: () => onTap(i),
            ),
          const Spacer(),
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
                style: MoxiapTheme.serif(size: 13, color: MoxiapTheme.inkSoft),
              ),
            ),
          ),
          const SizedBox(height: 20),
        ],
      ),
    );
  }
}

class _RailButton extends StatelessWidget {
  const _RailButton({required this.item, required this.selected, required this.onTap});

  final _NavItem item;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 4),
      child: Material(
        color: selected ? MoxiapTheme.cinnabarTint : Colors.transparent,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          hoverColor: MoxiapTheme.cinnabarTint.withValues(alpha: .55),
          child: SizedBox(
            width: 64,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    item.icon,
                    size: 19,
                    color: selected ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    item.label,
                    style: TextStyle(
                      fontSize: 11,
                      letterSpacing: 2,
                      color: selected ? MoxiapTheme.cinnabar : MoxiapTheme.inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
