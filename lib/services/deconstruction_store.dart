import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../domain/deconstruct/deconstruction_models.dart';

/// 拆书档案：以 JSON 文件归档在应用文档目录，不引入数据库迁移。
class DeconstructionStore {
  Future<Directory> _dir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'deconstructions'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<void> save(DeconstructionResult result) async {
    final dir = await _dir();
    final file = File(p.join(dir.path, '${result.id}.json'));
    await file.writeAsString(jsonEncode(result.toMap()));
  }

  Future<List<DeconstructionResult>> list({int limit = 40}) async {
    final dir = await _dir();
    final files = await dir
        .list()
        .where((e) => e is File && e.path.endsWith('.json'))
        .cast<File>()
        .toList();
    final results = <DeconstructionResult>[];
    for (final f in files) {
      try {
        final map = jsonDecode(await f.readAsString()) as Map<String, dynamic>;
        results.add(DeconstructionResult.fromMap(map));
      } catch (_) {
        // 单个档案损坏不影响整体列表。
      }
    }
    results.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return results.take(limit).toList(growable: false);
  }

  Future<void> delete(String id) async {
    final dir = await _dir();
    final file = File(p.join(dir.path, '$id.json'));
    if (await file.exists()) await file.delete();
  }
}
