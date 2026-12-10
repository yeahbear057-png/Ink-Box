import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants.dart';
import '../../data/models/book.dart';
import '../../data/models/outline_node.dart';

/// 大纲导出：Xmind（xmind-zen 格式）、Markdown、OPML。
class OutlineExporter {
  static Map<String, dynamic> _topic(
    String id,
    String title,
    List<OutlineNode> nodes,
    String? parentId,
  ) {
    final children = nodes.where((n) => n.parentId == parentId).toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    final topic = <String, dynamic>{
      'id': id,
      'class': 'topic',
      'title': title.isEmpty ? '未命名' : title,
      'structureClass': 'org.xmind.ui.map.unbalanced',
    };
    if (children.isNotEmpty) {
      topic['children'] = {
        'attached':
            children.map((c) => _topic(c.id, c.title, nodes, c.id)).toList(),
      };
    }
    return topic;
  }

  static Future<String> exportXmind(Book book, List<OutlineNode> nodes) async {
    final sheet = <String, dynamic>{
      'id': 'sheet_${book.id}',
      'class': 'sheet',
      'title': book.title,
      'rootTopic': _topic('root_${book.id}', book.title, nodes, null),
    };
    final content = JsonEncoder.withIndent('  ').convert([sheet]);
    final metadata = JsonEncoder.withIndent('  ').convert({
      'creator': {
        'name': AppConstants.appName,
        'version': AppConstants.appVersion
      },
    });
    final archive = Archive()
      ..addFile(ArchiveFile(
          'content.json', utf8.encode(content).length, utf8.encode(content)))
      ..addFile(ArchiveFile('metadata.json', utf8.encode(metadata).length,
          utf8.encode(metadata)));
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) throw Exception('Xmind 压缩失败');
    return _save('${book.title}.xmind', Uint8List.fromList(bytes), 'xmind');
  }

  static String buildMarkdown(Book book, List<OutlineNode> nodes) {
    final buffer = StringBuffer('# ${book.title} · 大纲\n\n');
    for (final level in OutlineLevel.values) {
      buffer.writeln('## ${level.label}');
      final list = nodes.where((n) => n.level == level).toList()
        ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
      for (final n in list) {
        buffer.writeln(
            '- **${n.title}**${n.content.isEmpty ? '' : '：${n.content}'}');
      }
      buffer.writeln();
    }
    return buffer.toString();
  }

  static Future<String> exportMarkdown(
      Book book, List<OutlineNode> nodes) async {
    return _save('${book.title}_大纲.md',
        Uint8List.fromList(utf8.encode(buildMarkdown(book, nodes))), 'md');
  }

  static String buildOpml(Book book, List<OutlineNode> nodes) {
    final buffer = StringBuffer(
      '<?xml version="1.0" encoding="UTF-8"?>\n'
      '<opml version="2.0"><head><title>${book.title}</title></head><body>\n',
    );
    final roots = nodes.where((n) => n.parentId == null).toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    for (final n in roots) {
      buffer.writeln(_opmlNode(n, nodes, 1));
    }
    buffer.writeln('</body></opml>');
    return buffer.toString();
  }

  static String _opmlNode(OutlineNode node, List<OutlineNode> all, int depth) {
    final children = all.where((n) => n.parentId == node.id).toList()
      ..sort((a, b) => a.orderIndex.compareTo(b.orderIndex));
    final text =
        node.content.isEmpty ? node.title : '${node.title}：${node.content}';
    if (children.isEmpty) {
      return '${'  ' * depth}<outline text="$text"/>';
    }
    final inner = children.map((c) => _opmlNode(c, all, depth + 1)).join('\n');
    return '${'  ' * depth}<outline text="$text">\n$inner\n${'  ' * depth}</outline>';
  }

  static Future<String> exportOpml(Book book, List<OutlineNode> nodes) async {
    return _save('${book.title}_大纲.opml',
        Uint8List.fromList(utf8.encode(buildOpml(book, nodes))), 'opml');
  }

  static Future<String> _save(
      String fileName, Uint8List bytes, String ext) async {
    Uri? uri;
    try {
      // file_picker 12+ 使用静态方法 FilePicker.saveFile，返回 Uri?
      uri = await FilePicker.saveFile(
        dialogTitle: '导出大纲',
        fileName: fileName,
        bytes: bytes,
      );
    } catch (_) {
      uri = null;
    }
    if (uri != null) {
      final file = File.fromUri(uri);
      if (!await file.exists()) await file.writeAsBytes(bytes);
      return file.path;
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes);
    return file.path;
  }
}
