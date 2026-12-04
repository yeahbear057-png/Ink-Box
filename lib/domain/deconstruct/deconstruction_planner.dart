import 'deconstruction_options.dart';
import 'deconstruction_toc.dart';

/// 一段准备送给模型分析的原文。
class PlanSegment {
  final String title;
  final String text;

  /// 所属卷（没有分卷时为空）。
  final String volume;

  /// 在全文中的顺序，用于按卷抽取后恢复时间线。
  final int order;

  const PlanSegment({
    required this.title,
    required this.text,
    this.volume = '',
    this.order = 0,
  });
}

/// 拆分前的统计信息，界面用来提示「切了多少段、这次分析几段」。
class PlanSummary {
  final int chars;
  final int chapters;
  final int volumes;
  final int blocks;
  final int suggestedChunks;

  const PlanSummary({
    required this.chars,
    required this.chapters,
    required this.volumes,
    required this.blocks,
    required this.suggestedChunks,
  });
}

/// 实际送进模型的分段。
class PreparedPlan {
  final List<PlanSegment> chunks;
  final PlanSummary summary;
  final String chapterList;
  final String volumeList;

  /// 本次真正送进模型的原文总字数（估算，含省略标记）。
  final int coveredChars;

  const PreparedPlan({
    required this.chunks,
    required this.summary,
    required this.chapterList,
    required this.volumeList,
    required this.coveredChars,
  });

  int get requested => chunks.length;
}

/// 拆书文本预处理：目录识别 → 勾选范围 → 连续切块 → 按策略抽取。
///
/// 与旧实现的关键差别：
/// - 目录先由 [TocDetector] 识别，用户可以在目录里挑章节，只分析选中的部分；
/// - 超过单段上限的章节不再「保留头尾、丢掉中间」，而是沿段落边界连续切成多块；
/// - 段数足够时就是全文逐段分析，而不是抽样。
class DeconstructPlanner {
  const DeconstructPlanner();

  /// 单段原文上限（字）。3600 字约 4k token，兼容上下文较小的模型。
  static const int blockSize = 3600;

  /// 自动模式的段数。
  static const int autoChunks = 12;

  /// 低于此长度的章节与后一章合并，避免碎片化调用。
  static const int minChapterChars = TocDetector.minChapterChars;

  static RegExp get chapterPattern => TocDetector.chapterPattern;
  static RegExp get volumePattern => TocDetector.volumePattern;

  static const TocDetector _detector = TocDetector();

  /// 只做统计，不保留文本，用于界面预览。
  PlanSummary summarize(String text) => summarizeToc(_detector.detect(text));

  /// 按目录与勾选范围统计。
  PlanSummary summarizeToc(DeconstructToc toc, {Set<int>? selected}) {
    final chapters = _chaptersOf(toc, selected);
    var chars = 0;
    var blocks = 0;
    final volumes = <String>{};
    for (final chapter in chapters) {
      chars += chapter.chars;
      blocks += chapter.blocks;
      if (chapter.volume.isNotEmpty) volumes.add(chapter.volume);
    }
    return PlanSummary(
      chars: chars,
      chapters: chapters.length,
      volumes: volumes.isEmpty ? 1 : volumes.length,
      blocks: blocks,
      suggestedChunks: blocks.clamp(1, DeconstructOptions.maxChunks),
    );
  }

  /// 按选项拆分全文。
  PreparedPlan prepare(String text, DeconstructOptions options) =>
      prepareToc(text, _detector.detect(text), options);

