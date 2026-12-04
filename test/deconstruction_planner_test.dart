import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_options.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_planner.dart';

/// 造一本有卷、有章、每章固定的书。
String _book({
  int volumes = 3,
  int chaptersPerVolume = 4,
  int chapterChars = 1800,
}) {
  final buffer = StringBuffer();
  for (var v = 0; v < volumes; v++) {
    buffer.writeln('第${v + 1}卷 风起');
    buffer.writeln();
    for (var c = 0; c < chaptersPerVolume; c++) {
      buffer.writeln('第${v * chaptersPerVolume + c + 1}章 夜行');
      buffer.writeln();
      buffer.writeln('正文内容占位。' * (chapterChars ~/ 7));
      buffer.writeln();
    }
  }
  return buffer.toString();
}

void main() {
  const planner = DeconstructPlanner();

  test('自动模式段数不超过默认上限，且每段不超单段上限', () {
    final text = _book(volumes: 4, chaptersPerVolume: 6, chapterChars: 2200);
    final prepared = planner.prepare(text, const DeconstructOptions());

    expect(prepared.chunks.length, lessThanOrEqualTo(DeconstructPlanner.autoChunks));
    for (final chunk in prepared.chunks) {
      expect(chunk.text.length, lessThanOrEqualTo(DeconstructPlanner.blockSize));
    }
    expect(prepared.summary.volumes, 4);
  });

  test('自定义段数能增多分析段，长章节被连续切块而不是丢中间', () {
    final text = _book(volumes: 2, chaptersPerVolume: 5, chapterChars: 5000);
    final auto = planner.prepare(text, const DeconstructOptions());
    final many = planner.prepare(
      text,
      const DeconstructOptions(
        mode: DeconstructSplitMode.byCount,
        chunks: 20,
      ),
    );

    expect(many.chunks.length, greaterThan(auto.chunks.length));
    expect(many.chunks.length, lessThanOrEqualTo(20));
    expect(many.coveredChars, greaterThan(auto.coveredChars));

    // 同一章节被切成多段时，标题会带 (1/2) 这样的分片序号。
    final sliced = many.chunks.where((c) => c.title.contains('/')).toList();
    expect(sliced, isNotEmpty);

    for (final chunk in many.chunks) {
      expect(chunk.text.length, lessThanOrEqualTo(DeconstructPlanner.blockSize));
      expect(chunk.text.contains('……（中略）……'), isFalse);
    }
  });

  test('自定义段数足够大时覆盖全文', () {
    final text = _book(volumes: 1, chaptersPerVolume: 3, chapterChars: 2000);
    final summary = planner.summarize(text);
    final prepared = planner.prepare(
      text,
      DeconstructOptions(
        mode: DeconstructSplitMode.byCount,
        chunks: summary.blocks.clamp(2, DeconstructOptions.maxChunks),
      ),
    );

    // 覆盖字数应接近全文（章节标题与空白会有少量差异）。
    expect(prepared.coveredChars, greaterThan(summary.chars * .95));
  });

  test('按卷拆分时每一卷都能分到段落', () {
    final text = _book(volumes: 5, chaptersPerVolume: 4, chapterChars: 2000);
    final prepared = planner.prepare(
      text,
      const DeconstructOptions(
        mode: DeconstructSplitMode.byVolume,
        chunks: 15,
      ),
    );

    final volumes = prepared.chunks.map((c) => c.volume).toSet();
    expect(prepared.summary.volumes, 5);
    expect(volumes.length, 5, reason: '每卷至少应有一段：$volumes');
    expect(prepared.volumeList, contains('第3卷'));
    // 结果仍按全文顺序排列。
    for (var i = 1; i < prepared.chunks.length; i++) {
      expect(prepared.chunks[i].order, greaterThan(prepared.chunks[i - 1].order));
    }
  });

  test('没有分卷标题时退化为按段抽取，不报错', () {
    final text = [
      '第一章 开头',
      '正文。' * 800,
      '第二章 中段',
      '正文。' * 800,
    ].join('\n\n');

    final byVolume = planner.prepare(
      text,
      const DeconstructOptions(
        mode: DeconstructSplitMode.byVolume,
        chunks: 8,
      ),
    );
    expect(byVolume.summary.volumes, 1);
    expect(byVolume.chunks, isNotEmpty);
  });

  test('无章节标题的长文按空行聚合并可继续切块', () {
    final text = List.generate(40, (i) => '第 $i 段：' + ('内容。' * 120)).join('\n\n');
    final summary = planner.summarize(text);
    expect(summary.blocks, greaterThan(1));

    final prepared = planner.prepare(text, const DeconstructOptions());
    expect(prepared.chunks, isNotEmpty);
    for (final chunk in prepared.chunks) {
      expect(chunk.text.length, lessThanOrEqualTo(DeconstructPlanner.blockSize));
    }
  });

  test('文本过短时仍能给出至少一段', () {
    final prepared = planner.prepare('很短的一段正文。' * 20, const DeconstructOptions());
    expect(prepared.chunks.length, 1);
  });
}
