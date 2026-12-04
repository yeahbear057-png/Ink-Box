import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../domain/market/market_models.dart';
import '../services/market_service.dart';

final marketServiceProvider = Provider<MarketService>((ref) => MarketService());

/// 单个榜单的状态：先给缓存，再拉实时数据。
class MarketRankState {
  final List<MarketBook> books;
  final DateTime? fetchedAt;
  final bool loading;
  final String? error;
  final bool fromCache;

  const MarketRankState({
    this.books = const [],
    this.fetchedAt,
    this.loading = false,
    this.error,
    this.fromCache = false,
  });

  bool get hasBooks => books.isNotEmpty;

  MarketRankState copyWith({
    List<MarketBook>? books,
    DateTime? fetchedAt,
    bool? loading,
    String? error,
    bool? fromCache,
    bool clearError = false,
  }) =>
      MarketRankState(
        books: books ?? this.books,
        fetchedAt: fetchedAt ?? this.fetchedAt,
        loading: loading ?? this.loading,
        error: clearError ? null : (error ?? this.error),
        fromCache: fromCache ?? this.fromCache,
      );
}

final marketRankProvider =
    StateNotifierProvider.family<MarketRankController, MarketRankState, String>(
  (ref, rankId) =>
      MarketRankController(ref.watch(marketServiceProvider), rankId),
);

class MarketRankController extends StateNotifier<MarketRankState> {
  MarketRankController(this._service, this.rankId)
      : super(const MarketRankState()) {
    load();
  }

  final MarketService _service;
  final String rankId;

  Future<void> load({bool force = false}) async {
    if (state.loading) return;

    // 有缓存先亮出来，避免每次进来都是空白；再用实时数据覆盖。
    if (!force && state.books.isEmpty) {
      final cache = await _service.cached(rankId);
      if (!mounted) return;
      if (cache != null) {
        state = state.copyWith(
          books: cache.books,
          fetchedAt: cache.fetchedAt,
          fromCache: true,
        );
      }
    }

    final rank = MarketCatalog.rankById(rankId);
    if (rank == null) {
      state = state.copyWith(
        loading: false,
        error: '这个榜单不在目录里，请重新选择平台。',
      );
      return;
    }

    state = state.copyWith(loading: true, clearError: true);
    try {
      final snapshot = await _service.fetch(rank);
      if (!mounted) return;
      state = MarketRankState(
        books: snapshot.books,
        fetchedAt: snapshot.fetchedAt,
        loading: false,
        fromCache: false,
      );
    } on MarketException catch (e) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: e.message);
    } catch (e) {
      if (!mounted) return;
      state = state.copyWith(loading: false, error: '抓取失败：$e');
    }
  }

  Future<void> refresh() => load(force: true);
}

/// 跨平台检索：按查询词缓存一次结果，避免每次重建都重抓。
final marketSearchProvider = FutureProvider.autoDispose
    .family<MarketSearchResult, String>((ref, query) async {
  return ref.watch(marketServiceProvider).search(query);
});
