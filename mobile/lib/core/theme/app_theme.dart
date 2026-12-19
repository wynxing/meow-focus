// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

class AppTheme {
  static const Color creamPaper = Color(0xFFF8F5EF);
  static const Color linenWall = Color(0xFFEFEBE2);
  static const Color lightOak = Color(0xFFDECBB7);
  static const Color toastedOak = Color(0xFFCDB8A2);
  static const Color dustyPeach = Color(0xFFE3A68C);
  static const Color honeyGold = Color(0xFFE9C37B);
  static const Color sageGreen = Color(0xFFA8BCA5);
  static const Color warmPencilLine = Color(0xFF9A8B82);
  static const Color cocoaText = Color(0xFF5C4033);
  static const Color lavenderShadow = Color(0xFFDCD9E3);
  static const Color nightSkyBlue = Color(0xFF8C9AB8);

  // 莫比乌斯清线 × Risograph 海报改版色板（docs/ART_STYLE_GUIDE.md v2）
  static const Color risoPaper = Color(0xFFF0E9D7);
  static const Color risoInk = Color(0xFF27242A);
  static const Color risoTerracotta = Color(0xFFC18F79);
  static const Color risoPowderBlue = Color(0xFF88A9BF);
  static const Color risoWarmGrey = Color(0xFFB9AE9F);
  static const Color risoTerracottaDeep = Color(0xFFA9705A);
  static const Color risoNightTint = Color(0xFF33405C);

  static ThemeData get warmTheme => ThemeData(
        useMaterial3: true,
        fontFamily: 'MeowSans',
        scaffoldBackgroundColor: creamPaper,
        cardColor: Colors.white,
        colorScheme: ColorScheme.fromSeed(
          seedColor: dustyPeach,
          surface: creamPaper,
          primary: dustyPeach,
          secondary: sageGreen,
          onSurface: cocoaText,
        ),
        textTheme: const TextTheme(
          headlineSmall: TextStyle(color: cocoaText, fontWeight: FontWeight.w700),
          titleMedium: TextStyle(color: cocoaText, fontWeight: FontWeight.w600),
          bodyMedium: TextStyle(color: cocoaText),
          bodySmall: TextStyle(color: warmPencilLine),
        ),
      );
}
