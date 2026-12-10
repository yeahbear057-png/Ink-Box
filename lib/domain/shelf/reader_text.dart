/// 阅读器里的文本切分：把一章按段落边界切成适合渲染的小块。
///
/// 直接把几十万字的正文交给一个 Text，布局会一次性测量全部字形，
/// Windows 上表现为「未响应」。这里只负责切分，界面用 ListView.builder
/// 按需构建，滚动到哪渲染到哪。
library;

const int kReaderSegmentChars = 1200;

List<String> splitForReading(
  String text, {
  int maxChars = kReaderSegmentChars,
}) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return const [];
  final out = <String>[];
  var rest = trimmed;

  while (rest.length > maxChars) {
    var cut = rest.lastIndexOf('\n', maxChars);
    if (cut < maxChars ~/ 2) cut = maxChars;
    out.add(rest.substring(0, cut).trimRight());
    rest = rest.substring(cut).trimLeft();
  }
  if (rest.isNotEmpty) out.add(rest);
  return out.isEmpty ? const [] : out;
}

/// 书签与阅读进度共用的时间格式。
String formatBookmarkTime(int millis) {
  if (millis <= 0) return '';
  final time = DateTime.fromMillisecondsSinceEpoch(millis);
  final mm = time.month.toString().padLeft(2, '0');
  final dd = time.day.toString().padLeft(2, '0');
  final hh = time.hour.toString().padLeft(2, '0');
  final mi = time.minute.toString().padLeft(2, '0');
  return '${time.year}-$mm-$dd $hh:$mi';
}
