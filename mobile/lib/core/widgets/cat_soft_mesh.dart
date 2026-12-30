import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/scheduler.dart';

import 'cat_orange_alive_rig.dart';
import 'cat_life.dart';
import 'cat_soft_mesh_masks.dart';

/// Pose template for the 1024×1024 v2 transparent cat sprites.
enum CatMeshPose { home, study }

/// Anatomical petting zone reported on touch/drag for tests & feedback.
enum CatPetRegion {
  none,
  leftEar,
  rightEar,
  crown,
  leftCheek,
  rightCheek,
  face,
  chin,
  chestBelly,
  back,
  paws,
  tail,
}

/// Elliptical normalized `[0, 1]` region on a cat sprite.
class CatSoftRegion {
  const CatSoftRegion({
    required this.center,
    required this.rx,
    required this.ry,
  });

  final Offset center;
  final double rx;
  final double ry;

  /// Smooth Gaussian-like influence in `[0, 1]`.
  double influence(Offset uv, {double falloff = 1.0}) {
    final dx = (uv.dx - center.dx) / (rx * falloff);
    final dy = (uv.dy - center.dy) / (ry * falloff);
    final d2 = dx * dx + dy * dy;
    if (d2 >= 4.0) return 0.0;
    return math.exp(-0.55 * d2);
  }

  /// Normalized elliptical distance (`<= 1` means inside region).
  double normDist(Offset uv) {
    final dx = (uv.dx - center.dx) / rx;
    final dy = (uv.dy - center.dy) / ry;
    return math.sqrt(dx * dx + dy * dy);
  }
}

/// Directional ear region anchored at [base] with a flexible [tip].
class CatEarGeometry {
  const CatEarGeometry({
    required this.base,
    required this.tip,
    required this.radius,
    required this.sideSign,
  });

  final Offset base;
  final Offset tip;
  final double radius;

  /// `-1` for left ear, `+1` for right ear.
  final double sideSign;

  /// Projection parameter along `base -> tip` in `[0, 1]`, or `0` if outside.
  double tipWeight(Offset uv) {
    final axis = tip - base;
    final len2 = axis.dx * axis.dx + axis.dy * axis.dy;
    if (len2 <= 1e-6) return 0.0;
    final rel = uv - base;
    final t = ((rel.dx * axis.dx + rel.dy * axis.dy) / len2).clamp(-0.15, 1.35);
    if (t <= 0.0) return 0.0;
    final closest = base + axis * t.clamp(0.0, 1.0);
    final dist = (uv - closest).distance;
    if (dist >= radius * 1.45) return 0.0;
    final radial = _smoothstep(radius * 1.45, radius * 0.35, dist);
    final along = _smoothstep(0.0, 0.95, t);
    return radial * along;
  }

  double distToAxis(Offset uv) {
    final axis = tip - base;
    final len2 = axis.dx * axis.dx + axis.dy * axis.dy;
    if (len2 <= 1e-6) return (uv - tip).distance;
    final t = (((uv.dx - base.dx) * axis.dx + (uv.dy - base.dy) * axis.dy) / len2)
        .clamp(0.0, 1.0);
    return (uv - (base + axis * t)).distance;
  }
}

/// Three-point tail chain anchored at [root] and swinging smoothly toward [tip].
class CatTailGeometry {
  const CatTailGeometry({
    required this.root,
    required this.mid,
    required this.tip,
    required this.radius,
    required this.maxSwingNorm,
  });

  final Offset root;
  final Offset mid;
  final Offset tip;
  final double radius;
  final double maxSwingNorm;

  /// Returns `(weight, alongT)` along the polyline `root -> mid -> tip`.
  ({double weight, double along}) sample(Offset uv) {
    final d1 = _segmentProj(uv, root, mid);
    final d2 = _segmentProj(uv, mid, tip);
    final bestDist = d1.dist <= d2.dist ? d1.dist : d2.dist;
    final along = d1.dist <= d2.dist ? d1.t * 0.5 : 0.5 + d2.t * 0.5;
    if (bestDist >= radius * 1.45) {
      return (weight: 0.0, along: along);
    }
    final radial = _smoothstep(radius * 1.45, radius * 0.4, bestDist);
    final tipRamp = _smoothstep(0.02, 0.85, along);
    return (weight: radial * tipRamp, along: along);
  }

  static ({double dist, double t}) _segmentProj(Offset p, Offset a, Offset b) {
    final ab = b - a;
    final len2 = ab.dx * ab.dx + ab.dy * ab.dy;
    if (len2 <= 1e-6) return (dist: (p - a).distance, t: 0.0);
    final t = (((p.dx - a.dx) * ab.dx + (p.dy - a.dy) * ab.dy) / len2).clamp(0.0, 1.0);
    return (dist: (p - (a + ab * t)).distance, t: t);
  }
}

/// Complete calibrated profile for one breed × pose sprite (`1024×1024`).
class CatPoseProfile {
  const CatPoseProfile({
    required this.breed,
    required this.pose,
    required this.leftEar,
    required this.rightEar,
    required this.crown,
    required this.leftCheek,
    required this.rightCheek,
    required this.faceCore,
    required this.leftEye,
    required this.rightEye,
    required this.nose,
    required this.chin,
    required this.chestBelly,
    required this.back,
    required this.paws,
    required this.tail,
    required this.contactAnchorNorm,
    this.bellyExtra,
    this.headAnchorCenter,
    this.cheekCompliance = 1.0,
    this.earBendScale = 1.0,
    this.bellyCompliance = 1.25,
    this.tailCompliance = 1.0,
    this.poseAmplitude = 1.0,
  });

  final String breed;
  final CatMeshPose pose;
  final CatEarGeometry leftEar;
  final CatEarGeometry rightEar;
  final CatSoftRegion crown;
  final CatSoftRegion leftCheek;
  final CatSoftRegion rightCheek;
  final CatSoftRegion faceCore;
  final Offset leftEye;
  final Offset rightEye;
  final Offset nose;
  final CatSoftRegion chin;
  final CatSoftRegion chestBelly;
  final CatSoftRegion? bellyExtra;
  final CatSoftRegion back;
  final List<CatSoftRegion> paws;
  final CatTailGeometry tail;
  final Offset contactAnchorNorm;
  final Offset? headAnchorCenter;
  final double cheekCompliance;
  final double earBendScale;
  final double bellyCompliance;
  final double tailCompliance;
  final double poseAmplitude;

  Offset get headCenter => headAnchorCenter ?? faceCore.center;

  CatAlphaMask get hitMask =>
      CatSoftMeshMasks.forCat(breed, study: pose == CatMeshPose.study);

  /// Strict face-protection mask (`1.0` inside eyes+nose core, smooth fade outside).
  /// Vertices where this is `1.0` only receive rigid group translation so eye/nose
  /// proportions and spacing never distort.
  double faceProtectWeight(Offset uv) {
    final d = faceCore.normDist(uv);
    return _smoothstep(1.22, 0.78, d);
  }

  /// Rigid paw/contact anchor lock (`1.0` = completely pinned at zero displacement).
  double pawLockWeight(Offset uv) {
    var maxLock = 0.0;
    for (final paw in paws) {
      final d = paw.normDist(uv);
      final lock = _smoothstep(1.42, 0.72, d);
      if (lock > maxLock) maxLock = lock;
    }
    // Bottom contact strip lock so paws never lift off cushion or desk.
    final bottomCut = pose == CatMeshPose.home ? 0.905 : 0.735;
    final bottomLock = _smoothstep(bottomCut - 0.035, bottomCut + 0.025, uv.dy) *
        (pose == CatMeshPose.home
            ? _smoothstep(0.62, 0.48, uv.dx)
            : (uv.dx < 0.34 ? 1.0 : _smoothstep(0.76, 0.68, uv.dx) * _smoothstep(0.56, 0.62, uv.dx)));
    return math.max(maxLock, bottomLock).clamp(0.0, 1.0);
  }

  /// Classifies normalized coordinate [uv] into its dominant anatomical region.
  CatPetRegion classifyRegion(Offset uv) {
    if (leftEar.distToAxis(uv) <= leftEar.radius * 1.15 && uv.dy < crown.center.dy + 0.05) {
      return CatPetRegion.leftEar;
    }
    if (rightEar.distToAxis(uv) <= rightEar.radius * 1.15 && uv.dy < crown.center.dy + 0.05) {
      return CatPetRegion.rightEar;
    }
    if (faceCore.normDist(uv) <= 0.85) return CatPetRegion.face;
    if (crown.normDist(uv) <= 0.95 && uv.dy <= faceCore.center.dy - 0.06) {
      return CatPetRegion.crown;
    }
    if (leftCheek.normDist(uv) <= 1.05) return CatPetRegion.leftCheek;
    if (rightCheek.normDist(uv) <= 1.05) return CatPetRegion.rightCheek;
    if (chin.normDist(uv) <= 1.05) return CatPetRegion.chin;
    for (final paw in paws) {
      if (paw.normDist(uv) <= 1.0) return CatPetRegion.paws;
    }
    final tailHit = tail.sample(uv);
    if (tailHit.weight > 0.14) return CatPetRegion.tail;
    if (chestBelly.normDist(uv) <= 1.05 || (bellyExtra?.normDist(uv) ?? 9.0) <= 1.0) {
      return CatPetRegion.chestBelly;
    }
    if (back.normDist(uv) <= 1.15) return CatPetRegion.back;
    return uv.dx < back.center.dx ? CatPetRegion.chestBelly : CatPetRegion.back;
  }

  /// Looks up the calibrated profile for any of the 5 breeds × 2 poses (10 total).
  static CatPoseProfile forCat(String breed, {required CatMeshPose pose}) {
    const valid = {'orange', 'calico', 'ragdoll', 'siamese', 'british_shorthair'};
    final key = valid.contains(breed) ? breed : 'orange';
    return pose == CatMeshPose.home ? _homeProfiles[key]! : _studyProfiles[key]!;
  }

  static final List<CatPoseProfile> allProfiles = <CatPoseProfile>[
    ..._homeProfiles.values,
    ..._studyProfiles.values,
  ];

