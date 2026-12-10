import 'package:flutter/services.dart';

import '../../domain/deconstruct/deconstruction_toc.dart';

/// 首行缩进：在每段开头补两个全角空格。
///
/// Flutter 的文本排版没有 `textIndent`，所以按中文写作软件的做法直接落到字符上；
/// 这一步是幂等的，重复执行不会叠加空格。
String applyFirstLineIndent(String text) {
  if (text.isEmpty) return text;
  final lines = text.split('\n');
  final out = <String>[];
  for (final line in lines) {
    if (line.trim().isEmpty) {
      out.add(line);
      continue;
    }
    final first = line.codeUnitAt(0);
    // 已经有全角空格 / 半角空格 / Tab / 其他空白开头就不动。
    if (first == 0x3000 || first == 0x20 || first == 0x09) {
      out.add(line);
      continue;
    }
    // 章节标题（第X章 / 序章 / 正文 第八章）不缩进，只缩进正文段落。
    if (line.length <= 60 && TocDetector.chapterPattern.hasMatch(line)) {
      out.add(line);
      continue;
    }
    out.add('\u3000\u3000$line');
  }
  return out.join('\n');
}

/// 回车换行后自动补两个全角空格，光标停在新段开头。
class FirstLineIndentFormatter extends TextInputFormatter {
  const FirstLineIndentFormatter();

  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final selection = newValue.selection;
    if (!selection.isCollapsed) return newValue;
    final offset = selection.baseOffset;
    final text = newValue.text;
    if (offset <= 0 || offset > text.length) return newValue;
    if (text.codeUnitAt(offset - 1) != 0x0A) return newValue;

    if (offset < text.length) {
      final next = text.codeUnitAt(offset);
      if (next == 0x3000 || next == 0x20 || next == 0x0A || next == 0x09) {
        return newValue;
      }
    }

    final inserted =
        text.substring(0, offset) + '\u3000\u3000' + text.substring(offset);
    return TextEditingValue(
      text: inserted,
      selection: TextSelection.collapsed(offset: offset + 2),
    );
  }
}
