import 'dart:io';
import 'dart:math' as math;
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
import 'package:meow_focus/core/widgets/cat_orange_alive_rig.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/features/focus/presentation/focus_screen.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

import 'support/ui_test_harness.dart';

const bool _captureCompare = bool.fromEnvironment('CAPTURE_SWIPE_COMPARE');
const String _outDir = String.fromEnvironment('COMPARE_DIR', defaultValue: '../demo-swipe-compare');

Future<void> _savePng(WidgetTester tester, GlobalKey key, String relPath, {double pixelRatio = 2.0}) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_outDir/$relPath');
    file.parent.createSync(recursive: true);
    file.writeAsBytesSync(data!.buffer.asUint8List());
  });
}

Future<void> _precacheOrangeRig(WidgetTester tester, GlobalKey key) async {
  final ctx = key.currentContext!;
  await tester.runAsync(() async {
    final paths = <String>[
      AssetManifest.v2HomeBackground,
      AssetManifest.v2StudyBackground,
      AssetManifest.v2GrainTile,
      AssetManifest.v2SunflowerBedBack,
      AssetManifest.v2SunflowerBedFront,
      'assets/images/v2/cats/cat_orange_home.png',
      'assets/images/v2/cats/cat_orange_study.png',
      for (final spec in const [CatOrangeRigSpec.home, CatOrangeRigSpec.study]) ...[
        spec.bodyAsset,
        spec.leftEar.asset,
        spec.rightEar.asset,
        spec.tail.asset,
        if (spec.elbowOccluderAsset != null) spec.elbowOccluderAsset!,
        for (final eye in [spec.leftEye, spec.rightEye]) ...[
          eye.maskAsset,
          eye.coverAsset,
          eye.irisAsset,
          eye.pupilAsset,
          eye.lidAsset,
        ],
      ],
    ];
    for (final path in paths) {
      await precacheImage(AssetImage(path), ctx);
    }
  });
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
}

Offset _uvToGlobal(Rect catRect, Offset uv) =>
    Offset(catRect.left + uv.dx * catRect.width, catRect.top + uv.dy * catRect.height);