  static final Map<String, CatPoseProfile> _homeProfiles = <String, CatPoseProfile>{
    'orange': const CatPoseProfile(
      breed: 'orange',
      pose: CatMeshPose.home,
      leftEar: CatEarGeometry(base: Offset(0.180, 0.220), tip: Offset(0.140, 0.085), radius: 0.064, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.460, 0.220), tip: Offset(0.505, 0.085), radius: 0.064, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.335, 0.195), rx: 0.145, ry: 0.082),
      leftCheek: CatSoftRegion(center: Offset(0.172, 0.375), rx: 0.080, ry: 0.090),
      rightCheek: CatSoftRegion(center: Offset(0.486, 0.375), rx: 0.080, ry: 0.090),
      faceCore: CatSoftRegion(center: Offset(0.340, 0.365), rx: 0.112, ry: 0.082),
      leftEye: Offset(0.262, 0.335),
      rightEye: Offset(0.422, 0.337),
      nose: Offset(0.342, 0.422),
      chin: CatSoftRegion(center: Offset(0.342, 0.500), rx: 0.095, ry: 0.056),
      chestBelly: CatSoftRegion(center: Offset(0.355, 0.675), rx: 0.220, ry: 0.155),
      back: CatSoftRegion(center: Offset(0.750, 0.560), rx: 0.205, ry: 0.165),
      paws: [
        CatSoftRegion(center: Offset(0.238, 0.900), rx: 0.095, ry: 0.065),
        CatSoftRegion(center: Offset(0.402, 0.900), rx: 0.095, ry: 0.065),
      ],
      tail: CatTailGeometry(root: Offset(0.905, 0.720), mid: Offset(0.840, 0.850), tip: Offset(0.640, 0.850), radius: 0.072, maxSwingNorm: 0.026),
      contactAnchorNorm: Offset(0.502, 0.951),
    ),
    'calico': const CatPoseProfile(
      breed: 'calico',
      pose: CatMeshPose.home,
      leftEar: CatEarGeometry(base: Offset(0.180, 0.218), tip: Offset(0.141, 0.082), radius: 0.064, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.462, 0.218), tip: Offset(0.506, 0.082), radius: 0.064, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.336, 0.193), rx: 0.146, ry: 0.082),
      leftCheek: CatSoftRegion(center: Offset(0.172, 0.376), rx: 0.080, ry: 0.090),
      rightCheek: CatSoftRegion(center: Offset(0.486, 0.376), rx: 0.080, ry: 0.090),
      faceCore: CatSoftRegion(center: Offset(0.340, 0.365), rx: 0.112, ry: 0.082),
      leftEye: Offset(0.263, 0.336),
      rightEye: Offset(0.421, 0.336),
      nose: Offset(0.346, 0.426),
      chin: CatSoftRegion(center: Offset(0.344, 0.502), rx: 0.095, ry: 0.056),
      chestBelly: CatSoftRegion(center: Offset(0.355, 0.675), rx: 0.222, ry: 0.155),
      back: CatSoftRegion(center: Offset(0.752, 0.562), rx: 0.206, ry: 0.165),
      paws: [
        CatSoftRegion(center: Offset(0.238, 0.902), rx: 0.095, ry: 0.065),
        CatSoftRegion(center: Offset(0.404, 0.902), rx: 0.095, ry: 0.065),
      ],
      tail: CatTailGeometry(root: Offset(0.905, 0.722), mid: Offset(0.842, 0.852), tip: Offset(0.642, 0.852), radius: 0.072, maxSwingNorm: 0.026),
      contactAnchorNorm: Offset(0.502, 0.955),
    ),
    'ragdoll': const CatPoseProfile(
      breed: 'ragdoll',
      pose: CatMeshPose.home,
      leftEar: CatEarGeometry(base: Offset(0.176, 0.214), tip: Offset(0.130, 0.076), radius: 0.068, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.474, 0.214), tip: Offset(0.523, 0.075), radius: 0.068, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.335, 0.188), rx: 0.152, ry: 0.084),
      leftCheek: CatSoftRegion(center: Offset(0.160, 0.378), rx: 0.090, ry: 0.096),
      rightCheek: CatSoftRegion(center: Offset(0.496, 0.378), rx: 0.090, ry: 0.096),
      faceCore: CatSoftRegion(center: Offset(0.335, 0.360), rx: 0.114, ry: 0.080),
      leftEye: Offset(0.270, 0.330),
      rightEye: Offset(0.401, 0.331),
      nose: Offset(0.333, 0.417),
      chin: CatSoftRegion(center: Offset(0.334, 0.496), rx: 0.105, ry: 0.060),
      chestBelly: CatSoftRegion(center: Offset(0.352, 0.678), rx: 0.236, ry: 0.165),
      back: CatSoftRegion(center: Offset(0.754, 0.562), rx: 0.210, ry: 0.168),
      paws: [
        CatSoftRegion(center: Offset(0.234, 0.904), rx: 0.098, ry: 0.065),
        CatSoftRegion(center: Offset(0.404, 0.904), rx: 0.098, ry: 0.065),
      ],
      tail: CatTailGeometry(root: Offset(0.908, 0.725), mid: Offset(0.848, 0.862), tip: Offset(0.642, 0.865), radius: 0.084, maxSwingNorm: 0.025),
      cheekCompliance: 1.12,
      bellyCompliance: 1.32,
      contactAnchorNorm: Offset(0.502, 0.957),
    ),
    'siamese': const CatPoseProfile(
      breed: 'siamese',
      pose: CatMeshPose.home,
      leftEar: CatEarGeometry(base: Offset(0.172, 0.206), tip: Offset(0.127, 0.062), radius: 0.066, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.460, 0.206), tip: Offset(0.505, 0.064), radius: 0.066, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.330, 0.180), rx: 0.140, ry: 0.080),
      leftCheek: CatSoftRegion(center: Offset(0.178, 0.368), rx: 0.074, ry: 0.088),
      rightCheek: CatSoftRegion(center: Offset(0.474, 0.368), rx: 0.074, ry: 0.088),
      faceCore: CatSoftRegion(center: Offset(0.332, 0.356), rx: 0.110, ry: 0.080),
      leftEye: Offset(0.269, 0.324),
      rightEye: Offset(0.395, 0.325),
      nose: Offset(0.334, 0.419),
      chin: CatSoftRegion(center: Offset(0.334, 0.494), rx: 0.088, ry: 0.052),
      chestBelly: CatSoftRegion(center: Offset(0.352, 0.678), rx: 0.214, ry: 0.155),
      back: CatSoftRegion(center: Offset(0.750, 0.562), rx: 0.205, ry: 0.165),
      paws: [
        CatSoftRegion(center: Offset(0.232, 0.908), rx: 0.095, ry: 0.065),
        CatSoftRegion(center: Offset(0.396, 0.908), rx: 0.095, ry: 0.065),
      ],
      tail: CatTailGeometry(root: Offset(0.910, 0.728), mid: Offset(0.848, 0.858), tip: Offset(0.645, 0.858), radius: 0.068, maxSwingNorm: 0.028),
      earBendScale: 1.12,
      bellyCompliance: 1.18,
      contactAnchorNorm: Offset(0.502, 0.963),
    ),
    'british_shorthair': const CatPoseProfile(
      breed: 'british_shorthair',
      pose: CatMeshPose.home,
      leftEar: CatEarGeometry(base: Offset(0.178, 0.218), tip: Offset(0.141, 0.086), radius: 0.062, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.456, 0.218), tip: Offset(0.501, 0.087), radius: 0.062, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.326, 0.194), rx: 0.148, ry: 0.082),
      leftCheek: CatSoftRegion(center: Offset(0.158, 0.376), rx: 0.090, ry: 0.096),
      rightCheek: CatSoftRegion(center: Offset(0.494, 0.376), rx: 0.090, ry: 0.096),
      faceCore: CatSoftRegion(center: Offset(0.326, 0.354), rx: 0.116, ry: 0.080),
      leftEye: Offset(0.246, 0.323),
      rightEye: Offset(0.406, 0.324),
      nose: Offset(0.324, 0.411),
      chin: CatSoftRegion(center: Offset(0.326, 0.492), rx: 0.104, ry: 0.058),
      chestBelly: CatSoftRegion(center: Offset(0.352, 0.678), rx: 0.232, ry: 0.160),
      back: CatSoftRegion(center: Offset(0.752, 0.562), rx: 0.208, ry: 0.168),
      paws: [
        CatSoftRegion(center: Offset(0.238, 0.904), rx: 0.098, ry: 0.065),
        CatSoftRegion(center: Offset(0.404, 0.904), rx: 0.098, ry: 0.065),
      ],
      tail: CatTailGeometry(root: Offset(0.908, 0.724), mid: Offset(0.848, 0.858), tip: Offset(0.642, 0.858), radius: 0.076, maxSwingNorm: 0.025),
      cheekCompliance: 1.16,
      earBendScale: 0.92,
      bellyCompliance: 1.30,
      contactAnchorNorm: Offset(0.502, 0.957),
    ),
  };

  static final Map<String, CatPoseProfile> _studyProfiles = <String, CatPoseProfile>{
    'orange': const CatPoseProfile(
      breed: 'orange',
      pose: CatMeshPose.study,
      leftEar: CatEarGeometry(base: Offset(0.194, 0.242), tip: Offset(0.160, 0.153), radius: 0.052, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.366, 0.236), tip: Offset(0.398, 0.141), radius: 0.052, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.285, 0.222), rx: 0.112, ry: 0.068),
      leftCheek: CatSoftRegion(center: Offset(0.184, 0.344), rx: 0.062, ry: 0.068),
      rightCheek: CatSoftRegion(center: Offset(0.392, 0.344), rx: 0.062, ry: 0.068),
      faceCore: CatSoftRegion(center: Offset(0.296, 0.340), rx: 0.088, ry: 0.064),
      leftEye: Offset(0.244, 0.319),
      rightEye: Offset(0.348, 0.317),
      nose: Offset(0.301, 0.387),
      chin: CatSoftRegion(center: Offset(0.300, 0.436), rx: 0.074, ry: 0.044),
      chestBelly: CatSoftRegion(center: Offset(0.315, 0.560), rx: 0.160, ry: 0.118),
      bellyExtra: CatSoftRegion(center: Offset(0.495, 0.618), rx: 0.175, ry: 0.112),
      back: CatSoftRegion(center: Offset(0.640, 0.455), rx: 0.215, ry: 0.115),
      paws: [
        CatSoftRegion(center: Offset(0.095, 0.720), rx: 0.075, ry: 0.055),
        CatSoftRegion(center: Offset(0.205, 0.730), rx: 0.082, ry: 0.055),
        CatSoftRegion(center: Offset(0.675, 0.680), rx: 0.095, ry: 0.058),
      ],
      tail: CatTailGeometry(root: Offset(0.916, 0.585), mid: Offset(0.905, 0.715), tip: Offset(0.732, 0.790), radius: 0.064, maxSwingNorm: 0.036),
      contactAnchorNorm: Offset(0.500, 0.760),
    ),
    'calico': const CatPoseProfile(
      breed: 'calico',
      pose: CatMeshPose.study,
      leftEar: CatEarGeometry(base: Offset(0.194, 0.244), tip: Offset(0.156, 0.151), radius: 0.052, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.368, 0.238), tip: Offset(0.403, 0.147), radius: 0.052, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.285, 0.224), rx: 0.112, ry: 0.068),
      leftCheek: CatSoftRegion(center: Offset(0.184, 0.348), rx: 0.062, ry: 0.068),
      rightCheek: CatSoftRegion(center: Offset(0.394, 0.348), rx: 0.062, ry: 0.068),
      faceCore: CatSoftRegion(center: Offset(0.296, 0.344), rx: 0.088, ry: 0.064),
      leftEye: Offset(0.240, 0.326),
      rightEye: Offset(0.354, 0.324),
      nose: Offset(0.303, 0.397),
      chin: CatSoftRegion(center: Offset(0.302, 0.440), rx: 0.074, ry: 0.044),
      chestBelly: CatSoftRegion(center: Offset(0.315, 0.562), rx: 0.160, ry: 0.118),
      bellyExtra: CatSoftRegion(center: Offset(0.495, 0.620), rx: 0.175, ry: 0.112),
      back: CatSoftRegion(center: Offset(0.640, 0.456), rx: 0.215, ry: 0.115),
      paws: [
        CatSoftRegion(center: Offset(0.095, 0.720), rx: 0.075, ry: 0.055),
        CatSoftRegion(center: Offset(0.205, 0.730), rx: 0.082, ry: 0.055),
        CatSoftRegion(center: Offset(0.675, 0.680), rx: 0.095, ry: 0.058),
      ],
      tail: CatTailGeometry(root: Offset(0.916, 0.585), mid: Offset(0.905, 0.715), tip: Offset(0.732, 0.790), radius: 0.064, maxSwingNorm: 0.036),
      contactAnchorNorm: Offset(0.500, 0.760),
    ),
    'ragdoll': const CatPoseProfile(
      breed: 'ragdoll',
      pose: CatMeshPose.study,
      leftEar: CatEarGeometry(base: Offset(0.190, 0.236), tip: Offset(0.150, 0.143), radius: 0.056, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.366, 0.232), tip: Offset(0.398, 0.135), radius: 0.056, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.284, 0.216), rx: 0.118, ry: 0.068),
      leftCheek: CatSoftRegion(center: Offset(0.168, 0.344), rx: 0.070, ry: 0.074),
      rightCheek: CatSoftRegion(center: Offset(0.412, 0.344), rx: 0.070, ry: 0.074),
      faceCore: CatSoftRegion(center: Offset(0.296, 0.336), rx: 0.086, ry: 0.062),
      leftEye: Offset(0.256, 0.318),
      rightEye: Offset(0.336, 0.317),
      nose: Offset(0.295, 0.374),
      chin: CatSoftRegion(center: Offset(0.296, 0.432), rx: 0.082, ry: 0.048),
      chestBelly: CatSoftRegion(center: Offset(0.305, 0.562), rx: 0.172, ry: 0.125),
      bellyExtra: CatSoftRegion(center: Offset(0.495, 0.625), rx: 0.180, ry: 0.118),
      back: CatSoftRegion(center: Offset(0.640, 0.456), rx: 0.220, ry: 0.120),
      paws: [
        CatSoftRegion(center: Offset(0.095, 0.725), rx: 0.080, ry: 0.058),
        CatSoftRegion(center: Offset(0.205, 0.735), rx: 0.085, ry: 0.058),
        CatSoftRegion(center: Offset(0.675, 0.686), rx: 0.098, ry: 0.060),
      ],
      tail: CatTailGeometry(root: Offset(0.916, 0.585), mid: Offset(0.902, 0.732), tip: Offset(0.715, 0.832), radius: 0.078, maxSwingNorm: 0.034),
      cheekCompliance: 1.12,
      bellyCompliance: 1.32,
      contactAnchorNorm: Offset(0.500, 0.768),
    ),
    'siamese': const CatPoseProfile(
      breed: 'siamese',
      pose: CatMeshPose.study,
      leftEar: CatEarGeometry(base: Offset(0.194, 0.236), tip: Offset(0.156, 0.150), radius: 0.054, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.376, 0.230), tip: Offset(0.416, 0.137), radius: 0.054, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.290, 0.242), rx: 0.110, ry: 0.066),
      leftCheek: CatSoftRegion(center: Offset(0.194, 0.348), rx: 0.058, ry: 0.066),
      rightCheek: CatSoftRegion(center: Offset(0.394, 0.348), rx: 0.058, ry: 0.066),
      faceCore: CatSoftRegion(center: Offset(0.296, 0.342), rx: 0.084, ry: 0.062),
      leftEye: Offset(0.244, 0.326),
      rightEye: Offset(0.346, 0.324),
      nose: Offset(0.301, 0.383),
      chin: CatSoftRegion(center: Offset(0.298, 0.432), rx: 0.068, ry: 0.042),
      chestBelly: CatSoftRegion(center: Offset(0.315, 0.562), rx: 0.152, ry: 0.112),
      bellyExtra: CatSoftRegion(center: Offset(0.495, 0.620), rx: 0.168, ry: 0.106),
      back: CatSoftRegion(center: Offset(0.640, 0.460), rx: 0.212, ry: 0.112),
      paws: [
        CatSoftRegion(center: Offset(0.095, 0.720), rx: 0.075, ry: 0.055),
        CatSoftRegion(center: Offset(0.205, 0.730), rx: 0.080, ry: 0.055),
        CatSoftRegion(center: Offset(0.675, 0.680), rx: 0.092, ry: 0.056),
      ],
      tail: CatTailGeometry(root: Offset(0.916, 0.585), mid: Offset(0.905, 0.715), tip: Offset(0.730, 0.795), radius: 0.058, maxSwingNorm: 0.040),
      earBendScale: 1.12,
      bellyCompliance: 1.18,
      contactAnchorNorm: Offset(0.500, 0.765),
    ),
    'british_shorthair': const CatPoseProfile(
      breed: 'british_shorthair',
      pose: CatMeshPose.study,
      leftEar: CatEarGeometry(base: Offset(0.188, 0.246), tip: Offset(0.151, 0.165), radius: 0.050, sideSign: -1),
      rightEar: CatEarGeometry(base: Offset(0.382, 0.240), tip: Offset(0.418, 0.157), radius: 0.050, sideSign: 1),
      crown: CatSoftRegion(center: Offset(0.292, 0.228), rx: 0.118, ry: 0.068),
      leftCheek: CatSoftRegion(center: Offset(0.172, 0.348), rx: 0.068, ry: 0.072),
      rightCheek: CatSoftRegion(center: Offset(0.414, 0.348), rx: 0.068, ry: 0.072),
      faceCore: CatSoftRegion(center: Offset(0.296, 0.342), rx: 0.090, ry: 0.064),
      leftEye: Offset(0.238, 0.322),
      rightEye: Offset(0.354, 0.321),
      nose: Offset(0.298, 0.390),
      chin: CatSoftRegion(center: Offset(0.298, 0.440), rx: 0.080, ry: 0.046),
      chestBelly: CatSoftRegion(center: Offset(0.312, 0.562), rx: 0.168, ry: 0.122),
      bellyExtra: CatSoftRegion(center: Offset(0.495, 0.620), rx: 0.178, ry: 0.116),
      back: CatSoftRegion(center: Offset(0.640, 0.456), rx: 0.218, ry: 0.118),
      paws: [
        CatSoftRegion(center: Offset(0.095, 0.722), rx: 0.078, ry: 0.056),
        CatSoftRegion(center: Offset(0.205, 0.732), rx: 0.082, ry: 0.056),
        CatSoftRegion(center: Offset(0.675, 0.684), rx: 0.096, ry: 0.058),
      ],
      tail: CatTailGeometry(root: Offset(0.916, 0.585), mid: Offset(0.905, 0.720), tip: Offset(0.738, 0.812), radius: 0.068, maxSwingNorm: 0.034),
      cheekCompliance: 1.16,
      earBendScale: 0.92,
      bellyCompliance: 1.30,
      contactAnchorNorm: Offset(0.500, 0.766),
    ),
  };
}

