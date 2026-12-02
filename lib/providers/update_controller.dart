import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../services/download_service.dart';
import '../services/update_service.dart';
import 'app_providers.dart';

enum UpdatePhase {
  idle,
  checking,
  upToDate,
  available,
  downloading,
  downloaded,
  installing,
  error,
}

class UpdateState {
  final UpdatePhase phase;
  final UpdateInfo? info;

  /// 0..1；小于 0 表示服务器未提供总大小，进度未知。
  final double progress;
  final int received;
  final int? total;
  final String? downloadedPath;
  final String? message;

  /// 是否应该弹出更新提示（由控制器按「跳过版本 / 24 小时稍后提醒」规则决定）。
  final bool promptVisible;

  const UpdateState({
    this.phase = UpdatePhase.idle,
    this.info,
    this.progress = 0,
    this.received = 0,
    this.total,
    this.downloadedPath,
    this.message,
    this.promptVisible = false,
  });

  bool get busy =>
      phase == UpdatePhase.checking ||
      phase == UpdatePhase.downloading ||
      phase == UpdatePhase.installing;

  bool get hasUpdate => info?.hasUpdate ?? false;

  UpdateState copyWith({
    UpdatePhase? phase,
    UpdateInfo? info,
    double? progress,
    int? received,
    int? total,
    String? downloadedPath,
    String? message,
    bool? promptVisible,
    bool clearMessage = false,
    bool clearDownloaded = false,
  }) {
    return UpdateState(
      phase: phase ?? this.phase,
      info: info ?? this.info,
      progress: progress ?? this.progress,
      received: received ?? this.received,
      total: total ?? this.total,
      downloadedPath:
          clearDownloaded ? null : (downloadedPath ?? this.downloadedPath),
      message: clearMessage ? null : (message ?? this.message),
      promptVisible: promptVisible ?? this.promptVisible,
    );
  }
}

/// 更新检查控制器：启动时自动检查一次，之后每 6 小时后台检查。
class UpdateController extends StateNotifier<UpdateState> {
  UpdateController(this._ref, this._service, this._downloader)
      : super(const UpdateState());

  final Ref _ref;
  final UpdateService _service;
  final DownloadService _downloader;

  static const Duration interval = Duration(hours: 6);
  static const Duration remindInterval = Duration(hours: 24);

  Timer? _timer;
  Timer? _startDelay;
  bool _started = false;
  int _lastCheckAt = 0;

  void start() {
    if (_started || !mounted) return;
    _started = true;
    _timer = Timer.periodic(interval, (_) => check(silent: true));
    // 等本地偏好加载完成后再静默检查。
    _startDelay = Timer(const Duration(seconds: 2), () {
      if (mounted) check(silent: true);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _startDelay?.cancel();
    super.dispose();
  }

  /// 应用回到前台时调用：距上次检查超过 1 小时才重新检查，避免频繁请求。
  Future<void> autoCheckIfDue() async {
    // 启动后的首次检查由 start() 的延迟任务负责，避免重复请求。
    if (_lastCheckAt == 0) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastCheckAt < const Duration(hours: 1).inMilliseconds) return;
    await check(silent: true);
  }

  Future<void> check({bool silent = false}) async {
    if (state.phase == UpdatePhase.downloading ||
        state.phase == UpdatePhase.installing) {
      return;
    }
    final endpoint = _ref.read(appPrefsProvider).updateEndpoint.trim();
    if (endpoint.isEmpty) {
      if (!silent) {
        state = state.copyWith(
          phase: UpdatePhase.idle,
          message: '尚未配置更新检查端点',
        );
      }
      return;
    }

    _lastCheckAt = DateTime.now().millisecondsSinceEpoch;
    state = state.copyWith(phase: UpdatePhase.checking, clearMessage: true);
    final result = await _service.check(endpoint: endpoint);
    if (!mounted) return;

    if (!result.ok) {
      // 关键：请求失败不能显示成「已是最新版本」，否则用户以为检查成功了。
      state = state.copyWith(
        phase: UpdatePhase.error,
        info: result.info,
        message: result.detail,
      );
      return;
    }

    final info = result.info;
    if (!info.hasUpdate) {
      state = state.copyWith(
        phase: UpdatePhase.upToDate,
        info: info,
        message: result.detail,
      );
      return;
    }

    final shouldPrompt = await _shouldPrompt(info.version);
    if (!mounted) return;
    state = state.copyWith(
      phase: UpdatePhase.available,
      info: info,
      message: result.detail,
      promptVisible: shouldPrompt,
    );
  }

  Future<bool> _shouldPrompt(String version) async {
    final prefs = await SharedPreferences.getInstance();
    final skipped = prefs.getString(AppConstants.prefUpdateSkippedVersion);
    if (skipped == version) return false;
    final lastPrompt = prefs.getInt(AppConstants.prefUpdateLastPromptAt) ?? 0;
    final now = DateTime.now().millisecondsSinceEpoch;
    return now - lastPrompt > remindInterval.inMilliseconds;
  }

  void hidePrompt() {
    state = state.copyWith(promptVisible: false);
  }

  /// 稍后提醒：24 小时内不再弹窗，但设置页仍可见。
  Future<void> remindLater() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(
      AppConstants.prefUpdateLastPromptAt,
      DateTime.now().millisecondsSinceEpoch,
    );
    state = state.copyWith(promptVisible: false);
  }

  /// 跳过此版本：直到出现更高版本才再次提示。
  Future<void> skipVersion() async {
    final version = state.info?.version;
    if (version != null) {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(AppConstants.prefUpdateSkippedVersion, version);
    }
    state = state.copyWith(promptVisible: false);
  }

  Future<void> download() async {
    final url = state.info?.downloadUrl;
    if (url == null || url.isEmpty) {
      state = state.copyWith(
        phase: UpdatePhase.error,
        message: '更新信息中没有当前平台可用的下载地址',
      );
      return;
    }

    state = UpdateState(phase: UpdatePhase.downloading, info: state.info);
    try {
      final file = await _downloader.download(
        url,
        onProgress: (received, total) {
          if (!mounted) return;
          state = state.copyWith(
            received: received,
            total: total,
            progress: total != null && total > 0 ? received / total : -1,
          );
        },
      );
      if (!mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.downloaded,
        downloadedPath: file.path,
        received: file.lengthSync(),
        progress: 1,
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: UpdatePhase.error, message: '$e');
    }
  }

  Future<void> installDownloaded() async {
    final path = state.downloadedPath;
    if (path == null) return;

    state = state.copyWith(phase: UpdatePhase.installing, clearMessage: true);
    try {
      final outcome = await _downloader.install(File(path));
      if (!mounted) return;
      state = state.copyWith(
        phase: UpdatePhase.downloaded,
        message: outcome == InstallOutcome.manualRequired
            ? '安装包已下载并在文件夹中定位，退出墨匣后解压覆盖即可完成更新'
            : '已调起安装程序，请按系统提示完成更新',
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(phase: UpdatePhase.error, message: '$e');
    }
  }
}

final downloadServiceProvider =
    Provider<DownloadService>((ref) => DownloadService());

final updateControllerProvider =
    StateNotifierProvider<UpdateController, UpdateState>((ref) {
  final controller = UpdateController(
    ref,
    ref.watch(updateServiceProvider),
    ref.watch(downloadServiceProvider),
  );
  // StateNotifierProvider 会在销毁时自动 dispose notifier，无需重复注册。
  controller.start();
  return controller;
});
