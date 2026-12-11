import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import 'editor_prefs.dart' show EditorPaper;

/// 阅读器的背景与字号偏好。背景复用码字界面的四套配色（宣纸/护眼绿/暖米/夜间）。
class ReaderPrefs {
  final EditorPaper paper;
  final double fontSize;
  final double lineHeight;

  const ReaderPrefs({
    this.paper = EditorPaper.paper,
    this.fontSize = 16,
    this.lineHeight = 2.0,
  });

  static const double minFontSize = 13;
  static const double maxFontSize = 28;

  ReaderPrefs copyWith({
    EditorPaper? paper,
    double? fontSize,
    double? lineHeight,
  }) =>
      ReaderPrefs(
        paper: paper ?? this.paper,
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
      );
}

class ReaderPrefsNotifier extends StateNotifier<ReaderPrefs> {
  ReaderPrefsNotifier() : super(const ReaderPrefs()) {
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final paperName = prefs.getString(AppConstants.prefReaderPaper);
    state = ReaderPrefs(
      paper: EditorPaper.values.firstWhere(
        (p) => p.name == paperName,
        orElse: () => state.paper,
      ),
      fontSize: (prefs.getDouble(AppConstants.prefReaderFontSize) ??
              state.fontSize)
          .clamp(ReaderPrefs.minFontSize, ReaderPrefs.maxFontSize),
    );
  }

  Future<void> update(ReaderPrefs value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefReaderPaper, value.paper.name);
    await prefs.setDouble(AppConstants.prefReaderFontSize, value.fontSize);
  }
}

final readerPrefsProvider =
    StateNotifierProvider<ReaderPrefsNotifier, ReaderPrefs>(
        (ref) => ReaderPrefsNotifier());
