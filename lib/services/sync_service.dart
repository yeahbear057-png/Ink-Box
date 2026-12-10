import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/app_repository.dart';
import '../data/models/sync_queue_item.dart';

class SyncReport {
  final int pushed;
  final int pulled;
  final String? error;

  const SyncReport({this.pushed = 0, this.pulled = 0, this.error});

  bool get ok => error == null;

  @override
  String toString() => error ?? '已推送 $pushed 条，已拉取 $pulled 条';
}

/// 云同步抽象层：本地优先，未配置端点时不执行任何网络操作。
abstract class SyncService {
  Future<SyncReport> run({required String endpoint, required String userId});
}

/// 通用 REST 同步实现，可对接腾讯云函数 / 自建服务。
/// 协议：POST {endpoint}/push、GET {endpoint}/pull?userId=xxx
class RestSyncService implements SyncService {
  final AppRepository _repo;
  final http.Client _client;

  RestSyncService(this._repo, {http.Client? client})
      : _client = client ?? http.Client();

  @override
  Future<SyncReport> run(
      {required String endpoint, required String userId}) async {
    final base = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return const SyncReport(error: '未配置同步端点');

    final pending = await _repo.getPendingSync();
    var pushed = 0;
    if (pending.isNotEmpty) {
      try {
        final response = await _client
            .post(
              Uri.parse('$base/push'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'userId': userId,
                'items': pending.map((e) => _itemToJson(e)).toList(),
              }),
            )
            .timeout(const Duration(seconds: 30));
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return SyncReport(error: '推送失败：HTTP ${response.statusCode}');
        }
        for (final item in pending) {
          await _repo.markSynced(item.id);
          pushed++;
        }
      } catch (e) {
        return SyncReport(error: '推送失败：$e');
      }
    }

    var pulled = 0;
    try {
      final response = await _client
          .get(Uri.parse('$base/pull?userId=${Uri.encodeComponent(userId)}'))
          .timeout(const Duration(seconds: 30));
      if (response.statusCode == 200) {
        final data = jsonDecode(response.body) as Map<String, dynamic>;
        final items = data['items'] as List? ?? [];
        for (final raw in items) {
          if (raw is Map<String, dynamic>) {
            await _repo.applyRemoteItem(raw);
            pulled++;
          }
        }
      } else {
        return SyncReport(
            pushed: pushed, error: '拉取失败：HTTP ${response.statusCode}');
      }
    } catch (e) {
      return SyncReport(pushed: pushed, error: '拉取失败：$e');
    }

    return SyncReport(pushed: pushed, pulled: pulled);
  }

  Map<String, dynamic> _itemToJson(SyncQueueItem item) => {
        'id': item.id,
        'entity': item.entity,
        'entityId': item.entityId,
        'operation': item.operation,
        'payload': item.payload,
        'timestamp': item.timestamp,
      };
}