void main() {
  setUpAll(loadMeowFonts);

  testWidgets(
    'capture dual-page slow-swipe, reversal, and localized dwell/micro-rub comparison',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final base = roomPairedDay();
      final orangeCat = CatState(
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

      const fps = 24;
      const stepMs = 42;
      final log = <String>[];

      Future<void> runScenario({
        required String scene,
        required GlobalKey key,
        required Rect catRect,
        required InteractiveCatMeshState mesh,
        required double rightX,
        required Offset cheek,
        required double rubAmp,
      }) async {
        // Timeline (12.0s @ 24fps = 288 frames):
        //   0.0 - 4.0s : Continuous SLOW swipe L->R at ~0.03 uv/s (0.16 -> 0.28)
        //   4.0 - 8.2s : Back-and-forth horizontal swipe with 0.40s endpoint deceleration pauses
        //                (4.0-5.4 R, 5.4-5.8 pause R, 5.8-7.2 L, 7.2-7.6 pause L, 7.6-8.2 move to cheek)
        //   8.2 - 11.0s: Localized cheek micro-rub dwell -> triggers nuzzle & happy squint
        //  11.0 - 12.0s: Drag left away from cheek -> exits nuzzle & eyes reopen cleanly!
        const totalFrames = 12 * fps;
        TestGesture? g;
        var maxSlowSquint = 0.0;
        var maxSlowBlink = 0.0;
        var maxRevSquint = 0.0;
        var maxRevBlink = 0.0;
        var maxDwellSquint = 0.0;
        var maxDwellNuz = 0.0;
        var endDragAwaySquint = 0.0;

        log.add('=== $scene (fps=$fps, slow~0.03uv/s, revPause=0.40s, rubAmp=$rubAmp) ===');
        await _savePng(tester, key, '${scene}_kf/00_rest.png');

        for (var f = 0; f < totalFrames; f++) {
          final t = f / fps;
          String phase = 'idle';
          Offset uv = const Offset(0.16, 0.21);

          if (f == 0) {
            uv = const Offset(0.16, 0.21);
            g = await tester.startGesture(_uvToGlobal(catRect, uv));
            phase = 'slow_swipe';
          } else if (t < 4.0) {
            // Ultra-slow constant glide (~0.03 uv/s, well below old 0.045 speed threshold!)
            final u = 0.16 + 0.030 * t;
            uv = Offset(u, 0.21);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'slow_swipe';
          } else if (t < 5.4) {
            // Accelerate to right endpoint & ease into turnaround
            final p = (t - 4.0) / 1.4;
            final e = 0.5 - 0.5 * math.cos(p * math.pi);
            final u = 0.28 + (rightX - 0.28) * e;
            uv = Offset(u, 0.21);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'reversal';
          } else if (t < 5.8) {
            // 0.40s endpoint pause at right turnaround
            uv = Offset(rightX, 0.21);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'reversal_pause_r';
          } else if (t < 7.2) {
            // Reverse left with cosine turnaround deceleration
            final p = (t - 5.8) / 1.4;
            final e = 0.5 - 0.5 * math.cos(p * math.pi);
            final u = rightX + (0.16 - rightX) * e;
            uv = Offset(u, 0.21);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'reversal';
          } else if (t < 7.6) {
            // 0.40s endpoint pause at left turnaround
            uv = const Offset(0.16, 0.21);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'reversal_pause_l';
          } else if (t < 8.1) {
            // Glide onto right cheek
            final p = (t - 7.6) / 0.5;
            uv = Offset(0.16 + (cheek.dx - 0.16) * p, 0.21 + (cheek.dy - 0.21) * p);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'move_to_cheek';
          } else if (t < 11.0) {
            // Localized cozy cheek micro-rubbing -> genuine dwell!
            final ht = t - 8.1;
            uv = Offset(
              cheek.dx + rubAmp * math.sin(ht * 2.2),
              cheek.dy + rubAmp * 0.75 * math.cos(ht * 1.9),
            );
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'dwell_rub';
          } else {
            // Drag away back toward left forehead -> exits nuzzle, eyes reopen cleanly!
            final p = ((t - 11.0) / 1.0).clamp(0.0, 1.0);
            uv = Offset(cheek.dx + (0.20 - cheek.dx) * p, cheek.dy + (0.21 - cheek.dy) * p);
            await g!.moveTo(_uvToGlobal(catRect, uv));
            phase = 'drag_away';
          }

          await tester.pump(const Duration(milliseconds: stepMs));
          await _savePng(tester, key, '${scene}_seq/f${f.toString().padLeft(4, '0')}.png');

          final a = mesh.currentAliveSnapshot;
          if (phase == 'slow_swipe') {
            if (a.happySquint > maxSlowSquint) maxSlowSquint = a.happySquint;
            if (a.blink > maxSlowBlink) maxSlowBlink = a.blink;
          } else if (phase.startsWith('reversal')) {
            if (a.happySquint > maxRevSquint) maxRevSquint = a.happySquint;
            if (a.blink > maxRevBlink) maxRevBlink = a.blink;
          } else if (phase == 'dwell_rub') {
            if (a.happySquint > maxDwellSquint) maxDwellSquint = a.happySquint;
            if (a.nuzzleStrength > maxDwellNuz) maxDwellNuz = a.nuzzleStrength;
          } else if (phase == 'drag_away' && f == totalFrames - 1) {
            endDragAwaySquint = a.happySquint;
          }

          if (f % 12 == 0 || f == (5.75 * fps).round() || f == (7.55 * fps).round() || f == (10.5 * fps).round()) {
            log.add(
              'f=$f t=${t.toStringAsFixed(2)}s [$phase] uv=(${uv.dx.toStringAsFixed(3)},${uv.dy.toStringAsFixed(3)}) '
              'blink=${a.blink.toStringAsFixed(2)} squint=${a.happySquint.toStringAsFixed(2)} '
              'gaze=(${a.gazeNorm.dx.toStringAsFixed(2)},${a.gazeNorm.dy.toStringAsFixed(2)}) '
              'nuz=${a.nuzzleStrength.toStringAsFixed(2)}',
            );
          }

          if (f == (2.8 * fps).round()) {
            await _savePng(tester, key, '${scene}_kf/01_slow_swipe.png');
          }
          if (f == (5.75 * fps).round()) {
            await _savePng(tester, key, '${scene}_kf/02_reversal_pause_r.png');
          }
          if (f == (7.55 * fps).round()) {
            await _savePng(tester, key, '${scene}_kf/03_reversal_pause_l.png');
          }
          if (f == (10.5 * fps).round()) {
            await _savePng(tester, key, '${scene}_kf/04_dwell_rub_nuzzle.png');
          }
          if (f == totalFrames - 1) {
            await _savePng(tester, key, '${scene}_kf/05_drag_away_reopen.png');
          }
        }
        if (g != null) await g.up();

        log.add(
          'SUMMARY $scene: maxSlowSquint=${maxSlowSquint.toStringAsFixed(3)} maxSlowBlink=${maxSlowBlink.toStringAsFixed(3)} '
          'maxRevSquint=${maxRevSquint.toStringAsFixed(3)} maxRevBlink=${maxRevBlink.toStringAsFixed(3)} '
          'maxDwellSquint=${maxDwellSquint.toStringAsFixed(3)} maxDwellNuz=${maxDwellNuz.toStringAsFixed(3)} '
          'endDragAwaySquint=${endDragAwaySquint.toStringAsFixed(3)}\n',
        );

        expect(maxSlowSquint, lessThan(0.05), reason: '$scene slow swipe must stay wide-eyed');
        expect(maxSlowBlink, lessThan(0.05), reason: '$scene slow swipe must not blink');
        expect(maxRevSquint, lessThan(0.05), reason: '$scene reversal endpoint pauses must stay wide-eyed');
        expect(maxRevBlink, lessThan(0.05), reason: '$scene reversals must not blink');
        expect(maxDwellNuz, greaterThan(0.95), reason: '$scene localized micro-rub must reach nuzzle');
        expect(endDragAwaySquint, lessThan(0.10), reason: '$scene dragging away must reopen eyes');
      }

      // 1. ROOM
      final roomKey = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          home: Scaffold(
            body: RepaintBoundary(
              key: roomKey,
              child: SizedBox(
                width: 390,
                height: 844,
                child: CatRoomStage(
                  cat: orangeCat,
                  actionState: CatActionState.idleNap,
                  lightingMode: RoomLightingMode.day,
                  latestNote: '',
                  showStarryWall: false,
                  showSunflowerBed: true,
                  showFeatherToy: false,
                  onTapCat: () {},
                  onTapBowl: () {},
                  aliveSeed: 2026,
                  debugShowTouchIndicator: true,
                ),
              ),
            ),
          ),
        ),
      );
      await _precacheOrangeRig(tester, roomKey);
      await runScenario(
        scene: 'room',
        key: roomKey,
        catRect: tester.getRect(find.byKey(const ValueKey('cat-sprite-layer'))),
        mesh: tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh)),
        rightX: 0.48,
        cheek: const Offset(0.485, 0.375),
        rubAmp: 0.004,
      );

      // 2. FOCUS
      final focusKey = GlobalKey();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            soundServiceProvider.overrideWithValue(NoopSoundService()),
            appControllerProvider.overrideWith((_) => SeededAppController(base.copyWith(cat: orangeCat))),
          ],
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            home: RepaintBoundary(
              key: focusKey,
              child: const FocusScreen(
                aliveSeed: 2033,
                debugShowTouchIndicator: true,
              ),
            ),
          ),
        ),
      );
      await _precacheOrangeRig(tester, focusKey);
      await runScenario(
        scene: 'focus',
        key: focusKey,
        catRect: tester.getRect(find.byKey(const ValueKey('study-cat-layer'))),
        mesh: tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh)),
        rightX: 0.40,
        cheek: const Offset(0.395, 0.35),
        rubAmp: 0.003,
      );

      final logFile = File('$_outDir/compare_telemetry.txt');
      logFile.parent.createSync(recursive: true);
      logFile.writeAsStringSync(log.join('\n'));
      expect(tester.takeException(), isNull);
    },
    skip: !_captureCompare,
  );
}
