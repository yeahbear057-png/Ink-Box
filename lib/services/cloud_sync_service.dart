import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import '../data/app_repository.dart';
import '../data/models/app_user.dart';
import '../data/models/sync_queue_item.dart';
import '../domain/deconstruct/deconstruction_models.dart';
import '../domain/shelf/shelf_bookmark.dart';
import '../domain/shelf/shelf_models.dart';
import 'auth_service.dart';
import 'deconstruction_store.dart';
import 'shelf_reader_store.dart';
import 'shelf_store.dart';

/// 同步结果。
class SyncReport {
  final int pushed;
  final int pulled;
  final int filesUp;
  final int filesDown;
  final String? error;

  const SyncReport({
    this.pushed = 0,
    this.pulled = 0,
    this.filesUp = 0,
    this.filesDown = 0,
    this.error,
  });

  bool get ok => error == null;

  @override
  String toString() {
    if (error != null) return error!;
    return '已上传 $pushed 条、下载 $pulled 条'
        '${filesUp + filesDown > 0 ? '，文件 上$filesUp/下$filesDown' : ''}';
  }
}

/// 墨匣云同步：本地优先，按 cloudUid 在手机与 PC 之间互通内容。
///
/// 覆盖范围：
/// - 结构化数据：作品、章节、大纲、设定、AI 配置、用量（走 sync_queue + /push）
/// - 书架、平台授权、书签、阅读进度、拆书档案（同样入队，按实体分别应用）
/// - 导入书籍正文（大文本，按 8 万字分块走 /file 接口）
class CloudSyncService {
  final AppRepository _repo;
  final AuthService _auth;
  final ShelfStore _shelf;
  final ShelfReaderStore _reader;
  final DeconstructionStore _decon;
  final http.Client _client;

  static const int _chunkChars = 80000;

  CloudSyncService(
    this._repo,
    this._auth, {
    ShelfStore? shelf,
    ShelfReaderStore? reader,
    DeconstructionStore? decon,
    http.Client? client,
  })  : _shelf = shelf ?? ShelfStore(),
        _reader = reader ?? ShelfReaderStore(),
        _decon = decon ?? DeconstructionStore(),
        _client = client ?? http.Client();

  /// 确保账号已绑定云端；未绑定则用当前用户名密码换取 cloudUid。
  Future<AppUser> ensureBound(AppUser user, String endpoint) async {
    if (user.cloudBound) return user;
    final result = await _auth.bindCloud(user: user, endpoint: endpoint);
    if (!result.ok) {
      throw StateError(result.error ?? '云端绑定失败');
    }
    final refreshed = await _repo.getUserById(user.id);
    return refreshed ?? user;
  }

  /// 静默自动同步：仅当用户启用了同步且已登录时执行。
  /// 服务地址内置，用户无需填写；未配置自定义地址时使用内置地址。
  /// 失败不打扰用户（离线是正常状态）。
  Future<void> autoRun() async {
    final prefs = await SharedPreferences.getInstance();
    final enabled = prefs.getBool(AppConstants.prefSyncEnabled) ?? false;
    if (!enabled) return;
    final custom = (prefs.getString(AppConstants.prefSyncEndpoint) ?? '').trim();
    final endpoint =
        custom.isEmpty ? AppConstants.defaultSyncEndpoint : custom;
    final user = await _auth.currentUser();
    if (user == null) return;
    try {
      await run(user: user, endpoint: endpoint);
    } catch (_) {
      // 自动同步失败保持静默，等用户手动同步或下次联网再试。
    }
  }

  Future<SyncReport> run({
    required AppUser user,
    required String endpoint,
  }) async {
    final base = endpoint.trim().replaceAll(RegExp(r'/+$'), '');
    if (base.isEmpty) return const SyncReport(error: '未配置同步服务地址');

    AppUser bound;
    try {
      bound = await ensureBound(user, base);
    } catch (e) {
      return SyncReport(error: '$e');
    }
    if (!bound.cloudBound) return const SyncReport(error: '云端尚未绑定');

    final cloudUid = bound.cloudUid;
    final token = bound.cloudToken;

    var pushed = 0;
    var pulled = 0;
    var filesUp = 0;
    var filesDown = 0;

    // 顺序很重要：先同步记录让两端书架/作品对齐，再传文件，
    // 最后按「刚拉到的书架」补下缺失的正文。
    try {
      pushed = await _push(base, cloudUid, token);
    } catch (e) {
      return SyncReport(error: '推送失败：$e');
    }
    try {
      pulled = await _pull(base, bound);
    } catch (e) {
      return SyncReport(pushed: pushed, error: '拉取失败：$e');
    }
    try {
      filesUp = await _pushFiles(base, bound);
    } catch (e) {
      return SyncReport(pushed: pushed, pulled: pulled, error: '文件上传失败：$e');
    }
    try {
      filesDown = await _pullFiles(base, bound);
    } catch (e) {
      return SyncReport(
          pushed: pushed, pulled: pulled, filesUp: filesUp, error: '文件下载失败：$e');
    }

    return SyncReport(
      pushed: pushed,
      pulled: pulled,
      filesUp: filesUp,
      filesDown: filesDown,
    );
  }

