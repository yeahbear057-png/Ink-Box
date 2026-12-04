import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../data/models/ai_config.dart';
import '../domain/deconstruct/deconstruction_models.dart';
import '../domain/deconstruct/deconstruction_options.dart';
import '../domain/deconstruct/deconstruction_planner.dart';
import '../domain/deconstruct/deconstruction_prompts.dart';
import 'ai_service.dart';
import 'deconstruction_store.dart';

/// 用户主动中断拆解时抛出，与真正的失败区分开（界面不显示成「拆解失败」）。
class DeconstructionCancelled implements Exception {
  const DeconstructionCancelled();

  @override
  String toString() => '拆解已取消';
}

/// 拆书流程编排：分卷切章 → 连续切块 → 逐段提炼 → 汇总为结构化结果 → 归档。
class DeconstructionService {
  DeconstructionService(this._ai,
      {DeconstructionStore? store, DeconstructPlanner? planner})
      : _store = store ?? DeconstructionStore(),
        _planner = planner ?? const DeconstructPlanner();

  final AiService _ai;
  final DeconstructionStore _store;
  final DeconstructPlanner _planner;
  final Uuid _uuid = const Uuid();

  /// 单段送给模型的原文上限（字），与 [DeconstructPlanner.blockSize] 一致。
  static const int chunkSize = DeconstructPlanner.blockSize;

