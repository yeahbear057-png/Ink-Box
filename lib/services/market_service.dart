import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import '../domain/market/market_models.dart';

/// 榜单抓取失败时抛出，消息可直接展示给用户。
class MarketException implements Exception {
  final String message;
  const MarketException(this.message);

  @override
  String toString() => message;
}

/// 榜单抓取与缓存。
///
/// 只解析平台公开页面的 SSR 内容：起点移动端、七猫榜单页。
/// 番茄与晋江暂不解析（脚本渲染 / GBK 编码），界面改为提供官方入口。
class MarketService {
  MarketService({http.Client? client}) : _client = client ?? http.Client();

  final http.Client _client;

  static const String _cachePrefix = 'market_cache_v1_';

  /// 移动端 UA：起点对桌面端会返回 JS 挑战页，移动端才是服务端渲染。
  static const String _userAgent =
      'Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) '
      'AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 '
      'Mobile/15E148 Safari/604.1';

  Future<MarketSnapshot?> cached(String rankId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('$_cachePrefix$rankId');
    if (raw == null || raw.isEmpty) return null;
    try {
      final map = jsonDecode(raw);
      if (map is! Map) return null;
      final snapshot = MarketSnapshot.fromMap(map.cast<String, dynamic>());
      return snapshot.books.isEmpty ? null : snapshot;
    } catch (_) {
      return null;
    }
  }

  Future<MarketSnapshot> fetch(MarketRank rank) async {
    final uri = Uri.parse(rank.url);
    http.Response response;
    try {
      response = await _client.get(uri, headers: {
        'User-Agent': _userAgent,
        'Accept': 'text/html,application/xhtml+xml,application/xml;q=0.9,*/*;q=0.8',
        'Accept-Language': 'zh-CN,zh;q=0.9',
        'Cache-Control': 'no-cache',
      }).timeout(const Duration(seconds: 18));
    } on TimeoutException {
      throw const MarketException('请求超时（18 秒），可能是网络不稳定或平台限速，稍后再试。');
    } catch (e) {
      throw MarketException('网络请求失败：$e');
    }

    if (response.statusCode != 200) {
      throw MarketException(
        '${rank.name}返回 HTTP ${response.statusCode}，可能触发了平台的反爬验证。'
        '可以点击右上角打开官方榜单查看。',
      );
    }

    final html = utf8.decode(response.bodyBytes, allowMalformed: true);
    final books = switch (rank.platformId) {
      'qidian' => _parseQidian(html),
      'qimao' => _parseQimao(html),
      _ => <MarketBook>[],
    };

    if (books.isEmpty) {
      throw MarketException(
        '没有从${rank.name}解析出条目，页面结构可能已经调整。'
        '可以点击右上角打开官方榜单。',
      );
    }

    final snapshot = MarketSnapshot(
      rankId: rank.id,
      books: books,
      fetchedAt: DateTime.now(),
    );
    await _save(snapshot);
    return snapshot;
  }

