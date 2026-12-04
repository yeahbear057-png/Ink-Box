/// 拆书时的文本拆分方式。
enum DeconstructSplitMode {
  /// 自动：按章节均匀抽样，默认最多 12 段，够用又不至于太贵。
  auto,

  /// 自定义段数：把全文连续切块后均匀取 N 段，N 足够大即可覆盖全文。
  byCount,

  /// 按卷：识别「第X卷 / 第X部 / 上卷」等卷标题，每卷按字数分配段数，保证每卷都有分析。
  byVolume,
}

extension DeconstructSplitModeX on DeconstructSplitMode {
  String get label => switch (this) {
        DeconstructSplitMode.auto => '自动',
        DeconstructSplitMode.byCount => '自定义段数',
        DeconstructSplitMode.byVolume => '按卷拆分',
      };

  String get hint => switch (this) {
        DeconstructSplitMode.auto => '按章节均匀抽样，最多 12 段',
        DeconstructSplitMode.byCount => '全文连续切块后按段数均匀取，段数够大即全覆盖',
        DeconstructSplitMode.byVolume => '先分卷，再按各卷字数分配段数',
      };
}

/// 一次拆解的拆分参数。
class DeconstructOptions {
  final DeconstructSplitMode mode;

  /// 目标段数（仅 [DeconstructSplitMode.byCount] 与 [DeconstructSplitMode.byVolume] 使用）。
  final int chunks;

  const DeconstructOptions({
    this.mode = DeconstructSplitMode.auto,
    this.chunks = 12,
  });

  /// 分段调用上限：再高就不是「拆书」而是「跑账单」了。
  static const int maxChunks = 30;
  static const int minChunks = 2;

  /// 可选的段数档位。
  static const List<int> presets = [6, 8, 12, 16, 20, 24, 30];

  DeconstructOptions copyWith({DeconstructSplitMode? mode, int? chunks}) =>
      DeconstructOptions(
        mode: mode ?? this.mode,
        chunks: chunks ?? this.chunks,
      );

  @override
  bool operator ==(Object other) =>
      other is DeconstructOptions && other.mode == mode && other.chunks == chunks;

  @override
  int get hashCode => Object.hash(mode, chunks);

  @override
  String toString() => '${mode.name}/$chunks';
}
