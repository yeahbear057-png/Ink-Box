class AiConfig {
  final String id;

  /// 归属账号：每个账号维护自己的 API Key。
  final String userId;
  final String name;
  final String baseUrl;
  final String apiKey;
  final String model;
  final int maxTokens;
  final double temperature;
  final bool isDefault;

  AiConfig({
    required this.id,
    this.userId = '',
    required this.name,
    required this.baseUrl,
    required this.apiKey,
    required this.model,
    this.maxTokens = 2048,
    this.temperature = 0.8,
    this.isDefault = false,
  });

  /// OpenAI 兼容端点，末尾不带斜杠。可填混元 / DeepSeek / OpenAI 等。
  String get chatEndpoint {
    final base = baseUrl.trim().replaceAll(RegExp(r'/+$'), '');
    return '$base/chat/completions';
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'userId': userId,
        'name': name,
        'baseUrl': baseUrl,
        'apiKey': apiKey,
        'model': model,
        'maxTokens': maxTokens,
        'temperature': temperature,
        'isDefault': isDefault ? 1 : 0,
      };

  factory AiConfig.fromMap(Map<String, dynamic> m) => AiConfig(
        id: m['id'] as String,
        userId: m['userId'] as String? ?? '',
        name: m['name'] as String? ?? '',
        baseUrl: m['baseUrl'] as String? ?? '',
        apiKey: m['apiKey'] as String? ?? '',
        model: m['model'] as String? ?? '',
        maxTokens: (m['maxTokens'] as int?) ?? 2048,
        temperature: (m['temperature'] as num?)?.toDouble() ?? 0.8,
        isDefault: (m['isDefault'] as int?) == 1,
      );

  AiConfig copyWith({
    String? name,
    String? baseUrl,
    String? apiKey,
    String? model,
    int? maxTokens,
    double? temperature,
    bool? isDefault,
    String? userId,
  }) =>
      AiConfig(
        id: id,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        baseUrl: baseUrl ?? this.baseUrl,
        apiKey: apiKey ?? this.apiKey,
        model: model ?? this.model,
        maxTokens: maxTokens ?? this.maxTokens,
        temperature: temperature ?? this.temperature,
        isDefault: isDefault ?? this.isDefault,
      );
}
