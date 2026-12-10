import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../../providers/shelf_provider.dart';
import '../shell/adaptive_shell.dart';
import 'login_screen.dart';
import 'setup_admin_screen.dart';

class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({super.key});

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate> {
  /// 已触发过自动同步的账号 id，避免账号不变时反复触发。
  String? _autoSyncedFor;

  /// 登录成功后静默同步一次：把本机变更推上去、把另一端的拉下来。
  /// 失败不打扰用户，离线是正常状态。
  Future<void> _autoSync(String userId) async {
    if (_autoSyncedFor == userId) return;
    _autoSyncedFor = userId;
    try {
      await ref.read(syncServiceProvider).autoRun();
      // 拉取到远端数据后刷新相关列表。
      ref.invalidate(booksProvider);
      ref.invalidate(bookStatsProvider);
      ref.invalidate(writingStatsProvider);
      ref.invalidate(shelfProvider);
    } catch (_) {
      // 自动同步失败保持静默，等手动同步或下次联网再试。
    }
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserProvider);
    return userAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        body: Center(child: Text('初始化失败：$e')),
      ),
      data: (user) {
        if (user != null) {
          // 进入应用即尝试一次自动同步（只在启用同步且配置了地址时执行）。
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _autoSync(user.id);
          });
          return const AdaptiveShell();
        }
        final hasUsers = ref.watch(hasUsersProvider);
        return hasUsers.when(
          loading: () => const Scaffold(
            body: Center(child: CircularProgressIndicator()),
          ),
          error: (e, _) => Scaffold(body: Center(child: Text('读取账号失败：$e'))),
          data: (exists) =>
              exists ? const LoginScreen() : const SetupAdminScreen(),
        );
      },
    );
  }
}
