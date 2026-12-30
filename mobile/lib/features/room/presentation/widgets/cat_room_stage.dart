import 'dart:async';
import 'dart:math' as math;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../../core/assets/asset_manifest.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/cat_orange_alive_rig.dart';
import '../../../../core/widgets/cat_life.dart';
import '../../../../core/widgets/cat_soft_mesh.dart';
import '../../../../core/widgets/cat_soft_mesh_masks.dart';
import '../../../../core/widgets/paper_ui.dart';
import 'room_decor_props.dart';

/// Shared geometry for the 1152×2048 room scene so the sunflower bed back layer,
/// contact shadow, cat sprite, and front rim share one contact anchor across all
/// growth stages (1..4) without floating or clipping through the bed base.
class CatRoomAnchorLayout {
  const CatRoomAnchorLayout({
    required this.stage,
    required this.stageScale,
    required this.contactAnchor,
    required this.bedRect,
    required this.shadowRect,
    required this.catRect,
    required this.frontRimPeakY,
    required this.frontRimCenterY,
    required this.headPetZone,
  });

  static const double sceneWidth = 1152.0;
  static const double sceneHeight = 2048.0;

  /// Shared anchor aligned to the woven basket cavity in `home_bg_day.jpg`
  /// (basket spans x: 140..760, y: 1396..1690; bowl starts at y: 1752).
  static const Offset defaultContactAnchor = Offset(450.0, 1592.0);

  /// Sunflower bed cropped layers (`434×403`) placed over the wicker basket
  /// while keeping a clear gap above the ceramic food bowl (`y = 1752`).
  static const Rect defaultBedRect = Rect.fromLTWH(88.0, 1198.0, 718.0, 524.0);

  /// Food bowl interactive hot zone in scene coordinates.
  static const Rect foodBowlRect = Rect.fromLTWH(250.0, 1700.0, 430.0, 290.0);

  /// Normalized height of the front rim inside `decor_sunflower_bed_front.png`.
  /// Side petal crests sit at `244/403`, center dip sits at `285/403`.
  static const double _frontRimPeakNormY = 244.0 / 403.0;
  static const double _frontRimCenterNormY = 285.0 / 403.0;

  /// Base cat sprite square size at stage 1 (`1024×1024` v2 transparent masters).
  static const double catBaseSize = 560.0;

  /// Normalized bottom edge of paws/belly across all 5 v2 home cat sprites
  /// (`orange` 0.951, `calico` 0.955, `ragdoll` 0.957, `siamese` 0.963,
  /// `british_shorthair` 0.957).
  static const double catContactNormY = 0.955;

  /// Horizontal center of visible cat bounds (`u ≈ 0.502`).
  static const double catContactNormX = 0.502;

  /// Growth factor applied around [contactAnchor].
  static double scaleForStage(int stage) {
    final clamped = stage.clamp(1, 4);
    return 1.0 + (clamped - 1) * 0.035;
  }

  final int stage;
  final double stageScale;
  final Offset contactAnchor;
  final Rect bedRect;
  final Rect shadowRect;
  final Rect catRect;
  final double frontRimPeakY;
  final double frontRimCenterY;
  final Rect headPetZone;

  /// Returns `true` when [localInCat] is covered by foreground sunflower petals
  /// or belongs to the food bowl prop.
  bool isCatOccluded(Offset localInCat, {required bool showSunflowerBed}) {
    final scenePt = Offset(catRect.left + localInCat.dx, catRect.top + localInCat.dy);
    if (foodBowlRect.contains(scenePt)) return true;
    if (showSunflowerBed && bedRect.contains(scenePt)) {
      final bedUv = Offset(
        ((scenePt.dx - bedRect.left) / bedRect.width).clamp(0.0, 0.9999),
        ((scenePt.dy - bedRect.top) / bedRect.height).clamp(0.0, 0.9999),
      );
      if (CatSoftMeshMasks.sunflowerBedFront.isOpaqueAt(bedUv)) {
        return true;
      }
    }
    return false;
  }

