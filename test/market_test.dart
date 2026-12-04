import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moxiap/domain/market/market_models.dart';
import 'package:moxiap/services/market_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

const String _qidianHtml = '''
<div>
<a class="_bookWrapper_2b9mb_9 _bookItem_sm6ke_402 auto-click-tr" href="//m.qidian.com/book/1035420986/" title="玄鉴仙族最新章节在线阅读" data-bid="1035420986"><img src="x"><div class="_rightAndMiddle_2b9mb_206"><div class="_ranking_sm6ke_406 _front_sm6ke_456">1</div><div class=""><div class="_bookMsg_2b9mb_113"><h2 class="_title_sm6ke_497" title="月票榜第1位">玄鉴仙族</h2><p class="_subTitle_sm6ke_541">季越人 <em>·</em> 仙侠 <em>·</em> 660.95万字</p></div></div></div></a>
<a class="_bookWrapper_2b9mb_9 _bookItem_sm6ke_402 auto-click-tr" href="//m.qidian.com/book/1050460263/" title="神宠供应商最新章节在线阅读" data-bid="1050460263"><img src="x"><div class="_rightAndMiddle_2b9mb_206"><div class="_ranking_sm6ke_406 _front_sm6ke_456">2</div><div class=""><div class="_bookMsg_2b9mb_113"><h2 class="_title_sm6ke_497" title="月票榜第2位">神宠供应商</h2><p class="_subTitle_sm6ke_541">轻泉流响 <em>·</em> 轻小说 <em>·</em> 99.6万字</p></div></div></div></a>
</div>
''';

const String _qimaoHtml = '''
<div class="txt"><div class="txt-row"><a href="https://www.qimao.com/shuku/195958/" class="s-book-title">盖世神医</a></div>
<span class="s-book-info"><a href="https://www.qimao.com/zuozhe/abc_1/">张三</a><em class="line"></em><a href="https://www.qimao.com/shuku/a-203-a-a-a-a-a-click-1/">都市</a><em class="line"></em><a href="https://www.qimao.com/shuku/a-203-220-a-a-a-a-a-click-1/">都市高手</a><em class="line"></em><em>连载中</em><em class="line"></em><em>408.84万字</em></span>
<span class="s-book-intro">叶楚替兄长顶罪入狱，三年后王者归来。</span></div>
<div class="other-info"><span class="rank-change-num"><em class="rank-num">56.0</em> <em class="rank-unit">万</em> <em>热度</em></span></div>
<div class="txt"><div class="txt-row"><a href="https://www.qimao.com/shuku/1834789/" class="s-book-title">警报！真龙出狱！</a></div>
<span class="s-book-info"><a href="https://www.qimao.com/zuozhe/def_2/">红透半边天</a><em>已完结</em><em>120万字</em></span>
<span class="s-book-intro">简介二。</span></div>
''';

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
  });

  test('平台目录可按榜单 id 找到平台与官方地址', () {
    final rank = MarketCatalog.rankById('qidian_yuepiao');
    expect(rank, isNotNull);
    expect(rank!.name, '月票榜');
    expect(MarketCatalog.platformOf('qidian_yuepiao')?.name, '起点中文网');
    expect(MarketCatalog.platformOf('qimao_boy_hot')?.crawlable, isTrue);
    expect(MarketCatalog.platformOf('unknown'), isNull);
  });

  test('起点移动端榜单可解析出书名、作者、分类与字数', () async {
    final client = MockClient((request) async {
      expect(request.url.toString(), contains('m.qidian.com/rank/yuepiao'));
      return http.Response.bytes(utf8.encode(_qidianHtml), 200);
    });
    final service = MarketService(client: client);
    final snapshot = await service.fetch(MarketCatalog.rankById('qidian_yuepiao')!);

    expect(snapshot.books.length, 2);
    expect(snapshot.books.first.rank, 1);
    expect(snapshot.books.first.title, '玄鉴仙族');
    expect(snapshot.books.first.author, '季越人');
    expect(snapshot.books.first.category, '仙侠');
    expect(snapshot.books.first.words, '660.95万字');
    expect(snapshot.books.first.url, 'https://m.qidian.com/book/1035420986/');
    expect(snapshot.books.last.title, '神宠供应商');
  });

  test('七猫榜单可解析作者、分类、状态、热度与简介', () async {
    final client = MockClient((request) async {
      return http.Response.bytes(utf8.encode(_qimaoHtml), 200);
    });
    final service = MarketService(client: client);
    final snapshot = await service.fetch(MarketCatalog.rankById('qimao_boy_hot')!);

    expect(snapshot.books.length, 2);
    final first = snapshot.books.first;
    expect(first.title, '盖世神医');
    expect(first.author, '张三');
    expect(first.category, '都市');
    expect(first.subCategory, '都市高手');
    expect(first.words, '408.84万字');
    expect(first.status, '连载中');
    expect(first.heat, '56.0万');
    expect(first.intro, contains('王者归来'));
    expect(first.wordCount, 4088400);
    expect(snapshot.books[1].status, '已完结');
  });

  test('抓取结果写入缓存，可用于下次秒开', () async {
    final client = MockClient((request) async {
      return http.Response.bytes(utf8.encode(_qidianHtml), 200);
    });
    final service = MarketService(client: client);
    expect(await service.cached('qidian_yuepiao'), isNull);

    await service.fetch(MarketCatalog.rankById('qidian_yuepiao')!);
    final cached = await service.cached('qidian_yuepiao');
    expect(cached, isNotNull);
    expect(cached!.books.length, 2);
    expect(cached.books.first.title, '玄鉴仙族');
  });

  test('页面结构异常时抛出可读错误，不返回空榜单', () async {
    final client = MockClient((request) async {
      return http.Response.bytes(utf8.encode('<html><body>验证中</body></html>'), 200);
    });
    final service = MarketService(client: client);
    expect(
      () => service.fetch(MarketCatalog.rankById('qidian_yuepiao')!),
      throwsA(isA<MarketException>()),
    );
  });

  test('HTTP 非 200 时提示反爬而不假装成功', () async {
    final client = MockClient((request) async {
      return http.Response('blocked', 403);
    });
    final service = MarketService(client: client);
    expect(
      () => service.fetch(MarketCatalog.rankById('qidian_yuepiao')!),
      throwsA(
        isA<MarketException>().having((e) => e.message, 'message', contains('403')),
      ),
    );
  });

  test('榜单洞察能统计题材分布与字数', () {
    const books = [
      MarketBook(rank: 1, title: 'A', category: '仙侠', words: '100万字'),
      MarketBook(rank: 2, title: 'B', category: '仙侠', words: '200万字'),
      MarketBook(rank: 3, title: 'C', category: '都市', words: '50万字'),
      MarketBook(rank: 4, title: 'D', category: '', words: '未标注'),
    ];
    final insight = MarketInsight.from(books);

    expect(insight.total, 4);
    expect(insight.categories.first.label, '仙侠');
    expect(insight.categories.first.count, 2);
    expect(insight.categories.any((c) => c.label == '未分类'), isTrue);
    expect(insight.averageWords, 1166666);
    expect(insight.shortBooks, 1);
  });
}
