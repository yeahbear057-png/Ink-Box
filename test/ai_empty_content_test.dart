import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:moxiap/data/app_repository.dart';
import 'package:moxiap/data/models/ai_config.dart';
import 'package:moxiap/services/ai_service.dart';
import 'package:moxiap/services/deconstruction_service.dart';

AiConfig _config() => AiConfig(
      id: 'cfg',
      name: '测试模型',
      baseUrl: 'https://example.test/v1',
      apiKey: 'sk-test',
      model: 'test-model',
      maxTokens: 2048,
    );

AiService _serviceReturning(Map<String, dynamic> body) => AiService(
      AppRepository(),
      client: MockClient((_) async => http.Response(
            jsonEncode(body),
            200,
            headers: {'content-type': 'application/json; charset=utf-8'},
          )),
    );

/// 记录每次请求，供断言使用。
class _Req {
  _Req({required this.system, required this.user, required this.maxTokens});

  final String system;
  final String user;
  final int maxTokens;

  bool get isChunk => user.contains('【原文】');
  bool get isSummary => user.contains('请严格按下面的 JSON 结构输出');
}

class _ScriptedAi extends AiService {
  _ScriptedAi(this.handler) : super(AppRepository());

  final AiResult Function(_Req req) handler;
  final List<_Req> calls = [];

  @override
  Future<AiResult> chat({
    required AiConfig config,
    required List<ChatMessage> messages,
    required String userId,
    int? maxTokens,
    double? temperature,
  }) async {
    final req = _Req(
      system: messages.first.content,
      user: messages.last.content,
      maxTokens: maxTokens ?? 0,
    );
    calls.add(req);
    return handler(req);
  }
}

const _summaryJson = '{"title":"长夜行","genre":"东方玄幻",'
    '"characters":[{"name":"沈砚","role":"主角","personality":"执拗"}],'
    '"mainPlot":[{"stage":"开端","title":"边城惊变","summary":"师父失踪，少年出城。"}]}';

String _longText() => '第一章 边城惊变\n\n' * 60;

void main() {
  group('AiService 空正文', () {
    test('思考链吃满预算时抛出可诊断的异常', () async {
      final service = _serviceReturning({
        'choices': [
          {
            'message': {'content': '', 'reasoning_content': '让我先想一想……'},
            'finish_reason': 'length',
          }
        ],
      });

      await expectLater(
        service.chat(
          config: _config(),
          messages: [ChatMessage.user('你好')],
          userId: 'u1',
          maxTokens: 1500,
        ),
        throwsA(
          isA<AiEmptyResponse>()
              .having((e) => e.reasoningOnly, 'reasoningOnly', isTrue)
              .having((e) => e.finishReason, 'finishReason', 'length')
              .having((e) => e.message, 'message', contains('思维链')),
        ),
      );
    });

    test('finish_reason=length 但没有思考内容时提示截断', () async {
      final service = _serviceReturning({
        'choices': [
          {
            'message': {'content': '   '},
            'finish_reason': 'length',
          }
        ],
      });

      await expectLater(
        service.chat(
          config: _config(),
          messages: [ChatMessage.user('你好')],
          userId: 'u1',
          maxTokens: 800,
        ),
        throwsA(isA<AiEmptyResponse>()
            .having((e) => e.message, 'message', contains('截断'))),
      );
    });

    test('多模态分段数组的 content 也能读成文本', () async {
      final service = _serviceReturning({
        'choices': [
          {
            'message': {
              'content': [
                {'type': 'text', 'text': '前半段'},
                {'type': 'text', 'text': '后半段'},
              ]
            },
            'finish_reason': 'stop',
          }
        ],
      });

      final result = await service.chat(
        config: _config(),
        messages: [ChatMessage.user('你好')],
        userId: 'u1',
      );
      expect(result.content, '前半段后半段');
      expect(result.truncated, isFalse);
    });
  });

  group('拆书分段重试', () {
    test('首轮空正文会自动重试并拿到笔记', () async {
      var chunkCalls = 0;
      final ai = _ScriptedAi((req) {
        if (req.isChunk) {
          chunkCalls++;
          if (chunkCalls == 1) {
            return const AiResult(content: '');
          }
          return const AiResult(content: '【人物】沈砚｜主角｜执拗｜夜闯城门');
        }
        return const AiResult(content: _summaryJson);
      });

      final result = await DeconstructionService(ai).analyze(
        text: _longText(),
        sourceName: '长夜行.txt',
        config: _config(),
        userId: 'u1',
      );

      expect(chunkCalls, 2, reason: '空正文应当重试一次');
      expect(result.title, '长夜行');
      // 重试时压低输入长度并调整预算，避免同样的失败重演。
      final retry = ai.calls.where((c) => c.isChunk).last;
      expect(retry.user, contains('不要输出思考过程'));
    });

    test('分段全失败时不放弃，改用原文摘录直接汇总', () async {
      final ai = _ScriptedAi((req) {
        if (req.isChunk) return const AiResult(content: '');
        return const AiResult(content: _summaryJson);
      });

      final result = await DeconstructionService(ai).analyze(
        text: _longText(),
        sourceName: '长夜行.txt',
        config: _config(),
        userId: 'u1',
      );

      final summary = ai.calls.firstWhere((c) => c.isSummary);
      expect(summary.user, contains('分段提炼未能完成'));
      expect(result.title, '长夜行');
    });

    test('全都返回空时给出具体原因，而不是「检查网络」', () async {
      final ai = _ScriptedAi((req) => const AiResult(content: ''));

      await expectLater(
        DeconstructionService(ai).analyze(
          text: _longText(),
          sourceName: '长夜行.txt',
          config: _config(),
          userId: 'u1',
        ),
        throwsA(isA<AiException>()
            .having((e) => e.message, 'message', isNot(contains('请检查 AI 配置或网络')))),
      );
    });
  });
}
