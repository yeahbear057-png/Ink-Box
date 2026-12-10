import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';

import '../../core/constants.dart';
import '../../domain/deconstruct/deconstruction_models.dart';

/// 拆书结果导出：Xmind（xmind-zen）、Markdown、OPML、JSON。
class DeconstructionExporter {
  const DeconstructionExporter._();

  // ------------------------------------------------------------- 大纲树
  static _Node _root(DeconstructionResult r) {
    return _Node(r.title.isEmpty ? '未命名拆解' : r.title, [
      _Node('作品概览', [
        _leaf('题材', r.genre),
        _leaf('一句话故事', r.oneLiner),
        _leaf('基调', r.tone),
        _leaf('叙事视角', r.pov),
        _leaf('目标读者', r.audience),
        _leaf('文风', r.style),
        if (r.sellingPoints.isNotEmpty)
          _Node('核心卖点', r.sellingPoints.map((e) => _Node(e)).toList()),
        if (r.themes.isNotEmpty)
          _Node('主题母题', r.themes.map((e) => _Node(e)).toList()),
      ]),
      _Node(
          '人物图谱',
          r.characters.map((c) {
            return _Node(
              c.role.isEmpty ? c.name : '${c.name}（${c.role}）',
              [
                _leaf('身份', c.identity),
                _leaf('性格', c.personality),
                _leaf('背景', c.background),
                _leaf('经历与弧线', c.arc),
                _leaf('动机与恐惧', c.motivation),
                _leaf('首次出场', c.firstAppear),
                _leaf('结局', c.ending),
                if (c.relations.isNotEmpty)
                  _Node('人物关系', c.relations.map((e) => _Node(e)).toList()),
              ],
            );
          }).toList()),
      _Node(
          '故事主线',
          r.mainPlot.map((t) {
            final label = t.kind.isEmpty ? t.title : '${t.kind} · ${t.title}';
            return _Node(label, [if (t.summary.isNotEmpty) _Node(t.summary)]);
          }).toList()),
      _Node(
          '暗线',
          r.subThreads.map((t) {
            final label = t.kind.isEmpty ? t.title : '${t.kind}：${t.title}';
            return _Node(label, [if (t.summary.isNotEmpty) _Node(t.summary)]);
          }).toList()),
      _Node(
          '时间线',
          r.timeline.map((e) {
            final order =
                e.order > 0 ? e.order.toString().padLeft(2, '0') : '·';
            final when = e.when.isEmpty ? '' : '（${e.when}）';
            return _Node('$order $when ${e.event}', [
              if (e.cause.isNotEmpty) _Node('起因：${e.cause}'),
              if (e.effect.isNotEmpty) _Node('影响：${e.effect}'),
            ]);
          }).toList()),
      _Node('世界观设定', _groupSettings(r.settings)),
      _Node(
          '分卷大纲',
          r.arcs.map((a) {
            return _Node(a.title, [
              if (a.summary.isNotEmpty) _Node(a.summary),
              ...a.beats.map((b) => _Node(b.title, [
                    if (b.summary.isNotEmpty) _Node(b.summary),
                  ])),
            ]);
          }).toList()),
      _Node('伏笔与钩子', [
        ...r.foreshadows.map((f) => _Node(
              f.setup,
              [
                if (f.payoff.isNotEmpty) _Node('回收：${f.payoff}'),
                if (f.status.isNotEmpty) _Node('状态：${f.status}'),
              ],
            )),
        if (r.hooks.isNotEmpty)
          _Node('爽点与钩子', r.hooks.map((e) => _Node(e)).toList()),
      ]),
      _Node('风险与建议', r.risks.map((e) => _Node(e)).toList()),
    ]);
  }

  static List<_Node> _groupSettings(List<DcSetting> settings) {
    final groups = <String, List<DcSetting>>{};
    for (final s in settings) {
      final key = s.category.isEmpty ? '其他设定' : s.category;
      groups.putIfAbsent(key, () => []).add(s);
    }
    return groups.entries
        .map((e) => _Node(
            e.key,
            e.value
                .map((s) => _Node(s.name, [
                      if (s.detail.isNotEmpty) _Node(s.detail),
                    ]))
                .toList()))
        .toList();
  }

  static _Node _leaf(String title, String value) =>
      _Node('$title：${value.isEmpty ? '原文未明确' : value}');

