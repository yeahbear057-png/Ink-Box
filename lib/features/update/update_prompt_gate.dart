import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../providers/update_controller.dart';

/// 监听更新状态，在发现新版本时弹出提示；同时负责应用回前台时的补充检查。
class UpdatePromptGate extends ConsumerStatefulWidget {
  final Widget child;

  const UpdatePromptGate({super.key, required this.child});

  @override
  ConsumerState<UpdatePromptGate> createState() => _UpdatePromptGateState();
}

class _UpdatePromptGateState extends ConsumerState<UpdatePromptGate>
    with WidgetsBindingObserver {
  bool _dialogOpen = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // 触发控制器初始化（启动检查 + 定时检查）。
    ref.read(updateControllerProvider);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(updateControllerProvider.notifier).autoCheckIfDue();
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen<UpdateState>(updateControllerProvider, (_, next) {
      _maybeShowPrompt(next);
    });
    return widget.child;
  }

  void _maybeShowPrompt(UpdateState state) {
    if (!state.promptVisible || _dialogOpen) return;
    _dialogOpen = true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted || !ref.read(updateControllerProvider).promptVisible) {
        _dialogOpen = false;
        return;
      }
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (_) => const UpdatePromptDialog(),
      );
      if (mounted) _dialogOpen = false;
    });
  }
}

class UpdatePromptDialog extends ConsumerWidget {
  const UpdatePromptDialog({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final info = state.info;
    final theme = Theme.of(context);
    final downloading = state.phase == UpdatePhase.downloading;
    final installing = state.phase == UpdatePhase.installing;
    final downloaded = state.phase == UpdatePhase.downloaded;

    return PopScope(
      canPop: !downloading && !installing,
      child: AlertDialog(
        title: Text(
          downloaded || installing
              ? '更新包已就绪'
              : '发现新版本 ${info?.version ?? ''}',
        ),
        content: SizedBox(
          width: 420,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (!downloaded && !installing) ...[
                  Text(
                    '当前版本 ${AppConstants.appVersion}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 12),
                  if ((info?.notes ?? '').isNotEmpty)
                    Text(info!.notes, style: theme.textTheme.bodyMedium),
                ],
                if (downloaded) ...[
                  Icon(
                    Icons.check_circle_outline,
                    size: 40,
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(height: 8),
                  const Text('下载完成，可以开始安装。'),
                ],
                if (downloading) ...[
                  const SizedBox(height: 16),
                  LinearProgressIndicator(
                    value: state.progress >= 0 ? state.progress : null,
                  ),
                  const SizedBox(height: 8),
                  Text(
                    state.progress >= 0
                        ? '正在下载 ${(state.progress * 100).toStringAsFixed(0)}%'
                        : '正在下载…',
                  ),
                ],
                if (state.message != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    state.message!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
        actions: _actions(
          context,
          controller,
          state,
          downloading,
          installing,
          downloaded,
        ),
      ),
    );
  }

  List<Widget> _actions(
    BuildContext context,
    UpdateController controller,
    UpdateState state,
    bool downloading,
    bool installing,
    bool downloaded,
  ) {
    void close() {
      controller.hidePrompt();
      Navigator.of(context).pop();
    }

    if (downloading) {
      return [
        const TextButton(onPressed: null, child: Text('下载中…')),
      ];
    }
    if (installing) {
      return [
        const TextButton(onPressed: null, child: Text('正在调起安装…')),
      ];
    }
    if (downloaded) {
      final finished = state.message != null;
      return [
        TextButton(onPressed: close, child: Text(finished ? '关闭' : '稍后')),
        if (!finished)
          FilledButton(
            onPressed: controller.installDownloaded,
            child: const Text('安装'),
          ),
      ];
    }
    if (state.phase == UpdatePhase.error) {
      return [
        TextButton(onPressed: close, child: const Text('关闭')),
        FilledButton(
          onPressed: controller.download,
          child: const Text('重试'),
        ),
      ];
    }
    return [
      TextButton(
        onPressed: () {
          controller.skipVersion();
          Navigator.of(context).pop();
        },
        child: const Text('跳过此版'),
      ),
      TextButton(
        onPressed: () {
          controller.remindLater();
          Navigator.of(context).pop();
        },
        child: const Text('稍后提醒'),
      ),
      FilledButton(
        onPressed: controller.download,
        child: const Text('立即更新'),
      ),
    ];
  }
}
