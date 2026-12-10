import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// 下载进度回调：[received] 为已下载字节，[total] 为总字节（服务器未告知时为 null）。
typedef DownloadProgressCallback = void Function(int received, int? total);

/// 安装调起结果。
enum InstallOutcome {
  /// 已调起系统安装器 / 安装程序。
  started,

  /// 便携压缩包等无法自动安装的格式，已定位到文件，等待用户手动处理。
  manualRequired,
}

/// 应用内更新：把安装包下载到本地，并按平台调起安装。
class DownloadService {
  static const MethodChannel _channel = MethodChannel('moxiap/updater');

  final http.Client _client;

  /// 测试时可注入临时目录。
  final Future<Directory> Function()? _directoryProvider;

  DownloadService(
      {http.Client? client, Future<Directory> Function()? directoryProvider})
      : _client = client ?? http.Client(),
        _directoryProvider = directoryProvider;

  /// 更新包存放目录。
  ///
  /// Android 使用应用外部私有目录（无需存储权限，且可被 FileProvider 共享）；
  /// 桌面端优先使用系统下载目录。
  Future<Directory> downloadDirectory() async {
    if (_directoryProvider != null) return _directoryProvider();
    Directory base;
    if (Platform.isAndroid) {
      base = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } else {
      base = await getDownloadsDirectory() ??
          await getApplicationSupportDirectory();
    }
    final dir = Directory(p.join(base.path, 'MoxiapUpdates'));
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// 流式下载安装包，避免把整个文件读进内存。
  ///
  /// GitHub 的 `github.com/.../releases/download/...` 在部分网络里会被阻断，
  /// 这种情况下改用 `api.github.com` 解析资源 id 再下载（同一条网络策略下
  /// API 通常仍可访问），不需要用户换代理。
  Future<File> download(
    String url, {
    DownloadProgressCallback? onProgress,
  }) async {
    final uri = Uri.tryParse(url);
    if (uri == null || uri.host.isEmpty) {
      throw UpdateException('下载地址无效：$url');
    }

    final attempts = <Future<File> Function()>[];
    if (_isGitHubRelease(uri)) {
      attempts.add(() => _downloadViaGitHubApi(uri, onProgress: onProgress));
      attempts.add(() => _downloadDirect(uri, onProgress: onProgress));
    } else {
      attempts.add(() => _downloadDirect(uri, onProgress: onProgress));
    }

    Object? lastError;
    for (var i = 0; i < attempts.length; i++) {
      try {
        return await attempts[i]();
      } catch (e) {
        lastError = e;
        if (i + 1 < attempts.length && onProgress != null) {
          // 换下一个通道时不重置进度，界面按收到的字节数重新爬升。
          onProgress(0, null);
        }
      }
    }
    throw UpdateException(_friendlyError(lastError));
  }

  static bool _isGitHubRelease(Uri uri) {
    if (uri.host != 'github.com' && uri.host != 'www.github.com') return false;
    final segments = uri.pathSegments;
    return segments.length >= 6 &&
        segments[2] == 'releases' &&
        segments[3] == 'download';
  }

  /// 通过 GitHub API 找到同名的 Release 资源，再以 octet-stream 下载。
  Future<File> _downloadViaGitHubApi(
    Uri releaseUri, {
    DownloadProgressCallback? onProgress,
  }) async {
    final segments = releaseUri.pathSegments;
    final owner = segments[0];
    final repo = segments[1];
    final tag = segments[4];
    final assetName = Uri.decodeComponent(segments[5]);

    final metaUri = Uri.parse(
      'https://api.github.com/repos/$owner/$repo/releases/tags/$tag',
    );
    final meta = await _client.get(metaUri, headers: {
      'Accept': 'application/vnd.github+json',
      'User-Agent': 'Moxiap-Updater',
    }).timeout(const Duration(seconds: 20));
    if (meta.statusCode != HttpStatus.ok) {
      throw UpdateException(
        'GitHub API 返回 ${meta.statusCode}，无法解析安装包地址',
      );
    }

    Map<String, dynamic>? target;
    try {
      final decoded = jsonDecode(meta.body);
      if (decoded is Map) {
        final assets = decoded['assets'];
        if (assets is List) {
          for (final item in assets) {
            if (item is Map && item['name'] == assetName) {
              target = item.cast<String, dynamic>();
              break;
            }
          }
        }
      }
    } catch (_) {
      // 交给下面的统一错误处理。
    }
    final id = target?['id'];
    if (id == null) {
      throw UpdateException('这个版本里找不到安装包 $assetName');
    }

    final apiAsset = Uri.parse(
      'https://api.github.com/repos/$owner/$repo/releases/assets/$id',
    );
    return _downloadDirect(
      apiAsset,
      onProgress: onProgress,
      fileName: assetName,
      extraHeaders: {'Accept': 'application/octet-stream'},
    );
  }

  Future<File> _downloadDirect(
    Uri uri, {
    DownloadProgressCallback? onProgress,
    String? fileName,
    Map<String, String>? extraHeaders,
  }) async {
    final dir = await downloadDirectory();
    final name = fileName ?? _resolveFileName(uri);
    final target = File(p.join(dir.path, name));
    if (await target.exists()) await target.delete();

    final request = http.Request('GET', uri);
    request.headers['User-Agent'] = 'Moxiap-Updater';
    if (extraHeaders != null) request.headers.addAll(extraHeaders);

    final response =
        await _client.send(request).timeout(const Duration(seconds: 30));
    if (response.statusCode != HttpStatus.ok) {
      throw UpdateException('下载失败：服务器返回 ${response.statusCode}');
    }

    final total = response.contentLength;
    final sink = target.openWrite();
    var received = 0;
    try {
      await for (final chunk in response.stream) {
        sink.add(chunk);
        received += chunk.length;
        onProgress?.call(received, total);
      }
      await sink.flush();
    } finally {
      await sink.close();
    }

    if (total != null && total > 0 && received != total) {
      await target.delete();
      throw UpdateException('下载不完整（$received / $total 字节），请重试');
    }
    return target;
  }

  static String _friendlyError(Object? error) {
    if (error == null) return '下载失败，请重试';
    final text = error.toString();
    if (text.contains('SocketException') ||
        text.contains('ClientException') ||
        text.contains('TimeoutException') ||
        text.contains('连接') ||
        text.contains('超时')) {
      return '无法连接下载服务器（已自动尝试 GitHub API 通道）。'
          '请检查网络或代理后重试：$text';
    }
    return text;
  }

  String _resolveFileName(Uri uri) {
    var name = uri.pathSegments.isEmpty
        ? ''
        : Uri.decodeComponent(uri.pathSegments.last);
    if (name.isEmpty) {
      name = 'moxiap-update';
    }
    if (!name.contains('.')) {
      name = '$name${Platform.isAndroid ? '.apk' : '.exe'}';
    }
    return name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '_');
  }

