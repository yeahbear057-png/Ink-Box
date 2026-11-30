import 'dart:convert';

import 'package:http/http.dart' as http;

import '../core/constants.dart';

class UpdateInfo {
  final String version;
  final String notes;
  final String? downloadUrl;
  final bool hasUpdate;

  const UpdateInfo({
    required this.version,
    required this.notes,
    this.downloadUrl,
    this.hasUpdate = false,
  });
}

/// 版本更新检查：未配置检查端点时展示本地更新记录。
class UpdateService {
  static const String currentVersion = AppConstants.appVersion;
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  Future<UpdateInfo> check({String? endpoint}) async {
    if (endpoint == null || endpoint.trim().isEmpty) {
      return UpdateInfo(
        version: currentVersion,
        notes: AppConstants.versionLog.join('\n'),
        hasUpdate: false,
      );
    }
    try {
      final response = await _client
          .get(Uri.parse('${endpoint.trim().replaceAll(RegExp(r'/+$'), '')}/version'))
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return _local();
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final remoteVersion = data['version'] as String? ?? currentVersion;
      return UpdateInfo(
        version: remoteVersion,
        notes: data['notes'] as String? ?? AppConstants.versionLog.join('\n'),
        downloadUrl: data['downloadUrl'] as String?,
        hasUpdate: _isNewer(remoteVersion, currentVersion),
      );
    } catch (_) {
      return _local();
    }
  }

  UpdateInfo _local() => UpdateInfo(
        version: currentVersion,
        notes: AppConstants.versionLog.join('\n'),
        hasUpdate: false,
      );

  bool _isNewer(String a, String b) {
    final pa = a.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    final pb = b.split('.').map((e) => int.tryParse(e) ?? 0).toList();
    for (var i = 0; i < pa.length; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va > vb) return true;
      if (va < vb) return false;
    }
    return false;
  }
}