  // ------------------------------------------------------------- Xmind
  static Future<String> exportXmind(DeconstructionResult r) async {
    var counter = 0;
    Map<String, dynamic> topic(_Node node) {
      final id = 'topic_${counter++}';
      final map = <String, dynamic>{
        'id': id,
        'class': 'topic',
        'title': _ellipsis(node.title),
        'structureClass': 'org.xmind.ui.map.unbalanced',
      };
      if (node.children.isNotEmpty) {
        map['children'] = {
          'attached': node.children.map(topic).toList(),
        };
      }
      return map;
    }

    final sheet = <String, dynamic>{
      'id': 'sheet_${r.id}',
      'class': 'sheet',
      'title': r.title.isEmpty ? '拆书结果' : r.title,
      'rootTopic': topic(_root(r)),
    };
    final content = const JsonEncoder.withIndent('  ').convert([sheet]);
    final metadata = const JsonEncoder.withIndent('  ').convert({
      'creator': {
        'name': AppConstants.appName,
        'version': AppConstants.appVersion
      },
    });
    final archive = Archive()
      ..addFile(ArchiveFile(
          'content.json', utf8.encode(content).length, utf8.encode(content)))
      ..addFile(ArchiveFile(
        'metadata.json',
        utf8.encode(metadata).length,
        utf8.encode(metadata),
      ));
    final bytes = ZipEncoder().encode(archive);
    if (bytes == null) throw Exception('Xmind 压缩失败');
    return _save('${_fileName(r)}_拆解.xmind', Uint8List.fromList(bytes));
  }

  // ------------------------------------------------------------- Markdown
  static String buildMarkdown(DeconstructionResult r) {
    final b = StringBuffer()
      ..writeln('# 《${r.title}》拆解报告')
      ..writeln()
      ..writeln('> 来源：${r.sourceName.isEmpty ? '粘贴文本' : r.sourceName}'
          ' · 约 ${r.sourceChars} 字 · 拆解于 ${_date(r.createdAt)}')
      ..writeln();

    b
      ..writeln('## 一、作品概览')
      ..writeln('- 题材：${_or(r.genre)}')
      ..writeln('- 一句话故事：${_or(r.oneLiner)}')
      ..writeln('- 基调：${_or(r.tone)}')
      ..writeln('- 叙事视角：${_or(r.pov)}')
      ..writeln('- 目标读者：${_or(r.audience)}')
      ..writeln('- 文风：${_or(r.style)}');
    if (r.sellingPoints.isNotEmpty) {
      b.writeln('- 核心卖点：${r.sellingPoints.join('；')}');
    }
    if (r.themes.isNotEmpty) {
      b.writeln('- 主题母题：${r.themes.join('；')}');
    }
    b.writeln();

    b.writeln('## 二、人物图谱');
    for (var i = 0; i < r.characters.length; i++) {
      final c = r.characters[i];
      b
        ..writeln(
            '### ${i + 1}. ${c.name}${c.role.isEmpty ? '' : '（${c.role}）'}')
        ..writeln('- 身份：${_or(c.identity)}')
        ..writeln('- 性格：${_or(c.personality)}')
        ..writeln('- 背景：${_or(c.background)}')
        ..writeln('- 经历与弧线：${_or(c.arc)}')
        ..writeln('- 动机与恐惧：${_or(c.motivation)}');
      if (c.firstAppear.isNotEmpty) b.writeln('- 首次出场：${c.firstAppear}');
      if (c.relations.isNotEmpty) {
        b.writeln('- 人物关系：');
        for (final rel in c.relations) {
          b.writeln('  - $rel');
        }
      }
      if (c.ending.isNotEmpty) b.writeln('- 结局：${c.ending}');
      b.writeln();
    }

    b.writeln('## 三、故事主线');
    for (var i = 0; i < r.mainPlot.length; i++) {
      final t = r.mainPlot[i];
      final stage = t.kind.isEmpty ? '阶段 ${i + 1}' : t.kind;
      b.writeln('${i + 1}. **$stage · ${t.title}**：${_or(t.summary)}');
    }
    b.writeln();

    b.writeln('## 四、暗线');
    if (r.subThreads.isEmpty) {
      b.writeln('- 原文未明确');
    } else {
      for (final t in r.subThreads) {
        b.writeln(
            '- **${t.kind.isEmpty ? '暗线' : t.kind} · ${t.title}**：${_or(t.summary)}');
      }
    }
    b.writeln();

    b.writeln('## 五、时间线');
    if (r.timeline.isEmpty) {
      b.writeln('- 原文未明确');
    } else {
      b.writeln('| 序 | 时间/位置 | 事件 | 起因 | 影响 |');
      b.writeln('| --- | --- | --- | --- | --- |');
      for (var i = 0; i < r.timeline.length; i++) {
        final e = r.timeline[i];
        final order = e.order > 0 ? e.order : i + 1;
        b.writeln('| $order | ${_esc(e.when)} | ${_esc(e.event)} | '
            '${_esc(e.cause)} | ${_esc(e.effect)} |');
      }
    }
    b.writeln();

    b.writeln('## 六、世界观设定');
    final grouped = <String, List<DcSetting>>{};
    for (final s in r.settings) {
      grouped
          .putIfAbsent(s.category.isEmpty ? '其他' : s.category, () => [])
          .add(s);
    }
    if (grouped.isEmpty) {
      b.writeln('- 原文未明确');
    } else {
      grouped.forEach((category, items) {
        b
          ..writeln('### $category')
          ..writeln();
        for (final s in items) {
          b.writeln('- **${s.name}**：${_or(s.detail)}');
        }
        b.writeln();
      });
    }

    b.writeln('## 七、分卷大纲');
    if (r.arcs.isEmpty) {
      b.writeln('- 原文未明确');
    } else {
      for (final arc in r.arcs) {
        b
          ..writeln('### ${arc.title}')
          ..writeln();
        if (arc.summary.isNotEmpty) b.writeln('${arc.summary}\n');
        for (final beat in arc.beats) {
          b.writeln('- **${beat.title}**：${_or(beat.summary)}');
        }
        b.writeln();
      }
    }

    b.writeln('## 八、伏笔与钩子');
    for (final f in r.foreshadows) {
      b.writeln(
        '- 伏笔：${f.setup}${f.payoff.isEmpty ? '' : ' → 回收：${f.payoff}'}'
        '${f.status.isEmpty ? '' : '（${f.status}）'}',
      );
    }
    for (final hook in r.hooks) {
      b.writeln('- 钩子：$hook');
    }
    if (r.foreshadows.isEmpty && r.hooks.isEmpty) b.writeln('- 原文未明确');
    b.writeln();

    b.writeln('## 九、风险与建议');
    if (r.risks.isEmpty) {
      b.writeln('- 暂无');
    } else {
      for (final risk in r.risks) {
        b.writeln('- $risk');
      }
    }
    b.writeln();

    return b.toString();
  }

