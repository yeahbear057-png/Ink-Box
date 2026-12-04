import 'deconstruction_options.dart';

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

/// 拆书文本预处理：识别卷 → 切章 → 连续切块 → 按策略抽取。
///
/// 与旧实现的关键差别：超过单段上限的章节不再「保留头尾、丢掉中间」，
/// 而是沿段落边界连续切成多块，再按用户选择的段数均匀抽取。
/// 段数足够时就是全文逐段分析，而不是抽样。
class DeconstructPlanner {
  const DeconstructPlanner();

  /// 单段原文上限（字）。3600 字约 4k token，兼容上下文较小的模型。
  static const int blockSize = 3600;

  /// 自动模式的段数。
  static const int autoChunks = 12;

  /// 低于此长度的章节与后一章合并，避免碎片化调用。
  static const int minChapterChars = 700;

  static final RegExp chapterPattern = RegExp(
    r'^[ \t\u3000]*(第[0-9０-９零一二三四五六七八九十百千两]+[章回节][^\n]{0,40}'
    r'|(?:序章|楔子|引子|尾声|后记|番外)[^\n]{0,30}'
    r'|(?:Chapter|CHAPTER)[ \t]+\d+[^\n]{0,40})[ \t\u3000]*$',
    multiLine: true,
  );

  /// 卷标题：第X卷/部/篇/集、上中下卷、Volume N。
  static final RegExp volumePattern = RegExp(
    r'^[ \t\u3000]*(第[0-9０-９零一二三四五六七八九十百千两]+[卷部篇集][^\n]{0,30}'
    r'|[上中下]卷[^\n]{0,20}'
    r'|(?:Volume|VOLUME)[ \t]+\d+[^\n]{0,20})[ \t\u3000]*$',
    multiLine: true,
  );

  /// 只做统计，不保留文本，用于界面预览。
  PlanSummary summarize(String text) {
    final chars = text.replaceAll(RegExp(r'\s'), '').length;
    final volumes = _splitVolumes(text);
    var chapters = 0;
    var blocks = 0;
    for (final vol in volumes) {
      final list = _splitChapters(vol.text);
      chapters += list.length;
      for (final c in list) {
        blocks += (c.text.length / blockSize).ceil().clamp(1, 9999);
      }
    }
    return PlanSummary(
      chars: chars,
      chapters: chapters,
      volumes: volumes.length,
      blocks: blocks,
      suggestedChunks: blocks.clamp(1, DeconstructOptions.maxChunks),
    );
  }

  /// 按选项拆分全文。
  PreparedPlan prepare(String text, DeconstructOptions options) {
    final summary = summarize(text);
    final volumes = _splitVolumes(text);

    final blocks = <PlanSegment>[];
    final chapterTitles = <String>[];
    final volumeTitles = <String>[];
    var order = 0;

    for (final vol in volumes) {
      if (vol.title.isNotEmpty && !volumeTitles.contains(vol.title)) {
        volumeTitles.add(vol.title);
      }
      for (final chapter in _splitChapters(vol.text)) {
        if (!chapterTitles.contains(chapter.title)) {
          chapterTitles.add(chapter.title);
        }
        final pieces = _slice(chapter.text, blockSize);
        for (var i = 0; i < pieces.length; i++) {
          blocks.add(PlanSegment(
            title: pieces.length == 1
                ? chapter.title
                : '${chapter.title}（${i + 1}/${pieces.length}）',
            text: pieces[i],
            volume: vol.title,
            order: order++,
          ));
        }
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

    final covered = picked.fold<int>(0, (sum, e) => sum + e.text.length);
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
      coveredChars: covered,
    );
  }

  // ------------------------------------------------------------ 卷 / 章
  List<_Volume> _splitVolumes(String text) {
    final matches = volumePattern.allMatches(text).toList();
    if (matches.isEmpty) return [_Volume('', text)];

    final volumes = <_Volume>[];
    // 首个卷标题之前可能有楔子或目录，作为「卷前」保留。
    final head = text.substring(0, matches.first.start).trim();
    if (head.length >= 300) volumes.add(_Volume('', head));

    for (var i = 0; i < matches.length; i++) {
      final start = matches[i].start;
      final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
      final title = matches[i].group(0)!.trim();
      final body = text.substring(start, end).trim();
      // 目录里的「第一卷 xxx」只有标题没有正文，按正文长度过滤。
      if (body.length - title.length < 300) continue;
      volumes.add(_Volume(title, body));
    }

    if (volumes.isEmpty) return [ _Volume('', text) ];
    // 只有一卷且没有卷前内容时，按「无分卷」处理。
    if (volumes.length == 1 && volumes.first.title.isEmpty) return volumes;
    return volumes;
  }

  List<_Chapter> _splitChapters(String text) {
    final matches = chapterPattern.allMatches(text).toList();
    final raw = <_Chapter>[];

    if (matches.length >= 2) {
      for (var i = 0; i < matches.length; i++) {
        final start = matches[i].start;
        final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
        final title = matches[i].group(0)!.trim();
        final body = text.substring(start, end).trim();
        if (body.length - title.length < 30) continue;
        raw.add(_Chapter(title, body));
      }
    }

    if (raw.isEmpty) {
      // 没有章节标题：按空行聚合成块。
      final buffer = StringBuffer();
      var size = 0;
      for (final paragraph in text.split(RegExp(r'\n{2,}'))) {
        final para = paragraph.trim();
        if (para.isEmpty) continue;
        buffer.writeln(para);
        size += para.length;
        if (size >= blockSize) {
          raw.add(_Chapter('未标章节', buffer.toString().trim()));
          buffer.clear();
          size = 0;
        }
      }
      if (buffer.toString().trim().isNotEmpty) {
        raw.add(_Chapter('未标章节', buffer.toString().trim()));
      }
      return raw;
    }

    // 合并过短的章节，减少无意义的模型调用。
    final merged = <_Chapter>[];
    for (final chapter in raw) {
      if (merged.isNotEmpty && merged.last.text.length < minChapterChars) {
        final last = merged.removeLast();
        merged.add(_Chapter(
          '${last.title} 起',
          '${last.text}\n\n${chapter.text}',
        ));
      } else {
        merged.add(chapter);
      }
    }
    return merged;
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

class _Volume {
  final String title;
  final String text;
  const _Volume(this.title, this.text);
}

class _Chapter {
  final String title;
  final String text;
  const _Chapter(this.title, this.text);
}
