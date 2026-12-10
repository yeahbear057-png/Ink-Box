import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../data/app_repository.dart';
import '../domain/deconstruct/deconstruction_models.dart';

/// 拆书档案：按账号分目录归档在应用文档目录，互不可见。
///
/// 升级前的档案在根目录，仅由第一个打开拆书的账号继承。
class DeconstructionStore {
  static String _safeId(String userId) =>
      userId.replaceAll(RegExp(r'[^0-9A-Za-z_-]'), '_');

  Future<Directory> _dir(String userId) async {
    final base = await getApplicationDocumentsDirectory();
    final root = Directory(p.join(base.path, 'deconstructions'));
    if (!await root.exists()) await root.create(recursive: true);

    final userDir = Directory(p.join(root.path, _safeId(userId)));
    final existed = await userDir.exists();
    if (!existed) {
      // 建目录前先看根目录有没有旧档案，以及是否已经有别的账号目录。
      final entries = await root.list().toList();
      final legacyFiles = entries
          .whereType<File>()
          .where((f) => f.path.endsWith('.json'))
          .toList();
      final hasUserDirs = entries.whereType<Directory>().isNotEmpty;
      await userDir.create(recursive: true);
      if (legacyFiles.isNotEmpty && !hasUserDirs) {
        for (final file in legacyFiles) {
          final name = p.basename(file.path);
          try {
            await file.rename(p.join(userDir.path, name));
          } catch (_) {
            // 移动失败就留在根目录，不影响本次阅读。
          }
        }
      }
    }
    return userDir;
  }

  Future<void> save(DeconstructionResult result,
      {required String userId, bool enqueue = true}) async {
    final dir = await _dir(userId);
    final file = File(p.join(dir.path, '${result.id}.json'));
    await file.writeAsString(jsonEncode(result.toMap()));
    if (!enqueue) return;
    try {
      await AppRepository().enqueueEntity(
        'deconstructions',
        {'userId': userId, ...result.toMap()},
      );
    } catch (_) {
      // 入队失败不影响本地归档。
    }
  }

  Future<List<DeconstructionResult>> list(
      {required String userId, int limit = 40}) async {
    final dir = await _dir(userId);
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

  Future<void> delete(String id,
      {required String userId, bool enqueue = true}) async {
    final dir = await _dir(userId);
    final file = File(p.join(dir.path, '$id.json'));
    if (await file.exists()) await file.delete();
    if (!enqueue) return;
    try {
      await AppRepository().enqueueEntity(
        'deconstructions',
        {'id': id, 'userId': userId, 'deleted': true},
        operation: 'delete',
      );
    } catch (_) {}
  }
}
