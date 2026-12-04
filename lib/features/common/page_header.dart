import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// 各板块统一的页头：同一套字号、字距与副标题样式。
///
/// 之前每个页面各写一套标题尺寸（30/34/27/25），看起来像四个应用；
/// 统一收在这里，改一处即可全站生效。
class PageHeader extends StatelessWidget {
  const PageHeader({
    super.key,
    required this.title,
    required this.wide,
    this.subtitle,
    this.actions = const [],
    this.leading,
  });

  final String title;
  final bool wide;
  final String? subtitle;
  final List<Widget> actions;
  final Widget? leading;

  /// 页面主标题字号：桌面 34，窄屏 27。
  static double titleSize(bool wide) => wide ? 34 : 27;

  static TextStyle titleStyle(bool wide) => MoxiapTheme.serif(
        size: titleSize(wide),
        letterSpacing: wide ? 10 : 6,
      );

  static TextStyle subtitleStyle() => MoxiapTheme.caption(
        size: 11.5,
        spacing: 1.2,
        color: MoxiapTheme.inkFaint,
      );

  @override
  Widget build(BuildContext context) {
    final heading = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (leading != null) ...[leading!, const SizedBox(width: 12)],
            Flexible(
              child: Text(title, style: titleStyle(wide), maxLines: 1),
            ),
          ],
        ),
        if ((subtitle ?? '').isNotEmpty) ...[
          const SizedBox(height: 10),
          Text(
            subtitle!,
            style: subtitleStyle(),
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
        ],
      ],
    );

    if (actions.isEmpty) return heading;

    final row = Wrap(spacing: 10, runSpacing: 8, children: actions);
    if (!wide) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [heading, const SizedBox(height: 16), row],
      );
    }
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        Expanded(child: heading),
        const SizedBox(width: 24),
        Flexible(child: row),
      ],
    );
  }
}