/// Traveling swipe pulse for head → back → tail wave propagation.
class CatSwipePulse {
  CatSwipePulse({
    required this.uv,
    required this.direction,
    required this.strength,
    this.age = 0.0,
  });

  Offset uv;
  Offset direction;
  double strength;
  double age;
}

/// Immutable snapshot of all coupled anatomical deformation channels.
class CatSoftMeshSnapshot {
  const CatSoftMeshSnapshot({
    required this.press,
    required this.touchUv,
    required this.drag,
    required this.leftEarBend,
    required this.rightEarBend,
    required this.crownDent,
    required this.cheekRub,
    required this.chinLift,
    required this.chestSquish,
    required this.chestOffset,
    required this.backWave,
    required this.backOffset,
    required this.tailSwing,
    required this.headNod,
    required this.activeRegion,
    required this.pulses,
  });

  static const CatSoftMeshSnapshot rest = CatSoftMeshSnapshot(
    press: 0.0,
    touchUv: Offset(0.34, 0.22),
    drag: Offset.zero,
    leftEarBend: Offset.zero,
    rightEarBend: Offset.zero,
    crownDent: 0.0,
    cheekRub: Offset.zero,
    chinLift: 0.0,
    chestSquish: 0.0,
    chestOffset: Offset.zero,
    backWave: 0.0,
    backOffset: Offset.zero,
    tailSwing: 0.0,
    headNod: Offset.zero,
    activeRegion: CatPetRegion.none,
    pulses: <CatSwipePulse>[],
  );

  final double press;
  final Offset touchUv;
  final Offset drag;
  final Offset leftEarBend;
  final Offset rightEarBend;
  final double crownDent;
  final Offset cheekRub;
  final double chinLift;
  final double chestSquish;
  final Offset chestOffset;
  final double backWave;
  final Offset backOffset;
  final double tailSwing;
  final Offset headNod;
  final CatPetRegion activeRegion;
  final List<CatSwipePulse> pulses;

  bool get isAtRest =>
      press.abs() <= 0.001 &&
      drag.distance <= 0.001 &&
      leftEarBend.distance <= 0.001 &&
      rightEarBend.distance <= 0.001 &&
      crownDent.abs() <= 0.001 &&
      cheekRub.distance <= 0.001 &&
      chinLift.abs() <= 0.001 &&
      chestSquish.abs() <= 0.001 &&
      chestOffset.distance <= 0.001 &&
      backWave.abs() <= 0.001 &&
      backOffset.distance <= 0.001 &&
      tailSwing.abs() <= 0.001 &&
      headNod.distance <= 0.001 &&
      pulses.isEmpty;
}

/// Pure-Dart multi-zone damped spring physics for full-body cat petting.
///
/// Works identically in Flutter widgets and headless Dart unit tests.
class CatSoftMeshSimulation {
  CatSoftMeshSimulation({
    required this.profile,
    this.amplitudeScale = 1.0,
  }) : _touchUv = profile.crown.center;

  CatPoseProfile profile;
  double amplitudeScale;

  // Pointer tracking state.
  bool _holding = false;
  Offset _pointerDownUv = Offset.zero;
  Offset _touchUv;
  Offset _targetTouchUv = Offset.zero;
  Offset _pointerVelUv = Offset.zero;
  Offset _dragTarget = Offset.zero;
  CatPetRegion _activeRegion = CatPetRegion.none;

  // Coupled spring channels (value + velocity).
  double _press = 0.0, _pressV = 0.0;
  Offset _drag = Offset.zero, _dragV = Offset.zero;
  Offset _leftEar = Offset.zero, _leftEarV = Offset.zero;
  Offset _rightEar = Offset.zero, _rightEarV = Offset.zero;
  double _crownDent = 0.0, _crownDentV = 0.0;
  Offset _cheekRub = Offset.zero, _cheekRubV = Offset.zero;
  double _chinLift = 0.0, _chinLiftV = 0.0;
  double _chestSquish = 0.0, _chestSquishV = 0.0;
  Offset _chestOff = Offset.zero, _chestOffV = Offset.zero;
  double _backWave = 0.0, _backWaveV = 0.0;
  Offset _backOff = Offset.zero, _backOffV = Offset.zero;
  double _tailSwing = 0.0, _tailSwingV = 0.0;
  Offset _headNod = Offset.zero, _headNodV = Offset.zero;

  // Delayed impulse queue for tail follow-through on head→back→tail swipes.
  double _pendingTailDelay = 0.0;
  double _pendingTailImpulse = 0.0;

