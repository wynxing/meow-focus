// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/router/app_router.dart';
import 'package:meow_focus/features/auth/presentation/pairing_screen.dart';
import 'package:meow_focus/features/couple/presentation/couple_screen.dart';
import 'package:meow_focus/features/focus/presentation/focus_screen.dart';
import 'package:meow_focus/features/room/presentation/room_screen.dart';
import 'package:meow_focus/features/shop/presentation/shop_screen.dart';

import 'support/ui_test_harness.dart';

Future<void> _frame(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  // The Android page transition can run longer than the regular UI frame.
  // Allow its reverse animation and Navigator disposal to finish without
  // pumpAndSettle (the cat animates continuously).
  await tester.pump(const Duration(milliseconds: 800));
  await tester.pump();
}

Future<void> _start(WidgetTester tester, {String path = '/room'}) async {
  // The app's router is intentionally shared, including across tests.
  appRouter.go('/room');
  await pumpMeowRoute(tester, seeded: roomPairedDay(), path: path);
}

Future<void> _tab(WidgetTester tester, String label) async {
  await tester.tap(
    find.descendant(of: find.byType(NavigationBar), matching: find.text(label)),
  );
  await _frame(tester);
}

Future<void> _back(WidgetTester tester) async {
  // Drive the WidgetsBinding path used by Android Back rather than invoking
  // a private navigation callback or tapping the in-app arrow.
  expect(await tester.binding.handlePopRoute(), isTrue);
  await _frame(tester);
  expect(tester.takeException(), isNull);
}

int _tabIndex(WidgetTester tester) =>
    tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex;

