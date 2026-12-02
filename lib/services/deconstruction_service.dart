import 'dart:convert';

import 'package:uuid/uuid.dart';

import '../data/models/ai_config.dart';
import '../domain/deconstruct/deconstruction_models.dart';
import '../domain/deconstruct/deconstruction_prompts.dart';
import 'ai_service.dart';
import 'deconstruction_store.dart';

/// 用户主动中断拆解时抛出，与真正的失败区分开（界面不显示成「拆解失败」）。
class DeconstructionCancelled implements Exception {
  const DeconstructionCancelled();

  @override
  String toString() => '拆解已取消';
}

/// 拆书流程编排：切章 → 采样 → 逐段提炼 → 汇总为结构化结果 → 归档。
class DeconstructionService {
  DeconstructionService(this._ai, {DeconstructionStore? store})
      : _store = store ?? DeconstructionStore();

  final AiService _ai;
  final DeconstructionStore _store;
  final Uuid _uuid = const Uuid();

  /// 单段送给模型的原文上限（字）。
  static const int chunkSize = 4500;

  /// 最多读多少段：超出时按均匀采样，兼顾开头与结尾。
  static const int maxChunks = 12;

  /// 低于此长度的章节与下一章合并，避免碎片化调用。
  static const int minChapterChars = 700;

  static final RegExp _chapterPattern = RegExp(
    r'^[ \t\u3000]*(第[0-9０-９零一二三四五六七八九十百千两]+[章回节卷部篇][^\n]{0,40}'
    r'|(?:序章|楔子|引子|尾声|后记|番外)[^\n]{0,30}'
    r'|(?:Chapter|CHAPTER)[ \t]+\d+[^\n]{0,40})[ \t\u3000]*$',
    multiLine: true,
  );

