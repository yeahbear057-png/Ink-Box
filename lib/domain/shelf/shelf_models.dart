import '../../domain/market/market_models.dart';

/// 书架里的一本书：可能来自平台榜单，也可能是本地导入的文件。
class ShelfBook {
  final String id;
  final String title;
  final String author;
  final String category;
  final String subCategory;
  final String words;
  final String status;
  final String intro;
  final String url;

  /// 来源平台 id / 名称；本地导入时 platformId 为 `local`。
  final String platformId;
  final String platformName;

  /// `market` = 从市场加入，`import` = 本机文件导入。
  final String origin;

  /// 导入书的正文文件路径（平台收藏为空）。
  final String? textPath;
  final int chars;
  final int addedAt;

  const ShelfBook({
    required this.id,
    required this.title,
    this.author = '',
    this.category = '',
    this.subCategory = '',
    this.words = '',
    this.status = '',
    this.intro = '',
    this.url = '',
    this.platformId = 'local',
    this.platformName = '本地导入',
    this.origin = 'import',
    this.textPath,
    this.chars = 0,
    required this.addedAt,
  });

  bool get fromMarket => origin == 'market';
  bool get readable => (textPath ?? '').isNotEmpty;

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'author': author,
        'category': category,
        'subCategory': subCategory,
        'words': words,
        'status': status,
        'intro': intro,
        'url': url,
        'platformId': platformId,
        'platformName': platformName,
        'origin': origin,
        'textPath': textPath,
        'chars': chars,
        'addedAt': addedAt,
      };

  factory ShelfBook.fromMap(Map<String, dynamic> map) => ShelfBook(
        id: (map['id'] ?? '').toString(),
        title: (map['title'] ?? '').toString(),
        author: (map['author'] ?? '').toString(),
        category: (map['category'] ?? '').toString(),
        subCategory: (map['subCategory'] ?? '').toString(),
        words: (map['words'] ?? '').toString(),
        status: (map['status'] ?? '').toString(),
        intro: (map['intro'] ?? '').toString(),
        url: (map['url'] ?? '').toString(),
        platformId: (map['platformId'] ?? 'local').toString(),
        platformName: (map['platformName'] ?? '本地导入').toString(),
        origin: (map['origin'] ?? 'import').toString(),
        textPath: (map['textPath'] as String?)?.trim().isEmpty == true
            ? null
            : map['textPath'] as String?,
        chars: (map['chars'] as num?)?.toInt() ?? 0,
        addedAt: (map['addedAt'] as num?)?.toInt() ?? 0,
      );

  ShelfBook copyWith(
          {String? title, String? textPath, int? chars, String? intro}) =>
      ShelfBook(
        id: id,
        title: title ?? this.title,
        author: author,
        category: category,
        subCategory: subCategory,
        words: words,
        status: status,
        intro: intro ?? this.intro,
        url: url,
        platformId: platformId,
        platformName: platformName,
        origin: origin,
        textPath: textPath ?? this.textPath,
        chars: chars ?? this.chars,
        addedAt: addedAt,
      );

  /// 从市场榜单条目生成书架条目。
  factory ShelfBook.fromMarket(
    MarketBook book,
    MarketPlatform platform, {
    required String id,
    required DateTime addedAt,
  }) =>
      ShelfBook(
        id: id,
        title: book.title,
        author: book.author,
        category: book.category,
        subCategory: book.subCategory,
        words: book.words,
        status: book.status,
        intro: book.intro,
        url: book.url,
        platformId: platform.id,
        platformName: platform.name,
        origin: 'market',
        addedAt: addedAt.millisecondsSinceEpoch,
      );
}

/// 平台账号授权记录。
///
/// 真实同步需要平台开放接口；在没有官方授权的前提下，这里只记录
/// 「用户已同意把自己的平台账号与书架关联」这一状态，用于标记来源与
/// 后续接入官方接口，不在本地保存密码。
class ShelfAccount {
  final String platformId;
  final String platformName;

  /// 用户填写的账号标识（手机号 / 昵称），用于展示。
  final String account;

  /// 本地生成的授权凭据，仅用于本机，不能替代平台官方 token。
  final String token;
  final int authorizedAt;

  const ShelfAccount({
    required this.platformId,
    required this.platformName,
    required this.account,
    required this.token,
    required this.authorizedAt,
  });

  String get maskedAccount {
    final value = account.trim();
    if (value.length <= 4) return value;
    if (value.length <= 8) return '${value.substring(0, 2)}****';
    return '${value.substring(0, 3)}****${value.substring(value.length - 2)}';
  }

  Map<String, dynamic> toMap() => {
        'platformId': platformId,
        'platformName': platformName,
        'account': account,
        'token': token,
        'authorizedAt': authorizedAt,
      };

  factory ShelfAccount.fromMap(Map<String, dynamic> map) => ShelfAccount(
        platformId: (map['platformId'] ?? '').toString(),
        platformName: (map['platformName'] ?? '').toString(),
        account: (map['account'] ?? '').toString(),
        token: (map['token'] ?? '').toString(),
        authorizedAt: (map['authorizedAt'] as num?)?.toInt() ?? 0,
      );
}

/// 需要先授权平台账号才能加入书架。
class ShelfAuthRequired implements Exception {
  final String platformId;
  final String platformName;
  const ShelfAuthRequired(this.platformId, this.platformName);

  @override
  String toString() => '需要先授权 $platformName 账号';
}
