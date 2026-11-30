class Book {
  final String id;
  final String title;
  final String author;
  final String genre;
  final String description;
  final String? coverPath;
  final int status; // 0 草稿 1 连载 2 完结
  final DateTime createdAt;
  final DateTime updatedAt;

  Book({
    required this.id,
    required this.title,
    required this.author,
    required this.genre,
    this.description = '',
    this.coverPath,
    this.status = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  int get wordCount => description.length;

  Map<String, dynamic> toMap() => {
        'id': id,
        'title': title,
        'author': author,
        'genre': genre,
        'description': description,
        'coverPath': coverPath,
        'status': status,
        'createdAt': createdAt.millisecondsSinceEpoch,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory Book.fromMap(Map<String, dynamic> m) => Book(
        id: m['id'] as String,
        title: m['title'] as String,
        author: m['author'] as String? ?? '',
        genre: m['genre'] as String? ?? '',
        description: m['description'] as String? ?? '',
        coverPath: m['coverPath'] as String?,
        status: (m['status'] as int?) ?? 0,
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
        updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
      );

  Book copyWith({
    String? title,
    String? author,
    String? genre,
    String? description,
    String? coverPath,
    int? status,
    DateTime? updatedAt,
  }) =>
      Book(
        id: id,
        title: title ?? this.title,
        author: author ?? this.author,
        genre: genre ?? this.genre,
        description: description ?? this.description,
        coverPath: coverPath ?? this.coverPath,
        status: status ?? this.status,
        createdAt: createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
