import 'dart:async';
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

/// 检查结果的可信度。
///
/// 之前所有失败都退化成「本地版本记录 + 已是最新」，用户看到的是「已是新版本」，
/// 完全无法判断到底是没网、地址写错还是服务器返回了脏数据，因此这里显式区分。
enum UpdateCheckStatus {
  /// 成功从服务器拿到并解析了版本信息。
  ok,

  /// 没有配置端点，属于正常状态。
  notConfigured,

  /// 网络层失败：域名解析不了、超时、TLS 失败等。
  unreachable,

  /// 连上了，但返回的不是可用的版本信息（404、HTML 页面、缺字段）。
  badResponse,
}

class UpdateCheckResult {
  final UpdateCheckStatus status;

  /// 无论成败都返回一份可展示的信息：失败时是内置版本记录，保证页面不空。
  final UpdateInfo info;

  /// 失败原因或成功时的提醒（例如服务器没给当前平台的下载地址）。
  final String? detail;

  const UpdateCheckResult(
      {required this.status, required this.info, this.detail});

  bool get ok => status == UpdateCheckStatus.ok;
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
class UpdateService {
  static const String currentVersion = AppConstants.appVersion;
  final http.Client _client;

  UpdateService({http.Client? client}) : _client = client ?? http.Client();

  /// 依次尝试多个地址，第一个成功即返回。
  ///
  /// 全失败时优先返回「连上了但内容不对」的那条，因为它更接近可修的问题
  /// （路径写错、返回了 HTML）；全是网络问题时返回最后一个。
  Future<UpdateCheckResult> check({List<String>? endpoints}) async {
    final candidates = (endpoints ?? AppConstants.updateManifestUrls)
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (candidates.isEmpty) {
      return UpdateCheckResult(
        status: UpdateCheckStatus.notConfigured,
        info: _local(),
        detail: '没有可用的更新地址',
      );
    }

    UpdateCheckResult? firstBadResponse;
    UpdateCheckResult? lastFailure;
    for (final base in candidates) {
      final result = await _checkOne(base);
      if (result.ok) return result;
      lastFailure = result;
      firstBadResponse ??=
          result.status == UpdateCheckStatus.badResponse ? result : null;
    }

    final chosen = firstBadResponse ?? lastFailure!;
    final mirrored = candidates.length > 1;
    return UpdateCheckResult(
      status: chosen.status,
      info: chosen.info,
      detail: mirrored
          ? '${chosen.detail}（已依次尝试 ${candidates.length} 个镜像地址）'
          : chosen.detail,
    );
  }

  Future<UpdateCheckResult> _checkOne(String base) async {
    final normalized = base.replaceAll(RegExp(r'/+$'), '');
    final Uri uri;
    try {
      uri = Uri.parse(
        normalized.endsWith('/version') || normalized.endsWith('.json')
            ? normalized
            : '$normalized/version',
      );
      if (!uri.isScheme('http') && !uri.isScheme('https')) {
        return _failure(
          UpdateCheckStatus.unreachable,
          '端点必须是 http:// 或 https:// 开头的完整地址',
        );
      }
    } on FormatException {
      return _failure(UpdateCheckStatus.unreachable, '端点地址格式不正确：$base');
    }

    final http.Response response;
    try {
      response = await _client.get(uri).timeout(const Duration(seconds: 10));
    } on TimeoutException {
      return _failure(
          UpdateCheckStatus.unreachable, '请求超时（10 秒），${uri.host} 无响应');
    } on SocketException catch (e) {
      return _failure(
        UpdateCheckStatus.unreachable,
        '无法连接 ${uri.host}：${_socketReason(e)}',
      );
    } on HandshakeException {
      return _failure(
        UpdateCheckStatus.unreachable,
        '与 ${uri.host} 的 TLS 握手失败，证书可能无效或系统时间不对',
      );
    } on http.ClientException catch (e) {
      return _failure(UpdateCheckStatus.unreachable, '请求失败：${e.message}');
    } catch (e) {
      return _failure(UpdateCheckStatus.unreachable, '请求失败：$e');
    }

    if (response.statusCode == 404) {
      return _failure(
        UpdateCheckStatus.badResponse,
        '服务器没有这个文件（404）：${uri.toString()}',
      );
    }
    if (response.statusCode != 200) {
      return _failure(
        UpdateCheckStatus.badResponse,
        '服务器返回 HTTP ${response.statusCode}',
      );
    }

    Map<String, dynamic> data;
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is! Map<String, dynamic>) {
        return _failure(
          UpdateCheckStatus.badResponse,
          '返回的不是 JSON 对象，可能命中了网页或错误页',
        );
      }
      data = decoded;
    } on FormatException {
      return _failure(
        UpdateCheckStatus.badResponse,
        '返回内容不是合法 JSON（开头是「${_preview(response.body)}」）',
      );
    }

    // GitHub Contents API 会把文件内容再包一层 base64，这里拆开。
    final unwrapped = _unwrapContentsApi(data);
    if (unwrapped != null) data = unwrapped;

    final remoteVersion = (data['version'] as String?)?.trim() ?? '';
    if (remoteVersion.isEmpty) {
      return _failure(
        UpdateCheckStatus.badResponse,
        'JSON 缺少 version 字段，无法判断是否有新版本',
      );
    }

    final downloadUrl = _pickDownload(data);
    final hasUpdate = _isNewer(remoteVersion, currentVersion);
    final info = UpdateInfo(
      version: remoteVersion,
      notes: (data['notes'] as String?) ?? AppConstants.versionLog.join('\n'),
      downloadUrl: downloadUrl,
      hasUpdate: hasUpdate,
    );
    return UpdateCheckResult(
      status: UpdateCheckStatus.ok,
      info: info,
      detail: hasUpdate && downloadUrl == null
          ? '服务器有新版本，但 downloads 里没有 ${Platform.operatingSystem} 的下载地址'
          : null,
    );
  }

  UpdateCheckResult _failure(UpdateCheckStatus status, String detail) =>
      UpdateCheckResult(status: status, info: _local(), detail: detail);

  String _socketReason(SocketException e) {
    final os = e.osError;
    if (os == null) return e.message;
    // 11001 = Windows 域名解析失败；-2/-5 为类 Unix 的 host not found。
    if (os.errorCode == 11001 || os.errorCode == -2 || os.errorCode == -5) {
      return '域名无法解析，请检查地址是否写错（${os.message}）';
    }
    return os.message;
  }

  /// GitHub Contents API 会把文件内容再包一层 base64：
  /// `{"content": "...", "encoding": "base64"}`，这里拆出来还原成真正的清单。
  Map<String, dynamic>? _unwrapContentsApi(Map<String, dynamic> data) {
    if (data.containsKey('version')) return null;
    final content = data['content'];
    if (content is! String || content.isEmpty) return null;
    try {
      final text =
          utf8.decode(base64Decode(content.replaceAll(RegExp(r'\s'), '')));
      final decoded = jsonDecode(text);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  String _preview(String body) {
    final text = body.trim().replaceAll(RegExp(r'\s+'), ' ');
    return text.length > 40 ? '${text.substring(0, 40)}…' : text;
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
