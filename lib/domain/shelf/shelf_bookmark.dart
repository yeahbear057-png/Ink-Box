/// 阅读书签：一本书可以有多条，按章节记录。
class ShelfBookmark {
  final String id;
  final String bookId;

  /// 对应目录里的章节下标（0 起）。
  final int chapterIndex;
  final String chapterTitle;

  /// 书签所在章节的摘录，方便在列表里认出来。
  final String excerpt;
  final int createdAt;

  const ShelfBookmark({
    required this.id,
    required this.bookId,
    required this.chapterIndex,
    required this.chapterTitle,
    this.excerpt = '',
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'bookId': bookId,
        'chapterIndex': chapterIndex,
        'chapterTitle': chapterTitle,
        'excerpt': excerpt,
        'createdAt': createdAt,
      };

  factory ShelfBookmark.fromMap(Map<String, dynamic> map) => ShelfBookmark(
        id: (map['id'] ?? '').toString(),
        bookId: (map['bookId'] ?? '').toString(),
        chapterIndex: (map['chapterIndex'] as num?)?.toInt() ?? 0,
        chapterTitle: (map['chapterTitle'] ?? '').toString(),
        excerpt: (map['excerpt'] ?? '').toString(),
        createdAt: (map['createdAt'] as num?)?.toInt() ?? 0,
      );
}
