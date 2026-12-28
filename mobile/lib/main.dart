import 'dart:async';

import 'package:flutter/foundation.dart';
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'core/providers/app_providers.dart';
import 'core/account/account_vault.dart';
import 'core/router/app_router.dart';
import 'core/storage/session_storage.dart';
import 'core/theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  LicenseRegistry.addLicense(() async* {
    final license = await rootBundle.loadString('assets/fonts/OFL.txt');
    yield LicenseEntryWithLineBreaks(const [
      'MeowSans (Noto Sans SC subset)',
    ], license);
  });
  final prefs = await SharedPreferences.getInstance();
  runApp(
    ProviderScope(
      overrides: [
        accountVaultProvider.overrideWithValue(const AndroidAccountVault()),
        sessionStorageProvider.overrideWithValue(
          SharedPreferencesSessionStorage(prefs),
        ),
      ],
      child: const MeowFocusApp(),
    ),
  );
}

class MeowFocusApp extends ConsumerStatefulWidget {
  const MeowFocusApp({super.key});

  @override
  ConsumerState<MeowFocusApp> createState() => _MeowFocusAppState();
}

class _MeowFocusAppState extends ConsumerState<MeowFocusApp>
    with WidgetsBindingObserver {
  final _messengerKey = GlobalKey<ScaffoldMessengerState>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Instantiate the timer independent of the focus tab, so recovery also
    // runs when the user relaunches into the room.
    ref.read(focusTimerProvider.notifier);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      unawaited(_resumeAccountAndFocus());
    }
  }

  Future<void> _resumeAccountAndFocus() async {
    final controller = ref.read(appControllerProvider.notifier);
    final saved = controller.storage.load();
    if (saved.secureAccount &&
        saved.isOnline &&
        !ref.read(appControllerProvider).isOnline) {
      await controller.restoreSession();
    }
    if (mounted) await ref.read(focusTimerProvider.notifier).recover();
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(focusTimerProvider, (previous, next) {
      if (next.completedNotice != null &&
          next.completedNotice != previous?.completedNotice &&
          appRouter.routeInformationProvider.value.uri.path != '/focus') {
        _messengerKey.currentState?.showSnackBar(
          SnackBar(content: Text(next.completedNotice!)),
        );
      }
    });
    return MaterialApp.router(
      title: '喵时 MeowFocus',
      scaffoldMessengerKey: _messengerKey,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.warmTheme,
      routerConfig: appRouter,
    );
  }
}
