// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/models/cat_surprise.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/features/couple/presentation/growth_memories_sheet.dart';

import 'support/ui_test_harness.dart';

AppViewState _online(List<CatSurprise>? gifts) => roomPairedDay().copyWith(
      isOnline: true,
      isPaired: true,
      activeCoupleId: 7,
      catSurprises: gifts,
    );

void main() {
  setUpAll(loadMeowFonts);
  testWidgets('verified latest gift is discoverable on small room, opens album',
      (tester) async {
    await pumpMeowRoute(tester,
        seeded: _online([CatSurprise.leaf]),
        path: '/room',
        size: tinyPhone,
        textScale: 1.3);
    final button = find.byKey(const ValueKey('room-surprises-open'));
    expect(button.hitTestable(), findsOneWidget);
    expect(find.text('小礼物 · 窗边的小叶子'), findsOneWidget);
    expect(find.byKey(const ValueKey('room-wardrobe-open')).hitTestable(),
        findsOneWidget);
    expect(find.text('开始专注').hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(button);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(find.byType(GrowthMemoriesSheet), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('empty supported album has calm entry; old server no entry',
      (tester) async {
    await pumpMeowRoute(tester, seeded: _online(const []), path: '/room');
    expect(find.text('猫咪小礼物'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await pumpMeowRoute(tester, seeded: _online(null), path: '/room');
    expect(find.byKey(const ValueKey('room-surprises-open')), findsNothing);
  });
  testWidgets('no gift entry in cooling/archived or local demo state',
      (tester) async {
    for (final state in [
      _online([CatSurprise.leaf]).copyWith(unbindCooling: true),
      _online([CatSurprise.leaf]).copyWith(isPaired: false),
      roomPairedDay(),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpMeowRoute(tester, seeded: state, path: '/room');
      expect(find.byKey(const ValueKey('room-surprises-open')), findsNothing);
    }
  });
}
