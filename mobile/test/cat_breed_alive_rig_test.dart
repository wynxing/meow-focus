import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/widgets/cat_orange_alive_rig.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';

const adaptedBreeds = ['calico', 'ragdoll', 'siamese', 'british_shorthair'];

CatOrangeAliveSnapshot combined(CatOrangeRigSpec spec, double sign) =>
    CatOrangeAliveSnapshot(
      blink: 0.65,
      happySquint: 0.47,
      gazeNorm: Offset(sign, -0.25),
      leftEarDeg: -spec.earTouchMaxDeg * sign,
      rightEarDeg: spec.earTouchMaxDeg * sign,
      tailSway: sign,
      tailPhase: sign * 1.57,
      nuzzleOffset: spec.nuzzleMaxOffset * sign * 0.6,
      nuzzleTiltRad: spec.nuzzleMaxTiltRad * sign * 0.7,
      nuzzleActive: true,
      nuzzleStrength: 0.7,
    );

void main() {
  for (final breed in adaptedBreeds) {
    for (final pose in CatMeshPose.values) {
      final profile = CatPoseProfile.forCat(breed, pose: pose);
      final spec = CatOrangeRigSpec.forCat(breed, pose: pose)!;
      test('$breed ${pose.name}: intact body, planted paws and local joint motion', () {
        expect(spec.bodyAsset, 'assets/images/v2/cats/cat_${breed}_${pose.name}.png');
        for (final sign in [-1.0, 1.0]) {
          final snapshot = combined(spec, sign);
          Offset motion(Offset uv) => CatOrangeAlivePainter.jointOffset(
                uv * CatOrangeRigSpec.spriteSize, spec, snapshot,
              );
          for (final paw in profile.paws) {
            expect(motion(paw.center).distance, lessThan(0.001));
          }
          expect(motion(profile.leftEar.tip).distance, greaterThan(1));
          expect(motion(profile.rightEar.tip).distance, greaterThan(1));
          // Do not drag an anchored tail root with the moving tip.
          expect(motion(profile.tail.root).distance, lessThan(0.01));
          expect(motion(profile.tail.tip).distance, greaterThan(1));
          const delta = 1 / CatSoftMeshPainter.grid;
          for (final uv in CatSoftMeshPainter.baseUvs) {
            for (final d in [const Offset(delta, 0), const Offset(0, delta)]) {
              final strain = (motion(uv) - motion(uv + d)).distance;
              expect(strain, lessThan(delta * CatOrangeRigSpec.spriteSize * 0.7));
            }
          }
        }
      });

      testWidgets('$breed ${pose.name}: load and render both extreme combined poses', (tester) async {
        await tester.runAsync(() async {
          final assets = await CatOrangeRigAssets.load(spec, ImageConfiguration.empty);
          try {
            expect(assets.ownedInfoCount, 7);
            expect(assets.body.width, 1024);
            expect(assets.body.height, 1024);
            for (final pair in [(spec.leftEye, assets.leftEye), (spec.rightEye, assets.rightEye)]) {
              for (final image in [pair.$2.iris, pair.$2.pupil, pair.$2.lid]) {
                expect(image.width, pair.$1.box.width.round());
                expect(image.height, pair.$1.box.height.round());
              }
            }
            for (final sign in [-1.0, 1.0]) {
              final recorder = ui.PictureRecorder();
              CatOrangeAlivePainter(
                origImage: assets.body,
                assets: assets,
                profile: profile,
                meshState: CatSoftMeshSnapshot.rest,
                aliveState: combined(spec, sign),
                amplitudeScale: pose == CatMeshPose.study ? 0.72 : 1,
              ).paint(Canvas(recorder), const Size.square(1024));
              final picture = recorder.endRecording();
              final image = await picture.toImage(1024, 1024);
              try {
                final rgba = (await image.toByteData())!;
                // Stable contact regions should stay opaque (no detached cuts
                // or gaps introduced by the additional joint deformation).
                for (final paw in profile.paws) {
                  final x = (paw.center.dx * 1024).round();
                  final y = (paw.center.dy * 1024).round();
                  expect(rgba.getUint8((y * 1024 + x) * 4 + 3), greaterThan(200));
                }
              } finally {
                image.dispose();
                picture.dispose();
              }
            }
          } finally {
            assets.dispose();
            expect(assets.ownedInfoCount, 0);
          }
        });
      });
    }
  }

  testWidgets('same-pose breed changes replace the exact rig and cancel stale eye loads', (tester) async {
    Widget mesh(String breed) {
      final spec = CatOrangeRigSpec.forCat(breed, pose: CatMeshPose.home)!;
      return MaterialApp(
        home: SizedBox.square(
          dimension: 260,
          child: InteractiveCatMesh(
            hitZoneKey: const ValueKey('breed-rig-hit'),
            assetPath: spec.bodyAsset,
            profile: CatPoseProfile.forCat(breed, pose: CatMeshPose.home),
            aliveRigSpec: spec,
            aliveSeed: 44,
          ),
        ),
      );
    }
    await tester.pumpWidget(mesh('orange'));
    final state = tester.state<InteractiveCatMeshState>(find.byType(InteractiveCatMesh));
    Future<void> waitFor(String breed) async {
      for (var i = 0; i < 60; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 40)));
        await tester.pump();
        if (state.loadedAliveSpec?.breed == breed) break;
      }
      expect(state.loadedAliveSpec?.breed, breed);
      expect(state.aliveOwnedInfoCount, 7);
    }
    await waitFor('orange');
    // Begin calico's asset load, then change again before it can complete.
    await tester.pumpWidget(mesh('calico'));
    await tester.pumpWidget(mesh('ragdoll'));
    await waitFor('ragdoll');
    await tester.pumpWidget(mesh('siamese'));
    await waitFor('siamese');
    await tester.pumpWidget(mesh('british_shorthair'));
    await waitFor('british_shorthair');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
    expect(tester.takeException(), isNull);
  });
}