  // ---------------------------------------------------------------- push
  Future<int> _push(String base, String cloudUid, String token) async {
    final pending = await _repo.getPendingSync();
    if (pending.isEmpty) return 0;
    final items = pending.map(_itemToJson).toList();
    final resp = await _client
        .post(
          Uri.parse('$base/push'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'cloudUid': cloudUid,
            'token': token,
            'items': items,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw StateError('HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    if (data['ok'] != true) {
      throw StateError((data['error'] ?? '服务返回失败').toString());
    }
    for (final item in pending) {
      await _repo.markSynced(item.id);
    }
    return pending.length;
  }

  Map<String, dynamic> _itemToJson(SyncQueueItem item) => {
        'id': item.id,
        'entity': item.entity,
        'entityId': item.entityId,
        'operation': item.operation,
        'payload': item.payload,
        'timestamp': item.timestamp,
      };

  // ---------------------------------------------------------------- pull
  Future<int> _pull(String base, AppUser user) async {
    final cloudUid = user.cloudUid;
    final token = user.cloudToken;
    final since = await _repo.getSyncCursor(cloudUid);

    final resp = await _client
        .post(
          Uri.parse('$base/pull'),
          headers: {'Content-Type': 'application/json'},
          body: jsonEncode({
            'cloudUid': cloudUid,
            'token': token,
            'since': since,
          }),
        )
        .timeout(const Duration(seconds: 30));
    if (resp.statusCode != 200) {
      throw StateError('HTTP ${resp.statusCode}');
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    if (data['ok'] != true) {
      throw StateError((data['error'] ?? '服务返回失败').toString());
    }

    final items = (data['items'] as List? ?? const []);
    var applied = 0;
    for (final raw in items) {
      if (raw is Map<String, dynamic>) {
        await _apply(raw, user.id);
        applied++;
      }
    }

    final cursor = (data['cursor'] as num?)?.toInt() ?? since;
    if (cursor > since) {
      await _repo.setSyncCursor(cloudUid, cursor);
    }
    return applied;
  }

  Future<void> _apply(Map<String, dynamic> remote, String localUserId) async {
    final entity = (remote['entity'] ?? '').toString();
    var payload = remote['payload'];
    if (payload is String) {
      try {
        payload = jsonDecode(payload);
      } catch (_) {
        return;
      }
    }
    if (payload is! Map) return;
    final map = payload.cast<String, dynamic>();
    map['userId'] = localUserId;

    switch (entity) {
      case 'shelf_books':
        await _applyShelfBook(map);
        break;
      case 'shelf_accounts':
        await _applyShelfAccount(map);
        break;
      case 'shelf_bookmarks':
        await _applyBookmark(map);
        break;
      case 'shelf_progress':
        await _applyProgress(map);
        break;
      case 'deconstructions':
        await _applyDeconstruction(map);
        break;
      default:
        await _repo.applyRemoteItem(remote, localUserId: localUserId);
    }
  }

  Future<void> _applyShelfBook(Map<String, dynamic> map) async {
    final userId = map['userId'] as String;
    final id = (map['id'] ?? '').toString();
    if (id.isEmpty) return;
    final books = await _shelf.loadBooks(userId);

    if (map['deleted'] == true) {
      final kept = books.where((b) => b.id != id).toList();
      await _shelf.saveBooks(userId, kept, enqueue: false);
      return;
    }

    final idx = books.indexWhere((b) => b.id == id);
    if (idx >= 0) {
      // 保留本机自己的正文路径，只更新元数据，避免把对方设备的绝对路径写进来。
      final merged = ShelfBook.fromMap({...map, 'textPath': books[idx].textPath});
      books[idx] = merged;
    } else {
      books.insert(0, ShelfBook.fromMap({...map, 'textPath': null}));
    }
    await _shelf.saveBooks(userId, books, enqueue: false);
  }

  Future<void> _applyShelfAccount(Map<String, dynamic> map) async {
    final userId = map['userId'] as String;
    final platformId = (map['platformId'] ?? '').toString();
    if (platformId.isEmpty) return;
    final accounts = await _shelf.loadAccounts(userId);
    final idx = accounts.indexWhere((a) => a.platformId == platformId);
    if (idx >= 0) {
      accounts[idx] = ShelfAccount.fromMap(map);
    } else {
      accounts.add(ShelfAccount.fromMap(map));
    }
    await _shelf.saveAccounts(userId, accounts, enqueue: false);
  }

  Future<void> _applyBookmark(Map<String, dynamic> map) async {
    final userId = map['userId'] as String;
    final bookId = (map['bookId'] ?? '').toString();
    final id = (map['id'] ?? '').toString();
    if (bookId.isEmpty || id.isEmpty) return;
    final list = await _reader.loadBookmarks(userId, bookId);
    final idx = list.indexWhere((b) => b.id == id);
    if (idx >= 0) {
      list[idx] = ShelfBookmark.fromMap(map);
    } else {
      list.add(ShelfBookmark.fromMap(map));
    }
    await _reader.saveBookmarks(userId, bookId, list, enqueue: false);
  }

  Future<void> _applyProgress(Map<String, dynamic> map) async {
    final userId = map['userId'] as String;
    final bookId = (map['bookId'] ?? '').toString();
    final chapter = (map['chapterIndex'] as num?)?.toInt();
    if (bookId.isEmpty || chapter == null) return;
    await _reader.saveProgress(userId, bookId, chapter, enqueue: false);
  }

  Future<void> _applyDeconstruction(Map<String, dynamic> map) async {
    final userId = map['userId'] as String;
    final id = (map['id'] ?? '').toString();
    if (id.isEmpty) return;
    if (map['deleted'] == true) {
      await _decon.delete(id, userId: userId, enqueue: false);
      return;
    }
    await _decon.save(DeconstructionResult.fromMap(map),
        userId: userId, enqueue: false);
  }

  // ----------------------------------------------------------- 文件同步
  String _fileMarkerKey(String cloudUid, String bookId) =>
      'sync_file_${cloudUid}_$bookId';

  Future<int> _pushFiles(String base, AppUser user) async {
    final userId = user.id;
    final cloudUid = user.cloudUid;
    final books = await _shelf.loadBooks(userId);
    final prefs = await SharedPreferences.getInstance();
    var uploaded = 0;

    for (final book in books) {
      if (!book.readable) continue;
      final text = await _shelf.readText(book);
      if (text == null || text.isEmpty) continue;
      final key = _fileMarkerKey(cloudUid, book.id);
      final marker = '${text.length}';
      if (prefs.getString(key) == marker) continue;

      final total = math.max(1, (text.length / _chunkChars).ceil());
      for (var i = 0; i < total; i++) {
        final start = i * _chunkChars;
        final end = math.min(start + _chunkChars, text.length);
        final chunk = text.substring(start, end);
        final resp = await _client
            .post(
              Uri.parse('$base/file/chunk'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'cloudUid': cloudUid,
                'token': user.cloudToken,
                'fileKey': book.id,
                'index': i,
                'total': total,
                'data': chunk,
              }),
            )
            .timeout(const Duration(seconds: 60));
        if (resp.statusCode != 200) {
          throw StateError('文件上传失败：HTTP ${resp.statusCode}');
        }
      }
      await prefs.setString(key, marker);
      uploaded++;
    }
    return uploaded;
  }

  Future<int> _pullFiles(String base, AppUser user) async {
    final userId = user.id;
    final books = await _shelf.loadBooks(userId);
    var downloaded = 0;

    for (final book in books) {
      // 只有本地导入的书才有正文文件；市场收藏的书本来就没有正文。
      if (book.fromMarket) continue;
      if (book.readable && await _shelf.readText(book) != null) continue;
      // 本机已有正文则跳过；没有的去云端取（按 book.id 作为 fileKey）。
      final metaResp = await _client
          .post(
            Uri.parse('$base/file/meta'),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'cloudUid': user.cloudUid,
              'token': user.cloudToken,
              'fileKeys': [book.id],
            }),
          )
          .timeout(const Duration(seconds: 20));
      if (metaResp.statusCode != 200) continue;
      final metaData = jsonDecode(metaResp.body) as Map<String, dynamic>;
      final files = (metaData['files'] as List? ?? const []);
      if (files.isEmpty) continue;
      final total = (files.first['total'] as num?)?.toInt() ?? 1;

      final buffer = StringBuffer();
      var okAll = true;
      for (var i = 0; i < total; i++) {
        final resp = await _client
            .post(
              Uri.parse('$base/file/get'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({
                'cloudUid': user.cloudUid,
                'token': user.cloudToken,
                'fileKey': book.id,
                'index': i,
              }),
            )
            .timeout(const Duration(seconds: 60));
        if (resp.statusCode != 200) {
          okAll = false;
          break;
        }
        final data = jsonDecode(resp.body) as Map<String, dynamic>;
        buffer.write((data['data'] ?? '').toString());
      }
      if (!okAll) continue;

      final path = await _shelf.saveText(book.id, buffer.toString());
      if (path != null) {
        final idx = books.indexWhere((b) => b.id == book.id);
        if (idx >= 0) {
          books[idx] = books[idx].copyWith(textPath: path);
          await _shelf.saveBooks(userId, books, enqueue: false);
        }
        downloaded++;
      }
    }
    return downloaded;
  }
}
