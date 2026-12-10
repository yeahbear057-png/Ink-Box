import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../core/sync_scheduler.dart';
import '../data/app_repository.dart';
import '../data/models/ai_config.dart';
import '../data/models/app_user.dart';
import '../data/models/book.dart';
import '../data/models/writing_stats.dart';
import '../services/ai_service.dart';
import '../services/auth_service.dart';
import '../services/cloud_sync_service.dart';
import '../services/update_service.dart';

final repositoryProvider = Provider<AppRepository>((ref) => AppRepository());
final aiServiceProvider =
    Provider<AiService>((ref) => AiService(ref.watch(repositoryProvider)));
final authServiceProvider =
    Provider<AuthService>((ref) => AuthService(ref.watch(repositoryProvider)));
final syncServiceProvider = Provider<CloudSyncService>((ref) {
  final service = CloudSyncService(
    ref.watch(repositoryProvider),
    ref.watch(authServiceProvider),
  );
  // 让本地变更触发的防抖同步走同一个实例。
  SyncScheduler.instance.runner = service.autoRun;
  return service;
});
final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

final currentUserProvider = FutureProvider<AppUser?>((ref) async {
  return ref.watch(authServiceProvider).currentUser();
});

/// 本地是否已经存在账号；为空时先引导创建管理员，而不是给默认账号。
final hasUsersProvider = FutureProvider<bool>((ref) async {
  return (await ref.watch(repositoryProvider).getUsers()).isNotEmpty;
});

/// 当前账号的 id；未登录 / 尚未加载时为空。
final currentUserIdProvider = Provider<String?>(
  (ref) => ref.watch(currentUserProvider).valueOrNull?.id,
);

/// 作品列表按账号隔离：切换账号后 Riverpod 会重新取数。
final booksProvider = FutureProvider<List<Book>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(repositoryProvider).getBooks(userId);
});

/// 全局写作统计：今日码字 / 连续创作 / 累计字数。
final writingStatsProvider = FutureProvider<WritingStats>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return WritingStats.empty;
  return ref.watch(repositoryProvider).getWritingStats(userId);
});

/// 每本书的章节数、字数、最后编辑时间。
final bookStatsProvider = FutureProvider<Map<String, BookStat>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const <String, BookStat>{};
  return ref.watch(repositoryProvider).getBookStats(userId);
});

final aiConfigsProvider = FutureProvider<List<AiConfig>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(repositoryProvider).getAiConfigs(userId);
});

final defaultAiConfigProvider = FutureProvider<AiConfig?>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return null;
  return ref.watch(repositoryProvider).getDefaultAiConfig(userId);
});

/// 应用偏好设置（导航位置、同步、额度、更新端点）。
class AppPrefs {
  final NavPosition navPosition;
  final bool syncEnabled;
  final String syncEndpoint;
  final int dailyTokenLimit;
  final String updateEndpoint;

  const AppPrefs({
    this.navPosition = NavPosition.left,
    this.syncEnabled = false,
    this.syncEndpoint = AppConstants.defaultSyncEndpoint,
    this.dailyTokenLimit = 200000,
    this.updateEndpoint = '',
  });

  AppPrefs copyWith({
    NavPosition? navPosition,
    bool? syncEnabled,
    String? syncEndpoint,
    int? dailyTokenLimit,
    String? updateEndpoint,
  }) =>
      AppPrefs(
        navPosition: navPosition ?? this.navPosition,
        syncEnabled: syncEnabled ?? this.syncEnabled,
        syncEndpoint: syncEndpoint ?? this.syncEndpoint,
        dailyTokenLimit: dailyTokenLimit ?? this.dailyTokenLimit,
        updateEndpoint: updateEndpoint ?? this.updateEndpoint,
      );
}

class AppPrefsNotifier extends StateNotifier<AppPrefs> {
  AppPrefsNotifier() : super(const AppPrefs()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    state = AppPrefs(
      navPosition: prefs.getString(AppConstants.prefNavPosition) == 'bottom'
          ? NavPosition.bottom
          : NavPosition.left,
      syncEnabled: prefs.getBool(AppConstants.prefSyncEnabled) ?? false,
      syncEndpoint: (prefs.getString(AppConstants.prefSyncEndpoint) ?? '')
          .trim()
          .isEmpty
          ? AppConstants.defaultSyncEndpoint
          : prefs.getString(AppConstants.prefSyncEndpoint)!.trim(),
      dailyTokenLimit: prefs.getInt(AppConstants.prefDailyTokenLimit) ?? 200000,
      updateEndpoint: prefs.getString(AppConstants.prefUpdateEndpoint) ?? '',
    );
  }

  Future<void> update(AppPrefs value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefNavPosition, value.navPosition.name);
    await prefs.setBool(AppConstants.prefSyncEnabled, value.syncEnabled);
    await prefs.setString(AppConstants.prefSyncEndpoint, value.syncEndpoint);
    await prefs.setInt(AppConstants.prefDailyTokenLimit, value.dailyTokenLimit);
    await prefs.setString(
        AppConstants.prefUpdateEndpoint, value.updateEndpoint);
  }
}

final appPrefsProvider = StateNotifierProvider<AppPrefsNotifier, AppPrefs>(
    (ref) => AppPrefsNotifier());
