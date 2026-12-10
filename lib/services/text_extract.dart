import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:path/path.dart' as p;

import '../core/gb18030.dart';
import '../data/models/deconstruction_source.dart';

/// 纯文本提取：支持 txt / md / docx / epub / html。
///
/// PDF 需要 OCR 或专门解析库，这里明确不支持并给出可执行建议。
class TextExtractor {
  const TextExtractor._();

  static const List<String> supportedExtensions = [
    'txt',
    'md',
    'markdown',
    'docx',
    'epub',
    'html',
    'htm'
  ];

  static Future<ExtractedText> fromPath(String path, {String? name}) async {
    final file = File(path);
    final bytes = await file.readAsBytes();
    final fileName = name ?? p.basename(path);
    // 大文件（含 GBK 转码）放到 isolate，避免导入时界面停住。
    if (bytes.length >= 2 * 1024 * 1024) {
      try {
        return await compute(_extractInIsolate, (bytes, fileName));
      } catch (_) {
        // isolate 不可用时退回同步处理。
      }
    }
    return fromBytes(bytes, fileName);
  }

  static ExtractedText fromBytes(Uint8List bytes, String fileName) {
    final ext = p.extension(fileName).replaceFirst('.', '').toLowerCase();
    switch (ext) {
      case 'docx':
        return _fromDocx(bytes, fileName);
      case 'epub':
        return _fromEpub(bytes, fileName);
      case 'html':
      case 'htm':
        final decoded = _decode(bytes);
        final text = _stripHtml(decoded.text);
        return ExtractedText(
          text: text,
          sourceName: fileName,
          format: 'HTML',
          encoding: decoded.encoding,
          warning: decoded.warning,
        );
      case 'pdf':
        return ExtractedText(
          text: '',
          sourceName: fileName,
          format: 'PDF',
          error: '暂不支持直接解析 PDF。请用阅读器另存为 txt，或复制正文粘贴到「粘贴文本」。',
        );
      default:
        final decoded = _decode(bytes);
        return ExtractedText(
          text: decoded.text,
          sourceName: fileName,
          format: ext.isEmpty ? 'TXT' : ext.toUpperCase(),
          encoding: decoded.encoding,
          warning: decoded.warning,
        );
    }
  }

