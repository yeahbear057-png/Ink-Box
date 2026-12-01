import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

/// 墨匣品牌视觉：宣纸 + 墨 + 朱砂（方案 A · 宣纸书阁）。
class MoxiapTheme {
  // ---------------------------------------------------------------- 色板
  /// 宣纸底色。
  static const Color paper = Color(0xFFF4EEE2);

  /// 侧栏纸色（比正文底略亮）。
  static const Color paperRail = Color(0xFFF7F1E5);
  static const Color paperRailDeep = Color(0xFFF1E9DA);

  /// 卡片（书页）色。
  static const Color paperCard = Color(0xFFFBF6EA);
  static const Color paperCardSoft = Color(0xFFFDF9F0);

  /// 分隔线与纸纹线。
  static const Color paperLine = Color(0xFFE2D6BF);
  static const Color paperLineSoft = Color(0xFFEDE4D1);

  static const Color ink = Color(0xFF1F1A13);
  static const Color inkSoft = Color(0xFF5A5244);
  static const Color inkMuted = Color(0xFF918875);
  static const Color inkFaint = Color(0xFFB0A48D);

  /// 朱砂。
  static const Color cinnabar = Color(0xFFA83B29);
  static const Color cinnabarDeep = Color(0xFF7E2A1C);
  static const Color cinnabarTint = Color(0xFFF0E3CE);

  /// 竹青（次要强调色）。
  static const Color jade = Color(0xFF5A6B52);
  static const Color jadeTint = Color(0xFFE7EBDF);

  // ---------------------------------------------------------------- 字体
  /// 中文衬线栈：Windows 用宋体，macOS 用宋体，其余回落系统 serif。
  static String get serifFamily => switch (defaultTargetPlatform) {
        TargetPlatform.windows => 'SimSun',
        TargetPlatform.macOS || TargetPlatform.iOS => 'Songti SC',
        _ => 'serif',
      };

  static const List<String> serifFallback = [
    'Songti SC',
    'SimSun',
    'Noto Serif CJK SC',
    'Source Han Serif SC',
    'serif',
  ];

  /// 标题/书名用的衬线样式。
  static TextStyle serif({
    double size = 16,
    Color color = ink,
    FontWeight weight = FontWeight.w400,
    double letterSpacing = 1.2,
    double? height,
  }) =>
      TextStyle(
        fontFamily: serifFamily,
        fontFamilyFallback: serifFallback,
        fontSize: size,
        color: color,
        fontWeight: weight,
        letterSpacing: letterSpacing,
        height: height,
      );

  /// 小号提示文字：字距拉开，模拟印刷体。
  static TextStyle caption({Color color = inkMuted, double size = 11.5, double spacing = 1.6}) =>
      TextStyle(fontSize: size, color: color, letterSpacing: spacing);

