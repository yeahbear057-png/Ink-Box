import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../core/constants.dart';
import 'editor_prefs.dart' show EditorPaper;

/// 阅读器的背景与字号偏好。背景复用码字界面的四套配色（宣纸/护眼绿/暖米/夜间）。
class ReaderPrefs {
  final EditorPaper paper;
  final double fontSize;
  final double lineHeight;

  /// 段落间距，以字号为单位（0 = 不额外留白，2 = 约两个字高）。
  final double paragraphSpacing;

  /// 自动阅读翻页间隔（秒）。
  final double autoSeconds;

  const ReaderPrefs({
    this.paper = EditorPaper.paper,
    this.fontSize = 16,
    this.lineHeight = 2.0,
    this.paragraphSpacing = 0.8,
    this.autoSeconds = 6,
  });

  static const double minFontSize = 13;
  static const double maxFontSize = 28;
  static const double maxParagraphSpacing = 2.0;

  /// 实际段落留白像素。
  double get paragraphGap => paragraphSpacing * fontSize;

  ReaderPrefs copyWith({
    EditorPaper? paper,
    double? fontSize,
    double? lineHeight,
    double? paragraphSpacing,
    double? autoSeconds,
  }) =>
      ReaderPrefs(
        paper: paper ?? this.paper,
        fontSize: fontSize ?? this.fontSize,
        lineHeight: lineHeight ?? this.lineHeight,
        paragraphSpacing: paragraphSpacing ?? this.paragraphSpacing,
        autoSeconds: autoSeconds ?? this.autoSeconds,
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
      paragraphSpacing:
          (prefs.getDouble(AppConstants.prefReaderParagraphSpacing) ??
                  state.paragraphSpacing)
              .clamp(0.0, ReaderPrefs.maxParagraphSpacing),
      autoSeconds:
          (prefs.getDouble(AppConstants.prefReaderAutoSeconds) ??
                  state.autoSeconds)
              .clamp(2.0, 30.0),
    );
  }

  Future<void> update(ReaderPrefs value) async {
    state = value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(AppConstants.prefReaderPaper, value.paper.name);
    await prefs.setDouble(AppConstants.prefReaderFontSize, value.fontSize);
    await prefs.setDouble(
        AppConstants.prefReaderParagraphSpacing, value.paragraphSpacing);
    await prefs.setDouble(
        AppConstants.prefReaderAutoSeconds, value.autoSeconds);
  }
}

final readerPrefsProvider =
    StateNotifierProvider<ReaderPrefsNotifier, ReaderPrefs>(
        (ref) => ReaderPrefsNotifier());
