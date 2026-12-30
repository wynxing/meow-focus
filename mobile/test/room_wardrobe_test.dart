import 'dart:async';

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/models/cat_surprise.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/features/room/presentation/room_screen.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

import 'support/ui_test_harness.dart';

class _EquipClient extends ApiClient {
  final calls = <bool>[];
  final response = Completer<Map<String, dynamic>>();

  @override
  Future<Map<String, dynamic>> equipDecor(String itemId, bool equipped) {
    calls.add(equipped);
    return response.future;
  }
}

class _EquipController extends AppController {
  _EquipController(_EquipClient client)
      : super(apiClient: client, storage: InMemorySessionStorage()) {
    state = roomPairedDay().copyWith(isOnline: true, serverUrl: client.baseUrl);
    client.currentUserId = state.self.userId;
    client.authToken = 'test';
  }

  bool didSync = false;

  @override
  Future<bool> syncFromServer() async {
    didSync = true;
    state = state.copyWith(
      inventory: state.inventory
          .map((e) => e.itemId == 'decor_sunflower_bed'
              ? e.copyWith(isEquipped: false)
              : e)
          .toList(),
    );
    return true;
  }

  void changeRoom() {
    state = state.copyWith(cat: CatState.fromJson({'id': 92}));
  }
}

Future<void> _animate(WidgetTester tester, [int ms = 350]) async {
  await tester.pump();
  await tester.pump(Duration(milliseconds: ms));
}

