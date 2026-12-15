// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/providers/app_providers.dart';
import 'core/router/app_router.dart';
import 'core/storage/session_storage.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        sessionStorageProvider.overrideWithValue(
          SharedPreferencesSessionStorage(prefs),
        ),
      ],
      child: const MeowFocusApp(),
    ),
  );
}

class MeowFocusApp extends StatelessWidget {
  const MeowFocusApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp.router(
      title: '喵时 MeowFocus',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.warmTheme,
      routerConfig: appRouter,
    );
  }
}
