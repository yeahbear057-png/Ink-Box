import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../providers/app_providers.dart';
import '../shell/adaptive_shell.dart';
import 'login_screen.dart';
import 'setup_admin_screen.dart';

class AuthGate extends ConsumerWidget {
  const AuthGate({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserProvider);
    return userAsync.when(
      loading: () => const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      ),
      error: (e, _) => Scaffold(
        body: Center(child: Text('初始化失败：$e')),
      ),
      data: (user) {
        if (user != null) return const AdaptiveShell();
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