void main() {
  setUpAll(loadMeowFonts);

  test('demo unique toy only costs coins once and placement is free', () async {
    final app = SeededAppController(roomPairedDay());
    addTearDown(app.dispose);
    final before = app.state.self.coins;
    expect(await app.buyItem('toy_feather'), contains('已购买'));
    expect(app.state.self.coins, before - 120);
    expect(app.state.isDecorEquipped('toy_feather'), isTrue);
    expect(await app.buyItem('toy_feather'), '这项小屋物品已经拥有了');
    expect(await app.setDecorEquipped('toy_feather', false), isNull);
    expect(await app.setDecorEquipped('toy_feather', false), isNull);
    expect(app.state.isDecorEquipped('toy_feather'), isFalse);
    expect(await app.setDecorEquipped('toy_feather', true), isNull);
    expect(app.state.isDecorEquipped('toy_feather'), isTrue);
    expect(await app.setDecorEquipped('decor_starry_wall', true), isNotNull);
    expect(await app.setDecorEquipped('staple_basic', true), isNotNull);
    expect(app.state.self.coins, before - 120);
    expect(
      app.state.inventory
          .singleWhere((e) => e.itemId == 'toy_feather')
          .quantity,
      1,
    );
  });

  test('online double tap sends only one absolute placement request', () async {
    final client = _EquipClient();
    final app = _EquipController(client);
    addTearDown(app.dispose);
    final first = app.setDecorEquipped('decor_sunflower_bed', false);
    expect(await app.setDecorEquipped('decor_sunflower_bed', false), isNotNull);
    client.response.complete({});
    expect(await first, isNull);
    expect(client.calls, [false]);
    expect(app.didSync, isTrue);
    expect(app.state.isDecorEquipped('decor_sunflower_bed'), isFalse);
  });

  test('lost placement response refreshes authoritative room before success',
      () async {
    final client = _EquipClient();
    final app = _EquipController(client);
    addTearDown(app.dispose);
    final first = app.setDecorEquipped('decor_sunflower_bed', false);
    client.response.completeError(StateError('connection lost'));
    expect(await first, isNull);
    expect(client.calls, [false]);
    expect(app.didSync, isTrue);
    expect(app.state.isDecorEquipped('decor_sunflower_bed'), isFalse);
  });

  test('changed household must not apply old placement response', () async {
    final client = _EquipClient();
    final app = _EquipController(client);
    addTearDown(app.dispose);
    final first = app.setDecorEquipped('decor_sunflower_bed', false);
    app.changeRoom();
    client.response.complete({});
    expect(await first, contains('小屋已变化'));
    expect(app.didSync, isFalse);
  });

  testWidgets(
      'buy and play with a feather from room wardrobe, then put it away',
      (tester) async {
    await pumpMeowRoute(tester, seeded: roomPairedDay(), path: '/room');
    final controller = ProviderScope.containerOf(
      tester.element(find.byType(RoomScreen)),
    ).read(appControllerProvider.notifier);
    final beforeCoins = controller.state.self.coins;
    final beforeMood = controller.state.cat.mood;
    final beforePets = controller.state.petCountToday;
    final wardrobe = find.byKey(const ValueKey('room-wardrobe-open'));
    final buyFeather =
        find.byKey(const ValueKey('room-decor-action-toy_feather'));
    final toy = find.byKey(const ValueKey('room-feather-toy'));

    expect(toy, findsNothing);
    await tester.tap(wardrobe);
    await _animate(tester);
    expect(find.text('装扮小屋'), findsOneWidget);
    expect(find.text('购买 120'), findsOneWidget);
    await tester.tap(buyFeather);
    await _animate(tester);
    expect(find.text('已摆放'), findsWidgets);
    expect(controller.state.self.coins, beforeCoins - 120);
    await tester.tap(find.byTooltip('关闭装扮'));
    await _animate(tester);
    expect(toy, findsOneWidget);

    // Play is an immediate cat reaction, not another reward-bearing pet action.
    await tester.tap(toy);
    await tester.pump();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 16));
    }
    final mesh = tester
        .state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh).first);
    expect(mesh.currentAliveSnapshot.gazeNorm.dx, greaterThan(0.3));
    expect(controller.state.self.coins, beforeCoins - 120);
    expect(controller.state.cat.mood, beforeMood);
    expect(controller.state.petCountToday, beforePets);
    await _animate(tester, 2400);

    await tester.tap(wardrobe);
    await _animate(tester);
    await tester.tap(buyFeather);
    await _animate(tester);
    expect(controller.state.isDecorEquipped('toy_feather'), isFalse);
    await tester.tap(find.byTooltip('关闭装扮'));
    await _animate(tester);
    expect(toy, findsNothing);
    expect(controller.state.self.coins, beforeCoins - 120);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
      'room window is a visible placement and its controls fit a tiny viewport',
      (tester) async {
    final seed = roomPairedDay();
    await pumpMeowRoute(
      tester,
      seeded: seed.copyWith(self: seed.self.copyWith(coins: 1600)),
      path: '/room',
      size: tinyViewport.value,
      textScale: 1.3,
    );
    await tester.tap(find.byKey(const ValueKey('room-wardrobe-open')));
    await _animate(tester);
    final buyWindow =
        find.byKey(const ValueKey('room-decor-action-decor_window'));
    await tester.ensureVisible(buyWindow);
    await tester.tap(buyWindow);
    await _animate(tester);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('关闭装扮'));
    await _animate(tester);
    expect(find.byKey(const ValueKey('room-sunny-window')), findsOneWidget);
    expect(
        tester.widget<CatRoomStage>(find.byType(CatRoomStage)).showSunnyWindow,
        isTrue);
  });
  for (final viewport in [tinyViewport, smallViewport]) {
    testWidgets(
        '${viewport.label}: each placed prop and the wardrobe is tappable',
        (tester) async {
      final seed = roomNightHungry();
      const window = InventoryItem(
        itemId: 'decor_window',
        itemName: '晴天落地窗',
        category: 'decor',
        quantity: 1,
        isEquipped: true,
      );
      await pumpMeowRoute(
        tester,
        seeded: seed.copyWith(
          inventory: [...seed.inventory, window],
          isOnline: true,
          isPaired: true,
          activeCoupleId: 7,
          catSurprises: const [CatSurprise.leaf],
        ),
        path: '/room',
        size: viewport.value,
      );
      expect(find.byKey(const ValueKey('room-surprises-open')).hitTestable(),
          findsOneWidget);
      final wardrobe = find.byKey(const ValueKey('room-wardrobe-open'));
      expect(wardrobe.hitTestable(), findsOneWidget);
      // The small phone may crop the room stage vertically. Use actual
      // visible artwork, not pane areas behind the status banners.
      final props = [
        ('room-sunny-window', const Alignment(0, 0.72), '猫咪抬头望了望窗外'),
        ('room-starry-wall', const Alignment(-0.1, 0.9), '小星星亮起来啦'),
        ('room-feather-toy', Alignment.center, '猫咪好奇地看着羽毛'),
        ('room-cozy-bed', Alignment.center, '猫咪舒服地眯了眯眼'),
      ];
      for (final (key, alignment, feedback) in props) {
        final prop = find.byKey(ValueKey(key));
        expect(prop.hitTestable(at: alignment), findsOneWidget, reason: key);
        final rect = tester.getRect(prop);
        await tester.tapAt(
          rect.center +
              Offset(
                  rect.width * alignment.x / 2, rect.height * alignment.y / 2),
        );
        await _animate(tester, 100);
        expect(find.text(feedback), findsOneWidget, reason: key);
      }
      await tester.tap(wardrobe);
      await _animate(tester);
      expect(find.text('装扮小屋'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}
