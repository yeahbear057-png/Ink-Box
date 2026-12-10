import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_options.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_planner.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_toc.dart';

/// 三卷，每卷四章，每章约 1800 字。
String _book({int volumes = 3, int chaptersPerVolume = 4}) {
  final buffer = StringBuffer();
  for (var v = 0; v < volumes; v++) {
    buffer.writeln('第${v + 1}卷 风起');
    buffer.writeln();
    for (var c = 0; c < chaptersPerVolume; c++) {
      buffer.writeln('第${v * chaptersPerVolume + c + 1}章 夜行');
      buffer.writeln();
      buffer.writeln('正文内容占位。' * 257);
      buffer.writeln();
    }
  }
  return buffer.toString();
}

void main() {
  const detector = TocDetector();
  const planner = DeconstructPlanner();

  test('自动识别目录：卷与章的层级、字数与偏移', () {
    final text = _book();
    final toc = detector.detect(text);

    expect(toc.detected, isTrue);
    expect(toc.chapters.length, 12);
    expect(toc.volumes.length, 3);
    expect(toc.volumes.first.title, '第1卷 风起');
    expect(toc.volumes.first.count, 4);
    expect(toc.chapters.first.title, '第1章 夜行');
    expect(toc.chapters.first.volume, '第1卷 风起');
    expect(toc.chapters.first.chars, greaterThan(1500));
    // 章节偏移必须落在原文里，且顺序向前；跨卷时中间夹的卷标题不算正文。
    expect(text.substring(toc.chapters.first.start, toc.chapters.first.end),
        contains('正文内容占位'));
    for (var i = 1; i < toc.chapters.length; i++) {
      expect(
          toc.chapters[i].start, greaterThanOrEqualTo(toc.chapters[i - 1].end));
      expect(toc.chapters[i].start - toc.chapters[i - 1].end, lessThan(80));
    }
  });

  test('带「正文」前缀的章节标题也能识别，并去掉前缀', () {
    final text = [
      '正文 第一章 陨落的天才',
      '正文。' * 900,
      '正文 第二章 斗气大陆',
      '正文。' * 900,
      '正文 第八章 神秘的老者',
      '正文。' * 900,
    ].join('\n\n');
    final toc = detector.detect(text);

    expect(toc.detected, isTrue);
    expect(toc.chapters.length, 3);
    expect(toc.chapters.first.title, '第一章 陨落的天才');
    expect(toc.chapters.last.title, '第八章 神秘的老者');
    expect(toc.chapters.any((c) => c.title.contains('正文')), isFalse);
  });

  test('没有章节标题时标记为未识别，并给出等距占位块', () {
    final text =
        List.generate(40, (i) => '第 $i 段：' + ('内容。' * 120)).join('\n\n');
    final toc = detector.detect(text);

    expect(toc.detected, isFalse);
    expect(toc.chapters.length, greaterThan(1));
    expect(toc.chapters.first.title, contains('未标章节'));
    // 占位块仍然覆盖全文，不丢中间内容。
    final covered = toc.chapters.fold<int>(0, (sum, c) => sum + c.chars);
    expect(covered, closeTo(toc.chars, toc.chars * .08));
  });

  test('目录里的卷名（没有正文）不会当成卷', () {
    final text = [
      '第一卷 风起',
      '第二卷 云涌',
      '第一章 开端',
      '正文。' * 900,
      '第二章 转折',
      '正文。' * 900,
    ].join('\n\n');
    final toc = detector.detect(text);

    expect(toc.detected, isTrue);
    expect(toc.volumes.length, greaterThanOrEqualTo(1));
    // 只有两章有正文，目录里的卷名不应各占一个只有标题的卷。
    expect(toc.chapters.length, 2);
  });

  test('按目录勾选章节后只分析选中的范围', () {
    final text = _book();
    final toc = detector.detect(text);
    final selected = {4, 5, 6, 7}; // 第 5–8 章

    final prepared = planner.prepare(
      text,
      DeconstructOptions(
        mode: DeconstructSplitMode.byCount,
        chunks: 4,
        selectedChapters: selected,
        selectionLabel: toc.describeSelection(selected),
      ),
    );

    expect(prepared.summary.chapters, 4);
    expect(prepared.summary.chars, greaterThan(0));
    expect(prepared.chunks, isNotEmpty);
    for (final chunk in prepared.chunks) {
      expect(chunk.text, isNot(contains('第1章')));
      expect(chunk.text, isNot(contains('第2章')));
    }
    // 选中的四章应覆盖，且标题带卷名。
    expect(prepared.volumeList, contains('第2卷'));
    expect(prepared.chapterList, contains('第5章'));
    expect(prepared.chapterList, contains('第8章'));
    expect(prepared.chapterList, isNot(contains('第1章')));
  });

  test('勾选为空（全书）时与旧行为一致', () {
    final text = _book();
    final all = planner.prepare(text, const DeconstructOptions());
    final explicitAll = planner.prepare(
      text,
      DeconstructOptions(
        mode: all.summary.blocks <= DeconstructPlanner.autoChunks
            ? DeconstructSplitMode.auto
            : DeconstructSplitMode.byCount,
        chunks: DeconstructOptions.maxChunks,
      ),
    );
    expect(all.chunks, isNotEmpty);
    expect(explicitAll.chunks.length, greaterThanOrEqualTo(all.chunks.length));
    expect(all.coveredChars, greaterThan(0));
  });

  test('范围描述能压缩成连续区间或章数', () {
    final toc = detector.detect(_book());
    expect(toc.describeSelection({}), '全部章节');
    expect(toc.describeSelection({for (var i = 0; i < 12; i++) i}), '全部章节');
    expect(toc.describeSelection({4, 5, 6, 7}), '第 5–8 章');
    expect(toc.describeSelection({0}), '第 1 章');
    expect(toc.describeSelection({0, 5}), '已选 2 章');
  });
}
