import 'dart:math' as math;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../../core/assets/asset_manifest.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/widgets/paper_ui.dart';

/// 满屏 2.5D 小屋舞台（改版 v2）：
/// 一张 1152×2048 的手绘场景板铺满屏幕，猫咪用透明母版按猫窝锚点叠上去，
/// 再用墨线纸片 UI 与纸纹颗粒压住画面，保持低文字密度与沉浸感。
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
    required this.onTapCat,
    required this.onTapBowl,
  });

  final CatState cat;
  final CatActionState actionState;
  final RoomLightingMode lightingMode;
  final String latestNote;
  final bool showStarryWall;
  final bool showSunflowerBed;
  final bool showFeatherToy;
  final VoidCallback onTapCat;
  final VoidCallback onTapBowl;

  @override
  State<CatRoomStage> createState() => _CatRoomStageState();
}

class _CatRoomStageState extends State<CatRoomStage> with TickerProviderStateMixin {
  late final AnimationController _breathCtrl;
  late final AnimationController _petCtrl;
  Offset? _pressAt;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 3600))..repeat(reverse: true);
    _petCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 420));
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    _petCtrl.dispose();
    super.dispose();
  }

  void _handlePetTap() {
    _petCtrl.forward(from: 0);
    widget.onTapCat();
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.lightingMode == RoomLightingMode.night;
    final catAsset = AssetManifest.v2CatAsset(widget.cat.breed, study: false);
    final stageScale = 1.0 + (widget.cat.stage - 1) * 0.035;

    final scene = SizedBox(
      width: 1152,
      height: 2048,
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
          if (widget.showSunflowerBed)
            Positioned(
              left: 96,
              top: 1272,
              width: 632,
              height: 632,
              child: Image.asset(AssetManifest.v2ItemIcons['decor_sunflower_bed']!, fit: BoxFit.contain),
            ),
          if (widget.showStarryWall)
            Positioned(
              left: 838,
              top: 562,
              width: 244,
              height: 244,
              child: Image.asset(AssetManifest.v2ItemIcons['decor_starry_wall']!, fit: BoxFit.contain),
            ),
          if (widget.showFeatherToy)
            Positioned(
              left: 858,
              top: 1452,
              width: 218,
              height: 218,
              child: Transform.rotate(angle: -0.25, child: Image.asset(AssetManifest.v2ItemIcons['toy_feather']!, fit: BoxFit.contain)),
            ),
          // 猫身与地毯的接触阴影（硬边平涂影，压住贴纸感）
          Positioned(
            left: 176,
            top: 1500,
            width: 520,
            height: 132,
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: AppTheme.risoInk.withValues(alpha: 0.13),
                borderRadius: BorderRadius.all(Radius.elliptical(260, 66)),
              ),
            ),
          ),
          // 猫咪本体：猫窝锚点（窝心约在画面 38%, 75.5%）
          Positioned(
            left: 96,
            top: 1020,
            width: 620,
            height: 620,
            child: Transform.scale(
              scale: stageScale,
              alignment: Alignment.bottomCenter,
              child: AnimatedBuilder(
                animation: Listenable.merge([_breathCtrl, _petCtrl]),
                builder: (context, child) {
                  final breath = 1 + 0.012 * math.sin(_breathCtrl.value * math.pi);
                  final t = _petCtrl.value;
                  final active = _petCtrl.isAnimating;
                  final bounce = active ? 1 + 0.055 * math.sin(math.pi * t) * (1 - 0.35 * t) : 1.0;
                  final tilt = active ? 0.022 * math.sin(2 * math.pi * t) : 0.0;
                  return Transform.rotate(
                    angle: tilt,
                    child: Transform.scale(
                      scale: breath * bounce,
                      alignment: Alignment.bottomCenter,
                      child: child,
                    ),
                  );
                },
                child: GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (d) => setState(() => _pressAt = d.localPosition),
                  onTapUp: (_) => _handlePetTap(),
                  onTapCancel: () => setState(() => _pressAt = null),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.asset(catAsset, fit: BoxFit.contain, filterQuality: FilterQuality.high),
                      IgnorePointer(
                        child: AnimatedBuilder(
                          animation: _petCtrl,
                          builder: (context, _) {
                            if (!_petCtrl.isAnimating) return const SizedBox.shrink();
                            return CustomPaint(painter: _PetMarksPainter(_petCtrl.value, _pressAt ?? const Offset(360, 240)));
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          // 食盆热区（画面下方偏左的白色瓷碗）
          Positioned(
            left: 250,
            top: 1700,
            width: 430,
            height: 290,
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
                    style: const TextStyle(fontFamily: 'MeowSans', fontSize: 34, height: 1.25, fontWeight: FontWeight.w700, color: AppTheme.risoInk),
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
  _PetMarksPainter(this.t, this.origin);
  final double t;
  final Offset origin;

  @override
  void paint(Canvas canvas, Size size) {
    final opacity = (1 - t).clamp(0.0, 1.0);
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
  bool shouldRepaint(covariant _PetMarksPainter oldDelegate) => oldDelegate.t != t || oldDelegate.origin != origin;
}
