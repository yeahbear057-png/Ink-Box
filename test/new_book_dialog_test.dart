import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/core/novel_catalog.dart';
import 'package:moxiap/core/theme.dart';
import 'package:moxiap/features/library/new_book_dialog.dart';

Widget _harness() {
  return MaterialApp(
    theme: MoxiapTheme.light,
    home: Builder(
      builder: (ctx) => Scaffold(
        body: Center(
          child: TextButton(
            onPressed: () => showNewBookDialog(ctx),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
}

Future<void> _openDialog(WidgetTester tester, Size size) async {
  await tester.binding.setSurfaceSize(size);
  addTearDown(() => tester.binding.setSurfaceSize(null));
  await tester.pumpWidget(_harness());
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('新建书籍：类型为下拉、标签可多选', (tester) async {
    await _openDialog(tester, const Size(1024, 900));

    expect(find.text('小说类型'), findsWidgets);
    expect(find.text('玄幻'), findsWidgets);

    await tester.tap(find.text('选择标签'));
    await tester.pumpAndSettle();
    expect(find.text('题材流派'), findsOneWidget);

    await tester.tap(find.text('重生'));
    await tester.pumpAndSettle();
    expect(find.text('已选 1/6'), findsOneWidget);

    await tester.tap(find.text('确 定'));
    await tester.pumpAndSettle();

    // 弹窗内出现已选标签，且带删除按钮。
    expect(find.text('重生'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('新建书籍：书名为空时不关闭并提示', (tester) async {
    await _openDialog(tester, const Size(1024, 900));

    await tester.tap(find.text('创 建'));
    await tester.pumpAndSettle();

    expect(find.text('书名不能为空'), findsOneWidget);
    expect(find.text('新建书籍'), findsOneWidget);
  });

  testWidgets('窄屏下弹窗不溢出', (tester) async {
    await _openDialog(tester, const Size(360, 720));
    expect(tester.takeException(), isNull);
    expect(find.text('新建书籍'), findsOneWidget);
  });

  test('标签库无重复且分组完整', () {
    final tags = NovelCatalog.allTags;
    expect(tags.toSet().length, tags.length);
    expect(NovelCatalog.tagGroups.length, 4);
    expect(NovelCatalog.maxTags, 6);
    expect(NovelCatalog.search('重生').expand((g) => g.tags), contains('重生'));
  });
}
