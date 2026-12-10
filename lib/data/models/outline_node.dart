import '../../core/constants.dart';

class OutlineNode {
  final String id;
  final String bookId;
  final String? parentId;
  final OutlineLevel level;
  final String title;
  final String content;
  final int orderIndex;

  OutlineNode({
    required this.id,
    required this.bookId,
    this.parentId,
    required this.level,
    required this.title,
    this.content = '',
    required this.orderIndex,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'bookId': bookId,
        'parentId': parentId,
        'level': level.value,
        'title': title,
        'content': content,
        'orderIndex': orderIndex,
      };

  factory OutlineNode.fromMap(Map<String, dynamic> m) => OutlineNode(
        id: m['id'] as String,
        bookId: m['bookId'] as String,
        parentId: m['parentId'] as String?,
        level: OutlineLevel.values[(m['level'] as int?) ?? 0],
        title: m['title'] as String? ?? '',
        content: m['content'] as String? ?? '',
        orderIndex: (m['orderIndex'] as int?) ?? 0,
      );

  OutlineNode copyWith(
          {String? title,
          String? content,
          String? parentId,
          int? orderIndex}) =>
      OutlineNode(
        id: id,
        bookId: bookId,
        parentId: parentId ?? this.parentId,
        level: level,
        title: title ?? this.title,
        content: content ?? this.content,
        orderIndex: orderIndex ?? this.orderIndex,
      );
}
