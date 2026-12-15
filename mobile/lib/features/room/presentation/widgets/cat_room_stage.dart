import 'dart:math' as math;
// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../../../core/assets/asset_manifest.dart';
import '../../../../core/models/app_models.dart';
import '../../../../core/theme/app_theme.dart';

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

class _CatRoomStageState extends State<CatRoomStage> with SingleTickerProviderStateMixin {
  late final AnimationController _breathCtrl;

  @override
  void initState() {
    super.initState();
    _breathCtrl = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat(reverse: true);
  }

  @override
  void dispose() {
    _breathCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isNight = widget.lightingMode == RoomLightingMode.night;
    final catAsset = AssetManifest.catSpriteAsset(widget.cat.breed, widget.actionState);
    final starryWallAsset = AssetManifest.decorSlots['decor_starry_wall']?.imageAsset;
    final sunflowerBedAsset = AssetManifest.decorSlots['decor_sunflower_bed']?.imageAsset;
    final featherToyAsset = AssetManifest.decorSlots['toy_feather']?.imageAsset;
    final stageScale = 0.86 + (widget.cat.stage - 1) * 0.06;

    return AspectRatio(
      aspectRatio: 1,
      child: LayoutBuilder(
        builder: (context, constraints) {
          final w = constraints.maxWidth;
          final isHungryBox = widget.actionState == CatActionState.hungryBox;
          final catSize = (isHungryBox ? w * 0.25 : w * 0.29) * stageScale;

          return Stack(
            alignment: Alignment.center,
            children: [
              Positioned.fill(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 350),
                  child: Image.asset(
                    AssetManifest.roomBackgroundAsset(widget.lightingMode),
                    key: ValueKey(widget.lightingMode),
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => CustomPaint(
                      size: Size.infinite,
                      painter: _IsometricGouacheRoomPainter(
                        isNight: isNight,
                        showStarryWall: widget.showStarryWall,
                        isEmptyBowl: widget.cat.satiety <= 20,
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.showStarryWall && starryWallAsset != null)
                Positioned(
                  right: w * 0.22,
                  top: w * 0.27,
                  child: Image.asset(
                    starryWallAsset,
                    width: w * 0.16,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              if (widget.showSunflowerBed && sunflowerBedAsset != null)
                Positioned(
                  left: w * 0.14,
                  bottom: w * 0.17,
                  child: Image.asset(
                    sunflowerBedAsset,
                    width: w * 0.24,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              if (widget.showFeatherToy && featherToyAsset != null)
                Positioned(
                  right: w * 0.20,
                  bottom: w * 0.20,
                  child: Image.asset(
                    featherToyAsset,
                    width: w * 0.17,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              Positioned(
                left: isHungryBox ? w * 0.59 : w * 0.28,
                top: isHungryBox ? w * 0.44 : w * 0.47,
                child: GestureDetector(
                  onTap: widget.onTapCat,
                  child: AnimatedBuilder(
                    animation: _breathCtrl,
                    builder: (context, child) {
                      final scaleY = 1.0 + 0.03 * math.sin(_breathCtrl.value * math.pi);
                      return Transform.scale(scaleY: scaleY, child: child);
                    },
                    child: catAsset != null
                        ? Image.asset(
                            catAsset,
                            width: catSize,
                            height: catSize,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) => _PlaceholderGouacheCat(
                              breed: widget.cat.breed,
                              actionState: widget.actionState,
                              stage: widget.cat.stage,
                            ),
                          )
                        : _PlaceholderGouacheCat(
                            breed: widget.cat.breed,
                            actionState: widget.actionState,
                            stage: widget.cat.stage,
                          ),
                  ),
                ),
              ),
              Positioned(
                bottom: w * 0.09,
                right: w * 0.12,
                child: GestureDetector(
                  onTap: widget.onTapBowl,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: AppTheme.creamPaper.withValues(alpha: 0.92),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: AppTheme.warmPencilLine.withValues(alpha: 0.4)),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(Icons.edit_note_rounded, size: 15, color: AppTheme.cocoaText),
                        const SizedBox(width: 4),
                        ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 135),
                          child: Text(widget.latestNote, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, color: AppTheme.cocoaText)),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              if (isHungryBox)
                Positioned(
                  top: w * 0.34,
                  right: w * 0.14,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    decoration: BoxDecoration(
                      color: AppTheme.creamPaper,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: AppTheme.warmPencilLine.withValues(alpha: 0.5)),
                    ),
                    child: const Text('🐟 饿肚肚了', style: TextStyle(fontSize: 11)),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _PlaceholderGouacheCat extends StatelessWidget {
  const _PlaceholderGouacheCat({required this.breed, required this.actionState, required this.stage});
  final String breed;
  final CatActionState actionState;
  final int stage;

  @override
  Widget build(BuildContext context) {
    final scale = 0.85 + (stage - 1) * 0.08;
    return Transform.scale(
      scale: scale,
      child: CustomPaint(
        size: const Size(98, 86),
        painter: _CatVectorPainter(coatColor: AssetManifest.breedCoatColor(breed), isHiding: actionState == CatActionState.hungryBox, isHappy: actionState == CatActionState.happyPet),
      ),
    );
  }
}

class _CatVectorPainter extends CustomPainter {
  _CatVectorPainter({required this.coatColor, required this.isHiding, required this.isHappy});
  final Color coatColor;
  final bool isHiding;
  final bool isHappy;

  @override
  void paint(Canvas canvas, Size size) {
    final fill = Paint()..color = coatColor;
    final line = Paint()..color = AppTheme.warmPencilLine.withValues(alpha: 0.65)..style = PaintingStyle.stroke..strokeWidth = 2.0..strokeCap = StrokeCap.round;
    if (!isHiding) {
      final body = RRect.fromRectAndRadius(const Rect.fromLTWH(16, 40, 66, 36), const Radius.circular(18));
      canvas.drawRRect(body, fill);
      canvas.drawRRect(body, line);
    }
    final headCenter = Offset(size.width * 0.48, isHiding ? 46 : 36);
    canvas.drawOval(Rect.fromCenter(center: headCenter, width: 48, height: 38), fill);
    canvas.drawOval(Rect.fromCenter(center: headCenter, width: 48, height: 38), line);
    final leftEar = Path()..moveTo(headCenter.dx - 19, headCenter.dy - 10)..quadraticBezierTo(headCenter.dx - 20, headCenter.dy - 26, headCenter.dx - 7, headCenter.dy - 17)..close();
    final rightEar = Path()..moveTo(headCenter.dx + 19, headCenter.dy - 10)..quadraticBezierTo(headCenter.dx + 20, headCenter.dy - 26, headCenter.dx + 7, headCenter.dy - 17)..close();
    canvas.drawPath(leftEar, fill);
    canvas.drawPath(rightEar, fill);
    canvas.drawPath(leftEar, line);
    canvas.drawPath(rightEar, line);
    if (!isHiding) {
      final collar = Paint()..color = AppTheme.dustyPeach..strokeWidth = 3.5..strokeCap = StrokeCap.round;
      canvas.drawLine(Offset(headCenter.dx - 13, headCenter.dy + 16), Offset(headCenter.dx + 13, headCenter.dy + 16), collar);
    }
    final eyePaint = Paint()..color = AppTheme.cocoaText..style = isHappy ? PaintingStyle.stroke : PaintingStyle.fill..strokeWidth = 2.0..strokeCap = StrokeCap.round;
    if (isHappy) {
      canvas.drawArc(Rect.fromCenter(center: Offset(headCenter.dx - 10, headCenter.dy - 1), width: 8, height: 6), math.pi, math.pi, false, eyePaint);
      canvas.drawArc(Rect.fromCenter(center: Offset(headCenter.dx + 10, headCenter.dy - 1), width: 8, height: 6), math.pi, math.pi, false, eyePaint);
    } else {
      canvas.drawCircle(Offset(headCenter.dx - 10, headCenter.dy - 1), 2.8, eyePaint);
      canvas.drawCircle(Offset(headCenter.dx + 10, headCenter.dy - 1), 2.8, eyePaint);
    }
    final blush = Paint()..color = AppTheme.dustyPeach.withValues(alpha: 0.55);
    canvas.drawOval(Rect.fromCenter(center: Offset(headCenter.dx - 15, headCenter.dy + 5), width: 7, height: 4), blush);
    canvas.drawOval(Rect.fromCenter(center: Offset(headCenter.dx + 15, headCenter.dy + 5), width: 7, height: 4), blush);
  }

  @override
  bool shouldRepaint(covariant _CatVectorPainter oldDelegate) => oldDelegate.coatColor != coatColor || oldDelegate.isHiding != isHiding || oldDelegate.isHappy != isHappy;
}

class _IsometricGouacheRoomPainter extends CustomPainter {
  _IsometricGouacheRoomPainter({required this.isNight, required this.showStarryWall, required this.isEmptyBowl});
  final bool isNight;
  final bool showStarryWall;
  final bool isEmptyBowl;

  @override
  void paint(Canvas canvas, Size size) {
    final cx = size.width / 2;
    final cy = size.height * 0.56;
    final dx = size.width * 0.37;
    final dy = size.height * 0.19;
    final top = Offset(cx, cy - dy);
    final left = Offset(cx - dx, cy);
    final bottom = Offset(cx, cy + dy);
    final right = Offset(cx + dx, cy);
    final wallH = size.height * 0.33;

    final shadowPath = Path()..moveTo(bottom.dx, bottom.dy + 12)..lineTo(right.dx + 14, right.dy + 22)..lineTo(right.dx - 24, right.dy + 40)..lineTo(bottom.dx - 16, bottom.dy + 26)..close();
    canvas.drawPath(shadowPath, Paint()..color = AppTheme.lavenderShadow.withValues(alpha: 0.72));

    final wallColor = isNight ? const Color(0xFFE3DFEA) : AppTheme.linenWall;
    final leftWall = Path()..moveTo(left.dx, left.dy)..lineTo(top.dx, top.dy)..lineTo(top.dx, top.dy - wallH)..lineTo(left.dx, left.dy - wallH)..close();
    final rightWall = Path()..moveTo(top.dx, top.dy)..lineTo(right.dx, right.dy)..lineTo(right.dx, right.dy - wallH)..lineTo(top.dx, top.dy - wallH)..close();
    canvas.drawPath(leftWall, Paint()..color = wallColor);
    canvas.drawPath(rightWall, Paint()..color = wallColor.withValues(alpha: 0.95));

    final winCenter = Offset(cx - dx * 0.52, cy - dy * 0.5 - wallH * 0.48);
    final winRect = RRect.fromRectAndRadius(Rect.fromCenter(center: winCenter, width: 52, height: 64), const Radius.circular(12));
    canvas.drawRRect(winRect, Paint()..color = isNight ? AppTheme.nightSkyBlue : const Color(0xFFFFF3DC));
    canvas.drawRRect(winRect, Paint()..color = AppTheme.toastedOak..style = PaintingStyle.stroke..strokeWidth = 3);

    if (showStarryWall || isNight) {
      final starPaint = Paint()..color = AppTheme.honeyGold.withValues(alpha: 0.7);
      for (final offset in [Offset(cx + 44, cy - wallH * 0.72), Offset(cx + 82, cy - wallH * 0.55), Offset(cx + 66, cy - wallH * 0.35)]) {
        canvas.drawCircle(offset, 2.4, starPaint);
      }
    }

    final floorPath = Path()..moveTo(top.dx, top.dy)..lineTo(right.dx, right.dy)..lineTo(bottom.dx, bottom.dy)..lineTo(left.dx, left.dy)..close();
    canvas.drawPath(floorPath, Paint()..color = AppTheme.lightOak);
    final edgePaint = Paint()..color = AppTheme.warmPencilLine.withValues(alpha: 0.45)..style = PaintingStyle.stroke..strokeWidth = 1.6;
    canvas.drawPath(floorPath, edgePaint);

    final cushionRect = Rect.fromCenter(center: Offset(cx - 12, cy + 12), width: 96, height: 50);
    canvas.drawOval(cushionRect, Paint()..color = AppTheme.dustyPeach.withValues(alpha: 0.85));
    canvas.drawOval(cushionRect.deflate(14), Paint()..color = AppTheme.creamPaper.withValues(alpha: 0.55));

    final boxRect = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx + dx * 0.52, cy + 6), width: 46, height: 34), const Radius.circular(8));
    canvas.drawRRect(boxRect, Paint()..color = const Color(0xFFD8B894));
    canvas.drawRRect(boxRect, edgePaint);

    final tableTop = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(cx + 22, cy - 34), width: 44, height: 22), const Radius.circular(6));
    canvas.drawRRect(tableTop, Paint()..color = AppTheme.toastedOak);

    if (isNight) {
      canvas.drawCircle(Offset(cx + 32, cy - 52), 28, Paint()..color = AppTheme.honeyGold.withValues(alpha: 0.24));
      canvas.drawCircle(Offset(cx + 32, cy - 52), 10, Paint()..color = AppTheme.honeyGold);
    } else {
      final beam = Path()..moveTo(winCenter.dx - 16, winCenter.dy + 20)..lineTo(winCenter.dx + 22, winCenter.dy + 20)..lineTo(cx + 12, cy + 36)..lineTo(cx - 46, cy + 28)..close();
      canvas.drawPath(beam, Paint()..color = Colors.white.withValues(alpha: 0.18));
    }

    final bowlRect = Rect.fromCenter(center: Offset(cx + 28, cy + 48), width: 34, height: 18);
    canvas.drawOval(bowlRect, Paint()..color = AppTheme.creamPaper);
    canvas.drawOval(bowlRect, edgePaint);
    if (!isEmptyBowl) {
      canvas.drawOval(bowlRect.deflate(6), Paint()..color = const Color(0xFFA77A57));
    }
  }

  @override
  bool shouldRepaint(covariant _IsometricGouacheRoomPainter oldDelegate) => oldDelegate.isNight != isNight || oldDelegate.showStarryWall != showStarryWall || oldDelegate.isEmptyBowl != isEmptyBowl;
}