  Future<void> _save(MarketSnapshot snapshot) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        '$_cachePrefix${snapshot.rankId}',
        jsonEncode(snapshot.toMap()),
      );
    } catch (_) {
      // 缓存失败不影响本次展示。
    }
  }

  // ------------------------------------------------------------ 起点
  //
  // 起点移动端榜单页的类名带构建哈希（如 `_bookItem_1i1u2_93`），每次发版都可能变，
  // 所以只依赖稳定的部分：书籍链接、"_title" 标题、"~_subTitle" 作者行。
  List<MarketBook> _parseQidian(String html) {
    final books = <MarketBook>[];
    final itemRe = RegExp(
      r'<a([^>]*href="//m\.qidian\.com/book/\d+/"[^>]*)>(.*?)</a>',
      dotAll: true,
    );

    for (final match in itemRe.allMatches(html)) {
      final attrs = match.group(1) ?? '';
      final inner = match.group(2) ?? '';
      // 页面上还有封面、推荐位等书籍链接，只有带 h2 标题的才是榜单条目。
      if (!inner.contains('<h2')) continue;

      final title = _stripTags(_first(inner, RegExp(r'<h2[^>]*>([^<]+)</h2>')));
      if (title.isEmpty) continue;

      final href = _first(attrs, RegExp(r'href="([^"]+)"'));
      final rankText = _first(inner, RegExp(r'_ranking[^"]*">\s*(\d+)\s*<'));
      final sub = _stripTags(
        _first(inner, RegExp(r'<p class="_subTitle[^"]*"[^>]*>(.*?)</p>', dotAll: true)),
      );
      final parts = sub
          .split('·')
          .map((e) => e.trim())
          .where((e) => e.isNotEmpty)
          .toList();
      final intro = _stripTags(
        _first(inner, RegExp(r'<p class="_bookDesc[^"]*"[^>]*>(.*?)</p>', dotAll: true)),
      );
      final heat = _stripTags(
        _first(inner, RegExp(r'_bookTitleR[^"]*"[^>]*>([^<]+)<')),
      );

      books.add(MarketBook(
        rank: int.tryParse(rankText) ?? books.length + 1,
        title: title,
        author: parts.isNotEmpty ? parts[0] : '',
        category: parts.length > 1 ? parts[1] : '',
        words: parts.length > 2 ? parts[2] : '',
        intro: intro,
        heat: heat,
        url: href.startsWith('//') ? 'https:$href' : href,
      ));
    }
    return books;
  }

  // ------------------------------------------------------------ 七猫
  List<MarketBook> _parseQimao(String html) {
    final books = <MarketBook>[];
    final titleRe = RegExp(
      r'<a[^>]*href="(https://www\.qimao\.com/shuku/\d+/)"[^>]*class="s-book-title"[^>]*>(.*?)</a>',
      dotAll: true,
    );
    final matches = titleRe.allMatches(html).toList();

    for (var i = 0; i < matches.length; i++) {
      final match = matches[i];
      final title = _stripTags(match.group(2) ?? '');
      if (title.isEmpty) continue;

      final start = match.start;
      final end = i + 1 < matches.length
          ? matches[i + 1].start
          : math.min(html.length, start + 5000);
      final block = html.substring(start, end);

      final author = _stripTags(_first(
        block,
        RegExp(r'<a href="https://www\.qimao\.com/zuozhe/[^"]*"[^>]*>([^<]+)</a>'),
      ));
      final cats = [
        for (final c in RegExp(
          r'<a href="https://www\.qimao\.com/shuku/a-[^"]*"[^>]*>([^<]+)</a>',
        ).allMatches(block))
          _stripTags(c.group(1) ?? ''),
      ].where((e) => e.isNotEmpty).toList();

      final status = _first(block, RegExp(r'<em[^>]*>\s*(连载中|已完结)\s*</em>'));
      final words = _first(block, RegExp(r'<em[^>]*>\s*([\d.]+\s*万字)\s*</em>'));
      final intro = _stripTags(_first(
        block,
        RegExp(r'<span class="s-book-intro"[^>]*>(.*?)</span>', dotAll: true),
      ));
      final heatMatch = RegExp(
        r'<em class="rank-num"[^>]*>([^<]+)</em>\s*<em class="rank-unit"[^>]*>([^<]+)</em>',
      ).firstMatch(block);
      final heat = heatMatch == null
          ? ''
          : '${(heatMatch.group(1) ?? '').trim()}${(heatMatch.group(2) ?? '').trim()}';

      books.add(MarketBook(
        rank: books.length + 1,
        title: title,
        author: author,
        category: cats.isNotEmpty ? cats[0] : '',
        subCategory: cats.length > 1 ? cats[1] : '',
        words: words,
        status: status,
        intro: intro,
        url: match.group(1) ?? '',
        heat: heat,
      ));
    }
    return books;
  }

  // ------------------------------------------------------------ 小工具
  static String _first(String text, RegExp pattern) {
    final match = pattern.firstMatch(text);
    if (match == null) return '';
    if (match.groupCount >= 1) return (match.group(1) ?? '').trim();
    return match.group(0)?.trim() ?? '';
  }

  static String _stripTags(String html) {
    if (html.isEmpty) return '';
    final text = html
        .replaceAll(RegExp(r'<script[\s\S]*?</script>'), '')
        .replaceAll(RegExp(r'<style[\s\S]*?</style>'), '')
        .replaceAll(RegExp(r'<[^>]+>'), ' ')
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
    return _unescape(text);
  }

  static String _unescape(String text) => text
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&apos;', "'")
      .replaceAll('&lt;', '<')
      .replaceAll('&gt;', '>')
      .replaceAll('&amp;', '&');
}