  Future<DeconstructionResult> analyze({
    required String text,
    required String sourceName,
    required AiConfig config,
    required String userId,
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

    onProgress?.call('切分章节', .06);
    final prepared = _prepare(cleaned);
    final chunks = prepared.chunks;
    if (chunks.isEmpty) throw AiException('未能读出正文内容，请确认文件不是纯图片或加密文档。');

    final notes = <String>[];
    var failed = 0;
    for (var i = 0; i < chunks.length; i++) {
      ensureNotCancelled();
      final chunk = chunks[i];
      final progress = .10 + (.62 * i / chunks.length);
      onProgress?.call('提炼第 ${i + 1}/${chunks.length} 段 · ${chunk.title}', progress);
      try {
        final result = await _ai.chat(
          config: config,
          messages: [
            ChatMessage.system(DeconstructionPrompts.system),
            ChatMessage.user(DeconstructionPrompts.chunkNotes(
              bookTitle: sourceName,
              index: i + 1,
              total: chunks.length,
              chapterHint: chunk.title,
              text: chunk.text,
            )),
          ],
          userId: userId,
          maxTokens: 1500,
          temperature: .3,
        );
        final note = result.content.trim();
        if (note.isNotEmpty) {
          notes.add('· 第 ${i + 1} 段（${chunk.title}）\n${_clamp(note, 1300)}');
        }
      } catch (e) {
        failed++;
        notes.add('· 第 ${i + 1} 段（${chunk.title}）：该段提炼失败（$e）。');
      }
    }

    if (notes.isEmpty) {
      throw AiException('全部片段提炼失败，请检查 AI 配置或网络后重试。');
    }

    ensureNotCancelled();
    onProgress?.call(
      failed > 0 ? '汇总结构（$failed 段提炼失败，已跳过）' : '汇总人物、主线与时间线',
      .76,
    );

    final prompt = DeconstructionPrompts.finalAnalysis(
      bookTitle: sourceName,
      sourceName: sourceName,
      totalChars: prepared.charCount,
      chapterList: prepared.chapterList,
      notes: notes.join('\n\n'),
      opening: _clamp(cleaned, 1200),
      ending: _tail(cleaned, 800),
      chunkCount: chunks.length,
    );

    var content = await _chatJson(config, userId, prompt);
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
      throw AiException('模型返回的内容不是合法 JSON，重试一次仍失败。建议换用支持长输出的模型（如 DeepSeek / 混元 Pro）后重试。');
    }

    final result = DeconstructionResult.fromAiJson(
      json,
      id: _uuid.v4(),
      sourceName: sourceName,
      sourceChars: prepared.charCount,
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

  Future<String> _chatJson(AiConfig config, String userId, String prompt) async {
    final result = await _ai.chat(
      config: config,
      messages: [
        ChatMessage.system(DeconstructionPrompts.system),
        ChatMessage.user(prompt),
      ],
      userId: userId,
      maxTokens: 7000,
      temperature: .4,
    );
    return result.content;
  }

  // ------------------------------------------------------------ 文本预处理
  _Prepared _prepare(String text) {
    final charCount = text.replaceAll(RegExp(r'\s'), '').length;
    final matches = _chapterPattern.allMatches(text).toList();

    final rawSegments = <_Segment>[];
    if (matches.length >= 2) {
      for (var i = 0; i < matches.length; i++) {
        final start = matches[i].start;
        final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
        final title = matches[i].group(0)!.trim();
        final body = text.substring(start, end).trim();
        // 目录页里「第一章 xxx」往往只有标题没有正文，这里按正文长度过滤掉。
        if (body.trim().length - title.length < 30) continue;
        rawSegments.add(_Segment(title: title, text: body));
      }
    }

    if (rawSegments.isEmpty) {
      // 没有章节标题：按空行聚合成块。
      final buffer = StringBuffer();
      var size = 0;
      for (final paragraph in text.split(RegExp(r'\n{2,}'))) {
        final para = paragraph.trim();
        if (para.isEmpty) continue;
        buffer.writeln(para);
        size += para.length;
        if (size >= chunkSize) {
          rawSegments.add(_Segment(title: '未标章节', text: buffer.toString().trim()));
          buffer.clear();
          size = 0;
        }
      }
      if (buffer.toString().trim().isNotEmpty) {
        rawSegments.add(_Segment(title: '未标章节', text: buffer.toString().trim()));
      }
    } else {
      // 合并过短的章节，减少无意义的模型调用。
      final merged = <_Segment>[];
      for (final seg in rawSegments) {
        if (merged.isNotEmpty && merged.last.text.length < minChapterChars) {
          final last = merged.removeLast();
          merged.add(_Segment(
            title: '${last.title} 起',
            text: '${last.text}\n\n${seg.text}',
          ));
        } else {
          merged.add(seg);
        }
      }
      rawSegments
        ..clear()
        ..addAll(merged);
    }

    final selected = _sample(rawSegments);
    final chunks = selected
        .map((s) => _Segment(title: s.title, text: _clampMiddle(s.text, chunkSize)))
        .toList(growable: false);

    final titles = rawSegments.map((s) => s.title).where((t) => t != '未标章节').toList();
    final chapterList = titles.isEmpty
        ? ''
        : titles.length <= 120
            ? titles.join('、')
            : '${titles.take(120).join('、')} …（共 ${titles.length} 章）';

    return _Prepared(
      chunks: chunks,
      chapterList: chapterList,
      charCount: charCount,
      totalChapters: titles.length,
      sampled: chunks.length,
    );
  }

  /// 均匀采样：始终保留首尾段，中间等距抽取。
  List<_Segment> _sample(List<_Segment> segments) {
    if (segments.length <= maxChunks) return segments;
    final picked = <_Segment>[];
    for (var i = 0; i < maxChunks; i++) {
      final idx = (i * (segments.length - 1) / (maxChunks - 1)).round();
      picked.add(segments[idx]);
    }
    return picked;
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
    cleaned = cleaned
        .replaceAll('“', '"')
        .replaceAll('”', '"')
        .replaceAll("'", '"');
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

class _Segment {
  final String title;
  final String text;
  const _Segment({required this.title, required this.text});
}

class _Prepared {
  final List<_Segment> chunks;
  final String chapterList;
  final int charCount;
  final int totalChapters;
  final int sampled;

  const _Prepared({
    required this.chunks,
    required this.chapterList,
    required this.charCount,
    required this.totalChapters,
    required this.sampled,
  });
}
