import 'dart:async';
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

  DownloadService({http.Client? client}) : _client = client ?? http.Client();

  /// 更新包存放目录。
  ///
  /// Android 使用应用外部私有目录（无需存储权限，且可被 FileProvider 共享）；
  /// 桌面端优先使用系统下载目录。
  Future<Directory> downloadDirectory() async {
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
  Future<File> download(
    String url, {
    DownloadProgressCallback? onProgress,
  }) async {
    final uri = Uri.parse(url);
    final dir = await downloadDirectory();
    final target = File(p.join(dir.path, _resolveFileName(uri)));

    if (await target.exists()) {
      await target.delete();
    }

    final response = await _client.send(http.Request('GET', uri));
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

    if (total != null && received != total) {
      await target.delete();
      throw UpdateException('下载不完整（$received / $total 字节），请重试');
    }
    return target;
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
