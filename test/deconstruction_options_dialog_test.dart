import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/data/models/ai_config.dart';
import 'package:moxiap/features/deconstruct/deconstruction_screen.dart';
import 'package:moxiap/providers/app_providers.dart';

AiConfig _config() => AiConfig(
      id: 'cfg',
      name: '测试模型',
      baseUrl: 'https://example.test/v1',
      apiKey: 'sk-test',
      model: 'test-model',
    );

Widget _app() => ProviderScope(
      overrides: [
        defaultAiConfigProvider.overrideWith((ref) async => _config()),
      ],
      child: MaterialApp(
        theme: MoxiapTheme.light,
        home: const DeconstructionScreen(),
      ),
    );

/// 从「粘贴文本」进入拆分设置弹窗，返回后停在弹窗上。
Future<void> _openSettingsDialog(WidgetTester tester) async {
  await tester.tap(find.text('粘贴文本').first);
  await tester.pumpAndSettle();

  final fields = find.byType(TextField);
  await tester.enterText(fields.first, '长夜行');
  await tester.enterText(
    fields.last,
    List.generate(30, (i) => '第${i + 1}章 夜行\n\n' + ('正文内容。' * 400)).join('\n\n'),
  );
  await tester.pumpAndSettle();

  await tester.tap(find.text('开始拆解'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('开始拆解前可选择自动 / 自定义段数 / 按卷', (tester) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openSettingsDialog(tester);

    expect(find.text('拆分方式'), findsOneWidget);
    expect(find.text('按卷拆分'), findsOneWidget);
    expect(find.text('自定义段数'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, '开始拆解'), findsOneWidget);
    expect(find.textContaining('本次约调用模型'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('切换到自定义段数后可选档位并提示覆盖比例', (tester) async {
    tester.view.physicalSize = const Size(1100, 1500);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openSettingsDialog(tester);

    await tester.tap(find.text('自定义段数'));
    await tester.pumpAndSettle();

    expect(find.text('分段数'), findsOneWidget);
    // 默认按建议段数预选，至少有一个档位被选中。
    final selected = tester
        .widgetList<ChoiceChip>(find.byType(ChoiceChip))
        .where((chip) => chip.selected)
        .length;
    expect(selected, greaterThanOrEqualTo(1));
    expect(find.textContaining('全文按 3600 字连续切成'), findsOneWidget);

    final lastPreset = find.text('30').last;
    await tester.ensureVisible(lastPreset);
    await tester.pumpAndSettle();
    await tester.tap(lastPreset);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('导入后自动识别目录，可按目录勾选分析范围', (tester) async {
    tester.view.physicalSize = const Size(1100, 1600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openSettingsDialog(tester);

    expect(find.text('目录'), findsOneWidget);
    expect(find.textContaining('已选 30 / 30 章'), findsOneWidget);
    expect(find.text('第1章 夜行'), findsOneWidget);

    // 全不选后不能开始；前 10 章可以恢复。
    await tester.tap(find.text('全不选'));
    await tester.pumpAndSettle();
    expect(find.textContaining('还没有选择章节'), findsOneWidget);
    final start = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始拆解'),
    );
    expect(start.onPressed, isNull);

    await tester.tap(find.text('前 10 章'));
    await tester.pumpAndSettle();
    expect(find.textContaining('已选 10 / 30 章'), findsOneWidget);
    final enabled = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '开始拆解'),
    );
    expect(enabled.onPressed, isNotNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('窄屏下拆分弹窗仍可滚动且不溢出', (tester) async {
    tester.view.physicalSize = const Size(380, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    await tester.pumpWidget(_app());
    await tester.pumpAndSettle();
    await _openSettingsDialog(tester);

    expect(find.text('拆分方式'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
