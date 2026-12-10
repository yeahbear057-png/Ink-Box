import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../core/constants.dart';
import '../../core/crypto_utils.dart';
import '../../core/theme.dart';
import '../../data/app_repository.dart';
import '../../data/models/ai_config.dart';
import '../../data/models/app_user.dart';
import '../../data/models/usage_record.dart';
import '../../domain/kernel/novel_types.dart';
import '../../providers/app_providers.dart';
import '../../services/ai_service.dart';

/// 去掉 Key 里的所有空白字符（含从控制台复制带入的换行），避免隐藏字符导致 401。
String _cleanKey(String raw) => raw.replaceAll(RegExp(r'\s'), '');

/// Key 指纹：首 5 位 + 尾 4 位，便于和后台掩码比对。
String keyFingerprint(String key) {
  final k = _cleanKey(key);
  if (k.isEmpty) return '未填写';
  if (k.length <= 12) return '$k（长度 ${k.length}，疑似复制不完整）';
  return '${k.substring(0, 5)}…${k.substring(k.length - 4)}（${k.length} 位）';
}

/// AI 模型配置：用户自带 API Key，可对接任意 OpenAI 兼容端点。
class AiConfigScreen extends ConsumerStatefulWidget {
  const AiConfigScreen({super.key});

  @override
  ConsumerState<AiConfigScreen> createState() => _AiConfigScreenState();
}

