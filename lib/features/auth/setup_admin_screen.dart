import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../data/app_repository.dart';

import '../../core/theme.dart';
import '../../data/models/app_user.dart';
import '../../providers/app_providers.dart';

/// 首次启动：由用户自己创建管理员账号。
///
/// 不再内置 admin / 默认密码，避免「初始账号」成为所有人都知道的入口。
class SetupAdminScreen extends ConsumerStatefulWidget {
  const SetupAdminScreen({super.key});

  @override
  ConsumerState<SetupAdminScreen> createState() => _SetupAdminScreenState();
}

class _SetupAdminScreenState extends ConsumerState<SetupAdminScreen> {
  final _username = TextEditingController();
  final _displayName = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();
  bool _obscure = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _username.dispose();
    _displayName.dispose();
    _password.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    final username = _username.text.trim();
    final password = _password.text;
    if (username.isEmpty) {
      setState(() => _error = '请填写用户名');
      return;
    }
    if (username.length < 2 || username.length > 20) {
      setState(() => _error = '用户名请控制在 2–20 个字符');
      return;
    }
    if (password.length < 6) {
      setState(() => _error = '密码至少 6 位');
      return;
    }
    if (password != _confirm.text) {
      setState(() => _error = '两次输入的密码不一致');
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final repo = ref.read(repositoryProvider);
      final existing = await repo.getUserByUsername(username);
      if (existing != null) {
        setState(() {
          _busy = false;
          _error = '这个用户名已经被占用';
        });
        return;
      }
      final user = AppUser(
        id: repo.newId(),
        username: username,
        displayName: _displayName.text.trim().isEmpty
            ? username
            : _displayName.text.trim(),
        passwordHash: AppRepository.hashPassword(password),
        role: UserRole.superAdmin,
        createdAt: DateTime.now(),
      );
      await repo.saveUser(user);
      await ref.read(authServiceProvider).setCurrentUser(user.id);
      ref.invalidate(hasUsersProvider);
      ref.invalidate(currentUserProvider);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = '创建失败：$e';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: SizedBox(
            width: 400,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  Icons.auto_stories_outlined,
                  size: 64,
                  color: MoxiapTheme.cinnabar,
                ),
                const SizedBox(height: 10),
                Text(
                  '墨匣',
                  textAlign: TextAlign.center,
                  style: MoxiapTheme.serif(size: 30, letterSpacing: 8),
                ),
                const SizedBox(height: 6),
                Text(
                  '第一次使用，请先创建你的管理员账号',
                  textAlign: TextAlign.center,
                  style: MoxiapTheme.caption(size: 12, spacing: .4),
                ),
                const SizedBox(height: 28),
                TextField(
                  controller: _username,
                  decoration: const InputDecoration(
                    labelText: '用户名',
                    hintText: '登录时使用，2–20 个字符',
                    prefixIcon: Icon(Icons.person_outline),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _displayName,
                  decoration: const InputDecoration(
                    labelText: '显示名称（可选）',
                    prefixIcon: Icon(Icons.badge_outlined),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: '密码',
                    hintText: '至少 6 位',
                    prefixIcon: const Icon(Icons.lock_outline),
                    suffixIcon: IconButton(
                      icon: Icon(
                          _obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _confirm,
                  obscureText: _obscure,
                  onSubmitted: (_) {
                    if (!_busy) _create();
                  },
                  decoration: const InputDecoration(
                    labelText: '确认密码',
                    prefixIcon: Icon(Icons.lock_reset_outlined),
                  ),
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(
                    _error!,
                    style: const TextStyle(color: MoxiapTheme.cinnabarDeep),
                  ),
                ],
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _busy ? null : _create,
                  child: _busy
                      ? const SizedBox(
                          width: 20,
                          height: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('创建并进入墨匣'),
                ),
                const SizedBox(height: 12),
                Text(
                  '账号与密码只保存在本机数据库，不会上传。'
                  '忘记密码时可用另一台电脑的数据库工具重置。',
                  textAlign: TextAlign.center,
                  style: MoxiapTheme.caption(
                    size: 11,
                    spacing: .2,
                    color: MoxiapTheme.inkFaint,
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
