import 'deconstruction_planner.dart' show DeconstructPlanner;

/// 目录里的一章：带原文偏移，方便只把选中的章节送去分析。
class TocChapter {
  /// 全书顺序（0 起），也是勾选时使用的下标。
  final int index;
  final String title;
  final String volume;

  /// 在原文中的字符区间 [start, end)。
  final int start;
  final int end;

  /// 该章正文字数（不含空白）。
  final int chars;

  const TocChapter({
    required this.index,
    required this.title,
    required this.volume,
    required this.start,
    required this.end,
    required this.chars,
  });

  int get blocks =>
      (chars / DeconstructPlanner.blockSize).ceil().clamp(1, 9999);
}

/// 目录里的一卷。
class TocVolume {
  final String title;

  /// 该卷包含的章节下标范围 [first, last]（闭区间）。
  final int first;
  final int last;
  final int chars;

  const TocVolume({
    required this.title,
    required this.first,
    required this.last,
    required this.chars,
  });

  int get count => last - first + 1;
}

/// 自动识别出的目录。
///
/// [detected] 为 false 表示原文没有稳定的章节标题（例如整篇没有「第X章」），
/// 此时 [chapters] 是按字数切出的占位块，界面不应展示成「目录」。
class DeconstructToc {
  final List<TocChapter> chapters;
  final List<TocVolume> volumes;
  final bool detected;
  final int chars;

  const DeconstructToc({
    required this.chapters,
    required this.volumes,
    required this.detected,
    required this.chars,
  });

  static const DeconstructToc empty = DeconstructToc(
    chapters: [],
    volumes: [],
    detected: false,
    chars: 0,
  );

  bool get hasChapters => chapters.isNotEmpty;

  /// 按「第 N 章—第 M 章」的形式描述一段连续选择。
  String describeSelection(Set<int> selected) {
    if (chapters.isEmpty) return '';
    if (selected.isEmpty) return '全部章节';
    if (selected.length == chapters.length) return '全部章节';
    final sorted = selected.toList()..sort();
    var ranges = 0;
    for (var i = 0; i < sorted.length; i++) {
      if (i == 0 || sorted[i] != sorted[i - 1] + 1) ranges++;
    }
    if (ranges == 1) {
      final first = sorted.first + 1;
      final last = sorted.last + 1;
      return first == last ? '第 $first 章' : '第 $first–$last 章';
    }
    return '已选 ${selected.length} 章';
  }
}

/// 目录识别：优先按「卷 → 章」两级切分，识别不到章节标题时按字数占位。
class TocDetector {
  const TocDetector();

  /// 章节标题：允许「正文 / 正文卷 / VIP」这类前缀（很多盗版 txt 带）。
  static final RegExp chapterPattern = RegExp(
    r'^[ \t\u3000]*(?:(?:正文卷?|作品正文|[Vv][Ii][Pp]卷?)[ \t\u3000]*)?'
    r'(第[0-9０-９零一二三四五六七八九十百千两]+[章回节][^\n]{0,40}'
    r'|(?:序章|楔子|引子|尾声|后记|番外)[^\n]{0,30}'
    r'|(?:Chapter|CHAPTER)[ \t]+\d+[^\n]{0,40})[ \t\u3000]*$',
    multiLine: true,
  );

  static final RegExp _titlePrefix = RegExp(
    r'^(?:正文卷?|作品正文|[Vv][Ii][Pp]卷?)[ \t\u3000]*',
  );

  /// 去掉「正文」等前缀，目录里只显示真正的章节名。
  static String cleanTitle(String raw) =>
      raw.replaceFirst(_titlePrefix, '').trim();

  static final RegExp volumePattern = RegExp(
    r'^[ \t\u3000]*(第[0-9０-９零一二三四五六七八九十百千两]+[卷部篇集][^\n]{0,30}'
    r'|[上中下]卷[^\n]{0,20}'
    r'|(?:Volume|VOLUME)[ \t]+\d+[^\n]{0,20})[ \t\u3000]*$',
    multiLine: true,
  );

  /// 低于此长度的章节在送模型时会与相邻段落合并，目录里仍单列。
  static const int minChapterChars = 700;

  /// 卷标题后正文太短，视为「目录里的卷名」，忽略。
  static const int minVolumeChars = 300;

  static int charCount(String text) =>
      text.replaceAll(RegExp(r'\s'), '').length;

