import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../data/app_repository.dart';
import '../data/models/ai_config.dart';
import '../data/models/app_user.dart';
import '../data/models/book.dart';
import '../services/ai_service.dart';
import '../services/auth_service.dart';
import '../services/sync_service.dart';
import '../services/update_service.dart';

final repositoryProvider = Provider<AppRepository>((ref) => AppRepository());
final aiServiceProvider = Provider<AiService>((ref) => AiService(ref.watch(repositoryProvider)));
final authServiceProvider = Provider<AuthService>((ref) => AuthService(ref.watch(repositoryProvider)));
final syncServiceProvider =
    Provider<RestSyncService>((ref) => RestSyncService(ref.watch(repositoryProvider)));
final updateServiceProvider = Provider<UpdateService>((ref) => UpdateService());

final currentUserProvider = FutureProvider<AppUser?>((ref) async {
  return ref.watch(authServiceProvider).currentUser();
});

final booksProvider = FutureProvider<List<Book>>((ref) async {
  return ref.watch(repositoryProvider).getBooks();
});

final aiConfigsProvider = FutureProvider<List<AiConfig>>((ref) async {
  return ref.watch(repositoryProvider).getAiConfigs();
});

final defaultAiConfigProvider = FutureProvider<AiConfig?>((ref) async {
  return ref.watch(repositoryProvider).getDefaultAiConfig();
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
    this.syncEndpoint = '',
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
      syncEndpoint: prefs.getString(AppConstants.prefSyncEndpoint) ?? '',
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
    await prefs.setString(AppConstants.prefUpdateEndpoint, value.updateEndpoint);
  }
}

final appPrefsProvider =
    StateNotifierProvider<AppPrefsNotifier, AppPrefs>((ref) => AppPrefsNotifier());
