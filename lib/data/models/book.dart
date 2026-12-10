import 'dart:convert';

class Book {
  final String id;

  /// 归属账号；历史数据迁移后会补上第一个账号的 id。
  final String userId;
  final String title;
  final String author;
  final String genre;
  final List<String> tags;
  final String description;
  final String? coverPath;
  final int status; // 0 草稿 1 连载 2 完结
  final DateTime createdAt;
  final DateTime updatedAt;

  Book({
    required this.id,
    this.userId = '',
    required this.title,
    required this.author,
    required this.genre,
    this.tags = const [],
    this.description = '',
    this.coverPath,
    this.status = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  int get wordCount => description.length;

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'title': title,
        'author': author,
        'genre': genre,
        'tags': jsonEncode(tags),
        'description': description,
        'coverPath': coverPath,
        'status': status,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory Book.fromMap(Map<String, dynamic> m) => Book(
        id: m['id'] as String,
        userId: m['userId'] as String? ?? '',
        title: m['title'] as String,
        author: m['author'] as String? ?? '',
        genre: m['genre'] as String? ?? '',
        tags: _decodeTags(m['tags']),
        description: m['description'] as String? ?? '',
        coverPath: m['coverPath'] as String?,
        status: (m['status'] as int?) ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
      );

  /// 兼容历史数据：早期版本没有 tags 列，也兼容逗号分隔的纯文本。
  static List<String> _decodeTags(dynamic raw) {
    if (raw == null) return const [];
    if (raw is List) {
      return raw.map((e) => e.toString()).where((e) => e.isNotEmpty).toList();
    }
    final text = raw.toString().trim();
    if (text.isEmpty) return const [];
    if (text.startsWith('[')) {
      try {
        final list = jsonDecode(text) as List;
        return list
            .map((e) => e.toString())
            .where((e) => e.isNotEmpty)
            .toList();
      } catch (_) {
        return const [];
      }
    }
    return text
        .split(RegExp(r'[,，、\s]+'))
        .where((e) => e.isNotEmpty)
        .toList(growable: false);
  }

  Book copyWith({
    String? title,
    String? author,
    String? genre,
    List<String>? tags,
    String? description,
    String? coverPath,
    int? status,
    DateTime? updatedAt,
    String? userId,
  }) =>
      Book(
        id: id,
        userId: userId ?? this.userId,
        title: title ?? this.title,
        author: author ?? this.author,
        genre: genre ?? this.genre,
        tags: tags ?? this.tags,
        description: description ?? this.description,
        coverPath: coverPath ?? this.coverPath,
        status: status ?? this.status,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