  static Future<String> exportMarkdown(DeconstructionResult r) async {
    return _save(
      '${_fileName(r)}_拆解.md',
      Uint8List.fromList(utf8.encode(buildMarkdown(r))),
    );
  }

  // ------------------------------------------------------------- OPML
  static String buildOpml(DeconstructionResult r) {
    final root = _root(r);
    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln(
          '<opml version="2.0"><head><title>${_xml(root.title)} 拆解</title></head><body>');
    for (final child in root.children) {
      b.writeln(_opmlNode(child, 1));
    }
    b.writeln('</body></opml>');
    return b.toString();
  }

  static String _opmlNode(_Node node, int depth) {
    final indent = '  ' * depth;
    final text = _xml(node.title);
    if (node.children.isEmpty) return '$indent<outline text="$text"/>';
    final inner = node.children.map((c) => _opmlNode(c, depth + 1)).join('\n');
    return '$indent<outline text="$text">\n$inner\n$indent</outline>';
  }

  static Future<String> exportOpml(DeconstructionResult r) async {
    return _save(
      '${_fileName(r)}_拆解.opml',
      Uint8List.fromList(utf8.encode(buildOpml(r))),
    );
  }

  // ------------------------------------------------------------- JSON
  static String buildJson(DeconstructionResult r) =>
      const JsonEncoder.withIndent('  ').convert(r.toMap());

  static Future<String> exportJson(DeconstructionResult r) async {
    return _save(
      '${_fileName(r)}_拆解.json',
      Uint8List.fromList(utf8.encode(buildJson(r))),
    );
  }

  // ------------------------------------------------------------- 工具
  static String _or(String v) => v.trim().isEmpty ? '原文未明确' : v;

  static String _esc(String v) => v.replaceAll('|', '｜').replaceAll('\n', ' ');

  static String _xml(String v) => v
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');

  static String _ellipsis(String v) {
    final one = v.replaceAll('\n', ' ');
    return one.length <= 80 ? one : '${one.substring(0, 80)}…';
  }

  static String _date(DateTime d) =>
      '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  static String _fileName(DeconstructionResult r) {
    final base = r.title.trim().isEmpty ? '拆书结果' : r.title.trim();
    return base.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  static Future<String> _save(String fileName, Uint8List bytes) async {
    Uri? uri;
    try {
      uri = await FilePicker.saveFile(
        dialogTitle: '导出拆书结果',
        fileName: fileName,
        bytes: bytes,
      );
    } catch (_) {
      uri = null;
    }
    if (uri != null) {
      try {
        final file = File.fromUri(uri);
        if (!await file.exists()) await file.writeAsBytes(bytes);
        return file.path;
      } catch (_) {
        // content:// 等非文件 URI 无法用 File 写入，回落到应用文档目录。
      }
    }
    final dir = await getApplicationDocumentsDirectory();
    final file = File('${dir.path}${Platform.pathSeparator}$fileName');
    await file.writeAsBytes(bytes);
    return file.path;
  }
}

class _Node {
  final String title;
  final List<_Node> children;
  const _Node(this.title, [this.children = const []]);
}