  // ---------------------------------------------------------------- 主题
  static ThemeData get light {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.light);
    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: cinnabar,
        primary: cinnabar,
        secondary: jade,
        surface: paperCard,
        onSurface: ink,
        surfaceContainerHighest: paperLineSoft,
      ),
      scaffoldBackgroundColor: paper,
      textTheme: _textTheme(base.textTheme),
      dividerTheme: const DividerThemeData(color: paperLineSoft, thickness: 1, space: 1),
      appBarTheme: const AppBarTheme(
        backgroundColor: paper,
        foregroundColor: ink,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        centerTitle: false,
      ),
      cardTheme: CardThemeData(
        color: paperCard,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(3),
          side: const BorderSide(color: paperLine),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: paperCardSoft,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(4)),
        titleTextStyle: serif(size: 17, color: ink, letterSpacing: 2),
        contentTextStyle: const TextStyle(fontSize: 13.5, color: inkSoft, height: 1.7),
      ),
      bottomSheetTheme: const BottomSheetThemeData(
        backgroundColor: paperCardSoft,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: paperCardSoft,
        hintStyle: const TextStyle(color: inkFaint, fontSize: 13, letterSpacing: .5),
        labelStyle: const TextStyle(color: inkMuted, fontSize: 13),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: paperLine),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: paperLine),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: cinnabar, width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: cinnabar,
          foregroundColor: paperCardSoft,
          elevation: 0,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 13, letterSpacing: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: cinnabar,
          side: const BorderSide(color: cinnabar),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
          textStyle: const TextStyle(fontSize: 12.5, letterSpacing: 1.5),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(2)),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: inkSoft,
          textStyle: const TextStyle(fontSize: 13, letterSpacing: 1),
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        backgroundColor: ink,
        contentTextStyle: const TextStyle(color: paperCard, fontSize: 13, letterSpacing: .5),
        behavior: SnackBarBehavior.floating,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: paperCardSoft,
        surfaceTintColor: Colors.transparent,
        textStyle: const TextStyle(fontSize: 13, color: inkSoft),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(3),
          side: const BorderSide(color: paperLine),
        ),
      ),
      sliderTheme: base.sliderTheme.copyWith(
        activeTrackColor: cinnabar,
        thumbColor: cinnabar,
        inactiveTrackColor: paperLine,
      ),
      progressIndicatorTheme: const ProgressIndicatorThemeData(
        color: cinnabar,
        linearTrackColor: paperLineSoft,
      ),
      navigationBarTheme: NavigationBarThemeData(
        backgroundColor: railBg,
        surfaceTintColor: Colors.transparent,
        indicatorColor: cinnabarTint,
        elevation: 0,
        labelTextStyle: WidgetStateProperty.all(
          const TextStyle(fontSize: 11, letterSpacing: 1, color: inkSoft),
        ),
        iconTheme: WidgetStateProperty.resolveWith(
          (states) => IconThemeData(
            size: 21,
            color: states.contains(WidgetState.selected) ? cinnabar : inkMuted,
          ),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thumbColor: WidgetStateProperty.all(const Color(0x33A83B29)),
        thickness: WidgetStateProperty.all(5),
        radius: const Radius.circular(3),
      ),
    );
  }

  static ThemeData get dark {
    final base = ThemeData(useMaterial3: true, brightness: Brightness.dark);
    return base.copyWith(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xFFD97266),
        primary: const Color(0xFFD97266),
        secondary: const Color(0xFF9BB08F),
        surface: const Color(0xFF232120),
        onSurface: const Color(0xFFF2EDE4),
        brightness: Brightness.dark,
      ),
      scaffoldBackgroundColor: const Color(0xFF171615),
      appBarTheme: const AppBarTheme(
        backgroundColor: Color(0xFF171615),
        foregroundColor: Color(0xFFF2EDE4),
        surfaceTintColor: Colors.transparent,
        elevation: 0,
      ),
      cardTheme: CardThemeData(
        color: const Color(0xFF232120),
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(3),
          side: const BorderSide(color: Color(0xFF3A3633)),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        isDense: true,
        filled: true,
        fillColor: const Color(0xFF262321),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFF3A3633)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFF3A3633)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(4),
          borderSide: const BorderSide(color: Color(0xFFD97266), width: 1.2),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFD97266),
          foregroundColor: const Color(0xFF1A1817),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(3)),
        ),
      ),
      navigationBarTheme: const NavigationBarThemeData(
        backgroundColor: Color(0xFF1E1C1B),
        surfaceTintColor: Colors.transparent,
        indicatorColor: Color(0xFF3A2E2A),
        elevation: 0,
      ),
    );
  }

  static const Color railBg = Color(0xFFF7F1E5);

  static TextTheme _textTheme(TextTheme base) => base.copyWith(
        displayLarge: serif(size: 34, color: ink, letterSpacing: 8),
        displayMedium: serif(size: 28, color: ink, letterSpacing: 6),
        headlineMedium: serif(size: 22, color: ink, letterSpacing: 3),
        headlineSmall: serif(size: 18, color: ink, letterSpacing: 2),
        titleLarge: serif(size: 16, color: ink, letterSpacing: 1.6),
        titleMedium: const TextStyle(
          fontSize: 14,
          color: ink,
          fontWeight: FontWeight.w600,
          letterSpacing: .8,
        ),
        bodyLarge: const TextStyle(fontSize: 14, color: inkSoft, height: 1.8, letterSpacing: .3),
        bodyMedium: const TextStyle(fontSize: 13, color: inkSoft, height: 1.75, letterSpacing: .3),
        bodySmall: const TextStyle(fontSize: 11.5, color: inkMuted, letterSpacing: 1),
      );
}
