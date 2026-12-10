import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';

/// 码字背景。参考市面写作软件：宣纸、护眼绿、暖米、夜间。
enum EditorPaper {
  paper('宣纸', 0xFFFBF6EA, 0xFF3A332A),
  eyeCare('护眼绿', 0xFFE7EFE2, 0xFF2F3A2C),
  warm('暖米', 0xFFF5EBD7, 0xFF43382A),
  night('夜间', 0xFF1E1C1B, 0xFFE6E0D4);

  final String label;
  final int background;
  final int foreground;

  const EditorPaper(this.label, this.background, this.foreground);

  bool get isDark => this == EditorPaper.night;
}

/// 码字界面的字号、行距、背景、字体与首行缩进偏好。
class EditorPrefs {
  final double fontSize;
  final double lineHeight;
  final EditorPaper paper;
  final bool serif;
  final bool indent;

  const EditorPrefs({
    this.fontSize = 16,
    this.lineHeight = 1.9,
    this.paper = EditorPaper.paper,
    this.serif = true,
    this.indent = true,
  });

  static const double minFontSize = 13;
  static const double maxFontSize = 26;
  static const double minLineHeight = 1.4;
  static const double maxLineHeight = 2.6;

  EditorPrefs copyWith({
    double? fontSize,
    double? lineHeight,
    EditorPaper? paper,
    bool? serif,
    bool? indent,
  }) =>
      EditorPrefs(
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
        paper: paper ?? this.paper,
        serif: serif ?? this.serif,
        indent: indent ?? this.indent,
      );
}

class EditorPrefsNotifier extends StateNotifier<EditorPrefs> {
  EditorPrefsNotifier() : super(const EditorPrefs()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final paperName = prefs.getString(AppConstants.prefEditorPaper);
    state = EditorPrefs(
      fontSize:
          (prefs.getDouble(AppConstants.prefEditorFontSize) ?? state.fontSize)
              .clamp(EditorPrefs.minFontSize, EditorPrefs.maxFontSize),
      lineHeight: (prefs.getDouble(AppConstants.prefEditorLineHeight) ??
              state.lineHeight)
          .clamp(EditorPrefs.minLineHeight, EditorPrefs.maxLineHeight),
      paper: EditorPaper.values.firstWhere(
        (p) => p.name == paperName,
        orElse: () => state.paper,
      ),
      serif: prefs.getBool(AppConstants.prefEditorSerif) ?? state.serif,
      indent: prefs.getBool(AppConstants.prefEditorIndent) ?? state.indent,
    );
  }

  Future<void> update(EditorPrefs value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble(AppConstants.prefEditorFontSize, value.fontSize);
    await prefs.setDouble(AppConstants.prefEditorLineHeight, value.lineHeight);
    await prefs.setString(AppConstants.prefEditorPaper, value.paper.name);
    await prefs.setBool(AppConstants.prefEditorSerif, value.serif);
    await prefs.setBool(AppConstants.prefEditorIndent, value.indent);
  }
}

final editorPrefsProvider =
    StateNotifierProvider<EditorPrefsNotifier, EditorPrefs>(
        (ref) => EditorPrefsNotifier());
