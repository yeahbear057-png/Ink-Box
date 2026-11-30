class UsageRecord {
  final String id;
  final String userId;
  final String date; // yyyy-MM-dd
  final int promptTokens;
  final int completionTokens;
  final String model;

  UsageRecord({
    required this.id,
    required this.userId,
    required this.date,
    required this.promptTokens,
    required this.completionTokens,
    required this.model,
  });

  int get totalTokens => promptTokens + completionTokens;

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'date': date,
        'promptTokens': promptTokens,
        'completionTokens': completionTokens,
        'model': model,
      };

  factory UsageRecord.fromMap(Map<String, dynamic> m) => UsageRecord(
        id: m['id'] as String,
        userId: m['userId'] as String,
        date: m['date'] as String,
        promptTokens: (m['promptTokens'] as int?) ?? 0,
        completionTokens: (m['completionTokens'] as int?) ?? 0,
        model: m['model'] as String? ?? '',
      );
}
