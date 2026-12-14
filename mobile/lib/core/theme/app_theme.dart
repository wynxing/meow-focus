import 'package:flutter/material.dart';

class AppTheme {
  static const Color creamBackground = Color(0xFFFFF8F0);
  static const Color warmOrange = Color(0xFFFF9B6A);
  static const Color cocoaText = Color(0xFF4A382E);

  static ThemeData get warmTheme => ThemeData(
        useMaterial3: true,
        scaffoldBackgroundColor: creamBackground,
        colorScheme: ColorScheme.fromSeed(
          seedColor: warmOrange,
          surface: creamBackground,
        ),
        textTheme: const TextTheme(
          bodyMedium: TextStyle(color: cocoaText),
        ),
      );
}
