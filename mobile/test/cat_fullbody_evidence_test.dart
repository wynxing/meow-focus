import 'dart:io';
import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/providers/app_providers.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/features/focus/presentation/focus_screen.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

import 'support/ui_test_harness.dart';

const bool _captureEvidence = bool.fromEnvironment('CAPTURE_EVIDENCE');
const String _evidenceDir = String.fromEnvironment('EVIDENCE_DIR', defaultValue: '../evidence-r2');

Future<void> _savePng(WidgetTester tester, GlobalKey key, String relPath) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_evidenceDir/$relPath');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _precacheAll(WidgetTester tester, GlobalKey key) async {
  final ctx = key.currentContext!;
  await tester.runAsync(() async {
    for (final path in const [
      AssetManifest.v2HomeBackground,
      AssetManifest.v2StudyBackground,
      AssetManifest.v2GrainTile,
      AssetManifest.v2SunflowerBedBack,
      AssetManifest.v2SunflowerBedFront,
      'assets/images/v2/cats/cat_orange_home.png',
      'assets/images/v2/cats/cat_calico_home.png',
      'assets/images/v2/cats/cat_ragdoll_home.png',
      'assets/images/v2/cats/cat_siamese_home.png',
      'assets/images/v2/cats/cat_british_shorthair_home.png',
      'assets/images/v2/cats/cat_orange_study.png',
      'assets/images/v2/cats/cat_calico_study.png',
      'assets/images/v2/cats/cat_ragdoll_study.png',
      'assets/images/v2/cats/cat_siamese_study.png',
      'assets/images/v2/cats/cat_british_shorthair_study.png',
    ]) {
      await precacheImage(AssetImage(path), ctx);
    }
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
}

Widget _wrapRoom(GlobalKey key, CatState cat, {bool showBed = true}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: 390,
          height: 844,
          child: CatRoomStage(
            cat: cat,
            actionState: CatActionState.happyPet,
            lightingMode: RoomLightingMode.day,
            latestNote: '刚留了一碗小鱼干，加油！',
            showStarryWall: false,
            showSunflowerBed: showBed,
            showFeatherToy: false,
            onTapCat: () {},
            onTapBowl: () {},
          ),
        ),
      ),
    ),
  );
}

Widget _wrapFocus(GlobalKey key, AppViewState state) {
  return ProviderScope(
    overrides: [
      soundServiceProvider.overrideWithValue(NoopSoundService()),
      appControllerProvider.overrideWith((_) => SeededAppController(state)),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      home: RepaintBoundary(
        key: key,
        child: const FocusScreen(),
      ),
    ),
  );
}

Offset _uvToGlobal(Rect catRect, Offset uv) =>
    Offset(catRect.left + uv.dx * catRect.width, catRect.top + uv.dy * catRect.height);

