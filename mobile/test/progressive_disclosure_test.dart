// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/ui_test_harness.dart';

/// 验证「渐进式披露」落点：原本常驻在主屏的规则说明，现在收进了按需层。
void main() {
  setUpAll(loadMeowFonts);

  testWidgets('focus rules live behind the info button, not on the dial screen', (tester) async {
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/focus');

    expect(find.textContaining('12 饱腹度'), findsNothing);

    await tester.tap(find.byTooltip('专注规则'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('专注规则'), findsOneWidget);
    expect(find.text('每 25 分钟消耗猫猫 12 饱腹度'), findsOneWidget);
    expect(find.text('双人同时专注，金币 1.5 倍'), findsOneWidget);
  });

  testWidgets('vacation mode explains the 48h pause in its confirm dialog', (tester) async {
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/couple');

    final tile = find.byType(SwitchListTile);
    await tester.scrollUntilVisible(
      tile,
      140,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump(const Duration(milliseconds: 50));

    expect(find.textContaining('48 小时'), findsNothing);

    await tester.tap(tile);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('开启假期小窝？'), findsOneWidget);
    expect(find.textContaining('48 小时'), findsOneWidget);

    await tester.tap(find.text('取消'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('开启假期小窝？'), findsNothing);
    expect(tester.widget<SwitchListTile>(find.byType(SwitchListTile)).value, isFalse);
  });

  testWidgets('feed sheet drops helper labels and leans on the placeholder', (tester) async {
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/room');

    await tester.tap(find.text('喂食'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('选择共享背包食物投喂'), findsNothing);
    expect(find.text('给 TA 留句话（选填）'), findsOneWidget);
    expect(find.text('营养猫粮 ×3'), findsOneWidget);
  });
}
