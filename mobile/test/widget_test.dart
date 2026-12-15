import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/main.dart';

void main() {
  testWidgets('MeowFocus boots to 2.5D room home shell', (tester) async {
    await tester.pumpWidget(const ProviderScope(child: MeowFocusApp()));
    await tester.pump();

    expect(find.text('开始专注'), findsOneWidget);
    expect(find.text('喂食'), findsOneWidget);
    expect(find.text('小屋'), findsOneWidget);
    expect(find.byType(Image), findsWidgets);
  });

  test('AssetManifest resolves v2 sprites and shop icons', () {
    expect(
      AssetManifest.catSpriteAsset('orange', CatActionState.idleNap),
      'assets/images/room/cat_orange_idle_nap.png',
    );
    expect(
      AssetManifest.catSpriteAsset('ragdoll', CatActionState.hungryBox),
      'assets/images/room/cat_ragdoll_hungry_box.png',
    );
    expect(
      AssetManifest.itemIconAsset('staple_basic'),
      'assets/images/room/food_kibble.png',
    );
  });
}
