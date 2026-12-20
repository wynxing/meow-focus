// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/widgets/cat_orange_alive_rig.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/features/focus/presentation/focus_screen.dart';
import 'package:meow_focus/features/room/presentation/room_screen.dart';

import 'support/ui_test_harness.dart';

void _advance(CatOrangeAliveSimulation sim, double seconds, {double dt = 1 / 60}) {
  final steps = (seconds / dt).round();
  for (var i = 0; i < steps; i++) {
    sim.step(dt);
  }
}

void main() {
  setUpAll(loadMeowFonts);

  test('orange rig spec applies only to orange breed; all other breeds stay untouched', () {
    expect(CatOrangeRigSpec.forCat('orange', pose: CatMeshPose.home), isNotNull);
    expect(CatOrangeRigSpec.forCat('orange', pose: CatMeshPose.study), isNotNull);
    for (final other in const ['calico', 'ragdoll', 'siamese', 'british_shorthair']) {
      expect(CatOrangeRigSpec.forCat(other, pose: CatMeshPose.home), isNull);
      expect(CatOrangeRigSpec.forCat(other, pose: CatMeshPose.study), isNull);
    }
  });

  test('alive simulation keeps initial quiet pause for goldens then runs natural blink, independent ears, and tail sway', () {
    final sim = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 42);

    // First 0.6s stays calm & completely at rest so golden captures stay exact.
    _advance(sim, 0.6);
    expect(sim.snapshot().isRest, isTrue, reason: 'initial idle pause must remain calm for baselines');

    var sawBlink = false;
    var sawFullBlink = false;
    var sawLeftWithoutRight = false;
    var sawRightWithoutLeft = false;
    var maxTail = 0.0;
    var sawTailPauseAfterSway = false;
    var tailEverActive = false;

    for (var i = 0; i < 60 * 14; i++) {
      sim.step(1 / 60);
      final s = sim.snapshot();
      if (s.blink > 0.2) sawBlink = true;
      if (s.blink > 0.92) sawFullBlink = true;
      if (s.leftEarDeg.abs() > 2.5 && s.rightEarDeg.abs() < 1.0) sawLeftWithoutRight = true;
      if (s.rightEarDeg.abs() > 2.5 && s.leftEarDeg.abs() < 1.0) sawRightWithoutLeft = true;
      if (s.tailSway.abs() > maxTail) maxTail = s.tailSway.abs();
      if (s.tailSway.abs() > 0.35) tailEverActive = true;
      if (tailEverActive && s.tailSway.abs() < 0.08) sawTailPauseAfterSway = true;
    }

    expect(sawBlink, isTrue, reason: 'orange cat must blink naturally during idle');
    expect(sawFullBlink, isTrue, reason: 'blink should reach full closure');
    expect(sawLeftWithoutRight, isTrue, reason: 'left ear must move independently');
    expect(sawRightWithoutLeft, isTrue, reason: 'right ear must move independently');
    expect(maxTail, greaterThan(0.35), reason: 'tail must sway autonomously during idle');
    expect(sawTailPauseAfterSway, isTrue, reason: 'tail should leave calm pauses between sways');
  });

  test('gaze tracks touch left/right within bounds and settles smoothly on release', () {
    final sim = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 7);

    // Look left.
    sim.setTouch(holding: true, touchUv: const Offset(0.10, 0.34), region: CatPetRegion.leftCheek);
    _advance(sim, 0.35);
    final leftGaze = sim.snapshot().gazeNorm;
    expect(leftGaze.dx, lessThan(-0.55));
    expect(leftGaze.dx.abs(), lessThanOrEqualTo(1.0));
    expect(leftGaze.dy.abs(), lessThanOrEqualTo(1.0));

    // Look right.
    sim.setTouch(holding: true, touchUv: const Offset(0.58, 0.30), region: CatPetRegion.rightCheek);
    _advance(sim, 0.40);
    final rightGaze = sim.snapshot().gazeNorm;
    expect(rightGaze.dx, greaterThan(0.55));
    expect(rightGaze.dx.abs(), lessThanOrEqualTo(1.0));

    // Release: gaze lingers softly then returns toward center.
    sim.setTouch(holding: false, touchUv: const Offset(0.58, 0.30), region: CatPetRegion.rightCheek);
    _advance(sim, 0.12);
    final linger = sim.snapshot().gazeNorm;
    expect(linger.dx, greaterThan(0.25), reason: 'gaze should linger warmly right after release');
    _advance(sim, 1.10);
    final settled = sim.snapshot().gazeNorm;
    expect(settled.dx.abs(), lessThan(0.10), reason: 'gaze should settle back to center');
  });

  test('continuous left-right gliding keeps eyes open watching the pointer without premature squinting', () {
    final sim = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 2026);
    for (var i = 0; i < 60; i++) {
      final u = 0.16 + 0.34 * (i / 59.0);
      sim.setTouch(holding: true, touchUv: Offset(u, 0.22), region: CatPetRegion.crown);
      sim.step(1 / 60);
    }
    final mid = sim.snapshot();
    expect(mid.gazeNorm.dx, greaterThan(0.40), reason: 'eyes must track pointer across face');
    expect(mid.happySquint, lessThan(0.20), reason: 'brisk gliding must keep eyes open instead of squinting');
  });

  test('sustained petting triggers directional nuzzle with happy squint and smooth settle on release', () {
    final sim = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 11);

    // Brief touch (< 0.45s) should NOT trigger full nuzzle immediately.
    sim.setTouch(holding: true, touchUv: const Offset(0.49, 0.36), region: CatPetRegion.rightCheek);
    _advance(sim, 0.25);
    expect(sim.isNuzzling, isFalse);

    // Continuing to pet past 0.45s activates directional nuzzle toward the right cheek.
    _advance(sim, 0.95);
    final nuzzling = sim.snapshot();
    expect(nuzzling.nuzzleActive, isTrue);
    expect(nuzzling.nuzzleStrength, greaterThan(0.65));
    expect(nuzzling.nuzzleOffset.dx, greaterThan(4.0), reason: 'head should lean toward right hand');
    expect(nuzzling.nuzzleTiltRad, greaterThan(0.015), reason: 'head should tilt gently into right hand');
    expect(nuzzling.happySquint, greaterThan(0.55), reason: 'sustained petting should soften into happy squint');

    // Release produces smooth follow-through settle (never snaps to zero on next frame!).
    sim.setTouch(holding: false, touchUv: const Offset(0.49, 0.36), region: CatPetRegion.rightCheek);
    sim.step(1 / 60);
    final rightAfter = sim.snapshot();
    expect(rightAfter.nuzzleStrength, greaterThan(0.55), reason: 'must settle smoothly without popping');
    _advance(sim, 1.8);
    final settled = sim.snapshot();
    expect(settled.nuzzleStrength, lessThan(0.05));
    expect(settled.nuzzleOffset.distance, lessThan(0.5));
    expect(settled.happySquint, lessThan(0.05));
  });

  test('study pose rig stays more restrained than home pose across ears, nuzzle, and squint', () {
    final home = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 99);
    final study = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.study, seed: 99);

    home.setTouch(holding: true, touchUv: const Offset(0.48, 0.34), region: CatPetRegion.rightCheek);
    study.setTouch(holding: true, touchUv: const Offset(0.42, 0.34), region: CatPetRegion.rightCheek);
    _advance(home, 1.25);
    _advance(study, 1.25);

    final hs = home.snapshot();
    final ss = study.snapshot();
    expect(ss.nuzzleOffset.distance, lessThan(hs.nuzzleOffset.distance));
    expect(ss.nuzzleTiltRad.abs(), lessThan(hs.nuzzleTiltRad.abs()));
    expect(ss.happySquint, lessThan(hs.happySquint));
    expect(CatOrangeRigSpec.study.earIdleMaxDeg, lessThan(CatOrangeRigSpec.home.earIdleMaxDeg));
    expect(CatOrangeRigSpec.study.restraintScale, lessThan(CatOrangeRigSpec.home.restraintScale));
  });

  test('6-second simulation runs fast (performance budget sanity)', () {
    final sim = CatOrangeAliveSimulation(spec: CatOrangeRigSpec.home, seed: 3);
    final sw = Stopwatch()..start();
    sim.setTouch(holding: true, touchUv: const Offset(0.42, 0.30), region: CatPetRegion.crown);
    _advance(sim, 6.0);
    sw.stop();
    expect(sw.elapsedMilliseconds, lessThan(250), reason: '360 alive-rig ticks should stay negligible');
  });

  testWidgets('disableAnimations pauses alive ticker; non-orange breed keeps ticker stopped', (tester) async {
    final base = roomPairedDay();

    // 1. Orange cat with disableAnimations: true stops ticker when idle.
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: ProviderScope(
          overrides: [
            soundServiceProvider.overrideWithValue(NoopSoundService()),
            appControllerProvider.overrideWith((_) => SeededAppController(base)),
          ],
          child: const MaterialApp(home: RoomScreen()),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final orangeState = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(orangeState.isTickerActive, isFalse, reason: 'reduced motion must pause idle ticker');

    // 2. Non-orange breed (calico) never starts idle alive ticker.
    final calico = base.copyWith(
      cat: CatState(
        id: base.cat.id,
        name: base.cat.name,
        breed: 'calico',
        stage: 1,
        level: base.cat.level,
        exp: base.cat.exp,
        nextLevelExp: base.cat.nextLevelExp,
        satiety: base.cat.satiety,
        mood: base.cat.mood,
        visualStatus: base.cat.visualStatus,
      ),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          appControllerProvider.overrideWith((_) => SeededAppController(calico)),
        ],
        child: const MaterialApp(home: RoomScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final calicoState = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(calicoState.isTickerActive, isFalse, reason: 'other breeds must keep idle ticker stopped');
  });

  testWidgets('app lifecycle pause stops orange alive ticker and resume restarts it', (tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          appControllerProvider.overrideWith((_) => SeededAppController(roomPairedDay())),
        ],
        child: const MaterialApp(home: RoomScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    final meshState = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(meshState.isTickerActive, isTrue);

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
    await tester.pump();
    expect(meshState.isTickerActive, isFalse, reason: 'backgrounded app must pause alive animation');

    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump();
    expect(meshState.isTickerActive, isTrue, reason: 'resumed app must restart alive animation');
  });

  testWidgets('Room preserves single reward per sustained nuzzle gesture with orange rig active', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final roomSeed = roomPairedDay().copyWith(petCountToday: 0, cat: roomPairedDay().cat.copyWith(mood: 60));
    final roomCtrl = SeededAppController(roomSeed);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          soundServiceProvider.overrideWithValue(NoopSoundService()),
          appControllerProvider.overrideWith((_) => roomCtrl),
        ],
        child: const MaterialApp(home: RoomScreen()),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    final rRect = tester.getRect(find.byKey(const ValueKey('cat-sprite-layer')));
    final g = await tester.startGesture(Offset(rRect.left + rRect.width * 0.48, rRect.top + rRect.height * 0.36));
    for (var i = 0; i < 36; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    final rMesh = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(rMesh.currentAliveSnapshot.nuzzleActive, isTrue, reason: 'sustained room petting must activate nuzzle');
    expect(roomCtrl.state.petCountToday, 0, reason: 'reward settles only on release');
    await g.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(roomCtrl.state.petCountToday, 1, reason: 'single gesture settles exactly once');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Focus preserves zero reward and usable timer after sustained nuzzle with orange rig active', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final focusSeed = roomPairedDay().copyWith(petCountToday: 0, cat: roomPairedDay().cat.copyWith(mood: 60));
    final focusCtrl = SeededAppController(focusSeed);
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
    await tester.pump(const Duration(milliseconds: 200));
    final fRect = tester.getRect(find.byKey(const ValueKey('study-cat-layer')));
    final fg = await tester.startGesture(Offset(fRect.left + fRect.width * 0.39, fRect.top + fRect.height * 0.34));
    for (var i = 0; i < 36; i++) {
      await tester.pump(const Duration(milliseconds: 33));
    }
    final fMesh = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    expect(fMesh.currentAliveSnapshot.nuzzleActive, isTrue);
    await fg.up();
    await tester.pump(const Duration(milliseconds: 300));
    expect(focusCtrl.state.petCountToday, 0, reason: 'focus petting grants no reward');
    expect(focusCtrl.state.cat.mood, 60);
    await tester.tap(find.text('开始番茄钟'));
    await tester.pump(const Duration(milliseconds: 150));
    expect(find.text('放弃本次专注'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
