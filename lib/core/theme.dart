import 'package:flutter/material.dart';

/// 墨匣品牌视觉：墨色 + 朱砂 + 宣纸。
class MoxiapTheme {
  static const Color ink = Color(0xFF1C1B1A);
  static const Color inkSoft = Color(0xFF4A4744);
  static const Color cinnabar = Color(0xFFB03A2E);
  static const Color cinnabarLight = Color(0xFFD97266);
  static const Color paper = Color(0xFFF7F3EA);
  static const Color paperCard = Color(0xFFFFFCF6);
  static const Color jade = Color(0xFF3E7C69);

  static ThemeData get light => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: cinnabar,
          primary: cinnabar,
          secondary: ink,
          surface: paperCard,
          onSurface: ink,
        ),
        scaffoldBackgroundColor: paper,
        appBarTheme: const AppBarTheme(
          backgroundColor: paper,
          foregroundColor: ink,
          surfaceTintColor: Colors.transparent,
          centerTitle: false,
        ),
        cardTheme: CardThemeData(
          color: paperCard,
          elevation: 1,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFFE6DFD2)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
          filled: true,
          fillColor: Colors.white,
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: cinnabar,
            foregroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          ),
        ),
      );

  static ThemeData get dark => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: cinnabarLight,
          primary: cinnabarLight,
          secondary: Colors.white70,
          surface: const Color(0xFF232120),
          onSurface: const Color(0xFFF2EDE4),
          brightness: Brightness.dark,
        ),
        scaffoldBackgroundColor: const Color(0xFF171615),
        appBarTheme: const AppBarTheme(
          backgroundColor: Color(0xFF171615),
          foregroundColor: Color(0xFFF2EDE4),
          surfaceTintColor: Colors.transparent,
        ),
        cardTheme: CardThemeData(
          color: const Color(0xFF232120),
          elevation: 1,
          surfaceTintColor: Colors.transparent,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: const BorderSide(color: Color(0xFF3A3633)),
          ),
        ),
        inputDecorationTheme: InputDecorationTheme(
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
}
