import 'dart:io';
import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:meow_focus/core/assets/asset_manifest.dart';
import 'package:meow_focus/core/models/app_models.dart';
import 'package:meow_focus/core/widgets/cat_life.dart';
import 'package:meow_focus/core/widgets/cat_orange_alive_rig.dart';
import 'package:meow_focus/core/widgets/cat_soft_mesh.dart';
import 'package:meow_focus/features/room/presentation/widgets/cat_room_stage.dart';

const _breeds = ['orange', 'calico', 'ragdoll', 'siamese', 'british_shorthair'];
const _capture = bool.fromEnvironment('CAPTURE_LIFE_EVIDENCE');
const _evidenceDir = String.fromEnvironment(
  'LIFE_EVIDENCE_DIR',
  defaultValue: '../evidence-cat-life',
);

CatLifeContext _context({
  String breed = 'orange',
  int mood = 90,
  int satiety = 90,
  int id = 1,
  bool night = false,
  bool feather = false,
}) =>
    CatLifeContext(
      catId: id,
      breed: breed,
      mood: mood,
      satiety: satiety,
      nightLighting: night,
      hasFeatherToy: feather,
    );

DateTime _day() => DateTime(2026, 1, 1, 13);
DateTime _night() => DateTime(2026, 1, 1, 23);

Map<CatLifeMoment, int> _counts(
  CatLifeContext context, {
  DateTime Function()? now,
}) {
  final counts = <CatLifeMoment, int>{};
  for (var seed = 0; seed < 40; seed++) {
    final sim = CatLifeSimulation(
      context: context,
      seed: seed,
      now: now ?? _day,
    );
    var last = CatLifeMoment.quiet;
    for (var frame = 0; frame < 12000; frame++) {
      final current = sim.step(0.025, allowed: true).moment;
      if (current != CatLifeMoment.quiet && last != current) {
        counts[current] = (counts[current] ?? 0) + 1;
      }
      last = current;
    }
  }
  return counts;
}

