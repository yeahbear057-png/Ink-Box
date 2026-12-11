import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/domain/market/market_models.dart';
import 'package:moxiap/features/market/market_screen.dart';
import 'package:moxiap/providers/market_provider.dart';
import 'package:moxiap/services/market_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _html = '''
<a class="_bookWrapper_2b9mb_9 _bookItem_sm6ke_402" href="//m.qidian.com/book/1035420986/" title="玄鉴仙族最新章节在线阅读"><div><div class="_ranking_sm6ke_406 _front_sm6ke_456">1</div><h2 class="_title_sm6ke_497">玄鉴仙族</h2><p class="_subTitle_sm6ke_541">季越人 <em>·</em> 仙侠 <em>·</em> 660.95万字</p></div></a>
<a class="_bookWrapper_2b9mb_9 _bookItem_sm6ke_402" href="//m.qidian.com/book/1050460263/" title="神宠供应商最新章节在线阅读"><div><div class="_ranking_sm6ke_406 _front_sm6ke_456">2</div><h2 class="_title_sm6ke_497">神宠供应商</h2><p class="_subTitle_sm6ke_541">轻泉流响 <em>·</em> 轻小说 <em>·</em> 99.6万字</p></div></a>
''';

Widget _app(MarketService service, {MarketSearchResult? searchResult}) =>
    ProviderScope(
      overrides: [
        marketServiceProvider.overrideWithValue(service),
        if (searchResult != null)
          marketSearchProvider.overrideWith((ref, query) async => searchResult),
      ],
      child: MaterialApp(
        theme: MoxiapTheme.light,
        home: const MarketScreen(),
      ),
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  MarketService fakeService() => MarketService(
        client: MockClient(
            (_) async => http.Response.bytes(utf8.encode(_html), 200)),
      );

  testWidgets('市场：默认展示起点月票榜、书名与榜单洞察', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(fakeService()));
    await tester.pumpAndSettle();

    expect(find.text('市场'), findsOneWidget);
    expect(find.text('玄鉴仙族'), findsOneWidget);
    expect(find.text('神宠供应商'), findsOneWidget);
    expect(find.text('榜单洞察'), findsOneWidget);
    expect(find.textContaining('平均字数'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('市场：窄屏切换平台到番茄时给出官方入口', (tester) async {
    tester.view.physicalSize = const Size(380, 820);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(fakeService()));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('番茄小说'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('番茄小说'));
    await tester.pumpAndSettle();

    expect(find.text('打开官方榜单'), findsOneWidget);
    expect(find.textContaining('无法稳定还原'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('市场：搜索栏可在窄屏展示跨平台结果并加入书架', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    const result = MarketSearchResult(
      query: '玄鉴',
      rankCount: 6,
      groups: [
        MarketSearchGroup(
          platformId: 'qidian',
          platformName: '起点中文网',
          books: [
            MarketBook(
              rank: 1,
              title: '玄鉴仙族',
              author: '季越人',
              category: '仙侠',
              words: '660万字',
            ),
          ],
        ),
      ],
    );

    await tester.pumpWidget(_app(fakeService(), searchResult: result));
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '玄鉴');
    await tester.pump(const Duration(milliseconds: 700));
    await tester.pumpAndSettle();

    expect(find.textContaining('「玄鉴」找到 1 本'), findsOneWidget);
    expect(find.text('玄鉴仙族'), findsOneWidget);
    expect(find.byIcon(Icons.bookmark_add_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('市场：点书签直接加入书架，不再要求平台授权', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app(fakeService()));
    await tester.pumpAndSettle();

    await tester.tap(find.byIcon(Icons.bookmark_add_outlined).first);
    await tester.pumpAndSettle();

    expect(find.textContaining('授权'), findsNothing);
    expect(find.textContaining('已加入书架'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('市场：抓取失败时保留可读原因与重试入口', (tester) async {
    tester.view.physicalSize = const Size(1000, 1400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final failing = MarketService(
      client: MockClient((_) async => http.Response('blocked', 403)),
    );
    await tester.pumpWidget(_app(failing));
    await tester.pumpAndSettle();

    expect(find.textContaining('403'), findsOneWidget);
    expect(find.text('重试'), findsOneWidget);
    expect(find.text('打开官方榜单'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
