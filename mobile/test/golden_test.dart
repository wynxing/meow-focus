import 'package:alchemist/alchemist.dart';
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/router/app_router.dart';

import 'support/ui_test_harness.dart';

class _GoldenScenario {
  const _GoldenScenario(this.name, this.path, this.buildState);

  final String name;
  final String path;
  final AppViewState Function() buildState;
}

const _scenarios = <_GoldenScenario>[
  _GoldenScenario('room_paired_day', '/room', roomPairedDay),
  _GoldenScenario('room_night_hungry', '/room', roomNightHungry),
  _GoldenScenario('room_living_keepsake', '/room', roomLivingWithKeepsake),
  _GoldenScenario('room_online_nocat', '/room', roomOnlineNoCat),
  _GoldenScenario('focus_idle', '/focus', roomPairedDay),
  _GoldenScenario('shop_catalog', '/shop', roomPairedDay),
  _GoldenScenario('couple_cooling', '/couple', coupleCooling),
  _GoldenScenario('pairing_offline', '/pairing', pairingOffline),
];

void main() {
  setUpAll(loadMeowFonts);

  for (final scenario in _scenarios) {
    for (final viewport in const [smallViewport, standardViewport]) {
      goldenTest(
        '${scenario.name} @ ${viewport.label}',
        fileName: '${scenario.name}_${viewport.label}',
        constraints: BoxConstraints.tight(viewport.value),
        pumpWidget: (tester, widget) async {
          tester.view.physicalSize = viewport.value;
          tester.view.devicePixelRatio = 1.0;
          addTearDown(tester.view.resetPhysicalSize);
          addTearDown(tester.view.resetDevicePixelRatio);
          await tester.pumpWidget(widget);
        },
        pumpBeforeTest: (tester) async {
          appRouter.go(scenario.path);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 400));
          await precacheGoldenImages(tester);
          await tester.pump(const Duration(milliseconds: 60));
        },
        builder: () => buildMeowApp(scenario.buildState()),
      );
    }
  }

  // 大字模式：验证布局在系统字体放大 1.3 倍时不溢出、不截断。
  goldenTest(
    'room_paired_day @ small textScale 1.3',
    fileName: 'room_paired_day_small_textscale13',
    constraints: BoxConstraints.tight(smallViewport.value),
    pumpWidget: (tester, widget) async {
      tester.view.physicalSize = smallViewport.value;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      tester.platformDispatcher.textScaleFactorTestValue = 1.3;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(widget);
    },
    pumpBeforeTest: (tester) async {
      appRouter.go('/room');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await precacheGoldenImages(tester);
      await tester.pump(const Duration(milliseconds: 60));
    },
    builder: () => buildMeowApp(roomPairedDay()),
  );
}