void main() {
  test(
      'day, night, mood, toy and breed gently bias choices without excluding actions',
      () {
    final day = _counts(_context());
    final night = _counts(_context(), now: _night);
    final dimmed = _counts(_context(night: true));
    final quieter = _counts(_context(mood: 20, satiety: 15));
    final toy = _counts(_context(feather: true));
    expect(
      night[CatLifeMoment.dozing]!,
      greaterThan(day[CatLifeMoment.dozing]!),
    );
    expect(dimmed[CatLifeMoment.dozing], night[CatLifeMoment.dozing]);
    expect(
      night[CatLifeMoment.tailPlay]!,
      lessThan(day[CatLifeMoment.tailPlay]!),
    );
    expect(
      quieter[CatLifeMoment.tailPlay]!,
      lessThan(day[CatLifeMoment.tailPlay]!),
    );
    expect(
      toy[CatLifeMoment.tailPlay]!,
      greaterThan(day[CatLifeMoment.tailPlay]!),
    );

    final breedTendencies = {
      'calico': CatLifeMoment.curious,
      'ragdoll': CatLifeMoment.slowBlink,
      'siamese': CatLifeMoment.listening,
      'british_shorthair': CatLifeMoment.dozing,
    };
    for (final entry in breedTendencies.entries) {
      final profile = _counts(_context(breed: entry.key));
      expect(profile.keys.toSet(), day.keys.toSet());
      expect(
        profile[entry.value]!,
        greaterThan(day[entry.value]!),
        reason: entry.key,
      );
    }
  });

  test(
      'clock and seed are reproducible; moments do not repeat or queue while hidden',
      () {
    final a = CatLifeSimulation(context: _context(), seed: 14, now: _day);
    final b = CatLifeSimulation(context: _context(), seed: 14, now: _day);
    CatLifeMoment previous = CatLifeMoment.quiet;
    CatLifeMoment lastSeen = CatLifeMoment.quiet;
    var distinctCount = 0;
    var quietFrames = 0;
    for (var i = 0; i < 7000; i++) {
      final f = a.step(0.025, allowed: true);
      final g = b.step(0.025, allowed: true);
      expect(f.moment, g.moment);
      expect(f.strength, g.strength);
      expect(f.strength, inInclusiveRange(0, 1));
      expect(f.lid, inInclusiveRange(0, 1));
      expect(f.tailEnergy, inInclusiveRange(0, 1));
      if (f.moment == CatLifeMoment.quiet) {
        quietFrames++;
      } else if (f.moment != lastSeen) {
        expect(quietFrames, greaterThanOrEqualTo(130));
        expect(f.moment, isNot(previous));
        previous = f.moment;
        distinctCount++;
        quietFrames = 0;
      }
      lastSeen = f.moment;
    }
    expect(distinctCount, greaterThan(8));

    // Cancel even if an action is in flight. Hidden wall time never queues one.
    a.noteInteraction();
    for (var i = 0; i < 1500; i++) {
      expect(a.step(0.05, allowed: false), same(CatLifeExpression.rest));
    }
    for (var i = 0; i < 60; i++) {
      expect(a.step(0.05, allowed: true), same(CatLifeExpression.rest));
    }
  });

  test(
    'recent touch increases the chance of a warm blink without requiring it',
    () {
      int warmBlinks(bool touched) {
        var count = 0;
        for (var seed = 0; seed < 200; seed++) {
          final sim = CatLifeSimulation(
            context: _context(),
            seed: seed,
            now: _day,
          );
          if (touched) sim.noteInteraction();
          CatLifeMoment moment = CatLifeMoment.quiet;
          for (var i = 0; i < 150; i++) {
            moment = sim.step(0.05, allowed: true).moment;
            if (moment != CatLifeMoment.quiet) break;
          }
          if (moment == CatLifeMoment.slowBlink) count++;
        }
        return count;
      }

      expect(warmBlinks(true), greaterThan(warmBlinks(false)));
    },
  );

  test(
    'same cat updates do not restart idle; new cat has its own calm interval',
    () {
      final sim = CatLifeSimulation(context: _context(), seed: 9, now: _day);
      var active = false;
      for (var i = 0; i < 150; i++) {
        sim.updateContext(_context(mood: i.isEven ? 85 : 90));
        active |= sim.step(0.05, allowed: true).moment != CatLifeMoment.quiet;
      }
      expect(active, isTrue);
      sim.updateContext(_context(id: 2, breed: 'calico'));
      for (var i = 0; i < 60; i++) {
        expect(sim.step(0.05, allowed: true), same(CatLifeExpression.rest));
      }
    },
  );

  for (final breed in _breeds) {
    testWidgets(
      '$breed coordinated moments render via intact rig with stable contact',
      (tester) async {
        final spec = CatOrangeRigSpec.forCat(breed, pose: CatMeshPose.home)!;
        final profile = CatPoseProfile.forCat(breed, pose: CatMeshPose.home);
        final sim = CatOrangeAliveSimulation(
          spec: spec,
          seed: 42,
          lifeContext: _context(breed: breed, feather: true),
          lifeNow: _day,
        );
        final snapshots = <CatLifeMoment, CatOrangeAliveSnapshot>{};
        final momentFrames = <CatLifeMoment, int>{};
        // Opt-in motion evidence captures a complete bout at 10 Hz, not just
        // the prettiest frame. Keep normal CI lightweight.
        final captureMotion = _capture && breed == 'orange';
        const captureMoments = {
          CatLifeMoment.tailPlay,
          CatLifeMoment.listening,
          CatLifeMoment.dozing,
        };
        final motionFrames = <CatLifeMoment, List<CatOrangeAliveSnapshot>>{};
        final motionComplete = <CatLifeMoment>{};
        for (var i = 0;
            i < 60 * 300 &&
                (snapshots.length < 5 ||
                    (captureMotion &&
                        motionComplete.length < captureMoments.length));
            i++) {
          sim.step(1 / 60);
          final snap = sim.snapshot();
          final moment = sim.lifeMoment;
          if (i % 6 == 0) {
            expect(snap.blink, inInclusiveRange(0, 1));
            expect(snap.tailSway.abs(), lessThan(1.2));
            expect(snap.nuzzleTiltRad.abs(), lessThan(0.13));
            expect(snap.gazeNorm.distance, lessThan(1.5));
            expect(snap.nuzzleActive, isFalse);
            expect(snap.nuzzleStrength, 0);
          }
          if (moment == CatLifeMoment.quiet) {
            if (captureMotion) {
              motionComplete
                  .addAll(momentFrames.keys.where(captureMoments.contains));
            }
            momentFrames.clear();
            continue;
          }
          final frames = (momentFrames[moment] ?? 0) + 1;
          momentFrames[moment] = frames;
          if (captureMotion &&
              captureMoments.contains(moment) &&
              !motionComplete.contains(moment) &&
              frames % 6 == 1) {
            motionFrames.putIfAbsent(moment, () => []).add(snap);
          }
          final captureFrame = switch (moment) {
            CatLifeMoment.slowBlink => 45,
            CatLifeMoment.dozing => 120,
            _ => 75,
          };
          if (frames == captureFrame) snapshots[moment] = snap;
        }
        expect(
          snapshots.keys,
          containsAll(
            CatLifeMoment.values.where((m) => m != CatLifeMoment.quiet),
          ),
        );

        // Validate the actual new rendered poses, not just synthetic offsets.
        await tester.runAsync(() async {
          final assets = await CatOrangeRigAssets.load(
            spec,
            ImageConfiguration.empty,
          );
          try {
            for (final entry in snapshots.entries) {
              final recorder = ui.PictureRecorder();
              CatOrangeAlivePainter(
                origImage: assets.body,
                assets: assets,
                profile: profile,
                meshState: CatSoftMeshSnapshot.rest,
                aliveState: entry.value,
                amplitudeScale: 1,
              ).paint(Canvas(recorder), const Size.square(1024));
              final picture = recorder.endRecording();
              final image = await picture.toImage(1024, 1024);
              try {
                final rgba = (await image.toByteData())!;
                for (final paw in profile.paws) {
                  final x = (paw.center.dx * 1024).round();
                  final y = (paw.center.dy * 1024).round();
                  expect(
                    rgba.getUint8((y * 1024 + x) * 4 + 3),
                    greaterThan(200),
                  );
                }
                if (_capture) {
                  final png = await image.toByteData(
                    format: ui.ImageByteFormat.png,
                  );
                  final file = File(
                    '$_evidenceDir/${breed}_${entry.key.name}.png',
                  );
                  file.parent.createSync(recursive: true);
                  file.writeAsBytesSync(png!.buffer.asUint8List());
                }
              } finally {
                image.dispose();
                picture.dispose();
              }
            }
            if (captureMotion) {
              expect(motionComplete, containsAll(captureMoments));
              for (final sequence in motionFrames.entries) {
                for (var i = 0; i < sequence.value.length; i++) {
                  final recorder = ui.PictureRecorder();
                  CatOrangeAlivePainter(
                    origImage: assets.body,
                    assets: assets,
                    profile: profile,
                    meshState: CatSoftMeshSnapshot.rest,
                    aliveState: sequence.value[i],
                    amplitudeScale: 1,
                  ).paint(Canvas(recorder), const Size.square(512));
                  final picture = recorder.endRecording();
                  final image = await picture.toImage(512, 512);
                  try {
                    final png =
                        await image.toByteData(format: ui.ImageByteFormat.png);
                    final frame = i.toString().padLeft(3, '0');
                    final file = File(
                        '$_evidenceDir/orange_motion/${sequence.key.name}/$frame.png');
                    file.parent.createSync(recursive: true);
                    file.writeAsBytesSync(png!.buffer.asUint8List());
                  } finally {
                    image.dispose();
                    picture.dispose();
                  }
                }
              }
            }
          } finally {
            assets.dispose();
          }
        });
      },
    );
  }

  test(
    'study pose stays restrained and a prop look yields to real petting',
    () {
      final study = CatOrangeAliveSimulation(
        spec: CatOrangeRigSpec.study,
        seed: 23,
        lifeContext: _context(),
      );
      final home = CatOrangeAliveSimulation(
        spec: CatOrangeRigSpec.home,
        seed: 23,
        lifeContext: _context(),
      );
      for (var i = 0; i < 360; i++) {
        study.step(1 / 60);
        home.step(1 / 60);
        expect(study.lifeMoment, CatLifeMoment.quiet);
      }
      home.triggerToyLook(const Offset(1.3, 0.5));
      for (var i = 0; i < 45; i++) {
        home.step(1 / 60);
        expect(home.lifeMoment, CatLifeMoment.quiet);
      }
      expect(home.snapshot().gazeNorm.dx, greaterThan(0.7));
      expect(home.snapshot().nuzzleActive, isFalse);
      home.setTouch(
        holding: true,
        touchUv: const Offset(0.08, 0.3),
        region: CatPetRegion.leftCheek,
      );
      for (var i = 0; i < 20; i++) {
        home.triggerToyLook(const Offset(1.3, 0.5));
        home.step(1 / 60);
      }
      expect(home.snapshot().gazeNorm.dx, lessThan(-0.5));
      expect(home.lifeMoment, CatLifeMoment.quiet);
      home.setTouch(
        holding: false,
        touchUv: const Offset(0.08, 0.3),
        region: CatPetRegion.leftCheek,
      );
      home.setIdleEnabled(false);
      home.triggerToyLook(const Offset(1.3, 0.5));
      home.triggerCozyBlink();
      for (var i = 0; i < 600; i++) {
        home.step(1 / 60);
        expect(home.lifeMoment, CatLifeMoment.quiet);
      }
      expect(home.snapshot().isRest, isTrue);
    },
  );

  testWidgets(
    'room feeds visual context and reduced motion pauses the new behavior',
    (tester) async {
      final cat = CatState(
        id: 9,
        name: '小橘',
        breed: 'orange',
        stage: 1,
        level: 1,
        exp: 0,
        nextLevelExp: 30,
        satiety: 90,
        mood: 95,
        visualStatus: 'energetic',
      );
      var pets = 0;
      Widget room(bool reduced) => MaterialApp(
            home: MediaQuery(
              data: MediaQueryData(disableAnimations: reduced),
              child: CatRoomStage(
                cat: cat,
                actionState: CatActionState.happyPet,
                lightingMode: RoomLightingMode.night,
                latestNote: '',
                showStarryWall: false,
                showFeatherToy: true,
                aliveSeed: 15,
                onTapCat: () => pets++,
                onTapBowl: () {},
              ),
            ),
          );
      await tester.pumpWidget(room(false));
      await tester.pump();
      final meshFinder = find.byType(InteractiveCatMesh);
      final mesh = tester.widget<InteractiveCatMesh>(meshFinder);
      expect(mesh.lifeContext!.mood, 95);
      expect(mesh.lifeContext!.nightLighting, isTrue);
      expect(mesh.lifeContext!.hasFeatherToy, isTrue);
      final state = tester.state<InteractiveCatMeshState>(meshFinder);
      state.triggerToyLook(const Offset(1.4, 0.8));
      for (var i = 0; i < 35; i++) {
        await tester.pump(const Duration(milliseconds: 16));
      }
      expect(state.currentAliveSnapshot.gazeNorm.dx, greaterThan(0.5));
      expect(pets, 0);
      await tester.pumpWidget(room(true));
      await tester.pump();
      expect(state.isTickerActive, isFalse);
      final reducedMesh = tester.widget<InteractiveCatMesh>(meshFinder);
      expect((reducedMesh.breathController as AnimationController).isAnimating,
          isFalse);
      state.triggerToyLook(const Offset(1.4, 0.8));
      state.triggerCozyBlink();
      await tester.pump(const Duration(seconds: 12));
      expect(state.currentLifeMoment, CatLifeMoment.quiet);
      expect(state.currentAliveSnapshot.isRest, isTrue);
      expect(pets, 0);
    },
  );
}