class _AiConfigScreenState extends ConsumerState<AiConfigScreen> {
  @override
  Widget build(BuildContext context) {
    final configsAsync = ref.watch(aiConfigsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('AI 模型配置')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showEditor(null),
        child: const Icon(Icons.add),
      ),
      body: configsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (configs) {
          if (configs.isEmpty) {
            return const Center(child: Text('还没有模型配置，点击右下角添加'));
          }
          return ListView.separated(
            padding: const EdgeInsets.all(16),
            itemCount: configs.length,
            separatorBuilder: (_, __) => const SizedBox(height: 8),
            itemBuilder: (context, index) {
              final c = configs[index];
              return Card(
                child: ListTile(
                  leading: Icon(
                    c.isDefault ? Icons.star : Icons.star_border,
                    color: c.isDefault ? Colors.amber : null,
                  ),
                  title: Text(c.name),
                  subtitle: Text(
                    '${c.model}  ·  Key ${keyFingerprint(c.apiKey)}\n${c.baseUrl}',
                  ),
                  isThreeLine: true,
                  trailing: PopupMenuButton<String>(
                    onSelected: (v) async {
                      final repo = ref.read(repositoryProvider);
                      final uid = ref.read(currentUserIdProvider);
                      if (uid == null) return;
                      if (v == 'default') {
                        await repo.saveAiConfig(
                            c.copyWith(isDefault: true), uid);
                      } else if (v == 'edit') {
                        await _showEditor(c);
                      } else {
                        await repo.deleteAiConfig(c.id, userId: uid);
                      }
                      ref.invalidate(aiConfigsProvider);
                      ref.invalidate(defaultAiConfigProvider);
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'default', child: Text('设为默认')),
                      PopupMenuItem(value: 'edit', child: Text('编辑')),
                      PopupMenuItem(value: 'delete', child: Text('删除')),
                    ],
                  ),
                  onTap: () => _showEditor(c),
                ),
              );
            },
          );
        },
      ),
    );
  }

  Future<void> _showEditor(AiConfig? existing) async {
    final nameCtrl = TextEditingController(text: existing?.name ?? '');
    final baseCtrl = TextEditingController(
        text: existing?.baseUrl ?? 'https://tokenhub.tencentmaas.com/v1');
    final keyCtrl = TextEditingController(text: existing?.apiKey ?? '');
    final modelCtrl =
        TextEditingController(text: existing?.model ?? 'hy4-flash');
    var maxTokens = existing?.maxTokens ?? 2048;
    var temperature = existing?.temperature ?? 0.8;
    var obscureKey = true;
    var testing = false;
    var testMessage = '';
    var testPassed = false;

    AiConfig draft() => (existing ??
                AiConfig(
                    id: const Uuid().v4(),
                    name: '',
                    baseUrl: '',
                    apiKey: '',
                    model: ''))
            .copyWith(
          name: nameCtrl.text.trim(),
          baseUrl: baseCtrl.text.trim(),
          apiKey: _cleanKey(keyCtrl.text),
          model: modelCtrl.text.trim(),
          maxTokens: maxTokens,
          temperature: temperature,
        );

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setStateSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(existing == null ? '新增模型' : '编辑模型',
                    style: Theme.of(context).textTheme.titleLarge),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    ActionChip(
                      label: const Text('腾讯 TokenHub（按量）'),
                      onPressed: () => setStateSheet(() {
                        baseCtrl.text = 'https://tokenhub.tencentmaas.com/v1';
                        modelCtrl.text = 'hy4-flash';
                        testMessage = '';
                      }),
                    ),
                    ActionChip(
                      label: const Text('腾讯 Token Plan'),
                      onPressed: () => setStateSheet(() {
                        baseCtrl.text =
                            'https://tokenhub.tencentmaas.com/plan/v3';
                        modelCtrl.text = 'hy4-flash';
                        testMessage = '';
                      }),
                    ),
                    ActionChip(
                      label: const Text('DeepSeek'),
                      onPressed: () => setStateSheet(() {
                        baseCtrl.text = 'https://api.deepseek.com/v1';
                        modelCtrl.text = 'deepseek-chat';
                        testMessage = '';
                      }),
                    ),
                    ActionChip(
                      label: const Text('OpenAI'),
                      onPressed: () => setStateSheet(() {
                        baseCtrl.text = 'https://api.openai.com/v1';
                        modelCtrl.text = 'gpt-4o-mini';
                        testMessage = '';
                      }),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextField(
                    controller: nameCtrl,
                    decoration: const InputDecoration(labelText: '配置名称 *')),
                const SizedBox(height: 12),
                TextField(
                  controller: baseCtrl,
                  decoration: const InputDecoration(
                    labelText: 'API Base URL *',
                    hintText: 'https://tokenhub.tencentmaas.com/v1',
                    helperText: '只填到 /v1 或 /plan/v3，不要带 /chat/completions',
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: keyCtrl,
                  obscureText: obscureKey,
                  decoration: InputDecoration(
                    labelText: 'API Key *',
                    hintText: '整段粘贴，勿手动框选掩码文本',
                    suffixIcon: IconButton(
                      icon: Icon(
                          obscureKey ? Icons.visibility_off : Icons.visibility),
                      onPressed: () =>
                          setStateSheet(() => obscureKey = !obscureKey),
                    ),
                  ),
                  onChanged: (_) => setStateSheet(() => testMessage = ''),
                ),
                if (keyCtrl.text.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 6, left: 4),
                    child: Text(
                      '当前 Key：${keyFingerprint(_cleanKey(keyCtrl.text))}',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                const SizedBox(height: 12),
                TextField(
                    controller: modelCtrl,
                    decoration: const InputDecoration(labelText: '模型名称 *')),
                const SizedBox(height: 12),
                Text('最大 Tokens：$maxTokens'),
                Slider(
                  value: maxTokens.toDouble(),
                  min: 512,
                  max: 8192,
                  divisions: 15,
                  onChanged: (v) => setStateSheet(() => maxTokens = v.round()),
                ),
                Text('创造性（temperature）：${temperature.toStringAsFixed(1)}'),
                Slider(
                  value: temperature,
                  min: 0,
                  max: 1.5,
                  divisions: 15,
                  onChanged: (v) => setStateSheet(() => temperature = v),
                ),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: testing
                            ? null
                            : () async {
                                if (baseCtrl.text.trim().isEmpty ||
                                    keyCtrl.text.trim().isEmpty ||
                                    modelCtrl.text.trim().isEmpty) {
                                  setStateSheet(() {
                                    testMessage = '请先填写 Base URL、API Key 和模型名称';
                                    testPassed = false;
                                  });
                                  return;
                                }
                                setStateSheet(() {
                                  testing = true;
                                  testMessage = '';
                                });
                                String msg;
                                var passed = false;
                                try {
                                  msg = await ref
                                      .read(aiServiceProvider)
                                      .testConnection(draft());
                                  passed = true;
                                } catch (e) {
                                  msg = e is AiException
                                      ? e.message
                                      : e.toString();
                                }
                                if (!ctx.mounted) return;
                                setStateSheet(() {
                                  testing = false;
                                  testMessage = msg;
                                  testPassed = passed;
                                });
                              },
                        icon: testing
                            ? const SizedBox(
                                width: 14,
                                height: 14,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2),
                              )
                            : Icon(
                                testPassed ? Icons.check_circle : Icons.bolt),
                        label: Text(testing ? '测试中…' : '测试连接'),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: const Text('保存'),
                      ),
                    ),
                  ],
                ),
                if (testMessage.isNotEmpty)
                  Container(
                    margin: const EdgeInsets.only(top: 12),
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: testPassed
                          ? Colors.green.withValues(alpha: 0.08)
                          : Theme.of(context)
                              .colorScheme
                              .error
                              .withValues(alpha: 0.08),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Text(
                      testMessage,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: testPassed
                            ? Colors.green.shade800
                            : Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
    if (ok != true) {
      if (mounted &&
          (keyCtrl.text.trim() != (existing?.apiKey ?? '') ||
              nameCtrl.text.trim() != (existing?.name ?? ''))) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('已取消，修改未保存')),
        );
      }
      return;
    }
    if (nameCtrl.text.trim().isEmpty ||
        baseCtrl.text.trim().isEmpty ||
        keyCtrl.text.trim().isEmpty ||
        modelCtrl.text.trim().isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(const SnackBar(content: Text('请填写完整信息')));
      }
      return;
    }
    final config = (existing ??
            AiConfig(
              id: const Uuid().v4(),
              name: '',
              baseUrl: '',
              apiKey: '',
              model: '',
            ))
        .copyWith(
      name: nameCtrl.text.trim(),
      baseUrl: baseCtrl.text.trim(),
      apiKey: _cleanKey(keyCtrl.text),
      model: modelCtrl.text.trim(),
      maxTokens: maxTokens,
      temperature: temperature,
      isDefault: existing?.isDefault ?? false,
    );
    final uid = ref.read(currentUserIdProvider);
    if (uid == null) return;
    await ref.read(repositoryProvider).saveAiConfig(config, uid);
    ref.invalidate(aiConfigsProvider);
    ref.invalidate(defaultAiConfigProvider);
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text(
                '已保存：${config.model} · Key ${keyFingerprint(config.apiKey)}')),
      );
    }
  }
}

