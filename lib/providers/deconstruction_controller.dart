import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../data/models/ai_config.dart';
import '../data/models/app_user.dart';
import '../data/models/deconstruction_source.dart';
import '../domain/deconstruct/deconstruction_models.dart';
import '../domain/deconstruct/deconstruction_options.dart';
import '../services/ai_service.dart';
import '../services/deconstruction_service.dart';
import '../services/deconstruction_store.dart';
import 'app_providers.dart';

enum DeconstructionPhase { idle, running, done, failed, cancelled }

/// 拆解任务的全局状态。
///
/// 之前这套状态放在 `DeconstructionScreen` 的 State 里，一切换板块页面就被销毁，
/// 正在跑的请求虽未中断，但结果与进度全被丢弃，看起来就是「拆书被取消了」。
/// 移到 Riverpod 后任务与界面解耦：切走再回来，进度还在，跑完的结果也在。
class DeconstructionTask {
  final DeconstructionPhase phase;
  final String status;
  final double progress;
  final DeconstructionResult? result;
  final String? error;

  /// 本次导入的原文，用于失败后「用同一份原文重试」。
  final ExtractedText? source;

  final String modelName;
  final DateTime? startedAt;
  final DateTime? finishedAt;

  /// 本次使用的拆分参数，重试时沿用。
  final DeconstructOptions options;

  const DeconstructionTask({
    this.phase = DeconstructionPhase.idle,
    this.status = '',
    this.progress = 0,
    this.result,
    this.error,
    this.source,
    this.modelName = '',
    this.startedAt,
    this.finishedAt,
    this.options = const DeconstructOptions(),
  });

  bool get running => phase == DeconstructionPhase.running;
  bool get hasResult => result != null;

  DeconstructionTask copyWith({
    DeconstructionPhase? phase,
    String? status,
    double? progress,
    DeconstructionResult? result,
    String? error,
    ExtractedText? source,
    String? modelName,
    DateTime? startedAt,
    DateTime? finishedAt,
    DeconstructOptions? options,
    bool clearResult = false,
    bool clearError = false,
  }) {
    return DeconstructionTask(
      phase: phase ?? this.phase,
      status: status ?? this.status,
      progress: progress ?? this.progress,
      result: clearResult ? null : (result ?? this.result),
      error: clearError ? null : (error ?? this.error),
      source: source ?? this.source,
      modelName: modelName ?? this.modelName,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      options: options ?? this.options,
    );
  }
}

final deconstructionServiceProvider = Provider<DeconstructionService>(
  (ref) => DeconstructionService(ref.watch(aiServiceProvider)),
);

final deconstructionStoreProvider = Provider<DeconstructionStore>(
  (ref) => DeconstructionStore(),
);

/// 历史档案按账号隔离，任务完成后 invalidate 即可刷新。
final deconstructionHistoryProvider =
    FutureProvider<List<DeconstructionResult>>((ref) async {
  final userId = ref.watch(currentUserIdProvider);
  if (userId == null) return const [];
  return ref.watch(deconstructionStoreProvider).list(userId: userId);
});

final deconstructionControllerProvider =
    StateNotifierProvider<DeconstructionController, DeconstructionTask>(
  (ref) => DeconstructionController(ref),
);

class DeconstructionController extends StateNotifier<DeconstructionTask> {
  DeconstructionController(this._ref) : super(const DeconstructionTask());

  final Ref _ref;
  bool _cancelRequested = false;

  /// 启动一次拆解。已有任务在跑时直接忽略，避免同一本书被拆两遍。
  Future<void> start(
    ExtractedText source, {
    AiConfig? config,
    DeconstructOptions options = const DeconstructOptions(),
  }) async {
    if (state.running) return;

    final cfg = config ?? await _ref.read(defaultAiConfigProvider.future);
    if (cfg == null || cfg.apiKey.trim().isEmpty) {
      state = DeconstructionTask(
        phase: DeconstructionPhase.failed,
        status: '未配置模型',
        error: '请先在「设置 → AI 模型配置」中配置模型与 API Key。',
        source: source,
        options: options,
      );
      return;
    }

    _cancelRequested = false;
    state = DeconstructionTask(
      phase: DeconstructionPhase.running,
      status: '准备中（${cfg.model}）',
      progress: 0,
      source: source,
      modelName: cfg.model,
      startedAt: DateTime.now(),
      options: options,
    );

    // 取用户只为记账，读不到也不该拦住拆解（例如首次启动 DB 尚未就绪）。
    AppUser? user;
    try {
      user = await _ref.read(currentUserProvider.future);
    } catch (_) {
      user = null;
    }
    if (!mounted) return;

    try {
      final result = await _ref.read(deconstructionServiceProvider).analyze(
            text: source.text,
            sourceName: source.sourceName,
            config: cfg,
            userId: user?.id ?? 'anonymous',
            options: options,
            isCancelled: () => _cancelRequested,
            onProgress: (status, progress) {
              if (!mounted) return;
              if (state.phase != DeconstructionPhase.running) return;
              state = state.copyWith(
                status: status,
                progress: progress.clamp(0, 1),
              );
            },
          );
      if (!mounted) return;
      state = state.copyWith(
        phase: DeconstructionPhase.done,
        status: '完成',
        progress: 1,
        result: result,
        clearError: true,
        finishedAt: DateTime.now(),
      );
      _ref.invalidate(deconstructionHistoryProvider);
    } on DeconstructionCancelled {
      if (!mounted) return;
      state = state.copyWith(
        phase: DeconstructionPhase.cancelled,
        status: '已取消',
        progress: 0,
        finishedAt: DateTime.now(),
      );
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(
        phase: DeconstructionPhase.failed,
        status: '拆解失败',
        error: e is AiException ? e.message : e.toString(),
        finishedAt: DateTime.now(),
      );
    }
  }

  /// 用同一份原文、同一套拆分参数重试（沿用当前 AI 配置）。
  Future<void> retry() async {
    final source = state.source;
    if (source == null || state.running) return;
    await start(source, options: state.options);
  }

  /// 主动中止：当前这一段请求会跑完，之后不再继续后续分段。
  void cancel() {
    if (!state.running) return;
    _cancelRequested = true;
    state = state.copyWith(status: '正在停止…');
  }

  /// 查看一份历史档案。
  void open(DeconstructionResult result) {
    if (state.running) return;
    state = DeconstructionTask(
      phase: DeconstructionPhase.done,
      status: '完成',
      progress: 1,
      result: result,
      source: state.source,
    );
  }

  /// 「重新拆解」：清掉当前结果，但保留原文以便再次启动。
  void clearResult() {
    if (state.running) return;
    state = state.copyWith(
      phase: DeconstructionPhase.idle,
      status: '',
      progress: 0,
      clearResult: true,
      clearError: true,
    );
  }
}
