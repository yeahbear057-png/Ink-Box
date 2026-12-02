import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moxiap/services/update_service.dart';

UpdateService serviceWith(MockClient client) => UpdateService(client: client);

void main() {
  group('更新检查：失败必须可区分', () {
    test('域名解析失败要报 unreachable，而不是「已是最新」', () async {
      final service = serviceWith(MockClient((_) async {
        throw const SocketException(
          'Failed host lookup',
          osError: OSError('no such host', 11001),
        );
      }));

      final result = await service.check(
        endpoints: ['https://your-host.com/update'],
      );

      expect(result.status, UpdateCheckStatus.unreachable);
      expect(result.ok, isFalse);
      expect(result.detail, contains('your-host.com'));
      expect(result.detail, contains('域名无法解析'));
      expect(result.info.hasUpdate, isFalse);
    });

    test('超时要单独说明，不能静默成功', () async {
      final service = serviceWith(MockClient((_) async {
        throw http.ClientException('Connection timed out');
      }));

      final result = await service.check(
        endpoints: ['https://example.org/moxiap'],
      );

      expect(result.status, UpdateCheckStatus.unreachable);
      expect(result.detail, contains('Connection timed out'));
    });

    test('404 说明地址写错了哪一层', () async {
      final service = serviceWith(MockClient((request) async {
        return http.Response('Not Found', 404);
      }));

      final result = await service.check(
        endpoints: ['https://cdn.test/moxiap'],
      );

      expect(result.status, UpdateCheckStatus.badResponse);
      expect(result.detail, contains('404'));
      expect(result.detail, contains('https://cdn.test/moxiap/version'));
    });

    test('返回网页而不是 JSON 时要提示内容不对', () async {
      final service = serviceWith(MockClient((_) async {
        return http.Response('<!DOCTYPE html><html><body>404</body></html>', 200);
      }));

      final result = await service.check(
        endpoints: ['https://cdn.test/moxiap'],
      );

      expect(result.status, UpdateCheckStatus.badResponse);
      expect(result.detail, contains('JSON'));
    });

    test('缺少 version 字段属于脏数据', () async {
      final service = serviceWith(MockClient((_) async {
        return http.Response(jsonEncode({'notes': 'x'}), 200);
      }));

      final result = await service.check(
        endpoints: ['https://cdn.test/moxiap'],
      );

      expect(result.status, UpdateCheckStatus.badResponse);
      expect(result.detail, contains('version'));
    });

    test('没有地址时返回 notConfigured，不发起请求', () async {
      var called = false;
      final service = serviceWith(MockClient((_) async {
        called = true;
        return http.Response('{}', 200);
      }));

      final result = await service.check(endpoints: const ['  ']);

      expect(result.status, UpdateCheckStatus.notConfigured);
      expect(called, isFalse);
    });
  });

  group('更新检查：镜像回退', () {
    test('第一个地址不通就换下一个，成功即用', () async {
      final tried = <String>[];
      final service = serviceWith(MockClient((request) async {
        tried.add(request.url.host);
        if (request.url.host == 'raw.test') {
          throw const SocketException(
            'Failed host lookup',
            osError: OSError('x', 11001),
          );
        }
        return http.Response(
          jsonEncode({
            'version': '99.0.0',
            'downloads': {'windows': 'https://cdn.test/setup.exe'},
          }),
          200,
        );
      }));

      final result = await service.check(
        endpoints: ['https://raw.test/version.json', 'https://cdn.test/v.json'],
      );

      expect(result.status, UpdateCheckStatus.ok);
      expect(result.info.hasUpdate, isTrue);
      expect(tried, ['raw.test', 'cdn.test']);
      expect(result.detail, isNull);
    });

    test('全部失败时提示已尝试几个镜像', () async {
      final service = serviceWith(MockClient((_) async {
        throw const SocketException(
          'Failed host lookup',
          osError: OSError('x', 11001),
        );
      }));

      final result = await service.check(
        endpoints: ['https://a.test/version.json', 'https://b.test/version.json'],
      );

      expect(result.status, UpdateCheckStatus.unreachable);
      expect(result.detail, contains('2 个镜像'));
    });

    test('连上了但内容坏掉，优先报这条而不是超时', () async {
      final service = serviceWith(MockClient((request) async {
        if (request.url.host == 'down.test') {
          throw const SocketException(
            'Failed host lookup',
            osError: OSError('x', 11001),
          );
        }
        return http.Response('<!DOCTYPE html><html></html>', 200);
      }));

      final result = await service.check(
        endpoints: [
          'https://down.test/version.json',
          'https://html.test/version.json',
        ],
      );

      expect(result.status, UpdateCheckStatus.badResponse);
      expect(result.detail, contains('JSON'));
    });
  });

  group('更新检查：正常返回', () {
    test('版本更高时给出下载地址', () async {
      final service = serviceWith(MockClient((request) async {
        expect(request.url.toString(), 'https://cdn.test/moxiap/version');
        return http.Response(
          jsonEncode({
            'version': '99.0.0',
            'notes': '未来版本',
            'downloads': {
              'windows': 'https://cdn.test/moxiap/releases/setup.exe',
              'android': 'https://cdn.test/moxiap/releases/app.apk',
            },
          }),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      }));

      final result = await service.check(
        endpoints: ['https://cdn.test/moxiap/'],
      );

      expect(result.status, UpdateCheckStatus.ok);
      expect(result.info.hasUpdate, isTrue);
      expect(result.info.version, '99.0.0');
      expect(result.info.notes, '未来版本');
      expect(result.info.downloadUrl, isNotNull);
      expect(result.detail, isNull);
    });

    test('版本相同则 hasUpdate 为 false', () async {
      final service = serviceWith(MockClient((_) async {
        return http.Response(
          jsonEncode({'version': UpdateService.currentVersion, 'notes': ''}),
          200,
        );
      }));

      final result = await service.check(
        endpoints: ['https://cdn.test/moxiap'],
      );

      expect(result.status, UpdateCheckStatus.ok);
      expect(result.info.hasUpdate, isFalse);
    });

    test('地址以 /version 结尾时不再重复拼接', () async {
      late Uri requested;
      final service = serviceWith(MockClient((request) async {
        requested = request.url;
        return http.Response(jsonEncode({'version': '1.0.0'}), 200);
      }));

      await service.check(endpoints: ['https://cdn.test/moxiap/version']);

      expect(requested.toString(), 'https://cdn.test/moxiap/version');
    });

    test('清单地址是 .json 时原样请求', () async {      late Uri requested;
      final service = serviceWith(MockClient((request) async {
        requested = request.url;
        return http.Response(jsonEncode({'version': '1.0.0'}), 200);
      }));

      await service.check(
        endpoints: ['https://raw.test/Ink-Box/main/update/version.json'],
      );

      expect(
        requested.toString(),
        'https://raw.test/Ink-Box/main/update/version.json',
      );
    });

    test('能拆开 GitHub Contents API 的 base64 包装', () async {
      final manifest = jsonEncode({
        'version': '99.0.0',
        'notes': '包装格式',
        'downloads': {'windows': 'https://cdn.test/setup.exe'},
      });
      final service = serviceWith(MockClient((_) async {
        return http.Response(
          jsonEncode({
            'name': 'version.json',
            'encoding': 'base64',
            'content': base64.encode(utf8.encode(manifest)),
          }),
          200,
        );
      }));

      final result = await service.check(
        endpoints: [
          'https://api.github.com/repos/o/r/contents/update/version.json',
        ],
      );

      expect(result.status, UpdateCheckStatus.ok);
      expect(result.info.version, '99.0.0');
      expect(result.info.notes, '包装格式');
      expect(result.info.hasUpdate, isTrue);
    });
  });
}