  static ExtractedText _fromDocx(Uint8List bytes, String fileName) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      ArchiveFile? entry;
      for (final f in archive.files) {
        if (f.name == 'word/document.xml') {
          entry = f;
          break;
        }
      }
      if (entry == null) {
        return ExtractedText(
          text: '',
          sourceName: fileName,
          format: 'DOCX',
          error: '这个 docx 里没有找到正文（可能已损坏或被加密）。',
        );
      }
      final xml = utf8.decode(entry.content as List<int>, allowMalformed: true);
      final text = _stripDocxXml(xml);
      return ExtractedText(text: text, sourceName: fileName, format: 'DOCX');
    } catch (e) {
      return ExtractedText(
        text: '',
        sourceName: fileName,
        format: 'DOCX',
        error: '解析 docx 失败：$e',
      );
    }
  }

  static ExtractedText _fromEpub(Uint8List bytes, String fileName) {
    try {
      final archive = ZipDecoder().decodeBytes(bytes);
      final buffer = StringBuffer();
      final chapters = archive.files.where((f) {
        final n = f.name.toLowerCase();
        if (!(n.endsWith('.xhtml') ||
            n.endsWith('.html') ||
            n.endsWith('.htm'))) return false;
        return !n.contains('nav') && !n.contains('toc') && !n.contains('cover');
      }).toList()
        ..sort((a, b) => a.name.compareTo(b.name));

      for (final f in chapters) {
        final html = utf8.decode(f.content as List<int>, allowMalformed: true);
        final text = _stripHtml(html);
        if (text.isEmpty) continue;
        buffer
          ..writeln()
          ..writeln(text);
      }
      final text = buffer.toString().trim();
      if (text.isEmpty) {
        return ExtractedText(
          text: '',
          sourceName: fileName,
          format: 'EPUB',
          error: '这个 epub 没有可提取的正文（可能是纯图片版）。',
        );
      }
      return ExtractedText(text: text, sourceName: fileName, format: 'EPUB');
    } catch (e) {
      return ExtractedText(
        text: '',
        sourceName: fileName,
        format: 'EPUB',
        error: '解析 epub 失败：$e',
      );
    }
  }

  /// docx 正文：段落标签换成换行，去掉全部标记。
  static String _stripDocxXml(String xml) {
    var text = xml;
    text = text.replaceAll(RegExp(r'<w:tab[^>]*/>'), '\t');
    text = text.replaceAll(RegExp(r'<w:br[^>]*/>'), '\n');
    text = text.replaceAll(RegExp(r'</w:p>'), '\n');
    text = text.replaceAll(RegExp(r'<[^>]+>'), '');
    text = _unescape(text);
    return _tidy(text);
  }

  static String _stripHtml(String html) {
    var text = html;
    text = text.replaceAll(
      RegExp(r'<(script|style)[\s\S]*?</\1>', caseSensitive: false),
      '',
    );
    text = text.replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n');
    text = text.replaceAll(
      RegExp(r'</(p|div|h[1-6]|li|tr|section|article)>', caseSensitive: false),
      '\n',
    );
    text = text.replaceAll(RegExp(r'<[^>]+>'), '');
    text = _unescape(text);
    return _tidy(text);
  }

  static String _unescape(String text) => text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&amp;', '&');

  static String _tidy(String text) {
    var t = text.replaceAll('\r\n', '\n').replaceAll('\r', '\n');
    t = t.replaceAll(RegExp(r'[ \t\u3000]+\n'), '\n');
    t = t.replaceAll(RegExp(r'\n[ \t\u3000]+'), '\n');
    t = t.replaceAll(RegExp(r'\n{3,}'), '\n\n');
    return t.trim();
  }

  /// 编码识别：BOM → UTF-16 零字节特征 → 严格 UTF-8 → GB18030 → 容错 UTF-8。
  ///
  /// 网文 txt 大量是 GBK/GB18030：以前只能提示用户另存为 UTF-8，
  /// 现在直接用内置码表转码，Windows / Android 行为一致。
  static ({String text, String? warning, String encoding}) _decode(
    Uint8List bytes,
  ) {
    if (bytes.length >= 3 &&
        bytes[0] == 0xEF &&
        bytes[1] == 0xBB &&
        bytes[2] == 0xBF) {
      return (
        text: utf8.decode(bytes.sublist(3), allowMalformed: true),
        warning: null,
        encoding: 'UTF-8',
      );
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return (
        text: _utf16(bytes.sublist(2), little: true),
        warning: null,
        encoding: 'UTF-16LE',
      );
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return (
        text: _utf16(bytes.sublist(2), little: false),
        warning: null,
        encoding: 'UTF-16BE',
      );
    }

    // 无 BOM 的 UTF-16LE：中文文本会出现大量 0x00 间隔。
    if (bytes.length > 8) {
      var zeros = 0;
      final step = bytes.length > 4000 ? bytes.length ~/ 2000 : 1;
      for (var i = 1; i < bytes.length; i += step) {
        if (bytes[i] == 0) zeros++;
      }
      final sampled = (bytes.length / step).ceil();
      if (zeros / sampled > 0.3) {
        return (
          text: _utf16(bytes, little: true),
          warning: null,
          encoding: 'UTF-16LE',
        );
      }
    }

    // 严格 UTF-8：能整体解开就是 UTF-8。
    try {
      return (text: utf8.decode(bytes), warning: null, encoding: 'UTF-8');
    } on FormatException {
      // 继续尝试其他编码。
    }

    final lenient = utf8.decode(bytes, allowMalformed: true);
    final utf8Bad = '\uFFFD'.allMatches(lenient).length;
    final utf8Ratio = lenient.isEmpty ? 1.0 : utf8Bad / lenient.length;

    // 只有少量坏字节：仍是 UTF-8，只是局部损坏。
    if (utf8Ratio <= 0.005) {
      return (
        text: lenient,
        warning: utf8Bad == 0 ? null : '文件里有少量字节不是合法 UTF-8，已用 □ 代替。',
        encoding: 'UTF-8',
      );
    }

    final gb = Gb18030Decoder.decode(bytes);
    final gbRatio = gb.text.isEmpty ? 1.0 : gb.invalid / gb.text.length;
    if (gbRatio < utf8Ratio) {
      return (
        text: gb.text,
        warning: gb.invalid == 0
            ? null
            : '已按 GB18030 转码，其中 ${gb.invalid} 个扩展字符暂不支持，显示为 □。',
        encoding: 'GB18030',
      );
    }

    return (
      text: lenient,
      warning: '识别不出文件编码，部分文字可能显示为乱码。'
          '可以另存为 UTF-8 后重新导入。',
      encoding: 'UTF-8',
    );
  }

  static String _utf16(List<int> bytes, {required bool little}) {
    final buffer = StringBuffer();
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final unit = little
          ? (bytes[i] | (bytes[i + 1] << 8))
          : ((bytes[i] << 8) | bytes[i + 1]);
      buffer.writeCharCode(unit);
    }
    return buffer.toString();
  }
}

/// isolate 入口：只做纯计算，避免大文件解码卡住界面。
ExtractedText _extractInIsolate((Uint8List, String) input) {
  return TextExtractor.fromBytes(input.$1, input.$2);
}
