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
import 'core/widget/widget_projection.dart';
import 'core/widget/widget_snapshot_bridge.dart';
import 'core/notifications/quiet_notification_controller.dart';
import 'core/notifications/quiet_notification_policy.dart';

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
  WidgetSnapshotPublisher? _widgetPublisher;
  AndroidWidgetRouteBridge? _widgetRoutes;
  bool _widgetRouteReady = false;
  QuietNotificationController? _notifications;
  StreamSubscription<CompanionNudgeSignal>? _nudgeSubscription;

  bool _isNotificationBackground(AppLifecycleState? lifecycle) =>
      lifecycle == AppLifecycleState.paused ||
      lifecycle == AppLifecycleState.hidden;

  void _publishWidget({bool force = false}) {
    final publisher = _widgetPublisher;
    if (!mounted || publisher == null) return;
    final snapshot = projectCurrentWidget(
      ref.read(appControllerProvider.notifier),
      ref.read(focusTimerProvider.notifier),
      now: DateTime.now(),
    );
    unawaited(publisher.update(snapshot, force: force));
  }

  Future<void> _consumeWidgetRoute() async {
    final bridge = _widgetRoutes;
    if (!mounted || !_widgetRouteReady || bridge == null) return;
    final route = await bridge.consumeLaunchRoute();
    if (mounted && route != null) {
      // The widget only opens an existing sibling tab; no timer mutation.
      appRouter.go(route);
    }
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Instantiate the timer independent of the focus tab, so recovery also
    // runs when the user relaunches into the room.
    ref.read(focusTimerProvider.notifier);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      final notifications = ref.read(quietNotificationProvider.notifier);
      _notifications = notifications;
      unawaited(notifications.clearVisible());
      notifications.bindScope(
        ref.read(appControllerProvider.notifier).currentReminderScope,
      );
      notifications.setBackground(
        _isNotificationBackground(WidgetsBinding.instance.lifecycleState),
      );
      ref.listenManual(appControllerProvider, (_, __) {
        notifications.bindScope(
          ref.read(appControllerProvider.notifier).currentReminderScope,
        );
      });
      _nudgeSubscription = ref
          .read(appControllerProvider.notifier)
          .companionNudges
          .listen((signal) => unawaited(notifications.companionNudge(signal)));
      ref.listenManual(focusTimerProvider, (previous, next) {
        final signal = next.notificationCompletion;
        if (signal != null &&
            !identical(signal, previous?.notificationCompletion)) {
          unawaited(notifications.completion(signal));
        }
      });
      final publisher = WidgetSnapshotPublisher(
        const AndroidWidgetSnapshotSink(),
      );
      _widgetPublisher = publisher;
      final routes = const AndroidWidgetRouteBridge();
      _widgetRoutes = routes;
      // Preserve the clear barrier before any subsequently verified state.
      unawaited(publisher.update(null, force: true));
      ref.listenManual(appControllerProvider, (_, __) => _publishWidget());
      ref.listenManual(focusTimerProvider, (_, __) => _publishWidget());
      routes.listen(_consumeWidgetRoute);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _widgetRouteReady = true;
        _publishWidget(force: true);
        unawaited(_consumeWidgetRoute());
      });
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _widgetRoutes?.listen(null);
    _widgetRouteReady = false;
    _widgetRoutes = null;
    _widgetPublisher = null;
    _notifications = null;
    unawaited(_nudgeSubscription?.cancel());
    _nudgeSubscription = null;
    // Normal app close keeps its last trustworthy observation in the widget.
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _notifications?.setBackground(_isNotificationBackground(state));
    if (state == AppLifecycleState.resumed) {
      unawaited(_consumeWidgetRoute());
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
    if (!mounted) return;
    await ref.read(focusTimerProvider.notifier).recover();
    if (!mounted) return;
    // Reuse one foreground refresh for the shared home (including cat
    // keepsakes) and the widget. Realtime may have missed a companion's
    // completion while the app was backgrounded; never poll for gifts.
    final bridge = _widgetRoutes;
    final before = ref.read(appControllerProvider);
    final paired = before.isOnline && before.isPaired && !before.unbindCooling;
    final hasWidgets = !paired && bridge != null && await bridge.hasWidgets();
    if (mounted &&
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed) {
      final current = ref.read(appControllerProvider);
      if (current.isOnline &&
          ((current.isPaired && !current.unbindCooling) ||
              (hasWidgets && current.secureAccount))) {
        await controller.syncFromServer();
      }
    }
    if (mounted) _publishWidget(force: true);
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
