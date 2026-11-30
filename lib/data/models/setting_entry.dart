import '../../core/constants.dart';

class SettingEntry {
  final String id;
  final String bookId;
  final SettingCategory category;
  final String name;
  final String content;
  final DateTime createdAt;

  SettingEntry({
    required this.id,
    required this.bookId,
    required this.category,
    required this.name,
    required this.content,
    required this.createdAt,
  });

  Map<String, dynamic> toMap() => {
        'id': id,
        'bookId': bookId,
        'category': category.index,
        'name': name,
        'content': content,
        'createdAt': createdAt.millisecondsSinceEpoch,
      };

  factory SettingEntry.fromMap(Map<String, dynamic> m) => SettingEntry(
        id: m['id'] as String,
        bookId: m['bookId'] as String,
        category: SettingCategory.values[(m['category'] as int?) ?? 0],
        name: m['name'] as String? ?? '',
        content: m['content'] as String? ?? '',
        createdAt: DateTime.fromMillisecondsSinceEpoch(m['createdAt'] as int),
      );
}