  factory CatRoomAnchorLayout.forStage(int stage) {
    final clamped = stage.clamp(1, 4);
    final scale = scaleForStage(clamped);
    final anchor = defaultContactAnchor;
    final bed = defaultBedRect;

    final catSide = catBaseSize * scale;
    final catLeft = anchor.dx - catSide * catContactNormX;
    final catTop = anchor.dy - catSide * catContactNormY;
    final catRect = Rect.fromLTWH(catLeft, catTop, catSide, catSide);

    // Contact shadow sits directly on the cushion behind the front rim,
    // constrained to the inner bed cavity width so it never spills off petals.
    final shadowWidth = (448.0 * scale).clamp(400.0, 520.0);
    final shadowHeight = (104.0 * scale).clamp(92.0, 122.0);
    final shadowRect = Rect.fromLTWH(
      anchor.dx - shadowWidth / 2,
      anchor.dy - shadowHeight * 0.72,
      shadowWidth,
      shadowHeight,
    );

    // Reference crown zone retained for callers/diagnostics.
    final headPetZone = Rect.fromLTWH(
      catLeft + catSide * 0.06,
      catTop + catSide * 0.04,
      catSide * 0.58,
      catSide * 0.52,
    );

    return CatRoomAnchorLayout(
      stage: clamped,
      stageScale: scale,
      contactAnchor: anchor,
      bedRect: bed,
      shadowRect: shadowRect,
      catRect: catRect,
      frontRimPeakY: bed.top + bed.height * _frontRimPeakNormY,
      frontRimCenterY: bed.top + bed.height * _frontRimCenterNormY,
      headPetZone: headPetZone,
    );
  }
}

/// 满屏 2.5D 小屋舞台（改版 v2）：
/// 一张 1152×2048 的手绘场景板铺满屏幕，太阳花猫窝拆分为后层（含内垫）与前缘（三片花瓣），
/// 共用接触锚点夹住接触阴影与猫咪，避免悬空或穿模；交互采用共享全身柔性网格，
/// 按实际轮廓校准触区（透明区、前缘花瓣遮挡区和食盆均不触发），
/// 且视觉/触感反馈与 `petCat()` 每日奖励次数解耦。
class CatRoomStage extends StatefulWidget {
  const CatRoomStage({
    super.key,
    required this.cat,
    required this.actionState,
    required this.lightingMode,
    required this.latestNote,
    required this.showStarryWall,
    this.showSunflowerBed = false,
    this.showFeatherToy = false,
    this.showSunnyWindow = false,
    required this.onTapCat,
    required this.onTapBowl,
    this.aliveSeed,
    this.debugShowTouchIndicator = false,
  });

  final CatState cat;
  final CatActionState actionState;
  final RoomLightingMode lightingMode;
  final String latestNote;
  final bool showStarryWall;
  final bool showSunflowerBed;
  final bool showFeatherToy;
  final bool showSunnyWindow;
  final VoidCallback onTapCat;
  final VoidCallback onTapBowl;
  final int? aliveSeed;
  final bool debugShowTouchIndicator;

  @override
  State<CatRoomStage> createState() => _CatRoomStageState();
}