void main() {
  setUpAll(loadMeowFonts);

  testWidgets('system Back skips sibling tabs and retains shop filter', (
    tester,
  ) async {
    await _start(tester);
    await _tab(tester, '商店');
    await tester.tap(find.text('零食'));
    await _frame(tester);
    expect(find.text('冻干小鱼干'), findsOneWidget);
    expect(find.text('营养猫粮'), findsNothing);
    final shopState = tester.state(find.byType(ShopScreen));

    await _tab(tester, '专注');
    await _tab(tester, '我们');
    await _tab(tester, '我们');
    expect(find.byType(CoupleScreen), findsOneWidget);
    await _back(tester);
    expect(_tabIndex(tester), 0);
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.text('退出 MeowFocus？'), findsNothing);

    // Reopening the shop still restores its filter and widget state.
    await _tab(tester, '商店');
    expect(tester.state(find.byType(ShopScreen)), same(shopState));
    expect(find.text('冻干小鱼干'), findsOneWidget);
    expect(find.text('营养猫粮'), findsNothing);
    await _back(tester);
    expect(_tabIndex(tester), 0);
    await _back(tester);
    expect(find.text('退出 MeowFocus？'), findsOneWidget);
    await tester.tap(find.text('继续使用'));
    await _frame(tester);
  });

  testWidgets('manual home selection never returns to earlier tabs', (
    tester,
  ) async {
    await _start(tester);
    await _tab(tester, '我们');
    await _tab(tester, '商店');
    await _tab(tester, '专注');
    await _tab(tester, '小屋');
    await _back(tester);
    expect(_tabIndex(tester), 0);
    expect(find.text('退出 MeowFocus？'), findsOneWidget);
    await tester.tap(find.text('继续使用'));
    await _frame(tester);
    expect(_tabIndex(tester), 0);
  });

  testWidgets('direct non-home tab Back returns to the room', (tester) async {
    await _start(tester, path: '/shop');
    expect(_tabIndex(tester), 2);
    await _back(tester);
    expect(_tabIndex(tester), 0);
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(find.text('退出 MeowFocus？'), findsNothing);
  });

  testWidgets(
    'pairing settings returns to the same caller via system and app Back',
    (tester) async {
      await _start(tester);
      await _tab(tester, '我们');
      final coupleState = tester.state(find.byType(CoupleScreen));

      await tester.tap(
        find.descendant(
          of: find.byType(CoupleScreen),
          matching: find.text('配对设置'),
        ),
      );
      await _frame(tester);
      expect(find.byType(PairingScreen), findsOneWidget);
      expect(appRouter.canPop(), isTrue);
      await _back(tester);
      expect(appRouter.canPop(), isFalse);
      expect(find.byType(PairingScreen), findsNothing);
      expect(_tabIndex(tester), 3);
      expect(tester.state(find.byType(CoupleScreen)), same(coupleState));

      await tester.tap(
        find.descendant(
          of: find.byType(CoupleScreen),
          matching: find.text('配对设置'),
        ),
      );
      await _frame(tester);
      await tester.tap(find.byTooltip('返回'));
      await _frame(tester);
      expect(appRouter.canPop(), isFalse);
      expect(find.byType(PairingScreen), findsNothing);
      expect(_tabIndex(tester), 3);
      expect(tester.state(find.byType(CoupleScreen)), same(coupleState));

      await _back(tester);
      expect(_tabIndex(tester), 0);
    },
  );

  testWidgets('room pairing entry returns to the original room', (
    tester,
  ) async {
    appRouter.go('/room');
    await pumpMeowRoute(tester, seeded: roomOnlineNoCat(), path: '/room');
    await tester.tap(find.text('去领养或配对'));
    await _frame(tester);
    expect(find.byType(PairingScreen), findsOneWidget);
    await _back(tester);
    expect(_tabIndex(tester), 0);
    expect(find.text('去领养或配对'), findsOneWidget);
  });

  testWidgets('direct pairing route without a caller falls back to room', (
    tester,
  ) async {
    await _start(tester, path: '/pairing');
    expect(find.byType(PairingScreen), findsOneWidget);
    expect(appRouter.canPop(), isFalse);
    await _back(tester);
    expect(find.byType(RoomScreen), findsOneWidget);
    expect(_tabIndex(tester), 0);
  });

  testWidgets(
    'Back dismisses root dialogs and local sheets before changing tab',
    (tester) async {
      await _start(tester);
      await tester.tap(find.text('开始专注'));
      await _frame(tester);
      expect(_tabIndex(tester), 1);
      await tester.tap(find.byTooltip('专注规则'));
      await _frame(tester);
      expect(find.text('每 25 分钟消耗猫猫 12 饱腹度'), findsOneWidget);
      await _back(tester);
      expect(find.text('每 25 分钟消耗猫猫 12 饱腹度'), findsNothing);
      expect(_tabIndex(tester), 1);
      await _back(tester);
      expect(_tabIndex(tester), 0);

      await tester.tap(find.text('喂食'));
      await _frame(tester);
      expect(find.text('给 TA 留句话（选填）'), findsOneWidget);
      await _back(tester);
      expect(find.text('给 TA 留句话（选填）'), findsNothing);
      expect(_tabIndex(tester), 0);
    },
  );

  testWidgets(
    'running focus survives navigation Back and returning to the tab',
    (tester) async {
      await _start(tester);
      await tester.tap(find.text('开始专注'));
      await _frame(tester);
      final focusState = tester.state(find.byType(FocusScreen));
      await tester.tap(find.text('开始番茄钟'));
      await _frame(tester);
      expect(find.text('放弃本次专注'), findsOneWidget);

      await _back(tester);
      expect(_tabIndex(tester), 0);
      await _tab(tester, '专注');
      expect(tester.state(find.byType(FocusScreen)), same(focusState));
      expect(find.text('放弃本次专注'), findsOneWidget);
      await tester.tap(find.text('放弃本次专注'));
      await _frame(tester);
    },
  );

  testWidgets('root Back asks before exiting and cancel leaves app open', (
    tester,
  ) async {
    await _start(tester);
    final exits = <MethodCall>[];
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'SystemNavigator.pop') exits.add(call);
      return null;
    });
    addTearDown(
      () => messenger.setMockMethodCallHandler(SystemChannels.platform, null),
    );

    await _back(tester);
    expect(find.text('退出 MeowFocus？'), findsOneWidget);
    expect(exits, isEmpty);
    await tester.tap(find.text('继续使用'));
    await _frame(tester);
    expect(find.text('退出 MeowFocus？'), findsNothing);
    expect(_tabIndex(tester), 0);
    expect(exits, isEmpty);

    await _back(tester);
    await tester.tap(find.text('退出应用'));
    await _frame(tester);
    expect(exits, hasLength(1));
  });
}
