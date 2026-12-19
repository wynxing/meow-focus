// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/providers/app_providers.dart';

import 'support/ui_test_harness.dart';

class _ScreenCase {
  const _ScreenCase(this.label, this.path, this.buildState);

  final String label;
  final String path;
  final AppViewState Function() buildState;
}

const _screens = <_ScreenCase>[
  _ScreenCase('room paired', '/room', roomPairedDay),
  _ScreenCase('room night hungry', '/room', roomNightHungry),
  _ScreenCase('room online no cat', '/room', roomOnlineNoCat),
  _ScreenCase('focus idle', '/focus', roomPairedDay),
  _ScreenCase('shop catalog', '/shop', roomPairedDay),
  _ScreenCase('couple cooling', '/couple', coupleCooling),
  _ScreenCase('pairing offline', '/pairing', pairingOffline),
];

/// Asserts [finder] resolves to exactly one widget that is tappable and fully
/// inside [viewport] (so nothing covers it or pushes it off screen).
void expectTappableInside(WidgetTester tester, Finder finder, Rect viewport, String label) {
  expect(finder, findsOneWidget, reason: '$label should exist exactly once');
  expect(finder.hitTestable(), findsOneWidget, reason: '$label should be tappable, not covered');
  final rect = tester.getRect(finder);
  expect(
    rect.left >= viewport.left &&
        rect.top >= viewport.top &&
        rect.right <= viewport.right &&
        rect.bottom <= viewport.bottom,
    isTrue,
    reason: '$label rect $rect should stay fully inside viewport $viewport',
  );
}

void main() {
  setUpAll(loadMeowFonts);

  group('no overflow at 1.3x system text scale', () {
    for (final screen in _screens) {
      for (final size in <Size>[smallViewport.value, standardViewport.value]) {
        final width = size.width.toInt();
        final height = size.height.toInt();
        testWidgets('${screen.label} @ ${width}x$height textScale 1.3', (tester) async {
          await pumpMeowRoute(
            tester,
            seeded: screen.buildState(),
            path: screen.path,
            size: size,
            textScale: 1.3,
          );
          expect(
            tester.takeException(),
            isNull,
            reason: '${screen.label} should render without overflow at 1.3x text on $size',
          );
        });
      }
    }
  });

  group('no overflow on every key screen', () {
    for (final screen in _screens) {
      for (final size in <Size>[smallViewport.value, standardViewport.value, tinyPhone]) {
        final width = size.width.toInt();
        final height = size.height.toInt();
        testWidgets('${screen.label} @ ${width}x$height', (tester) async {
          await pumpMeowRoute(
            tester,
            seeded: screen.buildState(),
            path: screen.path,
            size: size,
          );
          // RenderFlex overflow, text overflow and image errors surface here.
          expect(
            tester.takeException(),
            isNull,
            reason: '${screen.label} should render without overflow on $size',
          );
        });
      }
    }
  });

  testWidgets('room primary actions stay on screen and tappable', (tester) async {
    const size = Size(360, 640);
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/room', size: size);
    final viewport = Offset.zero & size;
    expectTappableInside(tester, find.text('开始专注'), viewport, '开始专注');
    expectTappableInside(tester, find.text('喂食'), viewport, '喂食');
    expect(find.byType(NavigationBar), findsOneWidget);
  });

  testWidgets('empty room guides to adoption and stays tappable', (tester) async {
    const size = Size(360, 640);
    await pumpMeowRoute(tester, seeded: roomOnlineNoCat(), path: '/room', size: size);
    final viewport = Offset.zero & size;
    expect(find.text('喂食'), findsNothing, reason: 'no feed entry without a cat');
    expectTappableInside(tester, find.text('去领养或配对'), viewport, '去领养或配对');
    expect(find.text('去领养'), findsNothing, reason: 'empty room keeps a single CTA');
    expect(find.text('开始专注'), findsNothing, reason: 'bottom action bar hides until a cat is adopted');
  });

  testWidgets('focus timer and primary control are visible', (tester) async {
    const size = Size(360, 640);
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/focus', size: size);
    final viewport = Offset.zero & size;
    expect(find.text('25:00'), findsOneWidget);
    final rect = tester.getRect(find.text('25:00'));
    expect(viewport.contains(rect.center), isTrue, reason: 'timer dial $rect should be on screen');
    expectTappableInside(tester, find.text('开始番茄钟'), viewport, 'focus start button');
  });

  testWidgets('shop title and first product stay on screen', (tester) async {
    const size = Size(360, 640);
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/shop', size: size);
    final viewport = Offset.zero & size;
    expectTappableInside(tester, find.text('喵喵杂货铺'), viewport, 'shop title');
    expectTappableInside(tester, find.text('营养猫粮'), viewport, 'first shop item');
  });

  testWidgets('cooling-off period exposes a working cancel-unbind button', (tester) async {
    const size = Size(390, 844);
    await pumpMeowRoute(tester, seeded: coupleCooling(), path: '/couple', size: size);
    final viewport = Offset.zero & size;
    final cancel = find.text('撤销解绑');
    await tester.scrollUntilVisible(
      cancel,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expectTappableInside(tester, cancel, viewport, '撤销解绑');
  });

  testWidgets('pairing screen keeps connect button reachable', (tester) async {
    const size = Size(390, 844);
    await pumpMeowRoute(tester, seeded: pairingOffline(), path: '/pairing', size: size);
    final viewport = Offset.zero & size;
    final connect = find.text('连接并登录');
    await tester.scrollUntilVisible(
      connect,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));
    expectTappableInside(tester, connect, viewport, '连接并登录');
  });
}