  // Active traveling wave trail along the spine.
  final List<CatSwipePulse> _pulses = <CatSwipePulse>[];
  double _lastPulseDist = 0.0;
  Offset _lastPulseUv = Offset.zero;

  bool get isHolding => _holding;
  CatPetRegion get activeRegion => _activeRegion;
  Offset get currentTouchUv => _touchUv;

  /// Smooth resistance curve that saturates gently near `±limit`.
  static double _resist(double x, double limit) {
    if (limit <= 0.0) return 0.0;
    final norm = x / limit;
    return limit * norm / (1.0 + norm.abs() * 0.85);
  }

  static Offset _resistOffset(Offset v, double limit) {
    final len = v.distance;
    if (len <= 1e-6) return Offset.zero;
    final scaled = _resist(len, limit) / len;
    return v * scaled;
  }

  void updateProfile(CatPoseProfile next) {
    profile = next;
  }

  /// Starts or re-engages a petting gesture without zeroing live rebound motion.
  void pointerDown(Offset uv) {
    final clamped = Offset(uv.dx.clamp(0.0, 1.0), uv.dy.clamp(0.0, 1.0));
    _holding = true;
    _pointerDownUv = clamped;
    _targetTouchUv = clamped;
    _lastPulseUv = clamped;
    _lastPulseDist = 0.0;
    _pointerVelUv = Offset.zero;
    // Blend touch origin smoothly if already moving during a rebound.
    if (_isSettled) {
      _touchUv = clamped;
    } else {
      _touchUv = Offset.lerp(_touchUv, clamped, 0.45)!;
    }
    _activeRegion = profile.classifyRegion(clamped);

    // Give a subtle tactile arrival impulse matching the touched zone.
    switch (_activeRegion) {
      case CatPetRegion.leftEar:
        _leftEarV += const Offset(-1.2, 1.8);
      case CatPetRegion.rightEar:
        _rightEarV += const Offset(1.2, 1.8);
      case CatPetRegion.crown:
        _crownDentV += 2.2;
        _leftEarV += const Offset(-0.7, 0.9);
        _rightEarV += const Offset(0.7, 0.9);
        _headNodV += const Offset(0.0, 0.9);
      case CatPetRegion.leftCheek:
        _cheekRubV += const Offset(1.4, 0.4);
        _headNodV += const Offset(0.7, 0.2);
      case CatPetRegion.rightCheek:
        _cheekRubV += const Offset(-1.4, 0.4);
        _headNodV += const Offset(-0.7, 0.2);
      case CatPetRegion.chin:
        _chinLiftV += 2.4;
        _headNodV += const Offset(0.0, -0.8);
      case CatPetRegion.chestBelly:
        _chestSquishV += 2.1;
      case CatPetRegion.back:
        _backWaveV += 1.6;
        _queueTailImpulse(0.95, delay: 0.09);
      case CatPetRegion.tail:
        _tailSwingV += 2.4;
      case CatPetRegion.face:
        _headNodV += const Offset(0.0, 0.65);
        _crownDentV += 0.7;
      case CatPetRegion.paws:
      case CatPetRegion.none:
        break;
    }
  }

  /// Tracks continuous drag across regions with velocity capture & spine waves.
  void pointerMove(Offset uv, {double dtSeconds = 1 / 60}) {
    if (!_holding) return;
    final dt = dtSeconds.clamp(1 / 240, 0.05);
    final clamped = Offset(uv.dx.clamp(0.0, 1.0), uv.dy.clamp(0.0, 1.0));
    final prevTarget = _targetTouchUv;
    final step = clamped - prevTarget;
    final instVel = Offset(
      (step.dx / dt).clamp(-6.0, 6.0),
      (step.dy / dt).clamp(-6.0, 6.0),
    );
    _pointerVelUv = Offset.lerp(_pointerVelUv, instVel, 0.38)!;
    _targetTouchUv = clamped;
    _activeRegion = profile.classifyRegion(clamped);

    final rawDelta = clamped - _pointerDownUv;
    _dragTarget = _resistOffset(rawDelta * 2.2, 1.0);

    // Emit spine traveling wave pulses as finger slides across head → back → tail.
    _lastPulseDist += (clamped - _lastPulseUv).distance;
    if (_lastPulseDist >= 0.055 && step.distance > 0.002) {
      final dir = step / step.distance;
      final strength = (0.35 + 0.65 * (instVel.distance / 2.2)).clamp(0.25, 1.0);
      _pulses.add(CatSwipePulse(uv: clamped, direction: dir, strength: strength));
      if (_pulses.length > 4) {
        _pulses.removeAt(0);
      }
      _lastPulseUv = clamped;
      _lastPulseDist = 0.0;

      // Cross-zone stroke from front (head/back) toward tail queues delayed tail swing.
      if (dir.dx > 0.25 && clamped.dx > 0.36) {
        _queueTailImpulse(strength * 2.1, delay: 0.095);
      }
      if (dir.dx.abs() > 0.2 && clamped.dx > 0.45 && clamped.dx < 0.85) {
        _backOffV += Offset(dir.dx * 1.1, dir.dy * 0.6);
      }
    }
  }

  /// Releases pointer with velocity-driven inertial rebound (never snaps to zero).
  void pointerUp({bool cancelled = false}) {
    if (!_holding) return;
    _holding = false;

    final velMag = _pointerVelUv.distance;
    if (!cancelled && velMag > 0.25) {
      // Launch inertial rebound along swipe velocity.
      final kick = _resistOffset(_pointerVelUv * 0.95, 3.8);
      _dragV += kick;
      switch (_activeRegion) {
        case CatPetRegion.leftEar:
          _leftEarV += kick * 1.35;
        case CatPetRegion.rightEar:
          _rightEarV += kick * 1.35;
        case CatPetRegion.leftCheek:
        case CatPetRegion.rightCheek:
          _cheekRubV += kick * 0.95;
          _headNodV += kick * 0.4;
        case CatPetRegion.chin:
          _chinLiftV += (-_pointerVelUv.dy * 0.9).clamp(-2.5, 2.5);
        case CatPetRegion.chestBelly:
          _chestOffV += kick * 0.9;
        case CatPetRegion.back:
          _backOffV += kick * 0.7;
          _queueTailImpulse(kick.dx * 0.9, delay: 0.07);
        case CatPetRegion.tail:
          _tailSwingV += (kick.dx * 1.2 + kick.dy * 0.7).clamp(-4.5, 4.5);
        case CatPetRegion.crown:
        case CatPetRegion.face:
        case CatPetRegion.paws:
        case CatPetRegion.none:
          break;
      }
    }
    _pointerVelUv = Offset.zero;
    _dragTarget = Offset.zero;
  }

  /// Quick semantic tap / accessibility impulse (no dangling held state).
  void triggerTapPulse([Offset? uv]) {
    final target = uv ?? profile.crown.center;
    pointerDown(target);
    _press = 0.65;
    _pressV = 2.6;
    pointerUp(cancelled: false);
  }

  void _queueTailImpulse(double impulse, {required double delay}) {
    _pendingTailImpulse = (impulse + _pendingTailImpulse * 0.4).clamp(-4.2, 4.2);
    if (_pendingTailDelay <= 0.0) {
      _pendingTailDelay = delay;
    }
  }

  /// Advances all coupled springs by [dtSeconds] (clamped safely for stability).
  bool step(double dtSeconds) {
    final dt = dtSeconds.clamp(1 / 240, 0.033);

    // Substep slightly on slow frames for crisp, stable ear/tail springs.
    final substeps = dt > 0.018 ? 2 : 1;
    final h = dt / substeps;
    for (var s = 0; s < substeps; s++) {
      _stepOnce(h);
    }
    return !_isSettled;
  }

