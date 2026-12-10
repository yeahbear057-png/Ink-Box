/// 导入文本的解析结果。
class ExtractedText {
  /// 正文（已做基础清洗）。
  final String text;

  /// 来源文件名，作为拆解结果的默认书名。
  final String sourceName;

  /// 来源格式：TXT / MD / DOCX / EPUB / HTML。
  final String format;

  /// 实际使用的编码；应用内会把 GBK/GB18030 自动转成 Unicode。
  final String encoding;

  /// 非致命提示，例如编码可疑。
  final String? warning;

  /// 致命错误，非空时 [text] 为空。
  final String? error;

  const ExtractedText({
    required this.text,
    required this.sourceName,
    this.format = 'TXT',
    this.encoding = 'UTF-8',
    this.warning,
    this.error,
  });

  /// 是否做过编码转换，界面用来提示。
  bool get transcoded => encoding != 'UTF-8';

  bool get ok => (error ?? '').isEmpty && text.trim().isNotEmpty;

  int get charCount => text.replaceAll(RegExp(r'\s'), '').length;
}
