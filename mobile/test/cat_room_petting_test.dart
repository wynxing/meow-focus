import 'dart:async';
import 'dart:typed_data';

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
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh_masks.dart';
import 'package:meow_focus/features/focus/presentation/focus_screen.dart';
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

void _stepSeconds(CatSoftMeshSimulation sim, double seconds) {
  final steps = (seconds / (1 / 60)).round();
  for (var i = 0; i < steps; i++) {
    sim.step(1 / 60);
  }
}

double _triangleSignedArea(Offset a, Offset b, Offset c) {
  return (b.dx - a.dx) * (c.dy - a.dy) - (b.dy - a.dy) * (c.dx - a.dx);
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

  test('all 10 breed x pose silhouettes reject transparent corners and classify core regions accurately', () {
    const breeds = ['orange', 'calico', 'ragdoll', 'siamese', 'british_shorthair'];
    for (final pose in CatMeshPose.values) {
      for (final breed in breeds) {
        final profile = CatPoseProfile.forCat(breed, pose: pose);
        final tag = '$breed/${pose.name}';

        // Transparent corners must never trigger petting.
        for (final corner in const [
          Offset(0.02, 0.02),
          Offset(0.98, 0.02),
          Offset(0.02, 0.98),
          Offset(0.98, 0.98),
        ]) {
          expect(profile.hitMask.isOpaqueAt(corner), isFalse, reason: '$tag corner $corner must be transparent');
        }
        // Empty sky above back on both poses must be rejected.
        expect(profile.hitMask.isOpaqueAt(const Offset(0.75, 0.12)), isFalse, reason: '$tag empty area above back must be transparent');

        // Core anatomical landmarks must sit inside opaque artwork and classify properly.
        expect(profile.hitMask.isOpaqueAt(profile.crown.center), isTrue, reason: '$tag crown must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.chestBelly.center), isTrue, reason: '$tag chest/belly must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.back.center), isTrue, reason: '$tag back must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.leftCheek.center), isTrue, reason: '$tag left cheek must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.rightCheek.center), isTrue, reason: '$tag right cheek must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.tail.mid), isTrue, reason: '$tag tail mid must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.leftEye), isTrue, reason: '$tag left eye must be opaque');
        expect(profile.hitMask.isOpaqueAt(profile.rightEye), isTrue, reason: '$tag right eye must be opaque');

        expect(profile.classifyRegion(profile.crown.center), CatPetRegion.crown, reason: '$tag crown zone');
        expect(profile.classifyRegion(profile.leftCheek.center), CatPetRegion.leftCheek, reason: '$tag left cheek zone');
        expect(profile.classifyRegion(profile.rightCheek.center), CatPetRegion.rightCheek, reason: '$tag right cheek zone');
        expect(profile.classifyRegion(profile.chin.center), CatPetRegion.chin, reason: '$tag chin zone');
        expect(profile.classifyRegion(profile.chestBelly.center), CatPetRegion.chestBelly, reason: '$tag belly zone');
        expect(profile.classifyRegion(profile.back.center), CatPetRegion.back, reason: '$tag back zone');
        expect(profile.classifyRegion(profile.paws.first.center), CatPetRegion.paws, reason: '$tag paw zone');
        expect(profile.classifyRegion(profile.tail.tip), CatPetRegion.tail, reason: '$tag tail zone');
      }
    }
  });

  test('full-body deformation shows ear snap-back, crown dent, cheek rub, chin lift, soft belly, linked back, rigid paws, and delayed tail', () {
    for (final pose in CatMeshPose.values) {
      final profile = CatPoseProfile.forCat('orange', pose: pose);
      final tag = 'orange/${pose.name}';

      // 1. Crown dent moves crown downward while ears splay slightly.
      final crownSim = CatSoftMeshSimulation(profile: profile);
      crownSim.pointerDown(profile.crown.center);
      _stepSeconds(crownSim, 0.25);
      final crownSnap = crownSim.snapshot();
      final crownDisp = CatSoftMeshSimulation.computeDisplacement(profile.crown.center, profile: profile, state: crownSnap);
      expect(crownDisp.dy, greaterThan(0.012), reason: '$tag crown should dent downward');
      final lEarCrown = CatSoftMeshSimulation.computeDisplacement(profile.leftEar.tip, profile: profile, state: crownSnap);
      final rEarCrown = CatSoftMeshSimulation.computeDisplacement(profile.rightEar.tip, profile: profile, state: crownSnap);
      expect(lEarCrown.dx, lessThan(0), reason: '$tag left ear splays left under crown press');
      expect(rEarCrown.dx, greaterThan(0), reason: '$tag right ear splays right under crown press');

      // 2. Ear bends and snaps back faster than tail swing settles.
      final earSim = CatSoftMeshSimulation(profile: profile);
      earSim.pointerDown(profile.leftEar.tip);
      _stepSeconds(earSim, 0.20);
      final earHeld = earSim.snapshot();
      expect(earHeld.leftEarBend.distance, greaterThan(0.45), reason: '$tag ear should bend under press');
      earSim.pointerUp();
      _stepSeconds(earSim, 0.22);
      final earAfter = earSim.snapshot();

      final tailSim = CatSoftMeshSimulation(profile: profile);
      tailSim.pointerDown(profile.tail.tip);
      _stepSeconds(tailSim, 0.20);
      tailSim.pointerUp();
      _stepSeconds(tailSim, 0.22);
      final tailAfter = tailSim.snapshot();
      expect(
        earAfter.leftEarBend.distance / earHeld.leftEarBend.distance,
        lessThan(tailAfter.tailSwing.abs() / 0.8),
        reason: '$tag ear must snap back faster than delayed tail swing',
      );

      // 3. Cheek rub moves cheek laterally.
      final cheekSim = CatSoftMeshSimulation(profile: profile);
      cheekSim.pointerDown(profile.rightCheek.center);
      cheekSim.pointerMove(profile.rightCheek.center + const Offset(0.03, 0.0), dtSeconds: 1 / 60);
      _stepSeconds(cheekSim, 0.20);
      final cheekDisp = CatSoftMeshSimulation.computeDisplacement(profile.rightCheek.center, profile: profile, state: cheekSim.snapshot());
      expect(cheekDisp.dx.abs(), greaterThan(0.005), reason: '$tag cheek should knead laterally');

      // 4. Chin lifts gently upward.
      final chinSim = CatSoftMeshSimulation(profile: profile);
      chinSim.pointerDown(profile.chin.center);
      _stepSeconds(chinSim, 0.22);
      final chinDisp = CatSoftMeshSimulation.computeDisplacement(profile.chin.center, profile: profile, state: chinSim.snapshot());
      expect(chinDisp.dy, lessThan(-0.006), reason: '$tag chin should lift upward when petted');

      // 5. Chest/belly is softer than back under identical press.
      final bellySim = CatSoftMeshSimulation(profile: profile);
      bellySim.pointerDown(profile.chestBelly.center);
      _stepSeconds(bellySim, 0.30);
      final bellyDisp = CatSoftMeshSimulation.computeDisplacement(profile.chestBelly.center, profile: profile, state: bellySim.snapshot());

      final backSim = CatSoftMeshSimulation(profile: profile);
      backSim.pointerDown(profile.back.center);
      _stepSeconds(backSim, 0.30);
      final backDisp = CatSoftMeshSimulation.computeDisplacement(profile.back.center, profile: profile, state: backSim.snapshot());
      expect(bellyDisp.distance, greaterThan(backDisp.distance * 1.15), reason: '$tag belly must feel softer than back');

      // 6. Paws stay firmly anchored (zero displacement) across all stimuli.
      for (final snap in [crownSnap, earHeld, bellySim.snapshot(), backSim.snapshot()]) {
        for (final paw in profile.paws) {
          final pd = CatSoftMeshSimulation.computeDisplacement(paw.center, profile: profile, state: snap);
          expect(pd.distance, lessThan(0.0005), reason: '$tag paw ${paw.center} must stay anchored');
        }
      }

      // 7. Cross-zone swipe head -> back -> tail drives delayed tail swing & spine pulses.
      final swipeSim = CatSoftMeshSimulation(profile: profile);
      swipeSim.pointerDown(profile.crown.center);
      for (var i = 1; i <= 18; i++) {
        final t = i / 18;
        final uv = Offset.lerp(profile.crown.center, profile.tail.mid, t)!;
        swipeSim.pointerMove(uv, dtSeconds: 1 / 60);
        swipeSim.step(1 / 60);
      }
      final midSwipe = swipeSim.snapshot();
      expect(midSwipe.pulses, isNotEmpty, reason: '$tag swipe should emit traveling spine pulses');
      swipeSim.pointerUp();
      _stepSeconds(swipeSim, 0.14);
      final delayedTail = swipeSim.snapshot();
      expect(delayedTail.tailSwing.abs(), greaterThan(0.15), reason: '$tag tail should swing with delayed follow-through');
    }
  });

  test('face proportions (eyes & nose geometry) stay rigid across extreme petting', () {
    for (final profile in CatPoseProfile.allProfiles) {
      final baseEyeDist = (profile.rightEye - profile.leftEye).distance;
      final baseNoseMidY = profile.nose.dy - 0.5 * (profile.leftEye.dy + profile.rightEye.dy);

      final sim = CatSoftMeshSimulation(profile: profile);
      for (final touch in [profile.crown.center, profile.leftCheek.center, profile.chin.center, profile.chestBelly.center]) {
        sim.pointerDown(touch);
        sim.pointerMove(touch + const Offset(0.05, 0.02), dtSeconds: 1 / 60);
        _stepSeconds(sim, 0.25);
        final snap = sim.snapshot();
        final lEye = profile.leftEye + CatSoftMeshSimulation.computeDisplacement(profile.leftEye, profile: profile, state: snap);
        final rEye = profile.rightEye + CatSoftMeshSimulation.computeDisplacement(profile.rightEye, profile: profile, state: snap);
        final nose = profile.nose + CatSoftMeshSimulation.computeDisplacement(profile.nose, profile: profile, state: snap);
        final eyeDist = (rEye - lEye).distance;
        final noseMidY = nose.dy - 0.5 * (lEye.dy + rEye.dy);

        expect((eyeDist / baseEyeDist - 1.0).abs(), lessThan(0.015), reason: '${profile.breed}/${profile.pose.name} eye spacing shifted at $touch');
        expect((noseMidY - baseNoseMidY).abs(), lessThan(0.004), reason: '${profile.breed}/${profile.pose.name} eye-nose proportion shifted at $touch');
        sim.pointerUp();
        _stepSeconds(sim, 0.6);
      }
    }
  });

  test('all 10 profiles keep every mesh triangle strictly positive area (fold-free) under extreme stress', () {
    const grid = CatSoftMeshPainter.grid;
    const cols = grid + 1;
    const dst = Rect.fromLTWH(0, 0, 560, 560);

    for (final profile in CatPoseProfile.allProfiles) {
      final states = <CatSoftMeshSnapshot>[
        const CatSoftMeshSnapshot(
          press: 1.12,
          touchUv: Offset(0.35, 0.62),
          drag: Offset(1.0, 1.0),
          leftEarBend: Offset(-1.0, 1.0),
          rightEarBend: Offset(1.0, 1.0),
          crownDent: 1.15,
          cheekRub: Offset(1.0, 0.6),
          chinLift: 1.18,
          chestSquish: 1.18,
          chestOffset: Offset(1.0, 1.0),
          backWave: 1.10,
          backOffset: Offset(1.0, 0.8),
          tailSwing: 1.15,
          headNod: Offset(0.7, 0.7),
          activeRegion: CatPetRegion.chestBelly,
          pulses: [],
        ),
        const CatSoftMeshSnapshot(
          press: -0.32,
          touchUv: Offset(0.64, 0.46),
          drag: Offset(-1.0, -1.0),
          leftEarBend: Offset(1.0, -0.6),
          rightEarBend: Offset(-1.0, -0.6),
          crownDent: -0.35,
          cheekRub: Offset(-1.0, -0.6),
          chinLift: -0.35,
          chestSquish: -0.36,
          chestOffset: Offset(-1.0, -1.0),
          backWave: -0.30,
          backOffset: Offset(-1.0, -0.8),
          tailSwing: -1.15,
          headNod: Offset(-0.7, -0.7),
          activeRegion: CatPetRegion.tail,
          pulses: [],
        ),
      ];

      for (final state in states) {
        final pos = Float32List(CatSoftMeshPainter.vertexCount * 2);
        for (var i = 0; i < CatSoftMeshPainter.vertexCount; i++) {
          final uv = CatSoftMeshPainter.baseUvs[i];
          final disp = CatSoftMeshSimulation.computeDisplacement(uv, profile: profile, state: state);
          pos[i * 2] = dst.left + (uv.dx + disp.dx) * dst.width;
          pos[i * 2 + 1] = dst.top + (uv.dy + disp.dy) * dst.height;
        }
        CatSoftMeshSimulation.enforceFoldFreeGrid(pos, grid: grid, dst: dst);

        for (var r = 0; r < grid; r++) {
          for (var c = 0; c < grid; c++) {
            Offset pt(int rr, int cc) {
              final idx = (rr * cols + cc) * 2;
              return Offset(pos[idx], pos[idx + 1]);
            }
            final tl = pt(r, c);
            final tr = pt(r, c + 1);
            final bl = pt(r + 1, c);
            final br = pt(r + 1, c + 1);
            expect(_triangleSignedArea(tl, tr, bl), greaterThan(0.0), reason: '${profile.breed}/${profile.pose.name} tri1 folded at ($r,$c)');
            expect(_triangleSignedArea(tr, br, bl), greaterThan(0.0), reason: '${profile.breed}/${profile.pose.name} tri2 folded at ($r,$c)');
          }
        }
      }
    }
  });

  test('fast swipe triggers stronger inertial rebound and re-press blends continuously without snapping', () {
    final profile = CatPoseProfile.forCat('orange', pose: CatMeshPose.study);

    final slow = CatSoftMeshSimulation(profile: profile);
    slow.pointerDown(profile.back.center);
    slow.pointerMove(profile.back.center + const Offset(0.08, 0), dtSeconds: 0.25);
    slow.pointerUp();
    _stepSeconds(slow, 0.08);

    final fast = CatSoftMeshSimulation(profile: profile);
    fast.pointerDown(profile.back.center);
    fast.pointerMove(profile.back.center + const Offset(0.08, 0), dtSeconds: 0.016);
    fast.pointerUp();
    _stepSeconds(fast, 0.08);

    expect(fast.snapshot().drag.distance, greaterThan(slow.snapshot().drag.distance),
        reason: 'fast swipe should launch stronger inertial follow-through');

    // Re-press mid-rebound must preserve live motion instead of popping to zero.
    final beforeRepress = fast.snapshot().press;
    fast.pointerDown(profile.crown.center);
    fast.step(1 / 60);
    final afterRepress = fast.snapshot().press;
    expect((afterRepress - beforeRepress).abs(), lessThan(0.25),
        reason: 're-pressing mid-rebound should blend smoothly without popping');
  });

  test('Focus amplitude is gentler than Room on identical physics state', () {
    final profile = CatPoseProfile.forCat('orange', pose: CatMeshPose.home);
    final sim = CatSoftMeshSimulation(profile: profile);
    sim.pointerDown(profile.crown.center);
    _stepSeconds(sim, 0.24);
    final snap = sim.snapshot();
    final roomDisp = CatSoftMeshSimulation.computeDisplacement(profile.crown.center, profile: profile, state: snap, amplitudeScale: 1.0);
    final focusDisp = CatSoftMeshSimulation.computeDisplacement(profile.crown.center, profile: profile, state: snap, amplitudeScale: 0.72);
    expect(focusDisp.distance, lessThan(roomDisp.distance));
    expect(focusDisp.distance / roomDisp.distance, closeTo(0.72, 0.05));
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

  testWidgets('room rejects transparent/occluded touches, settles once on release, and never on cancel', (tester) async {
    var petCalls = 0;
    final seeded = roomPairedDay();
    final layout = CatRoomAnchorLayout.forStage(seeded.cat.stage);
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

    final catBox = find.byKey(const ValueKey('cat-sprite-layer'));
    final rect = tester.getRect(catBox);

    // 1. Transparent upper-right corner inside cat bounding box must NOT trigger petting.
    await tester.tapAt(Offset(rect.left + rect.width * 0.90, rect.top + rect.height * 0.10));
    await tester.pump(const Duration(milliseconds: 100));
    expect(petCalls, 0, reason: 'transparent corner must not trigger petting');

    // 2. Occluded sunflower bed front petal pixel must NOT trigger petting.
    Offset? occludedLocal;
    final mask = CatSoftMeshMasks.forCat(seeded.cat.breed, study: false);
    for (var gy = 48; gy < 63 && occludedLocal == null; gy++) {
      for (var gx = 10; gx < 56 && occludedLocal == null; gx++) {
        final uv = Offset((gx + 0.5) / 64, (gy + 0.5) / 64);
        final local = Offset(uv.dx * layout.catRect.width, uv.dy * layout.catRect.height);
        if (mask.isOpaqueAt(uv) && layout.isCatOccluded(local, showSunflowerBed: true)) {
          occludedLocal = Offset(uv.dx, uv.dy);
        }
      }
    }
    expect(occludedLocal, isNotNull, reason: 'must find an occluded overlap pixel on bed front petal');
    await tester.tapAt(Offset(rect.left + occludedLocal!.dx * rect.width, rect.top + occludedLocal.dy * rect.height));
    await tester.pump(const Duration(milliseconds: 100));
    expect(petCalls, 0, reason: 'sunflower bed front petal must block petting');

    // 3. Cancel mid-swipe on opaque crown must settle zero times.
    final crownPt = Offset(rect.left + rect.width * 0.335, rect.top + rect.height * 0.195);
    final cancelled = await tester.startGesture(crownPt);
    await tester.pump(const Duration(milliseconds: 160));
    await cancelled.moveBy(const Offset(24, 6));
    await tester.pump(const Duration(milliseconds: 80));
    await cancelled.cancel();
    await tester.pump(const Duration(milliseconds: 520));
    expect(petCalls, 0);

    // 4. Hold + cross-zone swipe head -> back -> tail + release settles EXACTLY ONCE.
    final pet = await tester.startGesture(crownPt);
    await tester.pump(const Duration(milliseconds: 200));
    await pet.moveTo(Offset(rect.left + rect.width * 0.74, rect.top + rect.height * 0.56));
    await tester.pump(const Duration(milliseconds: 100));
    await pet.moveTo(Offset(rect.left + rect.width * 0.84, rect.top + rect.height * 0.82));
    await tester.pump(const Duration(milliseconds: 100));
    expect(petCalls, 0, reason: 'reward must not fire mid-gesture');
    await pet.up();
    await tester.pump(const Duration(milliseconds: 520));
    expect(petCalls, 1, reason: 'single gesture must settle reward exactly once');

    // 5. Quick tap on belly settles once.
    await tester.tapAt(Offset(rect.left + rect.width * 0.36, rect.top + rect.height * 0.66));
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

    final catRect = tester.getRect(find.byKey(const ValueKey('cat-sprite-layer')));
    final crownPt = Offset(catRect.left + catRect.width * 0.335, catRect.top + catRect.height * 0.195);
    final gesture = await tester.startGesture(crownPt);
    await tester.pump(const Duration(milliseconds: 180));
    final meshState = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(meshState.currentSnapshot.isAtRest, isFalse, reason: 'exhausted quota must still deform mesh');
    await gesture.up();
    await tester.pump(const Duration(milliseconds: 520));

    expect(tester.takeException(), isNull);
    expect(controller.state.cat.mood, 80);
    expect(controller.state.petCountToday, 3);
    expect(find.text('今天已经摸过3次啦，猫猫舒服得直呼噜'), findsOneWidget);
  });

  testWidgets('focus screen shares mesh with no rewards, ignores transparent hits, and keeps timer/buttons usable', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final seeded = roomPairedDay().copyWith(petCountToday: 0, cat: roomPairedDay().cat.copyWith(mood: 70));
    final controller = SeededAppController(seeded);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          appControllerProvider.overrideWith((_) => controller),
        ],
        child: const MaterialApp(home: FocusScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final catRect = tester.getRect(find.byKey(const ValueKey('study-cat-layer')));
    final meshState = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));

    // Transparent corner above study cat must NOT activate mesh.
    await tester.tapAt(Offset(catRect.left + catRect.width * 0.85, catRect.top + catRect.height * 0.10));
    await tester.pump(const Duration(milliseconds: 100));
    expect(meshState.currentSnapshot.isAtRest, isTrue);

    // Cross-zone swipe on study cat deforms mesh without giving mood/coins/quota.
    final g = await tester.startGesture(Offset(catRect.left + catRect.width * 0.28, catRect.top + catRect.height * 0.22));
    await tester.pump(const Duration(milliseconds: 160));
    expect(meshState.currentSnapshot.isAtRest, isFalse);
    await g.moveTo(Offset(catRect.left + catRect.width * 0.64, catRect.top + catRect.height * 0.46));
    await tester.pump(const Duration(milliseconds: 120));
    await g.moveTo(Offset(catRect.left + catRect.width * 0.90, catRect.top + catRect.height * 0.72));
    await tester.pump(const Duration(milliseconds: 100));
    await g.up();
    await tester.pump(const Duration(milliseconds: 600));

    expect(controller.state.cat.mood, 70);
    expect(controller.state.petCountToday, 0);
    expect(controller.state.self.coins, seeded.self.coins);

    // Primary timer start button remains responsive after petting.
    expect(find.text('25:00'), findsOneWidget);
    await tester.tap(find.text('开始番茄钟'));
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.text('放弃本次专注'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('all 5 v2 cat breeds render cleanly on both Room and Focus stages', (tester) async {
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
      expect(tester.takeException(), isNull, reason: 'room breed $breed should render cleanly');

      final focusCtrl = SeededAppController(base.copyWith(cat: cat));
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            soundServiceProvider.overrideWithValue(NoopSoundService()),
            appControllerProvider.overrideWith((_) => focusCtrl),
          ],
          child: const MaterialApp(home: FocusScreen()),
        ),
      );
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'focus breed $breed should render cleanly');
    }
  });
}
