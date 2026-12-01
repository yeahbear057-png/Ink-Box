import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;

import '../core/constants.dart';

class UpdateInfo {
  final String version;
  final String notes;

  /// 当前平台对应的安装包地址，可能为空。
  final String? downloadUrl;
  final bool hasUpdate;

  const UpdateInfo({
    required this.version,
    required this.notes,
    this.downloadUrl,
    this.hasUpdate = false,
  });
}

/// 版本更新检查。
///
/// 约定的检查端点为 `{endpoint}/version`（若填写的地址本身以 `/version` 结尾则直接使用），
/// 返回 JSON：
/// ```json
/// {
///   "version": "1.0.2",
///   "notes": "- 修复若干问题",
///   "downloads": {
///     "android": "https://…/Moxiap-1.0.2.apk",
///     "windows": "https://…/Moxiap-Setup-1.0.2.exe"
///   },
///   "downloadUrl": "https://…/fallback"
/// }
/// ```
/// 未配置端点或请求失败时回退到本地版本记录。
class UpdateService {
  static const String currentVersion = AppConstants.appVersion;
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  Future<UpdateInfo> check({String? endpoint}) async {
    final base = endpoint?.trim() ?? '';
    if (base.isEmpty) {
      return _local();
    }
    try {
      final normalized = base.replaceAll(RegExp(r'/+$'), '');
      final uri = Uri.parse(
        normalized.endsWith('/version') ? normalized : '$normalized/version',
      );
      final response =
          await _client.get(uri).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return _local();
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final remoteVersion =
          (data['version'] as String?)?.trim() ?? currentVersion;
      return UpdateInfo(
        version: remoteVersion,
        notes: (data['notes'] as String?) ?? AppConstants.versionLog.join('\n'),
        downloadUrl: _pickDownload(data),
        hasUpdate: _isNewer(remoteVersion, currentVersion),
      );
    } catch (_) {
      return _local();
    }
  }

  /// 优先取按平台区分的下载地址，其次取通用 downloadUrl。
  String? _pickDownload(Map<String, dynamic> data) {
    final downloads = data['downloads'];
    if (downloads is Map) {
      final platformUrl = downloads[Platform.operatingSystem];
      if (platformUrl is String && platformUrl.trim().isNotEmpty) {
        return platformUrl.trim();
      }
    }
    final fallback = data['downloadUrl'];
    if (fallback is String && fallback.trim().isNotEmpty) {
      return fallback.trim();
    }
    return null;
  }

  UpdateInfo _local() => UpdateInfo(
        version: currentVersion,
        notes: AppConstants.versionLog.join('\n'),
        hasUpdate: false,
      );

  bool _isNewer(String a, String b) {
    final pa = _segments(a);
    final pb = _segments(b);
    final length = pa.length > pb.length ? pa.length : pb.length;
    for (var i = 0; i < length; i++) {
      final va = i < pa.length ? pa[i] : 0;
      final vb = i < pb.length ? pb[i] : 0;
      if (va != vb) return va > vb;
    }
    return false;
  }

  /// 提取纯数字版本段，忽略 `+build`、`-beta` 等后缀。
  List<int> _segments(String version) {
    final core = version.split('+').first.split('-').first.trim();
    if (core.isEmpty) return const [0];
    return core
        .split('.')
        .map((e) => int.tryParse(e.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0)
        .toList();
  }
}