  void _stepOnce(double dt) {
    // 1. Damped pointer UV tracking.
    if (_holding) {
      final alpha = 1.0 - math.exp(-18.0 * dt);
      _touchUv = Offset.lerp(_touchUv, _targetTouchUv, alpha)!;
    }

    // 2. Delayed tail impulse countdown.
    if (_pendingTailDelay > 0.0) {
      _pendingTailDelay -= dt;
      if (_pendingTailDelay <= 0.0) {
        _tailSwingV += _pendingTailImpulse;
        _pendingTailImpulse = 0.0;
        _pendingTailDelay = 0.0;
      }
    }

    // 3. Age and advance traveling wave pulses slightly along +u (head -> back -> tail).
    for (var i = _pulses.length - 1; i >= 0; i--) {
      final p = _pulses[i];
      p.age += dt;
      p.uv = Offset(
        (p.uv.dx + p.direction.dx * 0.16 * dt).clamp(0.0, 1.0),
        (p.uv.dy + p.direction.dy * 0.06 * dt).clamp(0.0, 1.0),
      );
      if (p.age >= 0.42) {
        _pulses.removeAt(i);
      }
    }

    // 4. Compute region targets while holding.
    var tPress = 0.0;
    var tLeftEar = Offset.zero;
    var tRightEar = Offset.zero;
    var tCrown = 0.0;
    var tCheek = Offset.zero;
    var tChin = 0.0;
    var tChest = 0.0;
    var tChestOff = Offset.zero;
    var tBack = 0.0;
    var tBackOff = Offset.zero;
    var tTail = 0.0;
    var tHeadNod = Offset.zero;

    if (_holding) {
      tPress = 1.0;
      final d = _dragTarget;
      switch (_activeRegion) {
        case CatPetRegion.leftEar:
          tLeftEar = Offset((-0.65 + d.dx * 0.95).clamp(-1.0, 1.0), (0.65 + d.dy * 0.45).clamp(-0.6, 1.0));
          tRightEar = Offset(0.16, 0.14);
          tHeadNod = Offset(d.dx * 0.18, 0.15);
        case CatPetRegion.rightEar:
          tRightEar = Offset((0.65 + d.dx * 0.95).clamp(-1.0, 1.0), (0.65 + d.dy * 0.45).clamp(-0.6, 1.0));
          tLeftEar = Offset(-0.16, 0.14);
          tHeadNod = Offset(d.dx * 0.18, 0.15);
        case CatPetRegion.crown:
          tCrown = 1.0;
          tLeftEar = Offset((-0.52 + d.dx * 0.35).clamp(-1.0, 1.0), 0.32);
          tRightEar = Offset((0.52 + d.dx * 0.35).clamp(-1.0, 1.0), 0.32);
          tHeadNod = Offset(d.dx * 0.32, (0.35 + d.dy * 0.25).clamp(-0.4, 0.8));
          tBack = 0.28;
        case CatPetRegion.leftCheek:
          tCheek = Offset((0.78 + d.dx * 0.65).clamp(-1.0, 1.0), (d.dy * 0.45).clamp(-0.6, 0.6));
          tChin = 0.28;
          tHeadNod = Offset((0.35 + d.dx * 0.35).clamp(-0.7, 0.7), -0.10);
          tLeftEar = Offset(-0.24, 0.16);
        case CatPetRegion.rightCheek:
          tCheek = Offset((-0.78 + d.dx * 0.65).clamp(-1.0, 1.0), (d.dy * 0.45).clamp(-0.6, 0.6));
          tChin = 0.28;
          tHeadNod = Offset((-0.35 + d.dx * 0.35).clamp(-0.7, 0.7), -0.10);
          tRightEar = Offset(0.24, 0.16);
        case CatPetRegion.face:
          tHeadNod = Offset(d.dx * 0.36, (0.18 + d.dy * 0.22).clamp(-0.4, 0.6));
          tCrown = 0.35;
          tChin = 0.22;
        case CatPetRegion.chin:
          tChin = (0.95 - d.dy * 0.35).clamp(0.1, 1.15);
          tHeadNod = Offset(d.dx * 0.28, -0.45);
          tChest = 0.25;
        case CatPetRegion.chestBelly:
          tChest = 1.0;
          tChestOff = d * 0.85;
          tBack = 0.22;
          tHeadNod = Offset(d.dx * 0.12, 0.18);
        case CatPetRegion.back:
          tBack = 0.92;
          tBackOff = d * 0.72;
          tChest = 0.25;
          tTail = (0.35 + d.dx * 0.55).clamp(-0.9, 0.9);
        case CatPetRegion.tail:
          tTail = (0.55 + d.dx * 0.85 + d.dy * 0.35).clamp(-1.0, 1.0);
          tBack = 0.26;
        case CatPetRegion.paws:
        case CatPetRegion.none:
          tPress = 0.35;
      }
    }

    // 5. Integrate coupled 2nd-order damped springs:
    //    - Ears: high ω (25), snappy rebound (ζ ≈ 0.58)
    //    - Crown/cheek/chin: crisp medium (ω ≈ 18..20, ζ ≈ 0.64)
    //    - Chest/belly: softer, plumper (ω ≈ 13.5, ζ ≈ 0.54)
    //    - Back: linked gentle (ω ≈ 14.5, ζ ≈ 0.66)
    //    - Tail: slower delayed swing (ω ≈ 9.2, ζ ≈ 0.48)
    final sPress = _springScalar(_press, _pressV, tPress, omega: 20.0, zeta: 0.62, dt: dt);
    _press = sPress.x.clamp(-0.32, 1.12);
    _pressV = sPress.v;

    final sDrag = _springOffset(_drag, _dragV, _dragTarget, omega: 17.5, zeta: 0.65, dt: dt);
    _drag = sDrag.x;
    _dragV = sDrag.v;

    final sLEar = _springOffset(_leftEar, _leftEarV, tLeftEar, omega: 25.0, zeta: 0.58, dt: dt);
    _leftEar = sLEar.x;
    _leftEarV = sLEar.v;

    final sREar = _springOffset(_rightEar, _rightEarV, tRightEar, omega: 25.0, zeta: 0.58, dt: dt);
    _rightEar = sREar.x;
    _rightEarV = sREar.v;

    final sCrown = _springScalar(_crownDent, _crownDentV, tCrown, omega: 19.5, zeta: 0.62, dt: dt);
    _crownDent = sCrown.x.clamp(-0.35, 1.15);
    _crownDentV = sCrown.v;

    final sCheek = _springOffset(_cheekRub, _cheekRubV, tCheek, omega: 18.0, zeta: 0.62, dt: dt);
    _cheekRub = sCheek.x;
    _cheekRubV = sCheek.v;

    final sChin = _springScalar(_chinLift, _chinLiftV, tChin, omega: 18.5, zeta: 0.60, dt: dt);
    _chinLift = sChin.x.clamp(-0.35, 1.18);
    _chinLiftV = sChin.v;

    final sChest = _springScalar(_chestSquish, _chestSquishV, tChest, omega: 13.5, zeta: 0.54, dt: dt);
    _chestSquish = sChest.x.clamp(-0.36, 1.18);
    _chestSquishV = sChest.v;

    final sChestOff = _springOffset(_chestOff, _chestOffV, tChestOff, omega: 13.5, zeta: 0.56, dt: dt);
    _chestOff = sChestOff.x;
    _chestOffV = sChestOff.v;

    final sBack = _springScalar(_backWave, _backWaveV, tBack, omega: 14.5, zeta: 0.66, dt: dt);
    _backWave = sBack.x.clamp(-0.30, 1.10);
    _backWaveV = sBack.v;

    final sBackOff = _springOffset(_backOff, _backOffV, tBackOff, omega: 14.5, zeta: 0.66, dt: dt);
    _backOff = sBackOff.x;
    _backOffV = sBackOff.v;

    final sTail = _springScalar(_tailSwing, _tailSwingV, tTail, omega: 9.2, zeta: 0.48, dt: dt);
    _tailSwing = sTail.x.clamp(-1.15, 1.15);
    _tailSwingV = sTail.v;

    final sHead = _springOffset(_headNod, _headNodV, tHeadNod, omega: 17.0, zeta: 0.66, dt: dt);
    _headNod = sHead.x;
    _headNodV = sHead.v;
  }

  static ({double x, double v}) _springScalar(
    double x,
    double v,
    double target, {
    required double omega,
    required double zeta,
    required double dt,
  }) {
    final acc = -omega * omega * (x - target) - 2.0 * zeta * omega * v;
    final nextV = (v + acc * dt).clamp(-12.0, 12.0);
    final nextX = x + nextV * dt;
    return (x: nextX, v: nextV);
  }

  static ({Offset x, Offset v}) _springOffset(
    Offset x,
    Offset v,
    Offset target, {
    required double omega,
    required double zeta,
    required double dt,
  }) {
    final sx = _springScalar(x.dx, v.dx, target.dx, omega: omega, zeta: zeta, dt: dt);
    final sy = _springScalar(x.dy, v.dy, target.dy, omega: omega, zeta: zeta, dt: dt);
    return (x: Offset(sx.x, sy.x), v: Offset(sx.v, sy.v));
  }

  bool get _isSettled {
    if (_holding || _pulses.isNotEmpty || _pendingTailDelay > 0.0) return false;
    bool nearZero(double x, double v) => x.abs() < 0.002 && v.abs() < 0.015;
    bool nearZeroO(Offset x, Offset v) => nearZero(x.dx, v.dx) && nearZero(x.dy, v.dy);
    return nearZero(_press, _pressV) &&
        nearZeroO(_drag, _dragV) &&
        nearZeroO(_leftEar, _leftEarV) &&
        nearZeroO(_rightEar, _rightEarV) &&
        nearZero(_crownDent, _crownDentV) &&
        nearZeroO(_cheekRub, _cheekRubV) &&
        nearZero(_chinLift, _chinLiftV) &&
        nearZero(_chestSquish, _chestSquishV) &&
        nearZeroO(_chestOff, _chestOffV) &&
        nearZero(_backWave, _backWaveV) &&
        nearZeroO(_backOff, _backOffV) &&
        nearZero(_tailSwing, _tailSwingV) &&
        nearZeroO(_headNod, _headNodV);
  }

  CatSoftMeshSnapshot snapshot() {
    if (_isSettled) {
      return CatSoftMeshSnapshot.rest;
    }
    return CatSoftMeshSnapshot(
      press: _press,
      touchUv: _touchUv,
      drag: _drag,
      leftEarBend: _leftEar,
      rightEarBend: _rightEar,
      crownDent: _crownDent,
      cheekRub: _cheekRub,
      chinLift: _chinLift,
      chestSquish: _chestSquish,
      chestOffset: _chestOff,
      backWave: _backWave,
      backOffset: _backOff,
      tailSwing: _tailSwing,
      headNod: _headNod,
      activeRegion: _activeRegion,
      pulses: List<CatSwipePulse>.unmodifiable(
        _pulses.map((p) => CatSwipePulse(
              uv: p.uv,
              direction: p.direction,
              strength: p.strength,
              age: p.age,
            )),
      ),
    );
  }