/// AI 用量额度。
class UsageScreen extends ConsumerStatefulWidget {
  const UsageScreen({super.key});

  @override
  ConsumerState<UsageScreen> createState() => _UsageScreenState();
}

class _UsageScreenState extends ConsumerState<UsageScreen> {
  final _limitController = TextEditingController();

  @override
  void dispose() {
    _limitController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPrefsProvider);
    final user = ref.watch(currentUserProvider).value;
    final records = user == null
        ? <UsageRecord>[]
        : ref.watch(_usageProvider(user.id)).value ?? <UsageRecord>[];
    final tokens =
        user == null ? 0 : ref.watch(_todayTokensProvider(user.id)).value ?? 0;

    return Scaffold(
      appBar: AppBar(title: const Text('AI 用量额度')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('今日已用 Tokens',
                      style: Theme.of(context).textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text('$tokens',
                      style:
                          Theme.of(context).textTheme.headlineMedium?.copyWith(
                                color: MoxiapTheme.cinnabar,
                                fontWeight: FontWeight.bold,
                              )),
                  const SizedBox(height: 8),
                  LinearProgressIndicator(
                    value: prefs.dailyTokenLimit == 0
                        ? 0.0
                        : (tokens / prefs.dailyTokenLimit)
                            .clamp(0.0, 1.0)
                            .toDouble(),
                  ),
                  const SizedBox(height: 8),
                  Text('每日额度：${prefs.dailyTokenLimit}'),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _limitController,
                          keyboardType: TextInputType.number,
                          decoration:
                              const InputDecoration(labelText: '修改每日额度'),
                        ),
                      ),
                      const SizedBox(width: 8),
                      FilledButton(
                        onPressed: () async {
                          final value =
                              int.tryParse(_limitController.text) ?? 0;
                          if (value <= 0) return;
                          await ref.read(appPrefsProvider.notifier).update(
                                prefs.copyWith(dailyTokenLimit: value),
                              );
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('额度已更新')));
                          }
                        },
                        child: const Text('保存'),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text('最近用量记录', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          if (records.isEmpty)
            const Text('暂无记录', style: TextStyle(color: Colors.grey))
          else
            ...records.map(
              (r) => Card(
                child: ListTile(
                  leading: const Icon(Icons.auto_awesome_outlined),
                  title: Text(r.model),
                  subtitle: Text(
                      '${r.date} · 输入 ${r.promptTokens} / 输出 ${r.completionTokens}'),
                  trailing: Text('${r.totalTokens}'),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

final _usageProvider = FutureProvider.family<List<UsageRecord>, String>(
    (ref, String userId) => ref.watch(repositoryProvider).getUsage(userId));
final _todayTokensProvider = FutureProvider.family<int, String>(
    (ref, String userId) => ref.watch(repositoryProvider).todayTokens(userId));

/// 用户管理：仅超级管理员可见。
class UserManageScreen extends ConsumerStatefulWidget {
  const UserManageScreen({super.key});

  @override
  ConsumerState<UserManageScreen> createState() => _UserManageScreenState();
}

class _UserManageScreenState extends ConsumerState<UserManageScreen> {
  Future<void> _showEditor(AppUser? existing) async {
    final usernameCtrl = TextEditingController(text: existing?.username ?? '');
    final nameCtrl = TextEditingController(text: existing?.displayName ?? '');
    final passwordCtrl = TextEditingController();
    UserRole role = existing?.role ?? UserRole.user;

    final ok = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setSheet) => Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 20,
            bottom: MediaQuery.of(context).viewInsets.bottom + 20,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(existing == null ? '新增用户' : '编辑用户',
                  style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 12),
              TextField(
                controller: usernameCtrl,
                enabled: existing == null,
                decoration: const InputDecoration(labelText: '用户名 *'),
              ),
              const SizedBox(height: 12),
              TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: '显示名称')),
              const SizedBox(height: 12),
              TextField(
                controller: passwordCtrl,
                obscureText: true,
                decoration: InputDecoration(
                  labelText: existing == null ? '密码 *' : '重置密码（留空则不修改）',
                ),
              ),
              const SizedBox(height: 12),
              DropdownButtonFormField<UserRole>(
                initialValue: role,
                decoration: const InputDecoration(labelText: '角色'),
                items: UserRole.values
                    .map(
                        (r) => DropdownMenuItem(value: r, child: Text(r.label)))
                    .toList(),
                onChanged: (v) => setSheet(() => role = v ?? UserRole.user),
              ),
              const SizedBox(height: 16),
              FilledButton(
                  onPressed: () => Navigator.pop(ctx, true),
                  child: const Text('保存')),
            ],
          ),
        ),
      ),
    );
    if (ok != true) return;

    final repo = ref.read(repositoryProvider);
    final now = DateTime.now();
    final user = existing ??
        AppUser(
          id: const Uuid().v4(),
          username: '',
          displayName: '',
          passwordHash: '',
          role: UserRole.user,
          createdAt: now,
        );
    final passwordHash = passwordCtrl.text.isEmpty
        ? user.passwordHash
        : AppRepository.hashPassword(passwordCtrl.text);
    await repo.saveUser(user.copyWith(
      username: usernameCtrl.text.trim().isEmpty
          ? user.username
          : usernameCtrl.text.trim(),
      displayName: nameCtrl.text.trim(),
      passwordHash: passwordHash,
      role: role,
    ));
    ref.invalidate(_usersProvider);
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final usersAsync = ref.watch(_usersProvider);
    final current = ref.watch(currentUserProvider).value;
    return Scaffold(
      appBar: AppBar(title: const Text('用户管理')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _showEditor(null),
        child: const Icon(Icons.person_add_outlined),
      ),
      body: usersAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (users) => ListView.separated(
          padding: const EdgeInsets.all(16),
          itemCount: users.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final u = users[index];
            return Card(
              child: ListTile(
                leading: CircleAvatar(
                    child: Text(u.displayName.isEmpty
                        ? '?'
                        : u.displayName.substring(0, 1))),
                title: Text('${u.displayName}（${u.username}）'),
                subtitle: Text(u.role.label),
                trailing: PopupMenuButton<String>(
                  onSelected: (v) async {
                    if (v == 'edit') {
                      await _showEditor(u);
                    } else if (u.id == current?.id) {
                      ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(content: Text('不能删除当前账号')));
                    } else {
                      await ref.read(repositoryProvider).deleteUser(u.id);
                      ref.invalidate(_usersProvider);
                    }
                  },
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'edit', child: Text('编辑 / 重置密码')),
                    PopupMenuItem(value: 'delete', child: Text('删除')),
                  ],
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}

final _usersProvider = FutureProvider<List<AppUser>>(
    (ref) => ref.watch(repositoryProvider).getUsers());

/// 个人资料与安全。
class ProfileScreen extends ConsumerStatefulWidget {
  const ProfileScreen({super.key});

  @override
  ConsumerState<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends ConsumerState<ProfileScreen> {
  final _nameController = TextEditingController();
  final _oldPasswordController = TextEditingController();
  final _newPasswordController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _oldPasswordController.dispose();
    _newPasswordController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('个人资料与安全')),
      body: userAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (user) {
          if (user == null) return const SizedBox.shrink();
          _nameController.text = user.displayName;
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('用户名：${user.username}'),
                      Text('角色：${user.role.label}'),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _nameController,
                        decoration: const InputDecoration(labelText: '显示名称'),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () async {
                          await ref.read(repositoryProvider).saveUser(
                                user.copyWith(
                                    displayName: _nameController.text.trim()),
                              );
                          ref.invalidate(currentUserProvider);
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('资料已更新')));
                          }
                        },
                        child: const Text('保存资料'),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('修改密码',
                          style: Theme.of(context).textTheme.titleMedium),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _oldPasswordController,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: '当前密码'),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _newPasswordController,
                        obscureText: true,
                        decoration: const InputDecoration(labelText: '新密码'),
                      ),
                      const SizedBox(height: 12),
                      FilledButton(
                        onPressed: () async {
                          if (user.passwordHash !=
                              CryptoUtils.hashPassword(
                                  _oldPasswordController.text)) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('当前密码错误')));
                            return;
                          }
                          if (_newPasswordController.text.isEmpty) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('新密码不能为空')));
                            return;
                          }
                          await ref.read(repositoryProvider).saveUser(
                                user.copyWith(
                                  passwordHash: CryptoUtils.hashPassword(
                                      _newPasswordController.text),
                                ),
                              );
                          _oldPasswordController.clear();
                          _newPasswordController.clear();
                          if (mounted) {
                            ScaffoldMessenger.of(context).showSnackBar(
                                const SnackBar(content: Text('密码已修改')));
                          }
                        },
                        child: const Text('修改密码'),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

/// 墨匣内核：小说类型与创作规则说明。
class KernelScreen extends StatelessWidget {
  const KernelScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('墨匣内核')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Text(
                '墨匣内核负责把小说类型、创作规则与上下文转换为结构化 AI 指令，'
                '统一驱动续写、命名、背景生成与大纲生成。当前内置 ${NovelTypeLibrary.builtin.length} 种小说类型。',
              ),
            ),
          ),
          const SizedBox(height: 12),
          ...NovelTypeLibrary.builtin.map(
            (t) => Card(
              child: ExpansionTile(
                leading: const Icon(Icons.menu_book_outlined),
                title: Text(t.name),
                subtitle: Text(t.description),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('命名风格：${t.namingStyles.join('、')}'),
                        const SizedBox(height: 6),
                        Text(
                            '设定范畴：${t.settingCategories.map((c) => c.label).join('、')}'),
                        const SizedBox(height: 6),
                        Text('大纲模板：${t.outlineTemplate}'),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