  Future<DeconstructionResult> analyze({
    required String text,
    required String sourceName,
    required AiConfig config,
    required String userId,
    DeconstructOptions options = const DeconstructOptions(),
    void Function(String status, double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    final cleaned = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n').trim();
    if (cleaned.replaceAll(RegExp(r'\s'), '').length < 200) {
      throw AiException('正文太短（不足 200 字），无法拆解。请导入完整章节后再试。');
    }

    void ensureNotCancelled() {
      if (isCancelled?.call() ?? false) throw const DeconstructionCancelled();
    }

    onProgress?.call('识别目录与分卷', .06);
    final prepared = _planner.prepare(cleaned, options);
    final chunks = prepared.chunks;
    if (chunks.isEmpty) throw AiException('未能读出正文内容，请确认文件不是纯图片或加密文档。');

    final summary = prepared.summary;
    final notes = <String>[];
    final failures = <String>[];

    // 段数越多，单段笔记越短，避免汇总请求本身超上下文。
    final perNote = (7200 / chunks.length).clamp(280, 700).toInt();

    for (var i = 0; i < chunks.length; i++) {
      ensureNotCancelled();
      final chunk = chunks[i];
      final progress = .10 + (.62 * i / chunks.length);
      final where = chunk.volume.isEmpty
          ? chunk.title
          : '${chunk.volume} · ${chunk.title}';
      onProgress?.call('提炼第 ${i + 1}/${chunks.length} 段 · $where', progress);

      String? note;
      String? lastError;
      // 两轮：首轮正常请求；若空正文或被截断，缩短原文并加大输出预算再来一次。
      // 思考型模型（部分混元 / DeepSeek R1）首轮常把预算全用在思维链上。
      for (var attempt = 0; attempt < 2 && note == null; attempt++) {
        // 首轮 3600 字 + 3000 输出；重试压到 1800 字 + 4000 输出，
        // 兼顾「思考链吃预算」和「上下文超限」两种失败。
        final budget = attempt == 0 ? 3000 : 4000;
        final body = attempt == 0 ? chunk.text : _clampMiddle(chunk.text, 1800);
        var asked = DeconstructionPrompts.chunkNotes(
          bookTitle: sourceName,
          index: i + 1,
          total: chunks.length,
          chapterHint: where,
          text: body,
        );
        if (attempt > 0) {
          asked += '\n\n（直接输出笔记正文，不要输出思考过程，不要解释你在做什么。）';
        }
        try {
          final result = await _ai.chat(
            config: config,
            messages: [
              ChatMessage.system(DeconstructionPrompts.chunkSystem),
              ChatMessage.user(asked),
            ],
            userId: userId,
            maxTokens: budget,
            temperature: attempt == 0 ? .3 : .2,
          );
          final text = result.content.trim();
          if (text.isNotEmpty) {
            note = text;
          } else {
            lastError = '模型返回空内容';
          }
        } catch (e) {
          lastError = _readable(e);
        }
        ensureNotCancelled();
        if (note == null && attempt == 0) {
          onProgress?.call('第 ${i + 1} 段返回异常，正在重试 · $where', progress);
        }
      }

      if (note != null) {
        notes.add('· 第 ${i + 1} 段（$where）\n${_clamp(note, perNote)}');
      } else {
        failures.add('第 ${i + 1} 段：${lastError ?? '未知原因'}');
      }
    }

    // 全部分段失败时不直接放弃：用原文摘录兜底，整体汇总仍可能给出结果。
    // 这样至少能拿到一份可用的拆解，而不是一句笼统的「检查网络」。
    var degraded = false;
    if (notes.isEmpty) {
      degraded = true;
      notes.addAll(_fallbackNotes(chunks));
      onProgress?.call('分段提炼不可用，改用原文摘录直接汇总', .76);
    } else if (failures.isNotEmpty) {
      onProgress?.call('汇总结构（${failures.length} 段提炼失败，已跳过）', .76);
    } else {
      onProgress?.call('汇总人物、主线与时间线', .76);
    }

    final tight = chunks.length > 16;
    final prompt = DeconstructionPrompts.finalAnalysis(
      bookTitle: sourceName,
      sourceName: sourceName,
      totalChars: summary.chars,
      chapterList: prepared.chapterList,
      volumeList: prepared.volumeList,
      notes: notes.join('\n\n'),
      // 只把「本次选中的范围」的头尾交给汇总，避免用户只选了中段却混入全书开头。
      opening: _clamp(chunks.first.text, tight ? 600 : 1200),
      ending: _tail(chunks.last.text, tight ? 400 : 800),
      chunkCount: chunks.length,
    );

    // 汇总阶段失败时，把分段阶段的真实原因一并带出来，避免只给一句笼统结论。
    final chunkHint = failures.isEmpty ? '' : '\n分段阶段的首个失败原因：${failures.first}';

    String content;
    try {
      content = await _chatJson(config, userId, prompt);
    } on AiException catch (e) {
      throw AiException('${e.message}$chunkHint');
    }
    ensureNotCancelled();

    onProgress?.call('解析结构化结果', .92);
    var json = _parseJson(content);
    if (json == null) {
      onProgress?.call('修正输出格式', .95);
      try {
        content = await _chatJson(
          config,
          userId,
          DeconstructionPrompts.repair(_clamp(content, 12000)),
        );
        json = _parseJson(content);
      } catch (_) {
        json = null;
      }
    }
    if (json == null) {
      throw AiException(
        degraded
            ? '模型未能返回可解析的拆解结果。分段提炼与整体汇总都没拿到有效正文，'
                '通常是该模型输出预算不足或不是对话模型。建议换用支持长输出的模型后重试。'
                '$chunkHint'
            : '模型返回的内容不是合法 JSON，重试一次仍失败。建议换用支持长输出的模型（如 DeepSeek / 混元 Pro）后重试。',
      );
    }

    final result = DeconstructionResult.fromAiJson(
      json,
      id: _uuid.v4(),
      sourceName: sourceName,
      sourceChars: summary.chars,
      createdAt: DateTime.now(),
    );
    if (result.isEmpty) {
      throw AiException('模型返回的拆解结果为空（人物与主线均为空）。请换用能力更强的模型重试。');
    }

    onProgress?.call('归档拆书结果', .98);
    try {
      await _store.save(result);
    } catch (_) {
      // 归档失败不影响本次查看与导出。
    }
    onProgress?.call('完成', 1);
    return result;
  }

  /// 汇总请求：默认给足输出预算；若被截断或返回空正文，自动加预算再试一次。
  Future<String> _chatJson(
      AiConfig config, String userId, String prompt) async {
    const base = 7000;

    Future<String> call(int budget) async {
      final result = await _ai.chat(
        config: config,
        messages: [
          ChatMessage.system(DeconstructionPrompts.system),
          ChatMessage.user(prompt),
        ],
        userId: userId,
        maxTokens: budget,
        temperature: .4,
      );
      return result.content;
    }

    try {
      return await call(base);
    } on AiEmptyResponse catch (e) {
      // 思考型模型：思维链吃掉了预算。加一档预算再试。
      final bigger =
          e.finishReason == 'length' || e.reasoningOnly ? _bump(base) : null;
      if (bigger == null) rethrow;
      return call(bigger);
    } on AiException catch (e) {
      // 部分服务端对 max_tokens 有硬上限，会以 400 拒绝；退回用户配置值。
      if (!_looksLikeTokenLimit(e.message) || base <= config.maxTokens) rethrow;
      return call(config.maxTokens);
    }
  }

  static int? _bump(int budget) {
    final next = budget + 3000;
    return next > 16000 ? null : next;
  }

  static bool _looksLikeTokenLimit(String message) {
    final lower = message.toLowerCase();
    if (!lower.contains('token') && !lower.contains('max_tokens')) return false;
    return lower.contains('limit') ||
        lower.contains('maximum') ||
        lower.contains('exceed') ||
        lower.contains('too large') ||
        lower.contains('range') ||
        lower.contains('超过');
  }

  /// 把异常压成一句可直接展示的话（分段失败时汇总用）。
  static String _readable(Object error) {
    if (error is AiException) return error.message;
    return error.toString();
  }

  /// 分段全部失败时的兜底材料：取每段的头尾原文，直接交给汇总阶段。
  List<String> _fallbackNotes(List<PlanSegment> chunks) {
    final picked = chunks.length <= 6
        ? chunks
        : [
            for (var i = 0; i < 6; i++)
              chunks[(i * (chunks.length - 1) / 5).round()],
          ];
    return [
      '（注意：分段提炼未能完成，以下为原文摘录，请直接据此拆解。）',
      for (var i = 0; i < picked.length; i++)
        '· 摘录 ${i + 1}（${picked[i].title}）\n${_clampMiddle(picked[i].text, 600)}',
    ];
  }

  static String _clamp(String text, int max) =>
      text.length <= max ? text : '${text.substring(0, max)}…（后略）';

  static String _tail(String text, int max) =>
      text.length <= max ? text : '（前略）…${text.substring(text.length - max)}';

  /// 段落过长时保留头尾，中间标注省略，避免模型把开头当全部。
  static String _clampMiddle(String text, int max) {
    if (text.length <= max) return text;
    final head = text.substring(0, max * 2 ~/ 3);
    final tail = text.substring(text.length - max ~/ 3);
    return '$head\n……（中略）……\n$tail';
  }

  // ------------------------------------------------------------ JSON 解析
  Map<String, dynamic>? _parseJson(String raw) {
    var text = raw.trim();
    text = text.replaceAll(RegExp(r'^```[a-zA-Z]*\s*'), '');
    text = text.replaceAll(RegExp(r'```\s*$'), '');
    final start = text.indexOf('{');
    final end = text.lastIndexOf('}');
    if (start < 0 || end <= start) return null;
    final candidate = text.substring(start, end + 1);

    final direct = _tryDecode(candidate);
    if (direct != null) return direct;

    // 容错一：去掉对象/数组尾部的多余逗号。
    var cleaned = candidate.replaceAllMapped(
      RegExp(r',\s*([}\]])'),
      (m) => m.group(1)!,
    );
    final fixed = _tryDecode(cleaned);
    if (fixed != null) return fixed;

    // 容错二：中文引号、单引号包裹的键。
    cleaned =
        cleaned.replaceAll('“', '"').replaceAll('”', '"').replaceAll("'", '"');
    return _tryDecode(cleaned);
  }

  Map<String, dynamic>? _tryDecode(String text) {
    try {
      final value = jsonDecode(text);
      if (value is Map) {
        return value.map((k, v) => MapEntry(k.toString(), v));
      }
    } catch (_) {}
    return null;
  }
}
