import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../data/app_repository.dart';
import '../data/models/ai_config.dart';
import '../data/models/usage_record.dart';

class ChatMessage {
  final String role;
  final String content;

  ChatMessage.system(this.content) : role = 'system';
  ChatMessage.user(this.content) : role = 'user';
  ChatMessage.assistant(this.content) : role = 'assistant';

  Map<String, dynamic> toJson() => {'role': role, 'content': content};
}

class AiResult {
  final String content;
  final int promptTokens;
  final int completionTokens;

  const AiResult({
    required this.content,
    this.promptTokens = 0,
    this.completionTokens = 0,
  });
}

class AiException implements Exception {
  final String message;
  AiException(this.message);

  @override
  String toString() => 'AI 服务异常：$message';
}

/// OpenAI 兼容协议 AI 客户端：用户自带 API Key，可对接任意兼容端点。
class AiService {
  final AppRepository _repo;
  final http.Client _client;

  AiService(this._repo, {http.Client? client}) : _client = client ?? http.Client();

  Future<AiResult> chat({
    required AiConfig config,
    required List<ChatMessage> messages,
    required String userId,
    int? maxTokens,
    double? temperature,
  }) async {
    late final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(config.chatEndpoint),
            headers: _headers(config),
            body: jsonEncode(_body(
              config,
              messages,
              maxTokens: maxTokens,
              temperature: temperature,
              stream: false,
            )),
          )
          .timeout(const Duration(seconds: 180));
    } catch (e) {
      throw AiException('网络请求失败：$e');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw AiException(_errorText(response));
    }

    final Map<String, dynamic> data;
    try {
      data = jsonDecode(response.body) as Map<String, dynamic>;
    } catch (_) {
      throw AiException('响应解析失败：${response.body.substring(0, response.body.length > 200 ? 200 : response.body.length)}');
    }

    final choices = data['choices'] as List? ?? [];
    if (choices.isEmpty) throw AiException('响应中没有 choices');
    final content = (choices.first['message']?['content'] as String?) ?? '';
    final usage = data['usage'] as Map<String, dynamic>?;
    final promptTokens = (usage?['prompt_tokens'] as num?)?.toInt() ?? 0;
    final completionTokens = (usage?['completion_tokens'] as num?)?.toInt() ?? 0;

    await _record(userId, config.model, promptTokens, completionTokens);
    return AiResult(
      content: content,
      promptTokens: promptTokens,
      completionTokens: completionTokens,
    );
  }

  /// 测试连通性：发一条最小请求，把常见错误翻译成可直接执行的提示。
  Future<String> testConnection(AiConfig config) async {
    final watch = Stopwatch()..start();
    late final http.Response response;
    try {
      response = await _client
          .post(
            Uri.parse(config.chatEndpoint),
            headers: _headers(config),
            body: jsonEncode(_body(
              config,
              [ChatMessage.user('你好')],
              stream: false,
              maxTokens: 16,
              temperature: 0,
            )),
          )
          .timeout(const Duration(seconds: 30));
    } catch (e) {
      throw AiException('连不上服务器，请检查网络或代理：$e');
    }
    watch.stop();

    if (response.statusCode >= 200 && response.statusCode < 300) {
      return '连接成功（${watch.elapsedMilliseconds} ms），模型 ${config.model} 可正常调用。';
    }
    throw AiException(_diagnose(response, config));
  }

  /// 把服务端返回的错误翻译成用户能自行动手的结论。
  String _diagnose(http.Response response, AiConfig config) {
    final body = utf8.decode(response.bodyBytes, allowMalformed: true);
    final endpoint = config.chatEndpoint;

    if (response.statusCode == 401 || response.statusCode == 403) {
      if (endpoint.contains('api.hunyuan.cloud.tencent.com')) {
        return '鉴权失败，且域名不匹配。\n'
            'TokenHub 的 Key 要配 https://tokenhub.tencentmaas.com/v1（按量）'
            '或 https://tokenhub.tencentmaas.com/plan/v3（订阅）；\n'
            'api.hunyuan.cloud.tencent.com 是混元旧域名，不认 TokenHub 的 Key。';
      }
      return '鉴权失败：Key 无效、复制不完整，或与当前地域不符。\n'
          '请到 TokenHub → API Key 管理重新点「复制」（不要框选掩码文本），'
          '并确认该 Key 的可访问范围包含 ${config.model}。';
    }
    if (response.statusCode == 404) {
      return '地址或模型名不对。\n'
          'Base URL 只填到 /v1（按量）或 /plan/v3（订阅），不要带 /chat/completions；\n'
          '模型名照抄模型广场详情页的调用名。';
    }
    if (response.statusCode == 429) {
      return '触发限流或额度用尽：稍后重试，或到控制台确认每日额度与限流配置。';
    }
    if (response.statusCode >= 500) {
      return '服务端异常（HTTP ${response.statusCode}），稍后重试；持续失败请换备用域名。';
    }
    return 'HTTP ${response.statusCode}：${_extractMessage(body)}';
  }

  String _extractMessage(String body) {
    try {
      final data = jsonDecode(body) as Map<String, dynamic>;
      final error = data['error'];
      if (error is Map) {
        final msg = error['message_zh'] ?? error['message'];
        if (msg != null) return msg.toString();
      }
    } catch (_) {}
    return body.length > 200 ? body.substring(0, 200) : body;
  }

  /// 流式续写：逐块吐出文本，结束后按字符估算用量记账。
  Stream<String> chatStream({
    required AiConfig config,
    required List<ChatMessage> messages,
    required String userId,
    int? maxTokens,
    double? temperature,
  }) async* {
    final request = http.Request('POST', Uri.parse(config.chatEndpoint))
      ..headers.addAll(_headers(config))
      ..body = jsonEncode(_body(
        config,
        messages,
        maxTokens: maxTokens,
        temperature: temperature,
        stream: true,
      ));

    late final http.StreamedResponse response;
    try {
      response = await _client.send(request).timeout(const Duration(seconds: 30));
    } catch (e) {
      throw AiException('网络请求失败：$e');
    }

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final body = await response.stream.bytesToString();
      throw AiException('HTTP ${response.statusCode}：${body.substring(0, body.length > 300 ? 300 : body.length)}');
    }

    final buffer = StringBuffer();
    await for (final line
        in response.stream.transform(utf8.decoder).transform(const LineSplitter())) {
      if (!line.startsWith('data:')) continue;
      final data = line.substring(5).trim();
      if (data == '[DONE]') break;
      try {
        final json = jsonDecode(data) as Map<String, dynamic>;
        final choices = json['choices'] as List? ?? [];
        if (choices.isEmpty) continue;
        final delta = choices.first['delta'] as Map<String, dynamic>? ?? {};
        final content = delta['content'] as String?;
        if (content != null && content.isNotEmpty) {
          buffer.write(content);
          yield content;
        }
      } catch (_) {
        continue;
      }
    }

    final estimated = (buffer.length / 2).round();
    await _record(userId, config.model, 0, estimated);
  }

  Map<String, String> _headers(AiConfig config) => {
        'Content-Type': 'application/json',
        'Authorization': 'Bearer ${config.apiKey}',
      };

  Map<String, dynamic> _body(
    AiConfig config,
    List<ChatMessage> messages, {
    required bool stream,
    int? maxTokens,
    double? temperature,
  }) =>
      {
        'model': config.model,
        'messages': messages.map((m) => m.toJson()).toList(),
        'max_tokens': maxTokens ?? config.maxTokens,
        'temperature': temperature ?? config.temperature,
        'stream': stream,
      };

  String _errorText(http.Response response) {
    try {
      final data = jsonDecode(response.body) as Map<String, dynamic>;
      final error = data['error'];
      if (error is Map && error['message'] != null) {
        return 'HTTP ${response.statusCode}：${error['message']}';
      }
    } catch (_) {}
    return 'HTTP ${response.statusCode}：${response.body.substring(0, response.body.length > 200 ? 200 : response.body.length)}';
  }

  Future<void> _record(
    String userId,
    String model,
    int promptTokens,
    int completionTokens,
  ) async {
    if (promptTokens == 0 && completionTokens == 0) return;
    await _repo.recordUsage(
      UsageRecord(
        id: _repo.newId(),
        userId: userId,
        date: DateTime.now().toIso8601String().substring(0, 10),
        promptTokens: promptTokens,
        completionTokens: completionTokens,
        model: model,
      ),
    );
  }
}
