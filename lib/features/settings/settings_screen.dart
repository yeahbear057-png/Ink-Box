import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants.dart';
import '../../core/theme.dart';
import '../../providers/app_providers.dart';
import '../../providers/update_controller.dart';
import '../common/page_header.dart';
import 'settings_pages.dart';

class SettingsScreen extends ConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final userAsync = ref.watch(currentUserProvider);
    final isDesktop =
        Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    final wide = MediaQuery.sizeOf(context).width >= 860;
    final hPad = wide ? 52.0 : 18.0;

    return Scaffold(
      backgroundColor: MoxiapTheme.paper,
      body: userAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text('加载失败：$e')),
        data: (user) => ListView(
          padding: EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(hPad, wide ? 38 : 22, hPad, 10),
              child: PageHeader(
                wide: wide,
                title: '设置',
                subtitle: '账号、模型、同步与更新',
              ),
            ),
            _sectionTitle(context, '创作与智能'),
            if (user?.role.canManageAiConfig ?? false)
              ListTile(
                leading: const Icon(Icons.smart_toy_outlined),
                title: const Text('AI 模型配置'),
                subtitle:
                    const Text('自带 API Key，支持混元 / DeepSeek / OpenAI 等兼容端点'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const AiConfigScreen()),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.data_usage_outlined),
              title: const Text('AI 用量额度'),
              subtitle: const Text('查看今日用量并设置每日额度'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UsageScreen()),
              ),
            ),
            ListTile(
              leading: const Icon(Icons.cloud_sync_outlined),
              title: const Text('云同步'),
              subtitle: const Text('本地优先，可选接入云端多端同步'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const SyncScreen()),
              ),
            ),
            _sectionTitle(context, '内核与界面'),
            ListTile(
              leading: const Icon(Icons.menu_book_outlined),
              title: const Text('自研墨匣内核'),
              subtitle: const Text('小说类型、命名风格与 AI 创作规则'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const KernelScreen()),
              ),
            ),
            if (isDesktop)
              ListTile(
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: const Text('界面自定义'),
                subtitle: const Text('功能栏位置：左侧 / 底部（仅桌面端）'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(
                      builder: (_) => const InterfaceSettingsScreen()),
                ),
              ),
            _sectionTitle(context, '账户与系统'),
            ListTile(
              leading: const Icon(Icons.history),
              title: const Text('版本更新记录'),
              subtitle: Text('当前版本 V${AppConstants.appVersion}'),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const UpdateScreen()),
              ),
            ),
            if (user?.role.canManageUsers ?? false)
              ListTile(
                leading: const Icon(Icons.manage_accounts_outlined),
                title: const Text('用户管理'),
                subtitle: const Text('仅超级管理员可见'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(
                  context,
                  MaterialPageRoute(builder: (_) => const UserManageScreen()),
                ),
              ),
            ListTile(
              leading: const Icon(Icons.person_outline),
              title: const Text('个人资料与安全'),
              subtitle: Text(user?.displayName ?? ''),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const ProfileScreen()),
              ),
            ),
            const Divider(),
            ListTile(
              leading: const Icon(Icons.logout, color: Colors.red),
              title: const Text('退出登录', style: TextStyle(color: Colors.red)),
              onTap: () async {
                await ref.read(authServiceProvider).logout();
                ref.invalidate(currentUserProvider);
              },
            ),
            const SizedBox(height: 24),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
        child: Text(
          text,
          style: TextStyle(
            color: MoxiapTheme.cinnabar,
            fontWeight: FontWeight.bold,
            fontSize: 13,
          ),
        ),
      );
}

/// 功能栏位置设置（仅桌面端）。
class InterfaceSettingsScreen extends ConsumerWidget {
  const InterfaceSettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prefs = ref.watch(appPrefsProvider);
    final isDesktop =
        Platform.isWindows || Platform.isMacOS || Platform.isLinux;

