import 'package:crypto/crypto.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../data/app_repository.dart';
import '../data/models/deconstruction_source.dart';
import '../domain/market/market_models.dart';
import '../domain/shelf/shelf_models.dart';
import '../services/shelf_reader_store.dart';
import '../services/shelf_store.dart';
import 'app_providers.dart';

final shelfStoreProvider = Provider<ShelfStore>((ref) => ShelfStore());

class ShelfState {
  final List<ShelfBook> books;
  final List<ShelfAccount> accounts;
  final bool loading;

  const ShelfState({
    this.books = const [],
    this.accounts = const [],
    this.loading = true,
  });

  bool authorized(String platformId) =>
      accounts.any((a) => a.platformId == platformId);

  ShelfAccount? accountOf(String platformId) {
    for (final account in accounts) {
      if (account.platformId == platformId) return account;
    }
    return null;
  }

  bool contains(String title, String platformId) =>
      books.any((b) => b.title == title && b.platformId == platformId);

  List<ShelfBook> get localBooks => books.where((b) => !b.fromMarket).toList();
  List<ShelfBook> get marketBooks => books.where((b) => b.fromMarket).toList();
}

/// 书架按账号隔离：切换账号时 controller 会重新创建并从该账号的数据加载。
final shelfProvider = StateNotifierProvider<ShelfController, ShelfState>((ref) {
  final userId = ref.watch(currentUserIdProvider) ?? 'anonymous';
  return ShelfController(ref, userId);
});

class ShelfController extends StateNotifier<ShelfState> {
  ShelfController(this._ref, this.userId) : super(const ShelfState()) {
    // 依赖（当前账号）变化时 Riverpod 会重建 controller，
    // 这里先把 store 固定住，避免异步回来时 ref 已随旧 controller 销毁。
    _store = _ref.read(shelfStoreProvider);
    _ready = _load();
  }

  final Ref _ref;
  final String userId;
  late final ShelfStore _store;

  /// 首次加载完成信号；写操作先等它，避免「加载中」把刚写入的书覆盖掉。
  late final Future<void> _ready;
  final Uuid _uuid = const Uuid();

  Future<void> _load() async {
    final books = await _store.loadBooks(userId);
    if (!mounted) return;
    final accounts = await _store.loadAccounts(userId);
    if (!mounted) return;
    state = ShelfState(books: books, accounts: accounts, loading: false);
  }

  /// 记录平台授权。真实同步仍需平台官方接口，这里只保存授权状态与账号标识，
  /// 不保存密码，token 为本机生成的凭据。
  Future<ShelfAccount> authorize({
    required String platformId,
    required String platformName,
    required String account,
  }) async {
    await _ready;
    final now = DateTime.now();
    final existing = state.accountOf(platformId);
    final token = sha1
        .convert('$platformId|${account.trim()}|${now.millisecondsSinceEpoch}'
            .codeUnits)
        .toString();
    final record = ShelfAccount(
      platformId: platformId,
      platformName: platformName,
      account: account.trim(),
      token: existing?.token ?? token,
      authorizedAt: now.millisecondsSinceEpoch,
    );
    final accounts = [
      for (final item in state.accounts)
        if (item.platformId != platformId) item,
      record,
    ];
    await _store.saveAccounts(userId, accounts);
    if (mounted)
      state = ShelfState(
        books: state.books,
        accounts: accounts,
        loading: false,
      );
    return record;
  }

  Future<void> revoke(String platformId) async {
    await _ready;
    final accounts =
        state.accounts.where((a) => a.platformId != platformId).toList();
    await _store.saveAccounts(userId, accounts);
    if (!mounted) return;
    state = ShelfState(books: state.books, accounts: accounts, loading: false);
  }

  /// 从市场加入书架。市场只提供公开榜单信息，不再需要平台授权。
  Future<ShelfBook> addFromMarket(
      MarketBook book, MarketPlatform platform) async {
    await _ready;
    final existing = state.books.where(
      (b) => b.title == book.title && b.platformId == platform.id,
    );
    if (existing.isNotEmpty) return existing.first;

    final entry = ShelfBook.fromMarket(
      book,
      platform,
      id: _uuid.v4(),
      addedAt: DateTime.now(),
    );
    await _persist([entry, ...state.books]);
    return entry;
  }

  /// 导入本地书：正文落盘，元数据进书架。
  Future<ShelfBook> addImported(
    ExtractedText source, {
    String platformName = '本地导入',
    String? title,
  }) async {
    await _ready;
    final resolvedTitle =
        (title ?? '').trim().isEmpty ? source.sourceName : title!.trim();
    final plain = source.text.trim().replaceAll(RegExp(r'\s+'), ' ');
    final intro = plain.length <= 120 ? plain : '${plain.substring(0, 120)}…';

    // 同名本地书视为「重新导入」：覆盖正文，保留同一个 id，
    // 这样书签与阅读进度不会因为换了份文件就丢。
    final existing = state.books.where(
      (b) => !b.fromMarket && b.title == resolvedTitle,
    );
    if (existing.isNotEmpty) {
      final old = existing.first;
      final path = await _store.saveText(old.id, source.text);
      final updated = old.copyWith(
        textPath: path ?? old.textPath,
        chars: source.charCount,
        intro: intro,
      );
      await _persist([
        updated,
        ...state.books.where((b) => b.id != old.id),
      ]);
      return updated;
    }

    final id = _uuid.v4();
    final textPath = await _store.saveText(id, source.text);
    final entry = ShelfBook(
      id: id,
      title: resolvedTitle,
      platformId: 'local',
      platformName: platformName,
      origin: 'import',
      textPath: textPath,
      chars: source.charCount,
      intro: intro,
      addedAt: DateTime.now().millisecondsSinceEpoch,
    );
    await _persist([entry, ...state.books]);
    return entry;
  }

  Future<void> remove(ShelfBook book) async {
    await _ready;
    await _store.deleteText(book);
    // 书签与阅读进度跟着书一起清掉，避免下次导入同名书串进度。
    await ShelfReaderStore().clear(userId, book.id);
    // 通知云端删除，否则另一台设备会把这本「已删的书」当成新书又拉回来。
    try {
      await AppRepository().enqueueEntity(
        'shelf_books',
        {'id': book.id, 'userId': userId, 'deleted': true},
        operation: 'delete',
      );
    } catch (_) {}
    await _persist(state.books.where((b) => b.id != book.id).toList(),
        enqueue: false);
  }

  Future<String?> readText(ShelfBook book) => _store.readText(book);

  /// 重命名书架里的书。导入书只改显示名，正文文件与书签进度都不动。
  Future<ShelfBook?> rename(ShelfBook book, String newTitle) async {
    await _ready;
    final title = newTitle.trim();
    if (title.isEmpty) return null;
    final index = state.books.indexWhere((b) => b.id == book.id);
    if (index < 0) return null;
    final updated = book.copyWith(title: title);
    final books = [...state.books];
    books[index] = updated;
    await _persist(books);
    return updated;
  }

  Future<void> _persist(List<ShelfBook> books,
      {bool enqueue = true}) async {
    await _store.saveBooks(userId, books, enqueue: enqueue);
    if (!mounted) return;
    state = ShelfState(books: books, accounts: state.accounts, loading: false);
  }
}