  /// 已经算过目录时复用，避免大文件重复扫描。
  PreparedPlan prepareToc(
    String text,
    DeconstructToc toc,
    DeconstructOptions options,
  ) {
    final selected = options.hasSelection ? options.selectedChapters : null;
    final chapters = _chaptersOf(toc, selected);
    final summary = summarizeToc(toc, selected: selected);

    final blocks = <PlanSegment>[];
    final chapterTitles = <String>[];
    final seenChapters = <String>{};
    final volumeTitles = <String>[];
    var order = 0;

    for (final chapter in chapters) {
      if (chapter.title.isNotEmpty && seenChapters.add(chapter.title)) {
        chapterTitles.add(chapter.title);
      }
      if (chapter.volume.isNotEmpty && !volumeTitles.contains(chapter.volume)) {
        volumeTitles.add(chapter.volume);
      }

      final body = text.substring(chapter.start, chapter.end).trim();
      if (body.isEmpty) continue;
      final pieces = _slice(body, blockSize);

      for (var i = 0; i < pieces.length; i++) {
        final piece = pieces[i];
        final title = pieces.length == 1
            ? chapter.title
            : '${chapter.title}（${i + 1}/${pieces.length}）';

        // 极短章节（转场、分隔）优先并进上一段，但绝不越过单段上限。
        final last = blocks.isEmpty ? null : blocks.last;
        if (pieces.length == 1 &&
            chapter.chars < minChapterChars &&
            last != null &&
            last.volume == chapter.volume &&
            last.text.length + piece.length + 2 <= blockSize) {
          blocks[blocks.length - 1] = PlanSegment(
            title: last.title,
            text: '${last.text}\n\n$piece',
            volume: last.volume,
            order: last.order,
          );
          continue;
        }

        blocks.add(PlanSegment(
          title: title,
          text: piece,
          volume: chapter.volume,
          order: order++,
        ));
      }
    }

    final target = switch (options.mode) {
      DeconstructSplitMode.auto => autoChunks,
      DeconstructSplitMode.byCount => options.chunks,
      DeconstructSplitMode.byVolume => options.chunks,
    }
        .clamp(DeconstructOptions.minChunks, DeconstructOptions.maxChunks);

    final picked = options.mode == DeconstructSplitMode.byVolume
        ? _pickByVolume(blocks, target)
        : _pickEven(blocks, target);
    picked.sort((a, b) => a.order.compareTo(b.order));

    final coveredChars = picked.fold<int>(0, (sum, e) => sum + e.text.length);
    final titles = chapterTitles.where((t) => t.isNotEmpty).toList();

    return PreparedPlan(
      chunks: picked,
      summary: summary,
      chapterList: titles.isEmpty
          ? ''
          : titles.length <= 120
              ? titles.join('、')
              : '${titles.take(120).join('、')} …（共 ${titles.length} 章）',
      volumeList: volumeTitles.join('、'),
      coveredChars: coveredChars,
    );
  }

  static List<TocChapter> _chaptersOf(DeconstructToc toc, Set<int>? selected) {
    if (selected == null) return toc.chapters;
    return toc.chapters.where((c) => selected.contains(c.index)).toList();
  }

  /// 沿段落/句子边界把长文连续切成 ≤ [max] 的块，不丢中间内容。
  static List<String> _slice(String text, int max) {
    final out = <String>[];
    var rest = text.trim();
    while (rest.length > max) {
      var cut = rest.lastIndexOf('\n', max);
      if (cut < max * .5) cut = _lastSentenceEnd(rest, max);
      if (cut < max * .5) cut = max;
      out.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trimLeft();
    }
    if (rest.isNotEmpty) out.add(rest);
    return out;
  }

  static int _lastSentenceEnd(String text, int max) {
    final floor = (max * .6).floor();
    for (var i = max.clamp(0, text.length - 1); i > floor; i--) {
      final ch = text.codeUnitAt(i);
      // 。！？…
      if (ch == 0x3002 || ch == 0xFF01 || ch == 0xFF1F || ch == 0x2026) {
        return i + 1;
      }
      // 换行
      if (ch == 0x0A) return i + 1;
    }
    return -1;
  }

  // ------------------------------------------------------------ 抽取
  static List<PlanSegment> _pickEven(List<PlanSegment> blocks, int target) {
    if (blocks.isEmpty) return const [];
    if (blocks.length <= target) return List.of(blocks);
    final picked = <PlanSegment>[];
    for (var i = 0; i < target; i++) {
      final idx = (i * (blocks.length - 1) / (target - 1)).round();
      picked.add(blocks[idx]);
    }
    return picked;
  }

  /// 按卷分配段数：预算按各卷字数占比分配，每卷至少 1 段。
  static List<PlanSegment> _pickByVolume(
    List<PlanSegment> blocks,
    int target,
  ) {
    if (blocks.isEmpty) return const [];
    final groups = <String, List<PlanSegment>>{};
    for (final b in blocks) {
      groups.putIfAbsent(b.volume, () => []).add(b);
    }
    if (groups.length <= 1) return _pickEven(blocks, target);

    final entries = groups.entries.toList();
    final total = blocks.fold<int>(0, (sum, b) => sum + b.text.length);
    final picked = <PlanSegment>[];
    var remaining = target;

    for (var i = 0; i < entries.length; i++) {
      final group = entries[i].value;
      final left = entries.length - 1 - i;
      final chars = group.fold<int>(0, (sum, b) => sum + b.text.length);
      int budget;
      if (left == 0) {
        budget = remaining;
      } else {
        final share = total == 0 ? 0.0 : chars / total;
        final room = remaining - left;
        budget = (target * share).round().clamp(1, room < 1 ? 1 : room);
      }
      remaining = (remaining - budget).clamp(0, target);
      picked.addAll(_pickEven(group, budget));
    }
    return picked;
  }
}