    return Scaffold(
      appBar: AppBar(title: const Text('界面自定义')),
      body: !isDesktop
          ? const Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Text(
                  'APP 端用户无自定义权限，功能栏固定为底部。界面自定义仅对 Windows / macOS / Linux 客户端开放。',
                  textAlign: TextAlign.center,
                ),
              ),
            )
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                const Text('功能栏位置'),
                RadioListTile<NavPosition>(
                  title: const Text('左侧'),
                  subtitle: const Text('经典桌面布局，适合宽屏'),
                  value: NavPosition.left,
                  groupValue: prefs.navPosition,
                  onChanged: (v) async {
                    if (v != null) {
                      await ref
                          .read(appPrefsProvider.notifier)
                          .update(prefs.copyWith(navPosition: v));
                    }
                  },
                ),
                RadioListTile<NavPosition>(
                  title: const Text('底部'),
                  subtitle: const Text('更适合触屏或窄窗口'),
                  value: NavPosition.bottom,
                  groupValue: prefs.navPosition,
                  onChanged: (v) async {
                    if (v != null) {
                      await ref
                          .read(appPrefsProvider.notifier)
                          .update(prefs.copyWith(navPosition: v));
                    }
                  },
                ),
              ],
            ),
    );
  }
}

/// 版本更新记录与应用内更新。
class UpdateScreen extends ConsumerStatefulWidget {
  const UpdateScreen({super.key});

  @override
  ConsumerState<UpdateScreen> createState() => _UpdateScreenState();
}

