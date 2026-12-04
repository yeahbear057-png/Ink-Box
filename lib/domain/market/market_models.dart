/// 市场板块的数据模型与平台目录。
///
/// 榜单只收录可稳定解析的公开页面；解析不到时界面会明确说明并给出官方入口，
/// 不拿离线假数据冒充实时榜单。
library;

/// 一个可抓取的榜单。
class MarketRank {
  final String id;
  final String platformId;
  final String name;

  /// 用于抓取解析的地址（移动端页面通常更容易解析）。
  final String url;

  /// 打开浏览器时使用的官方地址。
  final String officialUrl;

  const MarketRank({
    required this.id,
    required this.platformId,
    required this.name,
    required this.url,
    required this.officialUrl,
  });
}

/// 一个小说平台。
class MarketPlatform {
  final String id;
  final String name;

  /// 一句话定位，例如「男频付费站，月票榜最能反映付费读者口味」。
  final String tagline;

  /// 平台强调色（十六进制），用于榜单徽标。
  final int accent;

  final List<MarketRank> ranks;

  /// 无法解析时给出的官方榜单入口。
  final String officialUrl;

  /// 应用内能否直接抓取。
  final String note;

  const MarketPlatform({
    required this.id,
    required this.name,
    required this.tagline,
    required this.accent,
    required this.ranks,
    required this.officialUrl,
    this.note = '',
  });

  bool get crawlable => ranks.isNotEmpty;
}

/// 榜单上的一本书。
class MarketBook {
  final int rank;
  final String title;
  final String author;
  final String category;
  final String subCategory;
  final String words;
  final String status;
  final String intro;
  final String url;
  final String heat;

  const MarketBook({
    required this.rank,
    required this.title,
    this.author = '',
    this.category = '',
    this.subCategory = '',
    this.words = '',
    this.status = '',
    this.intro = '',
    this.url = '',
    this.heat = '',
  });

  /// 字数换算成整数，用于统计；解析不出时按 0 处理。
  int get wordCount {
    final match = RegExp(r'([\d.]+)\s*万?字').firstMatch(words);
    if (match == null) return 0;
    final value = double.tryParse(match.group(1) ?? '') ?? 0;
    return words.contains('万') ? (value * 10000).round() : value.round();
  }

  Map<String, dynamic> toMap() => {
        'rank': rank,
        'title': title,
        'author': author,
        'category': category,
        'subCategory': subCategory,
        'words': words,
        'status': status,
        'intro': intro,
        'url': url,
        'heat': heat,
      };

  factory MarketBook.fromMap(Map<String, dynamic> map) => MarketBook(
        rank: (map['rank'] as num?)?.toInt() ?? 0,
        title: (map['title'] ?? '').toString(),
        author: (map['author'] ?? '').toString(),
        category: (map['category'] ?? '').toString(),
        subCategory: (map['subCategory'] ?? '').toString(),
        words: (map['words'] ?? '').toString(),
        status: (map['status'] ?? '').toString(),
        intro: (map['intro'] ?? '').toString(),
        url: (map['url'] ?? '').toString(),
        heat: (map['heat'] ?? '').toString(),
      );
}

/// 一次抓取的结果。
class MarketSnapshot {
  final String rankId;
  final List<MarketBook> books;
  final DateTime fetchedAt;

  const MarketSnapshot({
    required this.rankId,
    required this.books,
    required this.fetchedAt,
  });

  Map<String, dynamic> toMap() => {
        'rankId': rankId,
        'fetchedAt': fetchedAt.millisecondsSinceEpoch,
        'books': [for (final b in books) b.toMap()],
      };

  factory MarketSnapshot.fromMap(Map<String, dynamic> map) => MarketSnapshot(
        rankId: (map['rankId'] ?? '').toString(),
        fetchedAt: DateTime.fromMillisecondsSinceEpoch(
          (map['fetchedAt'] as num?)?.toInt() ?? 0,
        ),
        books: [
          for (final item in (map['books'] as List? ?? const []))
            if (item is Map) MarketBook.fromMap(item.cast<String, dynamic>()),
        ],
      );
}

/// 榜单题材分布：给作者看的「现在什么题材在上榜」。
class MarketInsight {
  final List<MarketInsightItem> categories;
  final int averageWords;
  final int shortBooks;
  final int total;

  const MarketInsight({
    required this.categories,
    required this.averageWords,
    required this.shortBooks,
    required this.total,
  });

  factory MarketInsight.from(List<MarketBook> books) {
    final counts = <String, int>{};
    for (final book in books) {
      final key = book.category.trim().isEmpty ? '未分类' : book.category.trim();
      counts[key] = (counts[key] ?? 0) + 1;
    }
    final sorted = counts.entries.toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final withWords = books.where((b) => b.wordCount > 0).toList();
    final avg = withWords.isEmpty
        ? 0
        : withWords.fold<int>(0, (sum, b) => sum + b.wordCount) ~/ withWords.length;
    return MarketInsight(
      categories: [
        for (final e in sorted.take(6))
          MarketInsightItem(label: e.key, count: e.value),
      ],
      averageWords: avg,
      shortBooks: withWords.where((b) => b.wordCount <= 600000).length,
      total: books.length,
    );
  }
}

