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

const bool _captureDemo = bool.fromEnvironment('CAPTURE_DEMO');
const String _demoDir = String.fromEnvironment('DEMO_DIR', defaultValue: '../demo-r3');

Future<void> _savePng(WidgetTester tester, GlobalKey key, String relPath, {double pixelRatio = 2.0}) async {
  final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
  await tester.runAsync(() async {
    final image = await boundary.toImage(pixelRatio: pixelRatio);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    final file = File('$_demoDir/$relPath');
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
    'capture round3 orange cat portrait demo sequences (room 18s, focus 12s) and face keyframes',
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

      // Fixed seeds chosen to show calm rest pause, natural blink, ear flick, and tail sway cleanly.
      const roomSeed = 2026;
      const focusSeed = 2033;
      const fps = 24;
      const stepMs = 42; // ~23.8 fps smooth playback with fast deterministic capture

      // ============================================================
      // 1. ROOM DEMO (18s = 432 frames) — 780x1688 portrait @ pixelRatio 2.0
      // ============================================================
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
                  aliveSeed: roomSeed,
                  debugShowTouchIndicator: true,
                ),
              ),
            ),
          ),
        ),
      );
      await _precacheOrangeRig(tester, roomKey);

      final rRect = tester.getRect(find.byKey(const ValueKey('cat-sprite-layer')));
      final rMesh = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));

      const roomTotalFrames = 18 * fps; // 432 frames (~18.0s)
      final roomTelemetry = <String>[];
      TestGesture? rg;
      var savedBlinkHalf = false;
      var savedBlinkClosed = false;
      var savedEarFlick = false;
      var minLeftEar = 0.0;
      var maxLeftEar = 0.0;
      var maxTailUp = 0.0;
      var minTailDown = 0.0;

      // Capture exact rest baseline frame.
      await _savePng(tester, roomKey, 'room_keyframes/00_rest.png');

      for (var f = 0; f < roomTotalFrames; f++) {
        final t = f / fps;

        // Scripted gentle touch timeline:
        //  0.0 - 5.2s : Calm idle wait (breathing room, blink, independent ear flick, tail sway)
        //  5.2 - 9.0s : Touch glides above eyes left -> right -> left (wide-open gaze tracking, no eye occlusion!)
        //  9.0 - 14.2s: Steady petting hold on right cheek (active nuzzle + happy squint + tail!)
        // 14.2 - 18.0s: Release & natural follow-through recovery + post-pet blink
        if (f == (5.2 * fps).round()) {
          rg = await tester.startGesture(_uvToGlobal(rRect, const Offset(0.16, 0.22)));
        } else if (t > 5.2 && t < 9.0 && rg != null) {
          final p = ((t - 5.2) / 3.8).clamp(0.0, 1.0);
          // Smooth sweep: left forehead -> right forehead (wide open eyes follow clearly!).
          final u = 0.16 + 0.34 * (0.5 - 0.5 * math.cos(p * math.pi));
          final v = 0.21 + 0.03 * math.sin(p * math.pi);
          await rg.moveTo(_uvToGlobal(rRect, Offset(u, v)));
        } else if (t >= 9.0 && t < 14.2 && rg != null) {
          // Settle onto right cheek with gentle cozy rubbing micro-motion -> triggers nuzzle!
          final holdT = t - 9.0;
          final blend = (holdT / 0.5).clamp(0.0, 1.0);
          final u = 0.50 * (1 - blend) + (0.485 + 0.004 * math.sin(holdT * 2.0)) * blend;
          final v = 0.21 * (1 - blend) + (0.375 + 0.003 * math.cos(holdT * 1.8)) * blend;
          await rg.moveTo(_uvToGlobal(rRect, Offset(u, v)));
        } else if (f == (14.2 * fps).round() && rg != null) {
          await rg.up();
          rg = null;
        }

        await tester.pump(const Duration(milliseconds: stepMs));
        await _savePng(tester, roomKey, 'room_seq/f${f.toString().padLeft(4, '0')}.png');

        final a = rMesh.currentAliveSnapshot;
        if (f % 12 == 0 || a.blink > 0.45) {
          roomTelemetry.add(
            'f=$f t=${t.toStringAsFixed(2)}s blink=${a.blink.toStringAsFixed(2)} '
            'squint=${a.happySquint.toStringAsFixed(2)} gaze=(${a.gazeNorm.dx.toStringAsFixed(2)},${a.gazeNorm.dy.toStringAsFixed(2)}) '
            'ear=(${a.leftEarDeg.toStringAsFixed(1)},${a.rightEarDeg.toStringAsFixed(1)}) '
            'tail=${a.tailSway.toStringAsFixed(2)} nuz=${a.nuzzleStrength.toStringAsFixed(2)}',
          );
        }

        // Capture extreme ear & tail keyframes for zoomed seam review!
        if (a.leftEarDeg < minLeftEar - 0.5) {
          minLeftEar = a.leftEarDeg;
          await _savePng(tester, roomKey, 'room_keyframes/extra_ear_left_neg.png');
        }
        if (a.leftEarDeg > maxLeftEar + 0.5) {
          maxLeftEar = a.leftEarDeg;
          await _savePng(tester, roomKey, 'room_keyframes/extra_ear_left_pos.png');
        }
        if (a.tailSway > maxTailUp + 0.08) {
          maxTailUp = a.tailSway;
          await _savePng(tester, roomKey, 'room_keyframes/extra_tail_up.png');
        }
        if (a.tailSway < minTailDown - 0.08) {
          minTailDown = a.tailSway;
          await _savePng(tester, roomKey, 'room_keyframes/extra_tail_down.png');
        }

        // Grab crisp real-Flutter keyframe snapshots!
        if (!savedBlinkHalf && t > 1.5 && a.blink >= 0.35 && a.blink <= 0.72) {
          await _savePng(tester, roomKey, 'room_keyframes/01_idle_blink_half.png');
          savedBlinkHalf = true;
        }
        if (!savedBlinkClosed && t > 1.5 && a.blink >= 0.90) {
          await _savePng(tester, roomKey, 'room_keyframes/02_idle_blink_closed.png');
          savedBlinkClosed = true;
        }
        if (!savedEarFlick && t > 1.5 && t < 5.2 && (a.leftEarDeg - a.rightEarDeg).abs() > 4.0) {
          await _savePng(tester, roomKey, 'room_keyframes/03_idle_ear_independent.png');
          savedEarFlick = true;
        }
        if (f == (5.8 * fps).round()) {
          await _savePng(tester, roomKey, 'room_keyframes/04_gaze_left.png');
        }
        if (f == (8.5 * fps).round()) {
          await _savePng(tester, roomKey, 'room_keyframes/05_gaze_right.png');
        }
        if (f == (12.0 * fps).round()) {
          await _savePng(tester, roomKey, 'room_keyframes/06_nuzzle_active.png');
        }
        if (f == (14.6 * fps).round()) {
          await _savePng(tester, roomKey, 'room_keyframes/07_release_settle.png');
        }
        if (f == (17.5 * fps).round()) {
          await _savePng(tester, roomKey, 'room_keyframes/08_recovered.png');
        }
      }
      if (rg != null) await rg.up();

      // ============================================================
      // 2. FOCUS DEMO (14s = 336 frames) — restrained study companion
      // ============================================================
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
                aliveSeed: focusSeed,
                debugShowTouchIndicator: true,
              ),
            ),
          ),
        ),
      );
      await _precacheOrangeRig(tester, focusKey);

      final fRect = tester.getRect(find.byKey(const ValueKey('study-cat-layer')));
      final fMesh = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));

      const focusTotalFrames = 14 * fps; // 336 frames (~14.0s)
      final focusTelemetry = <String>[];
      TestGesture? fg;
      var fSavedBlink = false;
      var fMaxTail = 0.0;
      var fMinTail = 0.0;
      var fSavedHalfSquint = false;

      await _savePng(tester, focusKey, 'focus_keyframes/00_rest.png');

      for (var f = 0; f < focusTotalFrames; f++) {
        final t = f / fps;

        //  0.0 - 5.2s : Calm idle study (guarantees natural blink + gentle draped tail S-wave!)
        //  5.2 - 8.2s : Touch glides above eyes left -> right (eyes wide open tracking clearly!)
        //  8.2 - 11.4s: Steady petting hold on right cheek (restrained nuzzle + soft squint)
        // 11.4 - 14.0s: Release & natural recovery
        if (f == (5.2 * fps).round()) {
          fg = await tester.startGesture(_uvToGlobal(fRect, const Offset(0.16, 0.22)));
        } else if (t > 5.2 && t < 8.2 && fg != null) {
          final p = ((t - 5.2) / 3.0).clamp(0.0, 1.0);
          final u = 0.16 + 0.24 * (0.5 - 0.5 * math.cos(p * math.pi));
          final v = 0.21 + 0.025 * math.sin(p * math.pi);
          await fg.moveTo(_uvToGlobal(fRect, Offset(u, v)));
        } else if (t >= 8.2 && t < 11.4 && fg != null) {
          final holdT = t - 8.2;
          final blend = (holdT / 0.45).clamp(0.0, 1.0);
          final u = 0.40 * (1 - blend) + (0.395 + 0.003 * math.sin(holdT * 1.8)) * blend;
          final v = 0.21 * (1 - blend) + (0.35 + 0.002 * math.cos(holdT * 1.5)) * blend;
          await fg.moveTo(_uvToGlobal(fRect, Offset(u, v)));
        } else if (f == (11.4 * fps).round() && fg != null) {
          await fg.up();
          fg = null;
        }

        await tester.pump(const Duration(milliseconds: stepMs));
        await _savePng(tester, focusKey, 'focus_seq/f${f.toString().padLeft(4, '0')}.png');

        final a = fMesh.currentAliveSnapshot;
        if (f % 12 == 0 || a.blink > 0.45) {
          focusTelemetry.add(
            'f=$f t=${t.toStringAsFixed(2)}s blink=${a.blink.toStringAsFixed(2)} '
            'squint=${a.happySquint.toStringAsFixed(2)} gaze=(${a.gazeNorm.dx.toStringAsFixed(2)},${a.gazeNorm.dy.toStringAsFixed(2)}) '
            'ear=(${a.leftEarDeg.toStringAsFixed(1)},${a.rightEarDeg.toStringAsFixed(1)}) '
            'tail=${a.tailSway.toStringAsFixed(2)} nuz=${a.nuzzleStrength.toStringAsFixed(2)}',
          );
        }

        if (!fSavedBlink && t > 1.5 && a.blink >= 0.72) {
          await _savePng(tester, focusKey, 'focus_keyframes/01_idle_blink.png');
          fSavedBlink = true;
        }
        if (!fSavedHalfSquint && a.happySquint >= 0.25 && a.happySquint <= 0.52) {
          await _savePng(tester, focusKey, 'focus_keyframes/extra_half_squint.png');
          fSavedHalfSquint = true;
        }
        if (a.tailSway > fMaxTail + 0.08) {
          fMaxTail = a.tailSway;
          await _savePng(tester, focusKey, 'focus_keyframes/extra_tail_right.png');
        }
        if (a.tailSway < fMinTail - 0.08) {
          fMinTail = a.tailSway;
          await _savePng(tester, focusKey, 'focus_keyframes/extra_tail_left.png');
        }
        if (f == (5.7 * fps).round()) {
          await _savePng(tester, focusKey, 'focus_keyframes/02_gaze_left.png');
        }
        if (f == (7.8 * fps).round()) {
          await _savePng(tester, focusKey, 'focus_keyframes/03_gaze_right.png');
        }
        if (f == (10.1 * fps).round()) {
          await _savePng(tester, focusKey, 'focus_keyframes/04_nuzzle_active.png');
        }
        if (f == (11.8 * fps).round()) {
          await _savePng(tester, focusKey, 'focus_keyframes/05_release_settle.png');
        }
        if (f == (13.6 * fps).round()) {
          await _savePng(tester, focusKey, 'focus_keyframes/06_recovered.png');
        }
      }
      if (fg != null) await fg.up();

      final logFile = File('$_demoDir/telemetry.txt');
      logFile.parent.createSync(recursive: true);
      logFile.writeAsStringSync(
        '=== ROOM (seed=$roomSeed, 18s @ ${fps}fps) ===\n'
        '${roomTelemetry.join('\n')}\n\n'
        '=== FOCUS (seed=$focusSeed, 14s @ ${fps}fps) ===\n'
        '${focusTelemetry.join('\n')}\n',
      );
      expect(tester.takeException(), isNull);
    },
    skip: !_captureDemo,
  );
}
