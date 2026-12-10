import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/features/auth/auth_gate.dart';
import 'package:moxiap/providers/app_providers.dart';

Widget _app({required bool hasUsers}) => ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) async => null),
        hasUsersProvider.overrideWith((ref) async => hasUsers),
      ],
      child: MaterialApp(theme: MoxiapTheme.light, home: const AuthGate()),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('没有任何账号时先进入创建管理员，而不是给默认账号', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(hasUsers: false));
    await tester.pumpAndSettle();

    expect(find.textContaining('第一次使用'), findsOneWidget);
    expect(find.text('创建并进入墨匣'), findsOneWidget);
    expect(find.textContaining('初始账号'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('已有账号时显示登录页，且不再提示初始账号', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(hasUsers: true));
    await tester.pumpAndSettle();

    expect(find.text('进入墨匣'), findsOneWidget);
    expect(find.textContaining('初始账号'), findsNothing);
    expect(find.textContaining('admin /'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('登录页用户名不再预填 admin', (tester) async {
    tester.view.physicalSize = const Size(1100, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(hasUsers: true));
    await tester.pumpAndSettle();

    final usernameField =
        tester.widget<TextField>(find.byType(TextField).first);
    expect(usernameField.controller?.text ?? '', isEmpty);
  });

  test('安卓下载二维码资源已打包', () async {
    final data = await rootBundle.load('assets/android_download_qr.png');
    expect(data.lengthInBytes, greaterThan(1000));
  });
}