class _CatRoomStageState extends State<CatRoomStage> with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;
  final _catMeshKey = GlobalKey<InteractiveCatMeshState>();
  Timer? _decorFeedbackTimer;
  String? _decorFeedback;

  void _showDecorFeedback(String message) {
    _decorFeedbackTimer?.cancel();
    setState(() => _decorFeedback = message);
    _decorFeedbackTimer = Timer(const Duration(seconds: 2), () {
      if (mounted) setState(() => _decorFeedback = null);
    });
  }

  void _lookAtProp(CatRoomAnchorLayout layout, Offset scenePoint) {
    final gaze = Offset(
      (scenePoint.dx - layout.catRect.left) / layout.catRect.width,
      (scenePoint.dy - layout.catRect.top) / layout.catRect.height,
    );
    _catMeshKey.currentState?.triggerToyLook(gaze);
  }


  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))
      ..repeat(reverse: true);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _breathCtrl.stop();
    } else if (!_breathCtrl.isAnimating) {
      _breathCtrl.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _decorFeedbackTimer?.cancel();
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.lightingMode == RoomLightingMode.night;
    final catAsset = AssetManifest.v2CatAsset(widget.cat.breed, study: false);
    final profile = CatPoseProfile.forCat(widget.cat.breed, pose: CatMeshPose.home);
    final layout = CatRoomAnchorLayout.forStage(widget.cat.stage);

    final scene = SizedBox(
      width: CatRoomAnchorLayout.sceneWidth,
      height: CatRoomAnchorLayout.sceneHeight,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Image.asset(
              AssetManifest.v2HomeBackground,
              fit: BoxFit.cover,
              filterQuality: FilterQuality.medium,
              errorBuilder: (_, __, ___) => const ColoredBox(color: AppTheme.risoPaper),
            ),
          ),
          // Warm sun replaces the previous invisible window decoration.
          // It follows the original glass panes, behind the furniture and cat.
          if (widget.showSunnyWindow)
            Positioned(
              left: 163,
              top: 148,
              width: 533,
              height: 915,
              child: RoomDecorProp(
                key: const ValueKey('room-sunny-window'),
                effect: RoomDecorEffect.window,
                label: '看看窗外',
                onEngage: () {
                  _lookAtProp(layout, const Offset(420, 650));
                  _showDecorFeedback('猫咪抬头望了望窗外');
                },
                child: const SizedBox.expand(),
              ),
            ),
          // 1. 太阳花猫窝后层（含后瓣与陶土内垫），位于接触阴影与猫咪下方
          if (widget.showSunflowerBed)
            Positioned.fromRect(
              key: const ValueKey('sunflower-bed-back'),
              rect: layout.bedRect,
              child: Image.asset(
                AssetManifest.v2SunflowerBedBack,
                fit: BoxFit.fill,
                filterQuality: FilterQuality.high,
              ),
            ),
          if (widget.showStarryWall)
            Positioned(
              left: 838,
              top: 562,
              width: 244,
              height: 244,
              child: RoomDecorProp(
                key: const ValueKey('room-starry-wall'),
                effect: RoomDecorEffect.stars,
                label: '点亮星空挂毯',
                onEngage: () {
                  _lookAtProp(layout, const Offset(940, 680));
                  _showDecorFeedback('小星星亮起来啦');
                },
                child: Image.asset(
                  AssetManifest.v2ItemIcons['decor_starry_wall']!,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          if (widget.showFeatherToy)
            Positioned(
              left: 858,
              top: 1452,
              width: 218,
              height: 218,
              child: RoomDecorProp(
                key: const ValueKey('room-feather-toy'),
                effect: RoomDecorEffect.feather,
                label: '和猫咪玩羽毛',
                onEngage: () {
                  _lookAtProp(layout, const Offset(965, 1540));
                  _showDecorFeedback('猫咪好奇地看着羽毛');
                },
                child: Image.asset(
                  AssetManifest.v2ItemIcons['toy_feather']!,
                  fit: BoxFit.contain,
                ),
              ),
            ),
          // 2. 接触阴影（共用 contactAnchor，位于猫与窝前缘之间，压住贴纸感）
          Positioned.fromRect(
            key: const ValueKey('cat-contact-shadow'),
            rect: layout.shadowRect,
            child: IgnorePointer(
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: AppTheme.risoInk.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.all(
                    Radius.elliptical(layout.shadowRect.width / 2, layout.shadowRect.height / 2),
                  ),
                ),
              ),
            ),
          ),
          // 3. 猫咪本体：共享全身柔性网格 + 按实际轮廓与遮挡校准的触区
          Positioned.fromRect(
            key: const ValueKey('cat-sprite-layer'),
            rect: layout.catRect,
            child: InteractiveCatMesh(
              key: _catMeshKey,
              assetPath: catAsset,
              profile: profile,
              hitZoneKey: const ValueKey('room-cat-pet-zone'),
              amplitudeScale: 1.0,
              breathController: _breathCtrl,
              breathScale: 0.01,
              breathAlignment: const Alignment(0.0, CatRoomAnchorLayout.catContactNormY * 2 - 1),
              aliveRigSpec: CatOrangeRigSpec.forCat(widget.cat.breed, pose: CatMeshPose.home),
              aliveSeed: widget.aliveSeed,
              lifeContext: CatLifeContext(
                catId: widget.cat.id,
                breed: widget.cat.breed,
                mood: widget.cat.mood,
                satiety: widget.cat.satiety,
                nightLighting: isNight,
                hasFeatherToy: widget.showFeatherToy,
              ),
              debugShowTouchIndicator: widget.debugShowTouchIndicator,
              isOccluded: (localPos, _) => layout.isCatOccluded(
                localPos,
                showSunflowerBed: widget.showSunflowerBed,
              ),
              onPetGestureComplete: widget.onTapCat,
              marksBuilder: (context, snapshot, holding, markProgress) {
                if (!holding && snapshot.isAtRest) return null;
                final origin = Offset(
                  snapshot.touchUv.dx * layout.catRect.width,
                  snapshot.touchUv.dy * layout.catRect.height,
                );
                return _PetMarksPainter(markProgress, origin, holding: holding);
              },
            ),
          ),
          // 4. 太阳花猫窝前缘（三片前景花瓣），压在猫咪与接触阴影前方，自然托住爪底
          if (widget.showSunflowerBed)
            Positioned.fromRect(
              key: const ValueKey('sunflower-bed-front'),
              rect: layout.bedRect,
              child: IgnorePointer(
                child: Image.asset(
                  AssetManifest.v2SunflowerBedFront,
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.high,
                ),
              ),
            ),
          // The rim is below every growth-stage cat mesh and above the bowl,
          // so it cannot consume cat-petting or feeding gestures.
          if (widget.showSunflowerBed)
            Positioned(
              left: 286,
              top: 1625,
              width: 320,
              height: 74,
              child: RoomDecorProp(
                key: const ValueKey('room-cozy-bed'),
                effect: RoomDecorEffect.bed,
                label: '陪猫咪歇一会儿',
                onEngage: () {
                  _catMeshKey.currentState?.triggerCozyBlink();
                  _showDecorFeedback('猫咪舒服地眯了眯眼');
                },
                child: const SizedBox.expand(),
              ),
            ),
          // 食盆热区（画面下方偏左的白色瓷碗）
          Positioned.fromRect(
            rect: CatRoomAnchorLayout.foodBowlRect,
            child: Semantics(
              button: true,
              label: '喂食',
              child: GestureDetector(behavior: HitTestBehavior.translucent, onTap: widget.onTapBowl),
            ),
          ),
          if (widget.latestNote.trim().isNotEmpty)
            Positioned(
              left: 520,
              top: 890,
              width: 300,
              child: Transform.rotate(
                angle: 0.025,
                child: InkPanel(
                  padding: const EdgeInsets.fromLTRB(22, 18, 22, 20),
                  radius: 16,
                  child: Text(
                    widget.latestNote,
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontFamily: 'MeowSans',
                      fontSize: 34,
                      height: 1.25,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.risoInk,
                    ),
                  ),
                ),
              ),
            ),
          // Brief response in the scene, rather than a snackbar over the
          // primary actions (or a reward/cost announcement).
          if (_decorFeedback != null)
            Positioned(
              left: 170,
              top: 910,
              width: 337,
              child: IgnorePointer(
                child: InkPanel(
                  radius: 18,
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                  shadowOffset: const Offset(3, 4),
                  child: Text(
                    _decorFeedback!,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontFamily: 'MeowSans',
                      fontSize: 27,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.risoInk,
                    ),
                  ),
                ),
              ),
            ),
          const Positioned.fill(child: PaperGrain(opacity: 0.42)),
        ],
      ),
    );

    final tinted = isNight
        ? ColorFiltered(
            colorFilter: const ColorFilter.matrix([
              0.66, 0, 0, 0, 14,
              0, 0.62, 0, 0, 16,
              0, 0, 0.72, 0, 36,
              0, 0, 0, 1, 0,
            ]),
            child: scene,
          )
        : scene;

    return ClipRect(
      child: FittedBox(
        fit: BoxFit.cover,
        alignment: Alignment.center,
        child: tinted,
      ),
    );
  }
}

