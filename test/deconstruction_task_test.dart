import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/data/app_repository.dart';
import 'package:moxiap/data/models/ai_config.dart';
import 'package:moxiap/data/models/deconstruction_source.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_models.dart';
import 'package:moxiap/domain/deconstruct/deconstruction_options.dart';
import 'package:moxiap/features/deconstruct/deconstruction_screen.dart';
import 'package:moxiap/providers/app_providers.dart';
import 'package:moxiap/providers/deconstruction_controller.dart';
import 'package:moxiap/services/ai_service.dart';
import 'package:moxiap/services/deconstruction_service.dart';

DeconstructionResult _result() => DeconstructionResult.fromAiJson(
      {
        'title': '长夜行',
        'genre': '东方玄幻',
        'oneLiner': '边城少年为寻师父踏入修行界。',
        'characters': [
          {'name': '沈砚', 'role': '主角', 'personality': '执拗'},
        ],
        'mainPlot': [
          {'stage': '开端', 'title': '边城惊变', 'summary': '师父失踪。'},
        ],
      },
      id: 'test-result',
      sourceName: '长夜行.txt',
      sourceChars: 12000,
      createdAt: DateTime(2026, 1, 1),
    );

ExtractedText _source() => ExtractedText(
      text: '第一章 边城惊变\n\n' * 40,
      sourceName: '长夜行.txt',
    );

AiConfig _config() => AiConfig(
      id: 'cfg',
      name: '测试模型',
      baseUrl: 'https://example.test/v1',
      apiKey: 'sk-test',
      model: 'test-model',
    );

/// 卡在 [gate] 上的假服务：模拟「正在拆解」的中间态，便于测试切页面。
class _FakeService extends DeconstructionService {
  _FakeService(this.gate) : super(AiService(AppRepository()));

  final Completer<void> gate;

  @override
  Future<DeconstructionResult> analyze({
    required String text,
    required String sourceName,
    required AiConfig config,
    required String userId,
    DeconstructOptions options = const DeconstructOptions(),
    void Function(String status, double progress)? onProgress,
    bool Function()? isCancelled,
  }) async {
    onProgress?.call('提炼第 1/2 段 · 第一章 边城惊变', .3);
    await gate.future;
    if (isCancelled?.call() ?? false) throw const DeconstructionCancelled();
    onProgress?.call('完成', 1);
    return _result();
  }
}

class _Host extends ConsumerStatefulWidget {
  const _Host({super.key});

  @override
  ConsumerState<_Host> createState() => _HostState();
}

class _HostState extends ConsumerState<_Host> {
  bool _showDeconstruct = true;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: _showDeconstruct
          ? const DeconstructionScreen()
          : const Center(child: Text('其他板块')),
    );
  }

  void switchAway() => setState(() => _showDeconstruct = false);
  void switchBack() => setState(() => _showDeconstruct = true);
}

void main() {
  testWidgets('切到其他板块后拆解继续，返回时能看到结果', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final gate = Completer<void>();
    final hostKey = GlobalKey<_HostState>();
    final container = ProviderContainer(
      overrides: [
        deconstructionServiceProvider.overrideWithValue(_FakeService(gate)),
        currentUserProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: MoxiapTheme.light, home: _Host(key: hostKey)),
      ),
    );

    // 直接启动任务，跳过文件选择器。
    unawaited(
      container
          .read(deconstructionControllerProvider.notifier)
          .start(_source(), config: _config()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));

    expect(find.text('正在拆解'), findsOneWidget);
    expect(find.textContaining('提炼第 1/2 段'), findsOneWidget);

    // 切走：页面销毁，但任务不能跟着没。
    hostKey.currentState!.switchAway();
    await tester.pump();
    expect(find.text('其他板块'), findsOneWidget);
    expect(find.text('正在拆解'), findsNothing);
    expect(container.read(deconstructionControllerProvider).running, isTrue);

    // 后台跑完。
    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    final task = container.read(deconstructionControllerProvider);
    expect(task.phase, DeconstructionPhase.done);
    expect(task.result?.title, '长夜行');

    // 回到拆书页，结果还在。
    hostKey.currentState!.switchBack();
    await tester.pumpAndSettle();
    expect(find.text('《长夜行》'), findsOneWidget);
  });

  testWidgets('点「停止」后任务标记为已取消，不显示成失败', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1200, 900));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    final gate = Completer<void>();
    final container = ProviderContainer(
      overrides: [
        deconstructionServiceProvider.overrideWithValue(_FakeService(gate)),
        currentUserProvider.overrideWith((ref) async => null),
      ],
    );
    addTearDown(container.dispose);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(theme: MoxiapTheme.light, home: const _Host()),
      ),
    );

    unawaited(
      container
          .read(deconstructionControllerProvider.notifier)
          .start(_source(), config: _config()),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.text('正在拆解'), findsOneWidget);

    await tester.tap(find.text('停止'));
    await tester.pump();
    expect(find.text('正在停止…'), findsOneWidget);

    gate.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));

    final task = container.read(deconstructionControllerProvider);
    expect(task.phase, DeconstructionPhase.cancelled);
    expect(find.text('拆解失败'), findsNothing);
  });
}
