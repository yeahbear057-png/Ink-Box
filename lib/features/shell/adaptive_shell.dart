import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../providers/app_providers.dart';
import '../editor/editor_screen.dart';
import '../generator/generator_screen.dart';
import '../library/library_screen.dart';
import '../outline/outline_screen.dart';
import '../settings/settings_screen.dart';

class _NavItem {
  final IconData icon;
  final String label;
  const _NavItem(this.icon, this.label);
}

const List<_NavItem> _navItems = [
  _NavItem(Icons.library_books_outlined, '书籍库'),
  _NavItem(Icons.person_search_outlined, '设定'),
  _NavItem(Icons.account_tree_outlined, '大纲'),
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

  bool get _isDesktop =>
      Platform.isWindows || Platform.isMacOS || Platform.isLinux;

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPrefsProvider);
    final position = _isDesktop ? prefs.navPosition : NavPosition.bottom;

    Widget page = switch (_index) {
      0 => const LibraryScreen(),
      1 => const GeneratorScreen(),
      2 => const OutlineScreen(),
      _ => const SettingsScreen(),
    };

    if (position == NavPosition.left) {
      return Scaffold(
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              labelType: NavigationRailLabelType.all,
              leading: const Padding(
                padding: EdgeInsets.only(bottom: 16, top: 8),
                child: Icon(Icons.auto_stories, color: Colors.deepOrange),
              ),
              destinations: _navItems
                  .map((e) => NavigationRailDestination(
                        icon: Icon(e.icon),
                        label: Text(e.label),
                      ))
                  .toList(),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: page),
          ],
        ),
      );
    }

    return Scaffold(
      body: Column(
        children: [
          Expanded(child: page),
          NavigationBar(
            selectedIndex: _index,
            onDestinationSelected: (i) => setState(() => _index = i),
            destinations: _navItems
                .map((e) => NavigationDestination(
                      icon: Icon(e.icon),
                      label: e.label,
                    ))
                .toList(),
          ),
        ],
      ),
    );
  }
}