class _PetMarksPainter extends CustomPainter {
  _PetMarksPainter(this.t, this.origin, {required this.holding});

  final double t;
  final Offset origin;
  final bool holding;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = holding ? 0.88 : (1 - t).clamp(0.0, 1.0);
    if (opacity <= 0.02) return;
    final paint = Paint()
      ..color = AppTheme.risoTerracottaDeep.withValues(alpha: opacity)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..strokeCap = StrokeCap.round;
    final center = Offset(origin.dx.clamp(60.0, size.width - 60), origin.dy.clamp(60.0, size.height - 60));
    final radius = 26 + 42 * t;
    for (var i = 0; i < 3; i++) {
      final a0 = -math.pi * 0.85 + i * 0.5;
      final a1 = a0 + 0.32;
      final refract = Path()..arcTo(Rect.fromCircle(center: center, radius: radius + i * 14), a0, a1 - a0, false);
      canvas.drawPath(refract, paint);
    }
    final pawPaint = Paint()..color = AppTheme.risoInk.withValues(alpha: opacity * 0.85);
    final pawCenter = Offset(center.dx + 78 * t, center.dy - 96 * t);
    canvas.drawCircle(pawCenter, 10, pawPaint);
    for (final d in [const Offset(-15, -13), const Offset(0, -20), const Offset(15, -13)]) {
      canvas.drawCircle(pawCenter + d, 5.5, pawPaint);
    }
  }

  @override
  bool shouldRepaint(covariant _PetMarksPainter oldDelegate) =>
      oldDelegate.t != t || oldDelegate.origin != origin || oldDelegate.holding != holding;
}
