import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/painting.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/assets/asset_manifest.dart' as art;
import 'package:meow_focus/core/widgets/cat_orange_alive_rig.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';

CatOrangeAliveSnapshot extreme(double sign) => CatOrangeAliveSnapshot(
      blink: 0,
      happySquint: 0,
      gazeNorm: Offset(sign, 0),
      leftEarDeg: -12 * sign,
      rightEarDeg: 12 * sign,
      tailSway: sign,
      tailPhase: 1.57 * sign,
      nuzzleOffset: Offset.zero,
      nuzzleTiltRad: 0,
      nuzzleActive: false,
      nuzzleStrength: 0,
    );

void main() {
  for (final pose in [CatMeshPose.home, CatMeshPose.study]) {
    final study = pose == CatMeshPose.study;
    final spec = CatOrangeRigSpec.forCat('orange', pose: pose)!;
    test(
        '${pose.name} animates the intact master without pulling the paw or forehead',
        () {
      expect(
          spec.bodyAsset, art.AssetManifest.v2CatAsset('orange', study: study));
      for (final sign in [-1.0, 1.0]) {
        final state = extreme(sign);
        Offset motion(double x, double y) =>
            CatOrangeAlivePainter.jointOffset(Offset(x, y), spec, state);
        expect(motion(study ? 290 : 325, 215), Offset.zero);
        expect(motion(study ? 790 : 625, study ? 720 : 862), Offset.zero);
        expect(motion(study ? 167 : 150, study ? 140 : 85).distance,
            greaterThan(5));
        expect(motion(study ? 413 : 515, study ? 125 : 85).distance,
            greaterThan(5));
        expect(motion(780, 818).distance, greaterThan(8));
        for (final uv in CatSoftMeshPainter.baseUvs) {
          final p = uv * 1024;
          const delta = 1024 / CatSoftMeshPainter.grid;
          for (final d in [Offset(delta, 0), Offset(0, delta)]) {
            final diff = motion(p.dx, p.dy) - motion(p.dx + d.dx, p.dy + d.dy);
            expect(diff.distance, lessThan(delta * 0.7),
                reason: 'joint strain at $p');
          }
        }
      }
    });
    testWidgets(
        '${pose.name} keeps a continuous silhouette at both swing extremes',
        (tester) async {
      await tester.runAsync(() async {
        final assets =
            await CatOrangeRigAssets.load(spec, ImageConfiguration.empty);
        try {
          for (final sign in [-1.0, 1.0]) {
            final rec = ui.PictureRecorder();
            final canvas = Canvas(rec);
            CatOrangeAlivePainter(
                    origImage: assets.body,
                    assets: assets,
                    profile: CatPoseProfile.forCat('orange', pose: pose),
                    meshState: CatSoftMeshSnapshot.rest,
                    aliveState: extreme(sign),
                    amplitudeScale: 1)
                .paint(canvas, const Size.square(1024));
            final pic = rec.endRecording();
            final frame = await pic.toImage(1024, 1024);
            pic.dispose();
            final rgba = (await frame.toByteData())!;
            void solid(int x, int y, int w, int h) {
              for (int j = y; j < y + h; j++) {
                for (int i = x; i < x + w; i++) {
                  if (rgba.getUint8((j * 1024 + i) * 4 + 3) < 245) {
                    fail('gap at $i,$j');
                  }
                }
              }
            }

            if (study) {
              solid(853, 595, 74, 60);
            } else {
              solid(163, 205, 315, 55);
              solid(680, 774, 260, 87);
            }
            const folder = String.fromEnvironment('CONTOUR_DIR');
            if (folder.isNotEmpty) {
              final png =
                  await frame.toByteData(format: ui.ImageByteFormat.png);
              await File('$folder/${pose.name}-${sign > 0 ? "out" : "in"}.png')
                  .writeAsBytes(png!.buffer.asUint8List());
            }
            frame.dispose();
          }
        } finally {
          assets.dispose();
        }
      });
    });
  }
}
