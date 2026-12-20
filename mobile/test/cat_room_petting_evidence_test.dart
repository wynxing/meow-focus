import 'dart:io';
import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

import 'support/ui_test_harness.dart';

const bool _captureEvidence = bool.fromEnvironment('CAPTURE_EVIDENCE');
const String _evidenceDir = String.fromEnvironment('EVIDENCE_DIR', defaultValue: '../evidence');

Future<void> _saveRepaintPng(WidgetTester tester, GlobalKey key, String filename) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final outDir = Directory(_evidenceDir);
    if (!outDir.existsSync()) outDir.createSync(recursive: true);
    File('${outDir.path}/$filename').writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _precacheStage(WidgetTester tester, GlobalKey key) async {
  final ctx = key.currentContext!;
  await tester.runAsync(() async {
    for (final path in const [
      AssetManifest.v2HomeBackground,
      AssetManifest.v2GrainTile,
      AssetManifest.v2SunflowerBedBack,
      AssetManifest.v2SunflowerBedFront,
      'assets/images/v2/cats/cat_orange_home.png',
      'assets/images/v2/cats/cat_calico_home.png',
    ]) {
      await precacheImage(AssetImage(path), ctx);
    }
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 60));
}

Widget _wrapStage(GlobalKey key, CatState cat, {bool showBed = true, Size size = const Size(390, 844)}) {
  return MaterialApp(
    debugShowCheckedModeBanner: false,
    home: Scaffold(
      body: RepaintBoundary(
        key: key,
        child: SizedBox(
          width: size.width,
          height: size.height,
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

void main() {
  setUpAll(loadMeowFonts);

  testWidgets('capture orange cat + sunflower bed layering and petting keyframes', (tester) async {
    final base = roomPairedDay();

    // 1. Standard 390x844 stage 1 keyframes (rest, hold, slide right, slide left, rebound mid, rebound settled)
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final key1 = GlobalKey();
    await tester.pumpWidget(_wrapStage(key1, base.cat.copyWith(stage: 1)));
    await _precacheStage(tester, key1);
    await _saveRepaintPng(tester, key1, '01_rest_stage1_standard.png');

    final zone = find.byKey(const ValueKey('room-cat-pet-zone'));
    final zoneCenter = tester.getCenter(zone);

    final g = await tester.startGesture(Offset(zoneCenter.dx, zoneCenter.dy - 14));
    await tester.pump(const Duration(milliseconds: 220));
    await _saveRepaintPng(tester, key1, '02_hold_press.png');

    await g.moveBy(const Offset(42, 6));
    await tester.pump(const Duration(milliseconds: 80));
    await _saveRepaintPng(tester, key1, '03_slide_right.png');

    await g.moveBy(const Offset(-84, 0));
    await tester.pump(const Duration(milliseconds: 80));
    await _saveRepaintPng(tester, key1, '04_slide_left.png');

    await g.up();
    await tester.pump(const Duration(milliseconds: 90));
    await _saveRepaintPng(tester, key1, '05_rebound_mid.png');

    await tester.pump(const Duration(milliseconds: 500));
    await _saveRepaintPng(tester, key1, '06_rebound_settled.png');

    // 2. Stage 4 growth check (390x844)
    final key4 = GlobalKey();
    await tester.pumpWidget(_wrapStage(key4, base.cat.copyWith(stage: 4)));
    await _precacheStage(tester, key4);
    await _saveRepaintPng(tester, key4, '07_rest_stage4_standard.png');

    // 3. Small viewport check (360x640, stage 1)
    tester.view.physicalSize = const Size(360, 640);
    final keySmall = GlobalKey();
    await tester.pumpWidget(_wrapStage(keySmall, base.cat.copyWith(stage: 1), size: const Size(360, 640)));
    await _precacheStage(tester, keySmall);
    await _saveRepaintPng(tester, keySmall, '08_rest_stage1_small.png');

    // 4. Default wicker basket (showSunflowerBed: false) compatibility
    tester.view.physicalSize = const Size(390, 844);
    final keyWicker = GlobalKey();
    await tester.pumpWidget(_wrapStage(keyWicker, base.cat.copyWith(stage: 1), showBed: false));
    await _precacheStage(tester, keyWicker);
    await _saveRepaintPng(tester, keyWicker, '09_wicker_default_rest.png');

    // 5. Other breed compatibility (calico + sunflower bed)
    final keyCalico = GlobalKey();
    final calico = CatState(
      id: 2,
      name: '花卷',
      breed: 'calico',
      stage: 2,
      level: 3,
      exp: 10,
      nextLevelExp: 90,
      satiety: 80,
      mood: 90,
      visualStatus: 'energetic',
    );
    await tester.pumpWidget(_wrapStage(keyCalico, calico));
    await _precacheStage(tester, keyCalico);
    await _saveRepaintPng(tester, keyCalico, '10_calico_compat.png');
  }, skip: !_captureEvidence);
}
