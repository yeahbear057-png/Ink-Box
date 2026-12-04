import 'package:flutter/material.dart';

import '../../core/theme.dart';

/// 平台账号授权弹窗。
///
/// 与「分贝通授权 12306」的操作路径一致：先说明用途，再让用户填写账号并确认。
/// 但这里不假装拿到了平台的官方同步能力——墨匣只在本机记录授权状态，
/// 不保存密码，真正的收藏同步要等平台开放接口。
Future<String?> showShelfAuthDialog(
  BuildContext context, {
  required String platformName,
  String? initialAccount,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => _ShelfAuthDialog(
      platformName: platformName,
      initialAccount: initialAccount,
    ),
  );
}

class _ShelfAuthDialog extends StatefulWidget {
  const _ShelfAuthDialog({required this.platformName, this.initialAccount});

  final String platformName;
  final String? initialAccount;

  @override
  State<_ShelfAuthDialog> createState() => _ShelfAuthDialogState();
}

class _ShelfAuthDialogState extends State<_ShelfAuthDialog> {
  late final TextEditingController _controller =
      TextEditingController(text: widget.initialAccount ?? '');
  bool _agreed = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final width = MediaQuery.of(context).size.width;
    final dialogWidth = width < 600 ? width * .86 : 460.0;
    final canSubmit = _agreed && _controller.text.trim().isNotEmpty;

    return AlertDialog(
      title: Text('授权${widget.platformName}账号'),
      content: SizedBox(
        width: dialogWidth,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '把${widget.platformName}账号与墨匣关联后，市场里的书可以一键收进书架，'
                '书架也能标记每本书来自哪个平台。',
                style: const TextStyle(fontSize: 13, height: 1.7),
              ),
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: MoxiapTheme.cinnabarTint.withValues(alpha: .55),
                  borderRadius: BorderRadius.circular(3),
                ),
                child: const Text(
                  '墨匣不会保存你的平台密码，也不会代你登录。当前版本只在本机记录'
                  '授权状态与账号标识，用于来源标记；收藏同步需要在平台开放接口后启用。',
                  style: TextStyle(
                    fontSize: 12,
                    height: 1.6,
                    color: MoxiapTheme.cinnabarDeep,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: _controller,
                autofocus: true,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  labelText: '${widget.platformName}账号',
                  hintText: '手机号 / 昵称，仅用于本机标记',
                ),
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  Checkbox(
                    value: _agreed,
                    visualDensity: VisualDensity.compact,
                    onChanged: (v) => setState(() => _agreed = v ?? false),
                  ),
                  Expanded(
                    child: Text(
                      '我确认使用自己的账号，并了解授权仅在本机生效',
                      style: MoxiapTheme.caption(size: 11.5, spacing: .2),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('取消'),
        ),
        FilledButton(
          onPressed: canSubmit
              ? () => Navigator.pop(context, _controller.text.trim())
              : null,
          child: const Text('授权'),
        ),
      ],
    );
  }
}
