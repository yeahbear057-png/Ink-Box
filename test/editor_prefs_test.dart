import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:moxiap/features/editor/first_line_indent.dart';
import 'package:moxiap/providers/editor_prefs.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('首行缩进给每段补两个全角空格，且可重复执行', () {
    const text = '第一段。\n\n第二段。\n　已经缩进的一段。';
    final once = applyFirstLineIndent(text);

    expect(once, '　　第一段。\n\n　　第二段。\n　已经缩进的一段。');
    expect(applyFirstLineIndent(once), once, reason: '重复执行不应叠加空格');
  });

  test('回车后自动补缩进，光标停在新段开头', () {
    const formatter = FirstLineIndentFormatter();
    final result = formatter.formatEditUpdate(
      const TextEditingValue(text: '第一段。'),
      const TextEditingValue(
        text: '第一段。\n',
        selection: TextSelection.collapsed(offset: 5),
      ),
    );

    expect(result.text, '第一段。\n　　');
    expect(result.selection.baseOffset, 7);
  });

  test('行中回车同样缩进，已有缩进则不重复插入', () {
    const formatter = FirstLineIndentFormatter();
    final mid = formatter.formatEditUpdate(
      const TextEditingValue(text: '前半后半'),
      const TextEditingValue(
        text: '前半\n后半',
        selection: TextSelection.collapsed(offset: 3),
      ),
    );
    expect(mid.text, '前半\n　　后半');

    final again = formatter.formatEditUpdate(
      const TextEditingValue(text: '前半\n'),
      const TextEditingValue(
        text: '前半\n　',
        selection: TextSelection.collapsed(offset: 4),
      ),
    );
    expect(again.text, '前半\n　');
  });

  test('码字偏好写入本地并可恢复', () async {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final notifier = container.read(editorPrefsProvider.notifier);

    await notifier.update(const EditorPrefs(
      fontSize: 20,
      lineHeight: 2.2,
      paper: EditorPaper.night,
      serif: false,
      indent: false,
    ));

    final restored = ProviderContainer();
    addTearDown(restored.dispose);
    restored.read(editorPrefsProvider.notifier); // 触发异步加载
    await Future<void>.delayed(const Duration(milliseconds: 50));
    final prefs = restored.read(editorPrefsProvider);
    expect(prefs.fontSize, 20);
    expect(prefs.lineHeight, 2.2);
    expect(prefs.paper, EditorPaper.night);
    expect(prefs.serif, isFalse);
    expect(prefs.indent, isFalse);
  });
}
