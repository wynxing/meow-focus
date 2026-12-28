import 'dart:io';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/config/android_manifest_patcher.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/router/app_router.dart';
import 'package:meow_focus/main.dart';
import 'package:meow_focus/core/widget/widget_snapshot.dart';
import 'package:meow_focus/core/widget/widget_snapshot_bridge.dart';

import 'support/ui_test_harness.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'widget destinations permit exactly room or focus and no arbitrary path',
    () {
      expect(widgetDestination('/room'), '/room');
      expect(widgetDestination('/focus'), '/focus');
      for (final invalid in [
        null,
        1,
        ['/focus'],
        '/shop',
        '/focus?start=true',
        'https://example.invalid',
        '/pairing',
        '/focus/finish',
      ]) {
        expect(widgetDestination(invalid), isNull);
      }
    },
  );

  test(
    'actual widget route channel consumes once and validates platform payload',
    () async {
      const channel = MethodChannel('meow_focus/widget');
      final messages = <String>[];
      Object? next = '/focus';
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(channel, (call) async {
        messages.add(call.method);
        if (call.method == 'hasWidgets') return true;
        final value = next;
        next = null;
        return value;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      const bridge = AndroidWidgetRouteBridge();
      expect(await bridge.hasWidgets(), isTrue);
      expect(await bridge.consumeLaunchRoute(), '/focus');
      expect(await bridge.consumeLaunchRoute(), isNull);
      next = '/focus?start=true';
      expect(await bridge.consumeLaunchRoute(), isNull);
      expect(messages, [
        'hasWidgets',
        'consumeLaunchRoute',
        'consumeLaunchRoute',
        'consumeLaunchRoute',
      ]);
    },
  );

  test('manifest registers only a home widget receiver and app-specific permissions, idempotent', () {
    const raw =
        '<manifest xmlns:android="http://schemas.android.com/apk/res/android">'
        '<application android:label="meow_focus"></application></manifest>';
    final patched = patchAndroidManifestXml(raw);
    final receiver = RegExp(r'<receiver[\s\S]*?</receiver>')
        .allMatches(patched)
        .single
        .group(0)!;
    expect(receiver, contains('android:name=".MeowWidgetProvider"'));
    expect(receiver, contains('android:exported="false"'));
    expect(receiver, contains('android.appwidget.action.APPWIDGET_UPDATE'));
    expect(receiver, contains('@xml/meow_widget_info'));
    expect(
      RegExp(r'<uses-permission android:name="([^"]+)"')
          .allMatches(patched)
          .map((m) => m.group(1)),
      [
        'android.permission.INTERNET',
        'android.permission.REQUEST_INSTALL_PACKAGES',
        'android.permission.POST_NOTIFICATIONS',
      ],
    );
    expect(patchAndroidManifestXml(patched), patched);
  });

  test('generated Android templates reference real full-body assets and read-only host layout', () {
    const base = 'tool/android_update';
    final provider = File('$base/MeowWidgetProvider.kt').readAsStringSync();
    final wire = File('$base/WidgetWire.kt').readAsStringSync();
    final layout = File('$base/widget_res/layout/meow_widget.xml')
        .readAsStringSync();
    final info = File('$base/widget_res/xml/meow_widget_info.xml')
        .readAsStringSync();
    expect(provider, contains('noBackupFilesDir'));
    expect(provider, contains('PendingIntent.FLAG_IMMUTABLE'));
    expect(provider, contains('inSampleSize = 4'));
    expect(provider, contains('onDisabled'));
    expect(info, contains('android:widgetCategory="home_screen"'));
    expect(info, contains('android:updatePeriodMillis="1800000"'));
    expect(info, contains('android:resizeMode="horizontal|vertical"'));
    expect(layout, contains('@drawable/meow_widget_paper'));
    for (final id in [
      'meow_widget_root',
      'meow_widget_cat',
      'meow_widget_title',
      'meow_widget_vibe',
      'meow_widget_observed',
      'meow_widget_focus',
    ]) {
      expect(layout, contains('@+id/$id'));
      expect(provider, contains('R.id.$id'));
    }
    for (final breed in widgetBreeds) {
      expect(wire, contains('"$breed"'));
      for (final pose in ['home', 'study']) {
        expect(
          File('assets/images/v2/cats/cat_${breed}_$pose.png').existsSync(),
          isTrue,
        );
      }
    }
    // This guard supplements compilation and projection tests; it is not
    // execution of the Android AppWidget host or a device smoke test.
    expect(provider, isNot(contains('AlarmManager')));
    expect(provider, isNot(contains('startService(')));
    expect(provider, isNot(contains('HttpURLConnection')));
    expect(provider, isNot(contains('startRecoverableFocus')));
  });
  testWidgets(
    'widget intent opens ordinary room/focus tabs in the real root, never starts focus',
    (tester) async {
      const channel = MethodChannel('meow_focus/widget');
      final messenger =
          TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
      final calls = <MethodCall>[];
      Object? pending;
      messenger.setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        if (call.method == 'consumeLaunchRoute') {
          final route = pending;
          pending = null;
          return route;
        }
        if (call.method == 'hasWidgets') return true;
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/room');
      expect(
        calls.where((c) => c.method == 'replaceSnapshot').first.arguments,
        isNull,
      );

      Future<void> signal(Object? route) async {
        pending = route;
        await messenger.handlePlatformMessage(
          channel.name,
          const StandardMethodCodec().encodeMethodCall(
            const MethodCall('routeAvailable'),
          ),
          (_) {},
        );
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pump();
      }

      await signal('/focus');
      expect(appRouter.routeInformationProvider.value.uri.path, '/focus');
      final ctx = tester.element(find.byType(MeowFocusApp));
      final container = ProviderScope.containerOf(ctx, listen: false);
      expect(container.read(focusTimerProvider).isRunning, isFalse);
      expect(container.read(focusTimerProvider).isStarting, isFalse);
      await signal('/focus?start=true');
      expect(appRouter.routeInformationProvider.value.uri.toString(), '/focus');
      await signal('/room');
      expect(appRouter.routeInformationProvider.value.uri.path, '/room');
      expect(appRouter.canPop(), isFalse);

      // A new engine/root can consume the launch route after its first frame.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      pending = '/focus';
      appRouter.go('/room');
      await tester.pumpWidget(buildMeowApp(roomPairedDay()));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump();
      expect(appRouter.routeInformationProvider.value.uri.path, '/focus');
      final coldCtx = tester.element(find.byType(MeowFocusApp));
      expect(
        ProviderScope.containerOf(
          coldCtx,
          listen: false,
        ).read(focusTimerProvider).isRunning,
        isFalse,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
      appRouter.go('/room');
    },
  );
}
