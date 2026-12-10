import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moxiap/services/download_service.dart';

const String _releaseUrl =
    'https://github.com/yeahbear057-png/Ink-Box/releases/download/'
    'v1.4.2.0.0/Moxiap-1.4.2.0.0-Setup-win-x64.exe';

const String _assetMeta =
    '{"assets":[{"id":859041953,"name":"Moxiap-1.4.2.0.0-Setup-win-x64.exe"}]}';

void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('moxiap_download_test_');
  });

  tearDown(() async {
    if (await dir.exists()) await dir.delete(recursive: true);
  });

  test('优先走 GitHub API：解析资源 id 后下载', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.toString());
      if (request.url.host == 'api.github.com' &&
          request.url.path.endsWith('/releases/tags/v1.4.2.0.0')) {
        return http.Response(_assetMeta, 200);
      }
      if (request.url.host == 'api.github.com' &&
          request.url.path.contains('/releases/assets/859041953')) {
        expect(request.headers['Accept'], 'application/octet-stream');
        return http.Response.bytes(List.filled(1024, 7), 200);
      }
      return http.Response('unexpected', 500);
    });

    final service = DownloadService(
      client: client,
      directoryProvider: () async => dir,
    );
    final file = await service.download(_releaseUrl);

    expect(file.path, contains('Moxiap-1.4.2.0.0-Setup-win-x64.exe'));
    expect(await file.length(), 1024);
    expect(calls.any((u) => u.contains('/releases/tags/')), isTrue);
    expect(calls.any((u) => u.contains('/releases/assets/')), isTrue);
    expect(calls.any((u) => u.contains('github.com/yeahbear057-png')), isFalse,
        reason: 'API 通道成功时不应再尝试被阻断的 github.com');
  });

  test('API 解析失败时回退到直链', () async {
    final client = MockClient((request) async {
      if (request.url.host == 'api.github.com') {
        return http.Response('rate limited', 403);
      }
      if (request.url.host == 'github.com') {
        return http.Response.bytes(List.filled(2048, 1), 200);
      }
      return http.Response('unexpected', 500);
    });

    final service = DownloadService(
      client: client,
      directoryProvider: () async => dir,
    );
    final file = await service.download(_releaseUrl);
    expect(await file.length(), 2048);
  });

  test('两条通道都失败时给出可读原因', () async {
    final client = MockClient((request) async {
      throw const SocketException('blocked by proxy');
    });

    final service = DownloadService(
      client: client,
      directoryProvider: () async => dir,
    );
    await expectLater(
      () => service.download(_releaseUrl),
      throwsA(
        isA<UpdateException>().having(
          (e) => e.message,
          'message',
          contains('GitHub API 通道'),
        ),
      ),
    );
  });

  test('非 GitHub 地址只走直链', () async {
    final calls = <String>[];
    final client = MockClient((request) async {
      calls.add(request.url.toString());
      return http.Response.bytes(List.filled(64, 2), 200);
    });

    final service = DownloadService(
      client: client,
      directoryProvider: () async => dir,
    );
    await service.download('https://example.com/update/app.apk');
    expect(calls.length, 1);
    expect(calls.first, 'https://example.com/update/app.apk');
  });
}
