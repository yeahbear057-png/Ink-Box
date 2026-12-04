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

const String _q17kHtml = '''
<table><tr><th>排名</th><th>类别</th><th>作品</th></tr>
<tr ><td width="30">1</td><td width="60"><a href="/all/book/2_22_93______1.html" target="_blank">[架空历史]</a></td><td><a class="red" href="//www.17k.com/book/3669552.html" title="娘子，我真不想考..." target="_blank">娘子，我真不想考...</a></td><td><a href="//www.17k.com/chapter/3669552/50697105.html">第805章</a></td><td>2026-12-04 08:32</td><td><a href="//user.17k.com/see/www/103855196.html" title="小俊爱汤圆">小俊爱汤圆</a></td><td width="30">连载</td><td>654960</td></tr>
<tr ><td width="30">2</td><td width="60"><a href="/all/book/2_22_93______1.html">[东方玄幻]</a></td><td><a class="red" href="//www.17k.com/book/3006464.html" title="万古第一神" target="_blank">万古第一神</a></td><td><a href="//www.17k.com/chapter/3006464/1.html">第1章</a></td><td>2026-12-04 08:30</td><td><a href="//user.17k.com/see/www/1.html">风青阳</a></td><td width="30">连载</td><td>500000</td></tr>
</table>
''';

const String _taduHtml = '''
<div class="classify_book"><div class="booklist">
<div class="bookname"><a href="/book/999879" target="_blank"><span class="bookname_number" style="color: #FF3636;">NO.1</span><span class="bookname_name">代晋</span></a></div>
<div class="booknick">大苹果 · 历史架空 · 756万字 · 日人气35600</div>
</div><div class="booklist">
<div class="bookname"><a href="/book/917314" target="_blank"><span class="bookname_number" style="color: #999;">NO.2</span><span class="bookname_name">相由心生</span></a></div>
<div class="booknick">某作者 · 现代言情 · 120万字 · 日人气21000</div>
</div></div>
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

  test('17K 表格榜单可解析排名、书名、作者与分类', () async {
    final service = MarketService(
      client: MockClient((_) async => http.Response.bytes(utf8.encode(_q17kHtml), 200)),
    );
    final snapshot = await service.fetch(MarketCatalog.rankById('q17_man')!);

    expect(snapshot.books.length, 2);
    final first = snapshot.books.first;
    expect(first.rank, 1);
    expect(first.title, contains('娘子'));
    expect(first.author, '小俊爱汤圆');
    expect(first.category, '架空历史');
    expect(first.status, '连载');
    expect(first.url, 'https://www.17k.com/book/3669552.html');
    expect(first.heat, contains('点击'));
  });

  test('塔读榜单可解析书名、作者、分类、字数与热度', () async {
    final service = MarketService(
      client: MockClient((_) async => http.Response.bytes(utf8.encode(_taduHtml), 200)),
    );
    final snapshot = await service.fetch(MarketCatalog.rankById('tadu_boy_hot')!);

    expect(snapshot.books.length, 2);
    final first = snapshot.books.first;
    expect(first.rank, 1);
    expect(first.title, '代晋');
    expect(first.author, '大苹果');
    expect(first.category, '历史架空');
    expect(first.words, '756万字');
    expect(first.heat, contains('日人气'));
    expect(first.url, 'https://www.tadu.com/book/999879');
  });

  test('跨平台搜索能同时命中多个平台，并隔离单个平台的失败', () async {
    final client = MockClient((request) async {
      final url = request.url.toString();
      if (url.contains('17k.com')) {
        return http.Response('blocked', 500);
      }
      if (url.contains('tadu.com')) {
        return http.Response.bytes(utf8.encode(_taduHtml), 200);
      }
      if (url.contains('qimao.com')) {
        return http.Response.bytes(utf8.encode(_qimaoHtml), 200);
      }
      return http.Response.bytes(utf8.encode(_qidianHtml), 200);
    });
    final service = MarketService(client: client);

    final result = await service.search('代晋');
    expect(result.query, '代晋');
    expect(result.rankCount, MarketCatalog.searchRanks.length);
    expect(result.groups.any((g) => g.platformId == 'tadu' && g.books.isNotEmpty), isTrue);
    expect(
      result.groups.any((g) => g.platformId == 'q17k' && g.error != null),
      isTrue,
      reason: '单个平台失败应给出原因，而不是悄悄当成没结果',
    );

    final qidian = await service.search('玄鉴');
    expect(qidian.groups.first.books.first.title, '玄鉴仙族');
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