  /// Evaluates normalized displacement `(du, dv)` at sprite coordinate [uv].
  ///
  /// Guarantees:
  /// - Eyes/nose group moves rigidly with [headNod] (proportions preserved).
  /// - Paws and bottom contact edge stay pinned at `Offset.zero`.
  /// - Local squash produces gentle surrounding bulge.
  /// - Combined magnitude is softly bounded so triangles never fold.
  static Offset computeDisplacement(
    Offset uv, {
    required CatPoseProfile profile,
    required CatSoftMeshSnapshot state,
    double amplitudeScale = 1.0,
  }) {
    if (state.isAtRest) return Offset.zero;
    final amp = profile.poseAmplitude * amplitudeScale;
    if (amp <= 0.0001) return Offset.zero;

    final pawLock = profile.pawLockWeight(uv);
    if (pawLock >= 0.999) return Offset.zero;

    final faceProtect = profile.faceProtectWeight(uv);
    final softFactor = 1.0 - faceProtect;

    // 0. Rigid head-group translation for natural nod/follow without distorting eyes/nose.
    final rigidNod = Offset(
      state.headNod.dx * 0.0115 * amp,
      state.headNod.dy * 0.0095 * amp,
    );
    final headArea = _smoothstep(
      profile.chin.center.dy + 0.14,
      profile.faceCore.center.dy + 0.02,
      uv.dy,
    ) * _smoothstep(
      profile.rightCheek.center.dx + 0.14,
      profile.faceCore.center.dx + 0.06,
      uv.dx,
    );

    var dx = rigidNod.dx * headArea;
    var dy = rigidNod.dy * headArea;

    // 1. Ears: bend away/sideways with fast snap-back.
    final leW = profile.leftEar.tipWeight(uv);
    if (leW > 0.0 && state.leftEarBend.distance > 0.0005) {
      dx += leW * state.leftEarBend.dx * 0.028 * profile.earBendScale * amp;
      dy += leW * state.leftEarBend.dy * 0.022 * profile.earBendScale * amp;
    }
    final reW = profile.rightEar.tipWeight(uv);
    if (reW > 0.0 && state.rightEarBend.distance > 0.0005) {
      dx += reW * state.rightEarBend.dx * 0.028 * profile.earBendScale * amp;
      dy += reW * state.rightEarBend.dy * 0.022 * profile.earBendScale * amp;
    }

    // 2. Crown dent (top of head sinks softly + slight outer flare).
    if (state.crownDent.abs() > 0.0005 && softFactor > 0.0) {
      final w = profile.crown.influence(uv, falloff: 1.15) * softFactor;
      if (w > 0.0) {
        final splay = (uv.dx - profile.crown.center.dx) * 0.095;
        dx += w * state.crownDent * splay * amp;
        dy += w * state.crownDent * 0.029 * amp;
      }
    }

    // 3. Cheeks: soft lateral kneading & slight plumpness.
    if (state.cheekRub.distance > 0.0005 && softFactor > 0.0) {
      final lW = profile.leftCheek.influence(uv, falloff: 1.12);
      final rW = profile.rightCheek.influence(uv, falloff: 1.12);
      final cW = (lW + rW).clamp(0.0, 1.0) * softFactor;
      if (cW > 0.0) {
        final outwardSign = lW >= rW ? -1.0 : 1.0;
        dx += cW * (state.cheekRub.dx * 0.028 + outwardSign * state.press.clamp(-0.2, 1.0) * 0.006) * profile.cheekCompliance * amp;
        dy += cW * state.cheekRub.dy * 0.015 * profile.cheekCompliance * amp;
      }
    }

    // 4. Chin lift (upward gentle nudge when scratched under the chin).
    if (state.chinLift.abs() > 0.0005 && softFactor > 0.0) {
      final w = profile.chin.influence(uv, falloff: 1.15) * softFactor;
      if (w > 0.0) {
        dy -= w * state.chinLift * 0.019 * amp;
      }
    }

    // 5. Chest & belly: softest part (higher compliance + slight side bulge).
    if ((state.chestSquish.abs() > 0.0005 || state.chestOffset.distance > 0.0005) && softFactor > 0.0) {
      var bW = profile.chestBelly.influence(uv, falloff: 1.15);
      if (profile.bellyExtra != null) {
        bW = math.max(bW, profile.bellyExtra!.influence(uv, falloff: 1.12));
      }
      bW *= softFactor;
      if (bW > 0.0) {
        final relX = uv.dx - profile.chestBelly.center.dx;
        final bulgeX = relX * 0.08 * state.chestSquish;
        dx += bW * (bulgeX + state.chestOffset.dx * 0.018) * profile.bellyCompliance * amp;
        dy += bW * (state.chestSquish * 0.019 + state.chestOffset.dy * 0.014) * profile.bellyCompliance * amp;
      }
    }

    // 6. Back: mild linked ripple/compression.
    if (state.backWave.abs() > 0.0005 || state.backOffset.distance > 0.0005) {
      final w = profile.back.influence(uv, falloff: 1.15) * softFactor;
      if (w > 0.0) {
        dx += w * state.backOffset.dx * 0.014 * amp;
        dy += w * (state.backWave * 0.014 + state.backOffset.dy * 0.010) * amp;
      }
    }

    // 7. Tail: delayed swinging follow-through around root.
    if (state.tailSwing.abs() > 0.0005) {
      final tSample = profile.tail.sample(uv);
      if (tSample.weight > 0.0) {
        final swing = state.tailSwing * profile.tail.maxSwingNorm * profile.tailCompliance * amp;
        if (profile.pose == CatMeshPose.home) {
          // Curled tail sways softly left-right with tiny lift while staying inside bed rim.
          dx += tSample.weight * swing * 0.90;
          dy -= tSample.weight * swing.abs() * 0.30;
        } else {
          // Draped desk tail swings freely like a cozy pendulum.
          dx += tSample.weight * swing * 1.00;
          dy += tSample.weight * (-0.38 * swing + 0.14 * swing.abs());
        }
      }
    }

    // 8. Local squash + gentle surrounding bulge around active touch point.
    if (state.press.abs() > 0.001 && softFactor > 0.0) {
      final rel = uv - state.touchUv;
      final r = rel.distance;
      const sigma = 0.115;
      if (r < sigma * 2.8) {
        final u2 = (r * r) / (sigma * sigma);
        // Core sinks gently in touch direction; outer ring puffs softly outward!
        final core = math.exp(-0.85 * u2);
        final ring = (u2 * 0.85 - 0.55) * math.exp(-0.55 * u2);
        final dir = r > 1e-5 ? rel / r : Offset.zero;
        final pressSoft = state.press * softFactor * amp;
        final isLowerBelly = state.touchUv.dy > profile.chestBelly.center.dy - 0.08 &&
            state.touchUv.dx < profile.back.center.dx - 0.08;
        final localCompliance = isLowerBelly ? 1.18 : 0.90;
        dx += dir.dx * ring * 0.0115 * pressSoft * localCompliance;
        dy += (core * 0.0105 + dir.dy * ring * 0.0075) * pressSoft * localCompliance;
      }
    }

    // 9. Traveling spine wave pulses (head -> back -> tail).
    if (state.pulses.isNotEmpty && softFactor > 0.0) {
      for (final p in state.pulses) {
        final rel = uv - p.uv;
        final d2 = rel.dx * rel.dx + rel.dy * rel.dy;
        if (d2 >= 0.036) continue;
        final fade = (1.0 - p.age / 0.42).clamp(0.0, 1.0);
        final w = math.exp(-d2 / 0.0095) * fade * fade * p.strength * softFactor * amp;
        dx += p.direction.dx * 0.009 * w;
        dy += (p.direction.dy * 0.005 + 0.004) * w;
      }
    }

    // 10. Clamp gently by paw lock and overall safety envelope (never fold mesh).
    final mobile = 1.0 - pawLock;
    final out = _resistOffset(Offset(dx * mobile, dy * mobile), 0.044 * amp.clamp(0.5, 1.15));
    return out;
  }

  /// Ensures no adjacent grid vertices ever invert horizontally or vertically.
  /// Called before uploading vertices to `Canvas.drawVertices`.
  static void enforceFoldFreeGrid(
    Float32List positions, {
    required int grid,
    required Rect dst,
  }) {
    final cols = grid + 1;
    final minStepX = (dst.width / grid) * 0.22;
    final minStepY = (dst.height / grid) * 0.22;

    // Two light sweeps enforce strictly increasing rows/cols without popping.
    for (var pass = 0; pass < 2; pass++) {
      for (var r = 0; r <= grid; r++) {
        for (var c = 0; c < grid; c++) {
          final i0 = (r * cols + c) * 2;
          final i1 = (r * cols + c + 1) * 2;
          final gap = positions[i1] - positions[i0];
          if (gap < minStepX) {
            final mid = 0.5 * (positions[i0] + positions[i1]);
            positions[i0] = mid - minStepX * 0.5;
            positions[i1] = mid + minStepX * 0.5;
          }
        }
      }
      for (var r = 0; r < grid; r++) {
        for (var c = 0; c <= grid; c++) {
          final i0 = (r * cols + c) * 2;
          final i1 = ((r + 1) * cols + c) * 2;
          final gap = positions[i1 + 1] - positions[i0 + 1];
          if (gap < minStepY) {
            final mid = 0.5 * (positions[i0 + 1] + positions[i1 + 1]);
            positions[i0 + 1] = mid - minStepY * 0.5;
            positions[i1 + 1] = mid + minStepY * 0.5;
          }
        }
      }
    }
  }
}

/// Shared hit-testing proxy that only accepts pointers inside opaque cat artwork
/// and outside any occluding props/layers (bed front petals, bowl, frames).
class CatSilhouetteHitRegion extends SingleChildRenderObjectWidget {
  const CatSilhouetteHitRegion({
    super.key,
    required this.profile,
    required this.srcSize,
    this.isOccluded,
    required super.child,
  });

  final CatPoseProfile profile;
  final Size srcSize;

  /// Optional callback receiving local offset inside this widget box.
  /// Return `true` if a foreground layer/prop covers that pixel.
  final bool Function(Offset localPos, Offset catUv)? isOccluded;

  @override
  RenderObject createRenderObject(BuildContext context) {
    return RenderCatSilhouetteHitRegion(
      profile: profile,
      srcSize: srcSize,
      isOccluded: isOccluded,
    );
  }

  @override
  void updateRenderObject(
    BuildContext context,
    covariant RenderCatSilhouetteHitRegion renderObject,
  ) {
    renderObject
      ..profile = profile
      ..srcSize = srcSize
      ..isOccluded = isOccluded;
  }
}

class RenderCatSilhouetteHitRegion extends RenderProxyBox {
  RenderCatSilhouetteHitRegion({
    required CatPoseProfile profile,
    required Size srcSize,
    this.isOccluded,
  })  : _profile = profile,
        _srcSize = srcSize;

  CatPoseProfile _profile;
  Size _srcSize;
  bool Function(Offset localPos, Offset catUv)? isOccluded;

  set profile(CatPoseProfile value) => _profile = value;
  set srcSize(Size value) => _srcSize = value;

  Offset? _toCatUv(Offset local) {
    final fitted = applyBoxFit(BoxFit.contain, _srcSize, size);
    final dst = Alignment.center.inscribe(fitted.destination, Offset.zero & size);
    if (!dst.contains(local)) return null;
    return Offset(
      ((local.dx - dst.left) / dst.width).clamp(0.0, 0.9999),
      ((local.dy - dst.top) / dst.height).clamp(0.0, 0.9999),
    );
  }

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) {
    if (!size.contains(position)) return false;
    final uv = _toCatUv(position);
    if (uv == null) return false;
    if (!_profile.hitMask.isOpaqueAt(uv)) return false;
    if (isOccluded != null && isOccluded!(position, uv)) return false;
    final hitChild = hitTestChildren(result, position: position);
    if (hitChild || hitTestSelf(position)) {
      result.add(BoxHitTestEntry(this, position));
      return true;
    }
    return false;
  }

  @override
  bool hitTestSelf(Offset position) => true;
}

/// Reusable soft-body cat renderer + silhouette-calibrated touch zone shared by
/// both Room (`CatRoomStage`) and Focus (`FocusScreen`).
class InteractiveCatMesh extends StatefulWidget {
  const InteractiveCatMesh({
    super.key,
    required this.assetPath,
    required this.profile,
    required this.hitZoneKey,
    this.amplitudeScale = 1.0,
    this.breathController,
    this.breathScale = 0.01,
    this.breathAlignment = Alignment.bottomCenter,
    this.isotropicBreath = false,
    this.isOccluded,
    this.onPetGestureComplete,
    this.onVisualTouch,
    this.marksBuilder,
    this.aliveRigSpec,
    this.aliveSeed,
    this.lifeContext,
    this.debugShowTouchIndicator = false,
    this.debugImageProviderBuilder,
  });

  final String assetPath;
  final CatPoseProfile profile;
  final Key hitZoneKey;
  final double amplitudeScale;
  final Animation<double>? breathController;
  final double breathScale;
  final Alignment breathAlignment;
  final bool isotropicBreath;
  final bool Function(Offset localPos, Offset catUv)? isOccluded;

  /// Optional articulated per-breed rig (null for unsupported sprites).
  final CatOrangeRigSpec? aliveRigSpec;

  /// Optional fixed RNG seed used strictly for deterministic tests/demos.
  final int? aliveSeed;

  /// Optional room-only visual context for coordinated autonomous moments.
  final CatLifeContext? lifeContext;

  /// Optional visible touch dot for demo capture harnesses (always false in production).
  final bool debugShowTouchIndicator;

  /// Optional override used by tests to verify [ImageStreamListener] ownership & edge cases.
  @visibleForTesting
  final ImageProvider Function(String assetPath)? debugImageProviderBuilder;

  /// Fired at most once per completed (non-cancelled) gesture.
  /// `null` on Focus screen (no reward).
  final VoidCallback? onPetGestureComplete;

  /// Optional callback when touch begins/moves/ends for ambient ripples.
  final void Function(Offset touchUv, bool holding, CatPetRegion region)? onVisualTouch;

  /// Optional overlay painter for petting ripples/paw marks.
  final CustomPainter? Function(
    BuildContext context,
    CatSoftMeshSnapshot snapshot,
    bool holding,
    double markProgress,
  )? marksBuilder;

  @override
  State<InteractiveCatMesh> createState() => InteractiveCatMeshState();
}

