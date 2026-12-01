import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:path/path.dart' as p;

import '../data/models/deconstruction_source.dart';

/// 纯文本提取：支持 txt / md / docx / epub / html。
///
/// PDF 需要 OCR 或专门解析库，这里明确不支持并给出可执行建议。
class TextExtractor {
  const TextExtractor._();

  static const List<String> supportedExtensions = ['txt', 'md', 'markdown', 'docx', 'epub', 'html', 'htm'];

  static Future<ExtractedText> fromPath(String path, {String? name}) async {
    final file = File(path);
    final bytes = await file.readAsBytes();
    final fileName = name ?? p.basename(path);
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
        final text = _stripHtml(_decode(bytes).text);
        return ExtractedText(text: text, sourceName: fileName, format: 'HTML');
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
        if (!(n.endsWith('.xhtml') || n.endsWith('.html') || n.endsWith('.htm'))) return false;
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

  /// 编码识别：优先 BOM，其次 UTF-8；UTF-16 无 BOM 时按零字节分布猜测。
  static ({String text, String? warning}) _decode(Uint8List bytes) {
    if (bytes.length >= 3 && bytes[0] == 0xEF && bytes[1] == 0xBB && bytes[2] == 0xBF) {
      return (text: utf8.decode(bytes.sublist(3), allowMalformed: true), warning: null);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFF && bytes[1] == 0xFE) {
      return (text: _utf16(bytes.sublist(2), little: true), warning: null);
    }
    if (bytes.length >= 2 && bytes[0] == 0xFE && bytes[1] == 0xFF) {
      return (text: _utf16(bytes.sublist(2), little: false), warning: null);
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
        return (text: _utf16(bytes, little: true), warning: null);
      }
    }

    final text = utf8.decode(bytes, allowMalformed: true);
    final bad = '\uFFFD'.allMatches(text).length;
    final ratio = text.isEmpty ? 0.0 : bad / text.length;
    if (ratio > 0.005) {
      return (
        text: text,
        warning: '疑似 GBK/GB18030 编码，部分文字可能显示为乱码。请用记事本另存为 UTF-8 后重新导入。',
      );
    }
    return (text: text, warning: null);
  }

  static String _utf16(List<int> bytes, {required bool little}) {
    final buffer = StringBuffer();
    for (var i = 0; i + 1 < bytes.length; i += 2) {
      final unit = little ? (bytes[i] | (bytes[i + 1] << 8)) : ((bytes[i] << 8) | bytes[i + 1]);
      buffer.writeCharCode(unit);
    }
    return buffer.toString();
  }
}
