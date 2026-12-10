import 'dart:async';

/// 变更后的自动同步调度器。
///
/// 本地写入（作品、章节、书架、书签、进度、拆书等）成功后调用 [request]，
/// 这里做**防抖**：连续多次改动只会在最后一次结束后触发一次同步，
/// 避免边打字边发请求。
///
/// 真正的同步函数由 Provider 层注册到 [runner]；未开启云同步时 runner
/// 内部会直接返回，因此这里不判断开关状态。
class SyncScheduler {
  static final SyncScheduler instance = SyncScheduler._();
  SyncScheduler._();

  /// 由 Provider 注入：执行一次自动同步（内部会检查开关/登录/地址）。
  Future<void> Function()? runner;

  /// 防抖间隔。写作时连续保存会不断重置计时器，停止输入后才真正同步。
  static const Duration debounce = Duration(seconds: 4);

  Timer? _timer;

  /// 请求一次"稍后同步"。可安全重复调用。
  void request() {
    _timer?.cancel();
    _timer = Timer(debounce, () async {
      final run = runner;
      if (run == null) return;
      try {
        await run();
      } catch (_) {
        // 自动同步失败保持静默，下次变更或手动同步会重试。
      }
    });
  }

  /// 立即触发（忽略防抖），用于开关打开、登录成功等场景。
  Future<void> flush() async {
    _timer?.cancel();
    final run = runner;
    if (run == null) return;
    try {
      await run();
    } catch (_) {}
  }

  void cancel() {
    _timer?.cancel();
  }
}