void main() {
  setUpAll(loadMeowFonts);

  testWidgets('capture round2 continuous frames and 5-breed comparisons', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final base = roomPairedDay();

    // ------------------------------------------------------------
    // 1. ROOM (orange home) keyframes + 36-frame continuous video sequence
    // ------------------------------------------------------------
    final roomKey = GlobalKey();
    final orangeHome = CatState(
      id: base.cat.id,
      name: base.cat.name,
      breed: 'orange',
      stage: 1,
      level: base.cat.level,
      exp: base.cat.exp,
      nextLevelExp: base.cat.nextLevelExp,
      satiety: base.cat.satiety,
      mood: base.cat.mood,
      visualStatus: base.cat.visualStatus,
    );
    final homeProf = CatPoseProfile.forCat('orange', pose: CatMeshPose.home);
    await tester.pumpWidget(_wrapRoom(roomKey, orangeHome));
    await _precacheAll(tester, roomKey);
    await _savePng(tester, roomKey, 'room/00_rest.png');

    final rRect = tester.getRect(find.byKey(const ValueKey('cat-sprite-layer')));

    // Multi-part press keyframes: ear, crown, cheek, chin, belly.
    final roomParts = <(String, Offset)>[
      ('01_left_ear_press.png', homeProf.leftEar.tip),
      ('03_crown_dent.png', homeProf.crown.center),
      ('04_cheek_rub.png', homeProf.rightCheek.center),
      ('05_chin_lift.png', homeProf.chin.center),
      ('06_belly_squish.png', homeProf.chestBelly.center),
    ];
    for (final (name, uv) in roomParts) {
      final g = await tester.startGesture(_uvToGlobal(rRect, uv));
      await tester.pump(const Duration(milliseconds: 220));
      if (name.contains('cheek')) {
        await g.moveTo(_uvToGlobal(rRect, uv + const Offset(0.035, 0.0)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      await _savePng(tester, roomKey, 'room/$name');
      await g.up();
      if (name.contains('left_ear')) {
        await tester.pump(const Duration(milliseconds: 110));
        await _savePng(tester, roomKey, 'room/02_left_ear_rebound.png');
        await tester.pump(const Duration(milliseconds: 700));
      } else {
        await tester.pump(const Duration(milliseconds: 850));
      }
    }

    // Continuous 36-frame head -> back -> tail swipe + rebound (30fps ≈ 33ms step)
    var frameIdx = 0;
    final rs = await tester.startGesture(_uvToGlobal(rRect, homeProf.crown.center));
    for (var i = 0; i < 18; i++) {
      final t = i / 17.0;
      final pt = t <= 0.5
          ? Offset.lerp(homeProf.crown.center, homeProf.back.center, t * 2)!
          : Offset.lerp(homeProf.back.center, homeProf.tail.mid, (t - 0.5) * 2)!;
      await rs.moveTo(_uvToGlobal(rRect, pt));
      await tester.pump(const Duration(milliseconds: 33));
      await _savePng(tester, roomKey, 'room_seq/f${frameIdx.toString().padLeft(3, '0')}.png');
      if (i == 1) await _savePng(tester, roomKey, 'room/07_swipe_head.png');
      if (i == 9) await _savePng(tester, roomKey, 'room/08_swipe_back.png');
      if (i == 17) await _savePng(tester, roomKey, 'room/09_swipe_tail.png');
      frameIdx++;
    }
    await rs.up();
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 33));
      await _savePng(tester, roomKey, 'room_seq/f${frameIdx.toString().padLeft(3, '0')}.png');
      if (i == 3) await _savePng(tester, roomKey, 'room/10_rebound_mid.png');
      frameIdx++;
    }
    await tester.pump(const Duration(milliseconds: 450));
    await _savePng(tester, roomKey, 'room/11_rebound_settled.png');

    // ------------------------------------------------------------
    // 2. FOCUS (orange study) keyframes + 36-frame continuous video sequence
    // ------------------------------------------------------------
    final focusKey = GlobalKey();
    final studyProf = CatPoseProfile.forCat('orange', pose: CatMeshPose.study);
    await tester.pumpWidget(_wrapFocus(focusKey, base.copyWith(cat: orangeHome)));
    await _precacheAll(tester, focusKey);
    await _savePng(tester, focusKey, 'focus/00_rest.png');

    final fRect = tester.getRect(find.byKey(const ValueKey('study-cat-layer')));

    final focusParts = <(String, Offset)>[
      ('01_left_ear_press.png', studyProf.leftEar.tip),
      ('02_crown_dent.png', studyProf.crown.center),
      ('03_cheek_rub.png', studyProf.rightCheek.center),
      ('04_chin_lift.png', studyProf.chin.center),
      ('05_belly_squish.png', studyProf.chestBelly.center),
    ];
    for (final (name, uv) in focusParts) {
      final g = await tester.startGesture(_uvToGlobal(fRect, uv));
      await tester.pump(const Duration(milliseconds: 220));
      if (name.contains('cheek')) {
        await g.moveTo(_uvToGlobal(fRect, uv + const Offset(0.032, 0.0)));
        await tester.pump(const Duration(milliseconds: 90));
      }
      await _savePng(tester, focusKey, 'focus/$name');
      await g.up();
      await tester.pump(const Duration(milliseconds: 850));
    }

    frameIdx = 0;
    final fs = await tester.startGesture(_uvToGlobal(fRect, studyProf.crown.center));
    for (var i = 0; i < 18; i++) {
      final t = i / 17.0;
      final pt = t <= 0.5
          ? Offset.lerp(studyProf.crown.center, studyProf.back.center, t * 2)!
          : Offset.lerp(studyProf.back.center, studyProf.tail.mid, (t - 0.5) * 2)!;
      await fs.moveTo(_uvToGlobal(fRect, pt));
      await tester.pump(const Duration(milliseconds: 33));
      await _savePng(tester, focusKey, 'focus_seq/f${frameIdx.toString().padLeft(3, '0')}.png');
      if (i == 1) await _savePng(tester, focusKey, 'focus/06_swipe_head.png');
      if (i == 9) await _savePng(tester, focusKey, 'focus/07_swipe_back.png');
      if (i == 17) await _savePng(tester, focusKey, 'focus/08_swipe_tail.png');
      frameIdx++;
    }
    await fs.up();
    for (var i = 0; i < 18; i++) {
      await tester.pump(const Duration(milliseconds: 33));
      await _savePng(tester, focusKey, 'focus_seq/f${frameIdx.toString().padLeft(3, '0')}.png');
      if (i == 3) await _savePng(tester, focusKey, 'focus/09_rebound_mid.png');
      frameIdx++;
    }
    await tester.pump(const Duration(milliseconds: 450));
    await _savePng(tester, focusKey, 'focus/10_rebound_settled.png');

    // ------------------------------------------------------------
    // 3. ALL 5 BREEDS x 2 POSES (rest + crown/tail deform)
    // ------------------------------------------------------------
    for (final breed in const ['orange', 'calico', 'ragdoll', 'siamese', 'british_shorthair']) {
      final cat = CatState(
        id: base.cat.id,
        name: base.cat.name,
        breed: breed,
        stage: 1,
        level: base.cat.level,
        exp: base.cat.exp,
        nextLevelExp: base.cat.nextLevelExp,
        satiety: base.cat.satiety,
        mood: base.cat.mood,
        visualStatus: base.cat.visualStatus,
      );
      final hp = CatPoseProfile.forCat(breed, pose: CatMeshPose.home);
      final sp = CatPoseProfile.forCat(breed, pose: CatMeshPose.study);

      final bkHome = GlobalKey();
      await tester.pumpWidget(_wrapRoom(bkHome, cat));
      await _precacheAll(tester, bkHome);
      await _savePng(tester, bkHome, 'breeds/home_${breed}_rest.png');
      final brh = tester.getRect(find.byKey(const ValueKey('cat-sprite-layer')));
      final gh = await tester.startGesture(_uvToGlobal(brh, hp.crown.center));
      await tester.pump(const Duration(milliseconds: 220));
      await _savePng(tester, bkHome, 'breeds/home_${breed}_deform.png');
      await gh.up();
      await tester.pump(const Duration(milliseconds: 400));

      final bkStudy = GlobalKey();
      await tester.pumpWidget(_wrapFocus(bkStudy, base.copyWith(cat: cat)));
      await _precacheAll(tester, bkStudy);
      await _savePng(tester, bkStudy, 'breeds/study_${breed}_rest.png');
      final brs = tester.getRect(find.byKey(const ValueKey('study-cat-layer')));
      final gs = await tester.startGesture(_uvToGlobal(brs, sp.back.center));
      await tester.pump(const Duration(milliseconds: 140));
      await gs.moveTo(_uvToGlobal(brs, sp.tail.mid));
      await tester.pump(const Duration(milliseconds: 180));
      await _savePng(tester, bkStudy, 'breeds/study_${breed}_deform.png');
      await gs.up();
      await tester.pump(const Duration(milliseconds: 400));
    }
  }, skip: !_captureEvidence);
}
