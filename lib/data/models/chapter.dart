class Chapter {
  final String id;
  final String bookId;
  final String title;
  final String content;
  final int orderIndex;
  final DateTime updatedAt;

  Chapter({
    required this.id,
    required this.bookId,
    required this.title,
    this.content = '',
    required this.orderIndex,
    required this.updatedAt,
  });

  int get wordCount => content.replaceAll(RegExp(r'\s'), '').length;

  Map<String, dynamic> toMap() => {
        'id': id,
        'bookId': bookId,
        'title': title,
        'content': content,
        'orderIndex': orderIndex,
        'updatedAt': updatedAt.millisecondsSinceEpoch,
      };

  factory Chapter.fromMap(Map<String, dynamic> m) => Chapter(
        id: m['id'] as String,
        bookId: m['bookId'] as String,
        title: m['title'] as String? ?? '',
        content: m['content'] as String? ?? '',
        orderIndex: (m['orderIndex'] as int?) ?? 0,
        updatedAt: DateTime.fromMillisecondsSinceEpoch(m['updatedAt'] as int),
      );

  Chapter copyWith({String? title, String? content, DateTime? updatedAt}) =>
      Chapter(
        id: id,
        bookId: bookId,
        title: title ?? this.title,
        content: content ?? this.content,
        orderIndex: orderIndex,
        updatedAt: updatedAt ?? this.updatedAt,
      );
}
