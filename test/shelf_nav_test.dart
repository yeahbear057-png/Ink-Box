import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/constants.dart';
import 'package:moxiap/data/models/deconstruction_source.dart';
import 'package:moxiap/domain/market/market_models.dart';
import 'package:moxiap/domain/shelf/shelf_models.dart';
import 'package:moxiap/providers/nav_order_provider.dart';
import 'package:moxiap/providers/shelf_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

MarketPlatform get _qidian => MarketCatalog.platformById('qidian')!;

const MarketBook _book = MarketBook(
  rank: 1,
  title: '玄鉴仙族',
  author: '季越人',
  category: '仙侠',
  words: '660万字',
  url: 'https://m.qidian.com/book/1035420986/',
);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('未授权平台时加入书架会被拒绝，并指明需要授权', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(shelfProvider.notifier);

    await expectLater(
      () => controller.addFromMarket(_book, _qidian),
      throwsA(isA<ShelfAuthRequired>()),
    );
    expect(container.read(shelfProvider).books, isEmpty);
  });

  test('授权后可加入书架，重复加入不产生副本，移出后清空', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(shelfProvider.notifier);

    await controller.authorize(
      platformId: 'qidian',
      platformName: '起点中文网',
      account: '13800001234',
    );
    expect(container.read(shelfProvider).authorized('qidian'), isTrue);
    expect(container.read(shelfProvider).accountOf('qidian')?.maskedAccount,
        '138****34');

    final first = await controller.addFromMarket(_book, _qidian);
    expect(first.title, '玄鉴仙族');
    expect(first.fromMarket, isTrue);
    expect(first.platformName, '起点中文网');

    final again = await controller.addFromMarket(_book, _qidian);
    expect(again.id, first.id);
    expect(container.read(shelfProvider).books.length, 1);

    await controller.remove(first);
    expect(container.read(shelfProvider).books, isEmpty);

    // 移出书架不影响授权状态。
    expect(container.read(shelfProvider).authorized('qidian'), isTrue);
  });

  test('授权记录写入本地，重新加载后仍在', () async {
    final container = ProviderContainer();
    final controller = container.read(shelfProvider.notifier);
    await controller.authorize(
      platformId: 'qimao',
      platformName: '七猫中文网',
      account: '墨小七',
    );
    await controller.addFromMarket(
      const MarketBook(rank: 2, title: '盖世神医', author: '张三', category: '都市'),
      MarketCatalog.platformById('qimao')!,
    );

    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    final state = restored.read(shelfProvider);
    // 构造时异步加载，给它一拍。
    await Future<void>.delayed(const Duration(milliseconds: 30));
    final loaded = restored.read(shelfProvider);
    expect(state.loading || loaded.books.isNotEmpty, isTrue);
    expect(loaded.accounts.any((a) => a.platformId == 'qimao'), isTrue);
    expect(loaded.books.any((b) => b.title == '盖世神医'), isTrue);
    container.dispose();
  });

  test('书架条目可序列化往返，正文路径为空时视为不可读', () {
    final book = ShelfBook.fromMarket(
      _book,
      _qidian,
      id: 'shelf_1',
      addedAt: DateTime(2026, 12, 4),
    );
    final back = ShelfBook.fromMap(book.toMap());

    expect(back.id, 'shelf_1');
    expect(back.title, '玄鉴仙族');
    expect(back.origin, 'market');
    expect(back.readable, isFalse);
    expect(back.addedAt, book.addedAt);
  });

  test('同名本地书重新导入会覆盖原条目，保留同一个 id', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final controller = container.read(shelfProvider.notifier);

    final first = await controller.addImported(
      ExtractedText(text: '旧正文内容。' * 40, sourceName: '斗破.txt'),
      title: '斗破苍穹',
    );
    final second = await controller.addImported(
      ExtractedText(text: '新正文内容，这次更完整一些。' * 60, sourceName: '斗破.txt'),
      title: '斗破苍穹',
    );

    expect(second.id, first.id);
    expect(container.read(shelfProvider).books.length, 1);
    expect(second.chars, greaterThan(first.chars));
  });

  test('导航顺序会过滤未知入口并补齐缺失入口', () {
    final saved = ['shelf', 'works', 'unknown', 'shelf', 'market'];
    final clean = NavOrderNotifier.sanitize(saved);

    expect(clean.first, 'shelf');
    expect(clean.contains('unknown'), isFalse);
    expect(clean.where((e) => e == 'shelf').length, 1);
    expect(clean.length, AppConstants.defaultNavOrder.length);
    for (final id in AppConstants.defaultNavOrder) {
      expect(clean.contains(id), isTrue);
    }
  });

  test('拖动排序后顺序持久化，可恢复默认', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(navOrderProvider.notifier);

    // 把「书架」拖到第一位。
    final from = container.read(navOrderProvider).indexOf('shelf');
    await notifier.move(from, 0);
    expect(container.read(navOrderProvider).first, 'shelf');

    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getStringList(AppConstants.prefNavOrder)?.first, 'shelf');

    await notifier.reset();
    expect(container.read(navOrderProvider).first, 'works');
    expect(prefs.getStringList(AppConstants.prefNavOrder), isNull);
  });
}