  DeconstructToc detect(String text) {
    final total = charCount(text);
    if (text.trim().isEmpty) return DeconstructToc.empty;

    final ranges = _volumeRanges(text);
    final chapters = <TocChapter>[];

    for (final range in ranges) {
      final volumeText = text.substring(range.start, range.end);
      final matches = chapterPattern.allMatches(volumeText).toList();
      var added = 0;

      for (var i = 0; i < matches.length; i++) {
        final localStart = matches[i].start;
        final localEnd =
            i + 1 < matches.length ? matches[i + 1].start : volumeText.length;
        final title = cleanTitle(matches[i].group(0)!);
        final body = volumeText.substring(localStart, localEnd);
        if (body.length - title.length < 30) continue;

        final start = range.start + localStart;
        final end = range.start + localEnd;
        chapters.add(TocChapter(
          index: chapters.length,
          title: title,
          volume: range.title,
          start: start,
          end: end,
          chars: charCount(text.substring(start, end)),
        ));
        added++;
      }

      // 有卷标题却没能切出章节：整卷作为一个条目，避免内容丢失。
      if (added == 0) {
        final body = volumeText.trim();
        if (body.isEmpty) continue;
        chapters.add(TocChapter(
          index: chapters.length,
          title: range.title.isEmpty ? '正文' : range.title,
          volume: range.title,
          start: range.start,
          end: range.end,
          chars: charCount(body),
        ));
      }
    }

    final detected = chapterPattern.allMatches(text).length >= 2;
    if (!detected) {
      // 没有章节标题：按段落边界切成占位块，界面不展示为目录。
      final synthetic = _syntheticChapters(text);
      return DeconstructToc(
        chapters: synthetic,
        volumes: [
          if (synthetic.isNotEmpty)
            TocVolume(
              title: '',
              first: 0,
              last: synthetic.length - 1,
              chars: total,
            ),
        ],
        detected: false,
        chars: total,
      );
    }

    final volumes = <TocVolume>[];
    for (var i = 0; i < chapters.length; i++) {
      final title = chapters[i].volume;
      if (volumes.isNotEmpty && volumes.last.title == title) {
        final last = volumes.removeLast();
        volumes.add(TocVolume(
          title: title,
          first: last.first,
          last: i,
          chars: last.chars + chapters[i].chars,
        ));
      } else {
        volumes.add(TocVolume(
          title: title,
          first: i,
          last: i,
          chars: chapters[i].chars,
        ));
      }
    }

    return DeconstructToc(
      chapters: chapters,
      volumes: volumes,
      detected: true,
      chars: total,
    );
  }

  /// 按字数把无章节的正文切成占位块（沿段落边界，不丢内容）。
  List<TocChapter> _syntheticChapters(String text) {
    final ends = <int>[];
    var cursor = 0;
    while (cursor < text.length) {
      final remaining = text.length - cursor;
      if (remaining <= DeconstructPlanner.blockSize) {
        ends.add(text.length);
        break;
      }
      var cut = text.lastIndexOf('\n', cursor + DeconstructPlanner.blockSize);
      if (cut <= cursor) cut = cursor + DeconstructPlanner.blockSize;
      ends.add(cut);
      cursor = cut;
    }

    final chapters = <TocChapter>[];
    var start = 0;
    for (final end in ends) {
      final body = text.substring(start, end);
      chapters.add(TocChapter(
        index: chapters.length,
        title: '未标章节 ${chapters.length + 1}',
        volume: '',
        start: start,
        end: end,
        chars: charCount(body),
      ));
      start = end;
    }
    return chapters;
  }

  List<_Range> _volumeRanges(String text) {
    final matches = volumePattern.allMatches(text).toList();
    if (matches.isEmpty) return [_Range('', 0, text.length)];

    final ranges = <_Range>[];
    final head = text.substring(0, matches.first.start).trim();
    if (head.length >= minVolumeChars)
      ranges.add(_Range('', 0, matches.first.start));

    for (var i = 0; i < matches.length; i++) {
      final start = matches[i].start;
      final end = i + 1 < matches.length ? matches[i + 1].start : text.length;
      final title = matches[i].group(0)!.trim();
      if (text.substring(start, end).length - title.length < minVolumeChars)
        continue;
      ranges.add(_Range(title, start, end));
    }

    return ranges.isEmpty ? [_Range('', 0, text.length)] : ranges;
  }
}

class _Range {
  final String title;
  final int start;
  final int end;
  const _Range(this.title, this.start, this.end);
}