class InteractiveCatMeshState extends State<InteractiveCatMesh>
    with TickerProviderStateMixin, WidgetsBindingObserver {
  late final CatSoftMeshSimulation _sim;
  CatOrangeAliveSimulation? _aliveSim;
  CatOrangeRigAssets? _aliveAssets;
  int _aliveLoadToken = 0;
  bool _appResumed = true;
  bool _reduceMotion = false;
  late final Ticker _ticker;
  late final AnimationController _marksCtrl;
  final ValueNotifier<int> _paintTick = ValueNotifier<int>(0);

  Duration? _lastTickElapsed;
  int? _activePointerId;
  bool _rewardSettledForPointer = false;
  bool _wasHolding = false;
  Offset? _debugPointerLocal;

  ui.Image? _image;
  ui.ImageShader? _shader;
  Float32List? _texCoords;
  ImageStream? _imageStream;
  ImageStreamListener? _imageListener;
  String? _loadedAsset;

  /// Exposes the current physics snapshot for automated inspection/tests.
  CatSoftMeshSnapshot get currentSnapshot => _sim.snapshot();

  /// Exposes the current alive rig snapshot (rest for unsupported sprites).
  CatOrangeAliveSnapshot get currentAliveSnapshot =>
      _aliveSim?.snapshot() ?? CatOrangeAliveSnapshot.rest;

  CatLifeMoment get currentLifeMoment => _aliveSim?.lifeMoment ?? CatLifeMoment.quiet;

  /// A visual-only response to playing with a toy, never a rewarded pet.
  void triggerToyLook(Offset gazeUv) {
    if (!_shouldRunAliveTicker) return;
    _aliveSim?.triggerToyLook(gazeUv);
    _ensureTickerRunning();
  }

  /// A visual-only response to a cozy room prop.
  void triggerCozyBlink() {
    if (!_shouldRunAliveTicker) return;
    _aliveSim?.triggerCozyBlink();
    _ensureTickerRunning();
  }

  /// Whether the internal animation ticker is currently running.
  bool get isTickerActive => _ticker.isActive;

  /// Triggers a soft tap feedback (used by accessibility `Semantics.onTap`).
  void triggerSemanticPet() {
    _sim.triggerTapPulse();
    _aliveSim?.setTouch(
      holding: false,
      touchUv: _sim.currentTouchUv,
      region: _sim.activeRegion,
    );
    _aliveSim?.triggerCozyBlink();
    _ensureTickerRunning();
    _marksCtrl.forward(from: 0);
    widget.onVisualTouch?.call(_sim.currentTouchUv, false, _sim.activeRegion);
    widget.onPetGestureComplete?.call();
    _paintTick.value++;
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _sim = CatSoftMeshSimulation(
      profile: widget.profile,
      amplitudeScale: widget.amplitudeScale,
    );
    if (widget.aliveRigSpec != null) {
      _aliveSim = CatOrangeAliveSimulation(
        spec: widget.aliveRigSpec!,
        seed: widget.aliveSeed,
        lifeContext: widget.lifeContext,
      );
    }
    _ticker = createTicker(_onTick);
    _marksCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final resumed = state == AppLifecycleState.resumed;
    if (resumed == _appResumed) return;
    _appResumed = resumed;
    _aliveSim?.setIdleEnabled(resumed && !_reduceMotion);
    if (!resumed) {
      if (_ticker.isActive) {
        _ticker.stop();
        _lastTickElapsed = null;
      }
    } else if (_shouldRunAliveTicker) {
      _ensureTickerRunning();
    }
  }

  bool get _shouldRunAliveTicker =>
      widget.aliveRigSpec != null &&
      _aliveSim != null &&
      _appResumed &&
      !_reduceMotion;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduceMotion = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    _aliveSim?.setIdleEnabled(!_reduceMotion && _appResumed);
    _resolveImage();
    _resolveAliveAssets();
    if (_shouldRunAliveTicker) {
      _ensureTickerRunning();
    } else if (_reduceMotion && !_sim.isHolding && _ticker.isActive) {
      _ticker.stop();
      _lastTickElapsed = null;
    }
  }

  @override
  void didUpdateWidget(covariant InteractiveCatMesh oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.profile.breed != widget.profile.breed ||
        oldWidget.profile.pose != widget.profile.pose) {
      _sim.updateProfile(widget.profile);
    }
    _sim.amplitudeScale = widget.amplitudeScale;
    if (oldWidget.assetPath != widget.assetPath) {
      _resolveImage();
    }
    if (oldWidget.aliveRigSpec != widget.aliveRigSpec ||
        oldWidget.aliveSeed != widget.aliveSeed) {
      final nextSpec = widget.aliveRigSpec;
      // A home-to-home breed switch is just as much a texture change as
      // switching poses. Invalidate in-flight loads and never retain the
      // previous breed's eye overlays or body shader.
      if (oldWidget.aliveRigSpec != nextSpec) {
        _aliveLoadToken++;
        _loadingAliveSpec = null;
        _aliveAssets?.dispose();
        _aliveAssets = null;
      }
      if (nextSpec == null) {
        _aliveSim = null;
      } else {
        _aliveSim = CatOrangeAliveSimulation(
          spec: nextSpec,
          seed: widget.aliveSeed,
          lifeContext: widget.lifeContext,
        );
        _aliveSim!.setIdleEnabled(!_reduceMotion && _appResumed);
        _resolveAliveAssets();
        if (_shouldRunAliveTicker) _ensureTickerRunning();
      }
    } else {
      _aliveSim?.updateLifeContext(widget.lifeContext);
    }
  }

  CatOrangeRigSpec? _loadingAliveSpec;
  ImageInfo? _imageInfo;
  Duration? _lastPointerMoveTime;

  @visibleForTesting
  int get aliveOwnedInfoCount => _aliveAssets?.ownedInfoCount ?? 0;

  @visibleForTesting
  bool get hasAliveAssets => _aliveAssets != null;

  @visibleForTesting
  CatOrangeRigSpec? get loadedAliveSpec => _aliveAssets?.spec;

  @visibleForTesting
  bool get hasOwnedBaseImageInfo => _imageInfo != null;

  void _resolveAliveAssets() {
    final spec = widget.aliveRigSpec;
    if (spec == null) return;
    if (_aliveAssets != null && identical(_aliveAssets!.spec, spec)) return;
    if (identical(_loadingAliveSpec, spec)) return;
    final token = ++_aliveLoadToken;
    _loadingAliveSpec = spec;
    final config = createLocalImageConfiguration(context);
    CatOrangeRigAssets.load(
      spec,
      config,
      isCancelled: () => !mounted || token != _aliveLoadToken,
    ).then((loaded) {
      if (!mounted || token != _aliveLoadToken || !identical(widget.aliveRigSpec, spec)) {
        loaded.dispose();
        return;
      }
      _loadingAliveSpec = null;
      setState(() {
        _aliveAssets?.dispose();
        _aliveAssets = loaded;
      });
    }, onError: (_) {
      if (token == _aliveLoadToken) _loadingAliveSpec = null;
      // Fall back gracefully to standard single-sprite soft mesh on load error.
    });
  }

  void _updateCachedImageInfo(ImageInfo? nextInfo) {
    if (identical(_imageInfo, nextInfo)) return;
    final image = nextInfo?.image;
    if (_imageInfo != null && nextInfo != null && _imageInfo!.isCloneOf(nextInfo)) {
      nextInfo.dispose();
      return;
    }
    _shader?.dispose();
    _shader = null;
    final oldInfo = _imageInfo;
    _imageInfo = nextInfo;
    _image = image;
    try {
      if (image == null) {
        _texCoords = null;
        return;
      }
      _shader = ui.ImageShader(
        image,
        TileMode.clamp,
        TileMode.clamp,
        Matrix4.identity().storage,
        filterQuality: FilterQuality.high,
      );
      _texCoords = CatSoftMeshPainter.buildTexCoords(
        image.width.toDouble(),
        image.height.toDouble(),
      );
    } finally {
      oldInfo?.dispose();
    }
  }

  void _resolveImage() {
    if (_loadedAsset == widget.assetPath && _imageStream != null) return;
    _loadedAsset = widget.assetPath;
    _detachImageStream();
    // While new pixels decode, use Image.asset's fallback instead of showing
    // the preceding breed through a newly loaded rig.
    _updateCachedImageInfo(null);
    final provider =
        widget.debugImageProviderBuilder?.call(widget.assetPath) ?? AssetImage(widget.assetPath);
    final stream = provider.resolve(createLocalImageConfiguration(context));
    var callingAddListener = true;
    final listener = ImageStreamListener(
      (info, synchronousCall) {
        if (!mounted || stream != _imageStream) {
          info.dispose();
          return;
        }
        // Take direct ownership of the clone transferred by ImageStreamCompleter.
        if (synchronousCall) {
          _updateCachedImageInfo(info);
        } else {
          setState(() => _updateCachedImageInfo(info));
        }
      },
      onError: (_, __) {
        if (!mounted || stream != _imageStream) return;
        if (callingAddListener) {
          _updateCachedImageInfo(null);
        } else {
          setState(() => _updateCachedImageInfo(null));
        }
      },
    );
    _imageStream = stream;
    _imageListener = listener;
    stream.addListener(listener);
    callingAddListener = false;
  }

  void _detachImageStream() {
    if (_imageStream != null && _imageListener != null) {
      _imageStream!.removeListener(_imageListener!);
    }
    _imageStream = null;
    _imageListener = null;
  }

  void _ensureTickerRunning() {
    if (!_ticker.isActive) {
      _lastTickElapsed = null;
      _ticker.start();
    }
  }

  void _onTick(Duration elapsed) {
    final prev = _lastTickElapsed;
    _lastTickElapsed = elapsed;
    final dt = prev == null ? 1 / 60 : (elapsed - prev).inMicroseconds / 1e6;
    final stillActive = _sim.step(dt);
    if (_aliveSim != null) {
      _aliveSim!.step(dt);
    }
    _paintTick.value++;
    final keepAlive = _shouldRunAliveTicker || (_aliveSim != null && !_aliveSim!.snapshot().isRest);
    if (!stillActive && !_sim.isHolding && !keepAlive && _ticker.isActive) {
      _ticker.stop();
      _lastTickElapsed = null;
    }
  }

  Offset _toCatUv(Offset local, Size box) {
    final src = _image != null
        ? Size(_image!.width.toDouble(), _image!.height.toDouble())
        : const Size(1024, 1024);
    final fitted = applyBoxFit(BoxFit.contain, src, box);
    final dst = Alignment.center.inscribe(fitted.destination, Offset.zero & box);
    return Offset(
      ((local.dx - dst.left) / dst.width).clamp(0.0, 1.0),
      ((local.dy - dst.top) / dst.height).clamp(0.0, 1.0),
    );
  }

  void _onPointerDown(PointerDownEvent event, Size box) {
    if (_activePointerId != null) return;
    final uv = _toCatUv(event.localPosition, box);
    if (!widget.profile.hitMask.isOpaqueAt(uv)) return;
    if (widget.isOccluded != null && widget.isOccluded!(event.localPosition, uv)) return;

    _activePointerId = event.pointer;
    _rewardSettledForPointer = false;
    _wasHolding = true;
    _debugPointerLocal = event.localPosition;
    _lastPointerMoveTime = event.timeStamp > Duration.zero ? event.timeStamp : null;
    _sim.pointerDown(uv);
    _aliveSim?.setTouch(holding: true, touchUv: uv, region: _sim.activeRegion);
    _ensureTickerRunning();
    _marksCtrl.forward(from: 0);
    widget.onVisualTouch?.call(uv, true, _sim.activeRegion);
    _paintTick.value++;
  }

  void _onPointerMove(PointerMoveEvent event, Size box) {
    if (event.pointer != _activePointerId) return;
    final uv = _toCatUv(event.localPosition, box);
    _debugPointerLocal = event.localPosition;
    double? moveDt;
    if (event.timeStamp > Duration.zero) {
      if (_lastPointerMoveTime != null) {
        final raw = (event.timeStamp - _lastPointerMoveTime!).inMicroseconds / 1e6;
        if (raw > 0.0005) {
          moveDt = raw.clamp(1 / 240, 0.08);
        }
      }
      _lastPointerMoveTime = event.timeStamp;
    }
    _sim.pointerMove(uv, dtSeconds: moveDt ?? 1 / 60);
    _aliveSim?.setTouch(
      holding: true,
      touchUv: uv,
      region: _sim.activeRegion,
      dtSeconds: moveDt,
    );
    _ensureTickerRunning();
    widget.onVisualTouch?.call(uv, true, _sim.activeRegion);
  }

  void _finishPointer({required bool cancelled}) {
    final shouldReward = !cancelled && !_rewardSettledForPointer;
    _rewardSettledForPointer = true;
    _activePointerId = null;
    _wasHolding = false;
    _debugPointerLocal = null;
    _lastPointerMoveTime = null;
    _sim.pointerUp(cancelled: cancelled);
    _aliveSim?.setTouch(
      holding: false,
      touchUv: _sim.currentTouchUv,
      region: _sim.activeRegion,
    );
    _ensureTickerRunning();
    if (!_marksCtrl.isAnimating) {
      _marksCtrl.forward(from: cancelled ? 0.6 : 0.25);
    }
    widget.onVisualTouch?.call(_sim.currentTouchUv, false, _sim.activeRegion);
    if (shouldReward) {
      widget.onPetGestureComplete?.call();
    }
    _paintTick.value++;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _aliveLoadToken++;
    _loadingAliveSpec = null;
    _aliveAssets?.dispose();
    _aliveAssets = null;
    _detachImageStream();
    _ticker.dispose();
    _marksCtrl.dispose();
    _paintTick.dispose();
    _shader?.dispose();
    _shader = null;
    _texCoords = null;
    _imageInfo?.dispose();
    _imageInfo = null;
    _image = null;
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final srcSize = _image != null
        ? Size(_image!.width.toDouble(), _image!.height.toDouble())
        : const Size(1024, 1024);

    return LayoutBuilder(
      builder: (context, constraints) {
        final box = Size(constraints.maxWidth, constraints.maxHeight);
        final listenables = <Listenable>[
          _paintTick,
          _marksCtrl,
          if (widget.breathController != null && !_reduceMotion)
            widget.breathController!,
        ];

        final paintedMesh = AnimatedBuilder(
          animation: Listenable.merge(listenables),
          builder: (context, _) {
            final snap = _sim.snapshot();
            final breathVal = _reduceMotion ? 0.0 : (widget.breathController?.value ?? 0.0);
            final breath = 1.0 + widget.breathScale * math.sin(breathVal * math.pi);

            final aliveSnap = _aliveSim?.snapshot() ?? CatOrangeAliveSnapshot.rest;
            final core = _image != null && _aliveAssets != null && _aliveSim != null &&
                    identical(_aliveAssets!.spec, widget.aliveRigSpec) &&
                    _aliveAssets!.spec.bodyAsset == widget.assetPath
                ? CustomPaint(
                    key: ValueKey('cat-orange-alive-${widget.profile.pose.name}'),
                    painter: CatOrangeAlivePainter(
                      origImage: _image!,
                      assets: _aliveAssets!,
                      profile: widget.profile,
                      meshState: snap,
                      aliveState: aliveSnap,
                      amplitudeScale: widget.amplitudeScale,
                    ),
                  )
                : _image != null && _shader != null && _texCoords != null
                    ? CustomPaint(
                        key: ValueKey('cat-soft-mesh-${widget.profile.pose.name}'),
                        painter: CatSoftMeshPainter(
                          image: _image!,
                          shader: _shader!,
                          texCoords: _texCoords!,
                          profile: widget.profile,
                          state: snap,
                          amplitudeScale: widget.amplitudeScale,
                        ),
                      )
                    : Image.asset(
                        widget.assetPath,
                        fit: BoxFit.contain,
                        filterQuality: FilterQuality.high,
                      );

            final transformed = Transform.scale(
              scaleY: breath,
              scaleX: widget.isotropicBreath ? breath : 1.0 + (breath - 1.0) * 0.4,
              alignment: widget.breathAlignment,
              child: core,
            );

            final marks = widget.marksBuilder?.call(
              context,
              snap,
              _wasHolding,
              _marksCtrl.isAnimating ? _marksCtrl.value : (_wasHolding ? 0.25 : 1.0),
            );
            final showDot = widget.debugShowTouchIndicator && _debugPointerLocal != null;

            if (marks == null && !showDot) return transformed;
            return Stack(
              fit: StackFit.expand,
              children: [
                transformed,
                if (marks != null) IgnorePointer(child: CustomPaint(painter: marks)),
                if (showDot)
                  IgnorePointer(
                    child: CustomPaint(
                      painter: _DebugTouchIndicatorPainter(_debugPointerLocal!),
                    ),
                  ),
              ],
            );
          },
        );

        return Semantics(
          button: true,
          label: widget.profile.pose == CatMeshPose.home ? '摸摸猫头' : '抚摸陪学猫咪',
          onTap: triggerSemanticPet,
          child: CatSilhouetteHitRegion(
            profile: widget.profile,
            srcSize: srcSize,
            isOccluded: widget.isOccluded,
            child: Listener(
              key: widget.hitZoneKey,
              behavior: HitTestBehavior.translucent,
              onPointerDown: (e) => _onPointerDown(e, box),
              onPointerMove: (e) => _onPointerMove(e, box),
              onPointerUp: (e) {
                if (e.pointer == _activePointerId) {
                  _finishPointer(cancelled: false);
                }
              },
              onPointerCancel: (e) {
                if (e.pointer == _activePointerId) {
                  _finishPointer(cancelled: true);
                }
              },
              child: paintedMesh,
            ),
          ),
        );
      },
    );
  }
}

