import 'dart:async';

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/network/api_client.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/storage/session_storage.dart';
import 'package:meow_focus/features/room/presentation/room_screen.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

import 'support/ui_test_harness.dart';

class _SlowPetApiClient extends ApiClient {
  _SlowPetApiClient(this.handler);

  final Future<Map<String, dynamic>> Function() handler;
  int calls = 0;

  @override
  Future<Map<String, dynamic>> petCat() {
    calls++;
    return handler();
  }
}

class _OnlineSeededController extends AppController {
  _OnlineSeededController(AppViewState seeded, ApiClient client)
      : super(apiClient: client, storage: InMemorySessionStorage()) {
    state = seeded;
  }
}

void main() {
  setUpAll(loadMeowFonts);

  test('CatRoomAnchorLayout pins contact anchor across stages 1..4 without floating or clipping', () {
    for (var stage = 1; stage <= 4; stage++) {
      final layout = CatRoomAnchorLayout.forStage(stage);
      final catBottomContactY = layout.catRect.top + layout.catRect.height * CatRoomAnchorLayout.catContactNormY;
      final catCenterContactX = layout.catRect.left + layout.catRect.width * CatRoomAnchorLayout.catContactNormX;

      expect(catBottomContactY, closeTo(layout.contactAnchor.dy, 0.001), reason: 'stage $stage paws must stay locked on anchor Y');
      expect(catCenterContactX, closeTo(layout.contactAnchor.dx, 0.001), reason: 'stage $stage cat must stay centered on anchor X');
      expect(layout.contactAnchor.dy, greaterThan(layout.frontRimCenterY), reason: 'stage $stage paws must nest inside the front rim');
      expect(layout.contactAnchor.dy, lessThan(layout.bedRect.bottom), reason: 'stage $stage paws must not clip below the bed base');
      expect(layout.bedRect.bottom, lessThan(1752.0), reason: 'bed must stay clear above the ceramic food bowl');
      expect(layout.shadowRect.center.dx, closeTo(layout.contactAnchor.dx, 0.001));
      expect(layout.shadowRect.left, greaterThanOrEqualTo(layout.bedRect.left));
      expect(layout.shadowRect.right, lessThanOrEqualTo(layout.bedRect.right));
      expect(layout.shadowRect.top, lessThan(layout.contactAnchor.dy));
      expect(layout.shadowRect.bottom, greaterThan(layout.contactAnchor.dy));
    }
  });

  test('CatHeadDeformField locks eyes, nose, paws, body, and tail while deforming crown locally', () {
    const rest = Offset.zero;
    expect(
      CatHeadDeformField.computeDisplacement(const Offset(0.335, 0.16), press: 0, drag: Offset.zero, touchUv: const Offset(0.335, 0.16)),
      rest,
    );

    final protectedPoints = <Offset>[
      const Offset(0.25, 0.34), // left eye
      const Offset(0.42, 0.34), // right eye
      const Offset(0.34, 0.42), // nose
      const Offset(0.34, 0.46), // mouth
      const Offset(0.24, 0.90), // left paw
      const Offset(0.40, 0.90), // right paw
      const Offset(0.75, 0.55), // body
      const Offset(0.86, 0.84), // tail
    ];

    for (final drag in const [Offset.zero, Offset(1, 0), Offset(-1, 0), Offset(1, 1), Offset(-1, -1)]) {
      for (final uv in protectedPoints) {
        final d = CatHeadDeformField.computeDisplacement(uv, press: 1.0, drag: drag, touchUv: const Offset(0.335, 0.18));
        expect(d, Offset.zero, reason: 'protected point $uv must stay rigid under press=1 drag=$drag');
      }
    }

    final crownPress = CatHeadDeformField.computeDisplacement(const Offset(0.335, 0.16), press: 1.0, drag: Offset.zero, touchUv: const Offset(0.335, 0.16));
    expect(crownPress.dy, greaterThan(0.03), reason: 'pressing crown should squish visibly downward');

    final leftEar = CatHeadDeformField.computeDisplacement(const Offset(0.16, 0.12), press: 1.0, drag: Offset.zero, touchUv: const Offset(0.335, 0.16));
    final rightEar = CatHeadDeformField.computeDisplacement(const Offset(0.50, 0.12), press: 1.0, drag: Offset.zero, touchUv: const Offset(0.335, 0.16));
    expect(leftEar.dx, lessThan(0), reason: 'left ear should splay slightly outward when pressed');
    expect(rightEar.dx, greaterThan(0), reason: 'right ear should splay slightly outward when pressed');

    final dragRight = CatHeadDeformField.computeDisplacement(const Offset(0.335, 0.16), press: 1.0, drag: const Offset(1, 0), touchUv: const Offset(0.335, 0.16));
    final dragLeft = CatHeadDeformField.computeDisplacement(const Offset(0.335, 0.16), press: 1.0, drag: const Offset(-1, 0), touchUv: const Offset(0.335, 0.16));
    expect(dragRight.dx, greaterThan(0.02));
    expect(dragLeft.dx, lessThan(-0.02));
  });

  test('CatHeadDeformField never folds grid triangles at extreme press, rebound overshoot, and drag', () {
    const grid = 18;
    for (final press in const [1.0, -0.22, -0.25]) {
      for (final drag in const [Offset(1, 1), Offset(1, -1), Offset(-1, 1), Offset(-1, -1)]) {
        final pts = List.generate(grid + 1, (r) {
          final v = r / grid;
          return List.generate(grid + 1, (c) {
            final u = c / grid;
            final disp = CatHeadDeformField.computeDisplacement(Offset(u, v), press: press, drag: drag, touchUv: const Offset(0.335, 0.16));
            return Offset(u + disp.dx, v + disp.dy);
          });
        });

        for (var r = 0; r < grid; r++) {
          for (var c = 0; c < grid; c++) {
            expect(pts[r][c + 1].dx, greaterThan(pts[r][c].dx), reason: 'horizontal inversion at ($r,$c) press=$press drag=$drag');
            expect(pts[r + 1][c].dy, greaterThan(pts[r][c].dy), reason: 'vertical inversion at ($r,$c) press=$press drag=$drag');
          }
        }
      }
    }

    final rebound = CatHeadDeformField.computeDisplacement(const Offset(0.335, 0.16), press: -0.22, drag: Offset.zero, touchUv: const Offset(0.335, 0.16));
    expect(rebound.dy, lessThan(0), reason: 'elastic rebound overshoot should spring slightly upward past rest');
  });

  test('AppController.petCat guards concurrent online requests while in-flight', () async {
    final first = Completer<Map<String, dynamic>>();
    final second = Completer<Map<String, dynamic>>();
    var callIdx = 0;
    final client = _SlowPetApiClient(() {
      callIdx++;
      return callIdx == 1 ? first.future : second.future;
    });
    final controller = _OnlineSeededController(roomPairedDay().copyWith(isOnline: true), client);

    final f1 = controller.petCat();
    final f2 = controller.petCat();
    expect(client.calls, 1, reason: 'second call during in-flight request must be suppressed');
    expect(await f2, isEmpty);

    final cat = roomPairedDay().cat;
    first.complete({
      'mood_added': 3,
      'cat': {
        'id': cat.id,
        'name': cat.name,
        'breed': cat.breed,
        'stage': cat.stage,
        'level': cat.level,
        'exp': cat.exp,
        'next_level_exp': cat.nextLevelExp,
        'satiety': cat.satiety,
        'mood': 95,
        'visual_status': cat.visualStatus,
      },
    });
    expect(await f1, '摸摸头成功，心情 +3');
    expect(controller.state.cat.mood, 95);

    final f3 = controller.petCat();
    expect(client.calls, 2, reason: 'request must be allowed again after previous completes');
    second.complete({'mood_added': 0});
    expect(await f3, '今天已经摸过3次啦，猫猫舒服得直呼噜');
    controller.dispose();
  });

  testWidgets('CatRoomStage stacks bed back, shadow, cat, and bed front in exact order', (tester) async {
    final seeded = roomPairedDay();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 844,
            child: CatRoomStage(
              cat: seeded.cat,
              actionState: seeded.currentCatAction,
              lightingMode: RoomLightingMode.day,
              latestNote: '',
              showStarryWall: false,
              showSunflowerBed: true,
              showFeatherToy: false,
              onTapCat: () {},
              onTapBowl: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final stack = tester.widget<Stack>(
      find.ancestor(of: find.byKey(const ValueKey('sunflower-bed-back')), matching: find.byType(Stack)).first,
    );
    final keys = stack.children.map((w) => w.key).toList();
    final iBack = keys.indexOf(const ValueKey('sunflower-bed-back'));
    final iShadow = keys.indexOf(const ValueKey('cat-contact-shadow'));
    final iCat = keys.indexOf(const ValueKey('cat-sprite-layer'));
    final iFront = keys.indexOf(const ValueKey('sunflower-bed-front'));

    expect(iBack, greaterThanOrEqualTo(0));
    expect(iShadow, greaterThan(iBack));
    expect(iCat, greaterThan(iShadow));
    expect(iFront, greaterThan(iCat));
  });

  testWidgets('pet gesture holds, slides, settles once on up, and never settles on cancel', (tester) async {
    var petCalls = 0;
    final seeded = roomPairedDay();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SizedBox(
            width: 390,
            height: 844,
            child: CatRoomStage(
              cat: seeded.cat,
              actionState: seeded.currentCatAction,
              lightingMode: RoomLightingMode.day,
              latestNote: '',
              showStarryWall: false,
              showSunflowerBed: true,
              showFeatherToy: false,
              onTapCat: () => petCalls++,
              onTapBowl: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pump();

    final zone = find.byKey(const ValueKey('room-cat-pet-zone'));
    expect(zone, findsOneWidget);
    final center = tester.getCenter(zone);

    // 1. Cancel must recover cleanly without rewarding.
    final cancelled = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 160));
    await cancelled.moveBy(const Offset(24, 6));
    await tester.pump(const Duration(milliseconds: 80));
    await cancelled.cancel();
    await tester.pump(const Duration(milliseconds: 520));
    expect(petCalls, 0);

    // 2. Hold + multiple slides + release settles EXACTLY ONCE.
    final pet = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 200));
    await pet.moveBy(const Offset(28, 4));
    await tester.pump(const Duration(milliseconds: 100));
    await pet.moveBy(const Offset(-52, -4));
    await tester.pump(const Duration(milliseconds: 100));
    expect(petCalls, 0, reason: 'reward must not fire mid-gesture');
    await pet.up();
    await tester.pump(const Duration(milliseconds: 520));
    expect(petCalls, 1, reason: 'single gesture must settle reward exactly once');

    // 3. Quick tap settles once.
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 520));
    expect(petCalls, 2);
  });

  testWidgets('exhausted daily pet quota still keeps visual feedback without increasing mood', (tester) async {
    final seeded = roomPairedDay().copyWith(petCountToday: 3, cat: roomPairedDay().cat.copyWith(mood: 80));
    final controller = SeededAppController(seeded);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          appControllerProvider.overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: RoomScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final zone = find.byKey(const ValueKey('room-cat-pet-zone'));
    final center = tester.getCenter(zone);
    final gesture = await tester.startGesture(center);
    await tester.pump(const Duration(milliseconds: 160));
    expect(find.byType(CustomPaint), findsWidgets);
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 520));

    expect(tester.takeException(), isNull);
    expect(controller.state.cat.mood, 80);
    expect(controller.state.petCountToday, 3);
    expect(find.text('今天已经摸过3次啦，猫猫舒服得直呼噜'), findsOneWidget);
  });

  testWidgets('other v2 cat breeds stay compatible with CatRoomStage', (tester) async {
    final base = roomPairedDay();
    for (final breed in const ['orange', 'calico', 'ragdoll', 'siamese', 'british_shorthair']) {
      final cat = CatState(
        id: base.cat.id,
        name: base.cat.name,
        breed: breed,
        stage: 2,
        level: base.cat.level,
        exp: base.cat.exp,
        nextLevelExp: base.cat.nextLevelExp,
        satiety: base.cat.satiety,
        mood: base.cat.mood,
        visualStatus: base.cat.visualStatus,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SizedBox(
              width: 390,
              height: 844,
              child: CatRoomStage(
                cat: cat,
                actionState: base.currentCatAction,
                lightingMode: RoomLightingMode.day,
                latestNote: '',
                showStarryWall: false,
                showSunflowerBed: true,
                showFeatherToy: false,
                onTapCat: () {},
                onTapBowl: () {},
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'breed $breed should render cleanly');
    }
  });
}