  /// Android 是否已获得「安装未知应用」权限。
  Future<bool> canInstallPackages() async {
    if (!Platform.isAndroid) return true;
    try {
      return await _channel.invokeMethod<bool>('canInstallPackages') ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  /// 跳转到系统「安装未知应用」授权页。
  Future<void> openInstallPermissionSettings() async {
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('openInstallPermissionSettings');
    } on PlatformException {
      // 部分定制系统没有该设置页，交给用户手动处理。
    } on MissingPluginException {
      // 原生通道不可用时忽略。
    }
  }

  /// 调起安装。Android 交给系统安装器，Windows 运行安装包或定位便携包。
  Future<InstallOutcome> install(File file) async {
    if (Platform.isAndroid) {
      if (!await canInstallPackages()) {
        await openInstallPermissionSettings();
        throw const UpdateException(
          '请在系统设置中允许「墨匣」安装未知应用，然后返回重试',
        );
      }
      try {
        await _channel.invokeMethod<void>('installApk', {'path': file.path});
      } on PlatformException catch (e) {
        throw UpdateException(e.message ?? '调起安装失败');
      } on MissingPluginException {
        throw const UpdateException('当前安装包不支持应用内安装，请手动打开下载文件');
      }
      return InstallOutcome.started;
    }

    if (Platform.isWindows) {
      final ext = p.extension(file.path).toLowerCase();
      if (ext == '.exe') {
        await Process.start(file.path, const [],
            mode: ProcessStartMode.detached);
        return InstallOutcome.started;
      }
      if (ext == '.msi') {
        await Process.start(
          'msiexec',
          ['/i', file.path],
          mode: ProcessStartMode.detached,
        );
        return InstallOutcome.started;
      }
      // 便携压缩包：在资源管理器中定位文件，由用户退出应用后解压覆盖。
      await Process.run('explorer', ['/select,${file.path}']);
      return InstallOutcome.manualRequired;
    }

    throw const UpdateException('当前平台暂不支持应用内安装');
  }
}

/// 更新流程中的可读错误。
class UpdateException implements Exception {
  final String message;

  const UpdateException(this.message);

  @override
  String toString() => message;
}