/// Renders a cat sprite using a fold-free 26×26 `Canvas.drawVertices` mesh
/// driven by [CatSoftMeshSimulation.computeDisplacement].
class CatSoftMeshPainter extends CustomPainter {
  CatSoftMeshPainter({
    required this.image,
    required this.shader,
    required this.texCoords,
    required this.profile,
    required this.state,
    this.amplitudeScale = 1.0,
  });

  static const int grid = 26;
  static const int vertexCount = (grid + 1) * (grid + 1);

  static final List<Offset> baseUvs = _buildBaseUvs();
  static final Uint16List indices = _buildIndices();

  static List<Offset> _buildBaseUvs() {
    final list = <Offset>[];
    for (var r = 0; r <= grid; r++) {
      final v = r / grid;
      for (var c = 0; c <= grid; c++) {
        list.add(Offset(c / grid, v));
      }
    }
    return List.unmodifiable(list);
  }

  static Uint16List _buildIndices() {
    final out = Uint16List(grid * grid * 6);
    var ii = 0;
    for (var r = 0; r < grid; r++) {
      for (var c = 0; c < grid; c++) {
        final tl = r * (grid + 1) + c;
        final tr = tl + 1;
        final bl = tl + (grid + 1);
        final br = bl + 1;
        out[ii++] = tl;
        out[ii++] = tr;
        out[ii++] = bl;
        out[ii++] = tr;
        out[ii++] = br;
        out[ii++] = bl;
      }
    }
    return out;
  }

  static Float32List buildTexCoords(double srcWidth, double srcHeight) {
    final coords = Float32List(vertexCount * 2);
    for (var i = 0; i < vertexCount; i++) {
      final uv = baseUvs[i];
      coords[i * 2] = uv.dx * srcWidth;
      coords[i * 2 + 1] = uv.dy * srcHeight;
    }
    return coords;
  }

  final ui.Image image;
  final ui.ImageShader shader;
  final Float32List texCoords;
  final CatPoseProfile profile;
  final CatSoftMeshSnapshot state;
  final double amplitudeScale;

  @override
  void paint(Canvas canvas, Size size) {
    final src = Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble());
    final fitted = applyBoxFit(BoxFit.contain, src.size, size);
    final dst = Alignment.center.inscribe(fitted.destination, Offset.zero & size);

    // At rest, draw the crisp unmodified sprite so static golden baselines stay exact.
    if (state.isAtRest) {
      canvas.drawImageRect(
        image,
        src,
        dst,
        Paint()..filterQuality = FilterQuality.high,
      );
      return;
    }

    final positions = Float32List(vertexCount * 2);
    for (var i = 0; i < vertexCount; i++) {
      final uv = baseUvs[i];
      final disp = CatSoftMeshSimulation.computeDisplacement(
        uv,
        profile: profile,
        state: state,
        amplitudeScale: amplitudeScale,
      );
      positions[i * 2] = dst.left + (uv.dx + disp.dx) * dst.width;
      positions[i * 2 + 1] = dst.top + (uv.dy + disp.dy) * dst.height;
    }

    CatSoftMeshSimulation.enforceFoldFreeGrid(positions, grid: grid, dst: dst);

    final vertices = ui.Vertices.raw(
      ui.VertexMode.triangles,
      positions,
      textureCoordinates: texCoords,
      indices: indices,
    );
    canvas.drawVertices(
      vertices,
      BlendMode.srcOver,
      Paint()
        ..shader = shader
        ..filterQuality = FilterQuality.high,
    );
    vertices.dispose();
  }

  @override
  bool shouldRepaint(covariant CatSoftMeshPainter oldDelegate) =>
      oldDelegate.image != image ||
      oldDelegate.shader != shader ||
      oldDelegate.texCoords != texCoords ||
      oldDelegate.profile != profile ||
      oldDelegate.state != state ||
      oldDelegate.amplitudeScale != amplitudeScale;
}

double _smoothstep(double edge0, double edge1, double x) {
  if ((edge1 - edge0).abs() < 1e-6) return x >= edge1 ? 1.0 : 0.0;
  final t = ((x - edge0) / (edge1 - edge0)).clamp(0.0, 1.0);
  return t * t * (3.0 - 2.0 * t);
}

class _DebugTouchIndicatorPainter extends CustomPainter {
  _DebugTouchIndicatorPainter(this.pos);
  final Offset pos;

  @override
  void paint(Canvas canvas, Size size) {
    final r = (size.width * 0.028).clamp(5.5, 11.0);
    final fill = Paint()..color = const Color(0xCCFFFFFF);
    final ring = Paint()
      ..color = const Color(0xFFD65E3F)
      ..style = PaintingStyle.stroke
      ..strokeWidth = (r * 0.28).clamp(1.8, 3.0);
    canvas.drawCircle(pos, r, fill);
    canvas.drawCircle(pos, r, ring);
    canvas.drawCircle(pos, r * 0.32, Paint()..color = const Color(0xFFD65E3F));
  }

  @override
  bool shouldRepaint(covariant _DebugTouchIndicatorPainter oldDelegate) =>
      oldDelegate.pos != pos;
}