class MarketInsightItem {
  final String label;
  final int count;
  const MarketInsightItem({required this.label, required this.count});
}

/// 内置平台与榜单目录。
class MarketCatalog {
  const MarketCatalog._();

  static const String _qidianRank = 'https://m.qidian.com/rank/';

  static const List<MarketPlatform> platforms = [
    MarketPlatform(
      id: 'qidian',
      name: '起点中文网',
      tagline: '男频付费站，月票榜最贴近付费读者口味',
      accent: 0xFFA83B29,
      officialUrl: _qidianRank,
      note: '月票、畅销、阅读、推荐四个榜单可直接在应用内查看。',
      ranks: [
        MarketRank(
          id: 'qidian_yuepiao',
          platformId: 'qidian',
          name: '月票榜',
          url: 'https://m.qidian.com/rank/yuepiao/',
          officialUrl: 'https://m.qidian.com/rank/yuepiao/',
        ),
        MarketRank(
          id: 'qidian_hotsales',
          platformId: 'qidian',
          name: '畅销榜',
          url: 'https://m.qidian.com/rank/hotsales/',
          officialUrl: 'https://m.qidian.com/rank/hotsales/',
        ),
        MarketRank(
          id: 'qidian_readindex',
          platformId: 'qidian',
          name: '阅读榜',
          url: 'https://m.qidian.com/rank/readindex/',
          officialUrl: 'https://m.qidian.com/rank/readindex/',
        ),
        MarketRank(
          id: 'qidian_rec',
          platformId: 'qidian',
          name: '推荐榜',
          url: 'https://m.qidian.com/rank/rec/',
          officialUrl: 'https://m.qidian.com/rank/rec/',
        ),
      ],
    ),
    MarketPlatform(
      id: 'qimao',
      name: '七猫中文网',
      tagline: '免费阅读站，热度榜反映下沉市场口味',
      accent: 0xFFB4762A,
      officialUrl: 'https://www.qimao.com/paihang/',
      note: '热门、收藏、新书、完结榜单可直接在应用内查看。',
      ranks: [
        MarketRank(
          id: 'qimao_boy_hot',
          platformId: 'qimao',
          name: '男频热榜',
          url: 'https://www.qimao.com/paihang/boy/hot/date/',
          officialUrl: 'https://www.qimao.com/paihang/boy/hot/date/',
        ),
        MarketRank(
          id: 'qimao_boy_collect',
          platformId: 'qimao',
          name: '男频收藏',
          url: 'https://www.qimao.com/paihang/boy/collect/date/',
          officialUrl: 'https://www.qimao.com/paihang/boy/collect/date/',
        ),
        MarketRank(
          id: 'qimao_boy_new',
          platformId: 'qimao',
          name: '男频新书',
          url: 'https://www.qimao.com/paihang/boy/new/date/',
          officialUrl: 'https://www.qimao.com/paihang/boy/new/date/',
        ),
        MarketRank(
          id: 'qimao_girl_hot',
          platformId: 'qimao',
          name: '女频热榜',
          url: 'https://www.qimao.com/paihang/girl/hot/date/',
          officialUrl: 'https://www.qimao.com/paihang/girl/hot/date/',
        ),
        MarketRank(
          id: 'qimao_girl_collect',
          platformId: 'qimao',
          name: '女频收藏',
          url: 'https://www.qimao.com/paihang/girl/collect/date/',
          officialUrl: 'https://www.qimao.com/paihang/girl/collect/date/',
        ),
      ],
    ),
    MarketPlatform(
      id: 'fanqie',
      name: '番茄小说',
      tagline: '免费流量池，畅销与热读榜看的是大众爽点',
      accent: 0xFFC0392B,
      officialUrl: 'https://fanqienovel.com/rank',
      note: '榜单由页面脚本动态渲染且书名字体做了混淆，应用内无法稳定还原；'
          '点击右上角可直接打开官方榜单。',
      ranks: [],
    ),
    MarketPlatform(
      id: 'jjwxc',
      name: '晋江文学城',
      tagline: '女频老牌站，积分榜与收藏榜看长线口碑',
      accent: 0xFF6E8B6B,
      officialUrl: 'https://www.jjwxc.net/topten.php',
      note: '页面使用 GBK 编码且结构较旧，应用内暂不解析；点击可直接打开官方榜单。',
      ranks: [],
    ),
  ];

  static MarketPlatform? platformOf(String rankId) {
    for (final platform in platforms) {
      if (platform.ranks.any((r) => r.id == rankId)) return platform;
    }
    return null;
  }

  static MarketRank? rankById(String rankId) {
    for (final platform in platforms) {
      for (final rank in platform.ranks) {
        if (rank.id == rankId) return rank;
      }
    }
    return null;
  }

  /// 默认展示第一个可抓取平台的第一个榜单。
  static MarketRank get defaultRank => platforms.first.ranks.first;
}