class _UpdateScreenState extends ConsumerState<UpdateScreen> {
  @override
  void initState() {
    super.initState();
    // 进入页面自动查一次，用户点「检查更新」时再强制查一次。
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      ref.read(updateControllerProvider.notifier).check();
    });
  }

  @override
  Widget build(BuildContext context) {
    final state = ref.watch(updateControllerProvider);
    final controller = ref.read(updateControllerProvider.notifier);
    final theme = Theme.of(context);
    final info = state.info;
    final downloading = state.phase == UpdatePhase.downloading;

    final status = switch (state.phase) {
      UpdatePhase.checking => '正在检查…',
      UpdatePhase.upToDate => '已是最新版本',
      UpdatePhase.available => '发现新版本 ${info?.version ?? ''}',
      UpdatePhase.downloading => state.progress >= 0
          ? '正在下载 ${(state.progress * 100).toStringAsFixed(0)}%'
          : '正在下载…',
      UpdatePhase.downloaded => '更新包已下载，可以安装',
      UpdatePhase.installing => '正在调起安装…',
      UpdatePhase.error => (info?.hasUpdate ?? false) ? '更新失败' : '检查失败',
      UpdatePhase.idle => '尚未检查',
    };

    final canDownload = state.phase == UpdatePhase.available &&
        (info?.downloadUrl?.isNotEmpty ?? false);
    final canInstall = state.phase == UpdatePhase.downloaded;
    final serverNotes = (info?.notes ?? '').trim();
    final showServerNotes = serverNotes.isNotEmpty &&
        !AppConstants.versionLog.any((e) => e.trim() == serverNotes);

    return Scaffold(
      appBar: AppBar(title: const Text('版本更新记录')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text('当前版本：V${AppConstants.appVersion}'),
                  const SizedBox(height: 8),
                  Text(status),
                  if (state.message != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      state.message!,
                      style: TextStyle(
                        color: state.phase == UpdatePhase.error
                            ? theme.colorScheme.error
                            : theme.textTheme.bodySmall?.color,
                      ),
                    ),
                  ],
                  if (state.phase == UpdatePhase.error) ...[
                    const SizedBox(height: 6),
                    Text(
                      '下面是应用内置的更新日志，不是服务器返回的内容',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  if (downloading) ...[
                    const SizedBox(height: 12),
                    LinearProgressIndicator(
                      value: state.progress >= 0 ? state.progress : null,
                    ),
                    const SizedBox(height: 6),
                    Text(
                      state.total != null
                          ? '${(state.received / 1024 / 1024).toStringAsFixed(1)} / '
                              '${(state.total! / 1024 / 1024).toStringAsFixed(1)} MB'
                          : '${(state.received / 1024 / 1024).toStringAsFixed(1)} MB',
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 12,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        onPressed: state.busy
                            ? null
                            : () => controller.check(forcePrompt: true),
                        icon: const Icon(Icons.refresh),
                        label: const Text('检查更新'),
                      ),
                      if (canDownload)
                        FilledButton.icon(
                          onPressed: controller.download,
                          icon: const Icon(Icons.download_outlined),
                          label: const Text('下载更新'),
                        ),
                      if (canInstall)
                        FilledButton.icon(
                          onPressed: controller.installDownloaded,
                          icon: const Icon(Icons.system_update_alt),
                          label: const Text('立即安装'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Wrap(
                spacing: 18,
                runSpacing: 12,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Image.asset(
                    'assets/android_download_qr.png',
                    width: 132,
                    height: 132,
                    filterQuality: FilterQuality.none,
                  ),
                  SizedBox(
                    width: 300,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '手机安装 · Android',
                          style: theme.textTheme.titleMedium,
                        ),
                        const SizedBox(height: 6),
                        Text(
                          '用手机扫码直接下载 arm64 安装包（绝大多数机型适用）。'
                          '二维码指向「最新版本」的固定地址，以后发版不用换码。',
                          style: theme.textTheme.bodySmall,
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          'https://github.com/yeahbear057-png/Ink-Box/'
                          'releases/latest/download/Moxiap-Android-arm64.apk',
                          style: MoxiapTheme.caption(
                            size: 10.5,
                            spacing: .2,
                            color: MoxiapTheme.inkFaint,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '32 位旧机型请在 Release 页选择 armv7 包。',
                          style: MoxiapTheme.caption(
                            size: 10.5,
                            spacing: .2,
                            color: MoxiapTheme.inkFaint,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 12),
          Text(
            '更新来源已内置，无需配置。检查会按顺序尝试多个镜像地址，任一成功即可。',
            style: theme.textTheme.bodySmall,
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Text('更新日志', style: theme.textTheme.titleMedium),
              const SizedBox(width: 8),
              Text(
                '共 ${AppConstants.versionLog.length} 个版本',
                style: MoxiapTheme.caption(
                  size: 11.5,
                  spacing: .4,
                  color: MoxiapTheme.inkFaint,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Card(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // 历史版本始终完整保留：服务端返回的 notes 只代表「这一次更新」，
                  // 不能拿它顶替整份更新日志（会让人误以为历史记录丢了）。
                  for (var i = 0; i < AppConstants.versionLog.length; i++)
                    _VersionLogTile(
                      entry: AppConstants.versionLog[i],
                      current: i == 0,
                    ),
                  if (showServerNotes) ...[
                    const Divider(height: 24),
                    Text(
                      '服务器补充说明',
                      style: MoxiapTheme.caption(
                        size: 11.5,
                        spacing: .4,
                        color: MoxiapTheme.inkFaint,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(serverNotes),
                    const SizedBox(height: 8),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// 一条更新日志：版本号 + 说明，当前版本加一个「当前」标记。
class _VersionLogTile extends StatelessWidget {
  const _VersionLogTile({required this.entry, required this.current});

  final String entry;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final split = entry.indexOf(' — ');
    final version = split > 0 ? entry.substring(0, split) : '';
    final body = split > 0 ? entry.substring(split + 3) : entry;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 58,
            child: Text(
              version,
              style: MoxiapTheme.serif(
                size: 12.5,
                color: current ? MoxiapTheme.cinnabar : MoxiapTheme.inkSoft,
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (current)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 6, vertical: 1),
                      decoration: BoxDecoration(
                        color: MoxiapTheme.cinnabarTint,
                        borderRadius: BorderRadius.circular(2),
                      ),
                      child: Text(
                        '当前版本',
                        style: MoxiapTheme.caption(
                          size: 10,
                          spacing: .5,
                          color: MoxiapTheme.cinnabarDeep,
                        ),
                      ),
                    ),
                  ),
                Text(
                  body,
                  style: theme.textTheme.bodyMedium?.copyWith(height: 1.65),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// 云同步设置。
class SyncScreen extends ConsumerStatefulWidget {
  const SyncScreen({super.key});

  @override
  ConsumerState<SyncScreen> createState() => _SyncScreenState();
}

class _SyncScreenState extends ConsumerState<SyncScreen> {
  late final TextEditingController _endpointController;
  bool _syncing = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _endpointController =
        TextEditingController(text: ref.read(appPrefsProvider).syncEndpoint);
  }

  @override
  void dispose() {
    _endpointController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final prefs = ref.read(appPrefsProvider);
    await ref.read(appPrefsProvider.notifier).update(
          prefs.copyWith(syncEndpoint: _endpointController.text.trim()),
        );
    if (mounted) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('已保存')));
    }
  }

  Future<void> _bind() async {
    final user = await ref.read(currentUserProvider.future);
    if (user == null) return;
    final endpoint = _endpointController.text.trim();
    if (endpoint.isEmpty) {
      setState(() => _message = '请先填写同步服务地址');
      return;
    }
    setState(() {
      _syncing = true;
      _message = null;
    });
    final result = await ref
        .read(authServiceProvider)
        .bindCloud(user: user, endpoint: endpoint);
    if (!mounted) return;
    ref.invalidate(currentUserProvider);
    setState(() {
      _syncing = false;
      _message = result.ok
          ? '已绑定云端身份：${result.cloudUid}（手机与 PC 用同一账号登录即可互通）'
          : (result.error ?? '绑定失败');
    });
  }

  Future<void> _syncNow() async {
    final user = await ref.read(currentUserProvider.future);
    if (user == null) return;
    if (!mounted) return;
    setState(() {
      _syncing = true;
      _message = null;
    });
    final report = await ref.read(syncServiceProvider).run(
          user: user,
          endpoint: _endpointController.text.trim(),
        );
    if (!mounted) return;
    ref.invalidate(currentUserProvider);
    setState(() {
      _syncing = false;
      _message = report.toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    final prefs = ref.watch(appPrefsProvider);
    final user = ref.watch(currentUserProvider).valueOrNull;
    final bound = user?.cloudBound ?? false;
    return Scaffold(
      appBar: AppBar(title: const Text('云同步')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Card(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: Text(
                '作品默认保存在本机。绑定云端后，作品、章节、大纲、设定、AI 配置、'
                '书架、书签、阅读进度、拆书档案与导入的书籍正文都会在手机与 PC 之间互通。'
                '变更先写入本地队列，联网时自动同步；断网仍可正常写作。',
              ),
            ),
          ),
          const SizedBox(height: 12),
          Card(
            child: ListTile(
              leading: Icon(
                bound ? Icons.cloud_done_outlined : Icons.cloud_off_outlined,
                color: bound ? Colors.teal : Theme.of(context).colorScheme.error,
              ),
              title: Text(bound ? '云端已绑定' : '尚未绑定云端'),
              subtitle: Text(
                bound
                    ? '云端身份：${user!.cloudUid}\n手机与 PC 用同一组账号密码登录即可互通。'
                    : '填写服务地址后点「绑定云端」，两台设备用同一账号登录就会得到同一身份。',
              ),
            ),
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            title: const Text('启用云同步'),
            subtitle: const Text('关闭后只在本机保存，不再上传或拉取'),
            value: prefs.syncEnabled,
            onChanged: (v) async {
              await ref
                  .read(appPrefsProvider.notifier)
                  .update(prefs.copyWith(syncEnabled: v));
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _endpointController,
            decoration: const InputDecoration(
              labelText: '同步服务地址',
              hintText: 'https://你的环境ID.service.tcloudbase.com/moxiap-sync',
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 12,
            runSpacing: 8,
            children: [
              OutlinedButton(onPressed: _save, child: const Text('保存设置')),
              OutlinedButton.icon(
                onPressed: _syncing ? null : _bind,
                icon: const Icon(Icons.link),
                label: const Text('绑定云端'),
              ),
              FilledButton.icon(
                onPressed: _syncing ? null : _syncNow,
                icon: _syncing
                    ? const SizedBox(
                        height: 16,
                        width: 16,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.sync),
                label: const Text('立即同步'),
              ),
            ],
          ),
          if (_message != null) ...[
            const SizedBox(height: 16),
            Text(_message!),
          ],
        ],
      ),
    );
  }
}
