import 'dart:math' as math;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../assets/asset_manifest.dart';
import '../theme/app_theme.dart';

/// 莫比乌斯清线 × Risograph 海报质感的通用小组件：
/// 硬边墨线描边、硬投影、纸纹颗粒、手绘感图标。
enum RisoGlyphKind { hourglass, bowl, sun, moon, coin, paw, link, fish, play, stop, info, sound, back, refresh, copy, home, timer, shop, heart }

class RisoGlyph extends StatelessWidget {
  const RisoGlyph(this.kind, {super.key, this.size = 22, this.color = AppTheme.risoInk});

  final RisoGlyphKind kind;
  final double size;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: _RisoGlyphPainter(kind, color)),
    );
  }
}

class _RisoGlyphPainter extends CustomPainter {
  _RisoGlyphPainter(this.kind, this.color);
  final RisoGlyphKind kind;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final stroke = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = size.width * 0.085
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final fill = Paint()
      ..color = color
      ..style = PaintingStyle.fill;
    final w = size.width;
    final h = size.height;

    switch (kind) {
      case RisoGlyphKind.hourglass:
        final p = Path()
          ..moveTo(w * 0.24, h * 0.16)
          ..lineTo(w * 0.76, h * 0.16)
          ..moveTo(w * 0.24, h * 0.84)
          ..lineTo(w * 0.76, h * 0.84)
          ..moveTo(w * 0.28, h * 0.16)
          ..lineTo(w * 0.28, h * 0.3)
          ..quadraticBezierTo(w * 0.28, h * 0.44, w * 0.5, h * 0.5)
          ..quadraticBezierTo(w * 0.72, h * 0.56, w * 0.72, h * 0.7)
          ..lineTo(w * 0.72, h * 0.84)
          ..moveTo(w * 0.72, h * 0.16)
          ..lineTo(w * 0.72, h * 0.3)
          ..quadraticBezierTo(w * 0.72, h * 0.44, w * 0.5, h * 0.5)
          ..quadraticBezierTo(w * 0.28, h * 0.56, w * 0.28, h * 0.7)
          ..lineTo(w * 0.28, h * 0.84);
        canvas.drawPath(p, stroke);
        final sand = Path()
          ..moveTo(w * 0.36, h * 0.2)
          ..lineTo(w * 0.64, h * 0.2)
          ..lineTo(w * 0.5, h * 0.38)
          ..close();
        canvas.drawPath(sand, fill);
      case RisoGlyphKind.bowl:
        final bowl = Path()
          ..moveTo(w * 0.14, h * 0.48)
          ..quadraticBezierTo(w * 0.18, h * 0.84, w * 0.5, h * 0.84)
          ..quadraticBezierTo(w * 0.82, h * 0.84, w * 0.86, h * 0.48)
          ..close();
        canvas.drawPath(bowl, stroke);
        canvas.drawLine(Offset(w * 0.12, h * 0.48), Offset(w * 0.88, h * 0.48), stroke);
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.38, h * 0.32), width: w * 0.12, height: h * 0.1), fill);
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.58, h * 0.28), width: w * 0.12, height: h * 0.1), fill);
        canvas.drawOval(Rect.fromCenter(center: Offset(w * 0.7, h * 0.38), width: w * 0.1, height: h * 0.09), fill);
      case RisoGlyphKind.sun:
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.2, stroke);
        for (var i = 0; i < 8; i++) {
          final a = i * math.pi / 4;
          final p1 = Offset(w * 0.5 + math.cos(a) * w * 0.31, h * 0.5 + math.sin(a) * h * 0.31);
          final p2 = Offset(w * 0.5 + math.cos(a) * w * 0.42, h * 0.5 + math.sin(a) * h * 0.42);
          canvas.drawLine(p1, p2, stroke);
        }
      case RisoGlyphKind.moon:
        final outer = Path()..addOval(Rect.fromCircle(center: Offset(w * 0.48, h * 0.5), radius: w * 0.32));
        final cut = Path()..addOval(Rect.fromCircle(center: Offset(w * 0.64, h * 0.4), radius: w * 0.27));
        canvas.drawPath(Path.combine(PathOperation.difference, outer, cut), fill);
        canvas.drawCircle(Offset(w * 0.76, h * 0.26), w * 0.045, fill);
      case RisoGlyphKind.coin:
        final c = Offset(w * 0.5, h * 0.52);
        final r = w * 0.34;
        canvas.drawCircle(c, r, Paint()..color = const Color(0xFFE6C174));
        canvas.drawCircle(c, r, stroke);
        final ear = Path()
          ..moveTo(c.dx - r * 0.62, c.dy - r * 0.72)
          ..lineTo(c.dx - r * 0.5, c.dy - r * 1.1)
          ..lineTo(c.dx - r * 0.18, c.dy - r * 0.86)
          ..moveTo(c.dx + r * 0.62, c.dy - r * 0.72)
          ..lineTo(c.dx + r * 0.5, c.dy - r * 1.1)
          ..lineTo(c.dx + r * 0.18, c.dy - r * 0.86);
        canvas.save();
        canvas.clipRect(Rect.fromLTWH(0, 0, w, h));
        canvas.drawPath(ear, stroke..strokeWidth = w * 0.07);
        canvas.restore();
        stroke.strokeWidth = w * 0.085;
        canvas.drawLine(Offset(c.dx - w * 0.11, c.dy - h * 0.11), Offset(c.dx + w * 0.11, c.dy + h * 0.11), stroke);
        canvas.drawLine(Offset(c.dx + w * 0.11, c.dy - h * 0.11), Offset(c.dx - w * 0.11, c.dy + h * 0.11), stroke);
      case RisoGlyphKind.paw:
        final pad = Path()
          ..moveTo(w * 0.5, h * 0.5)
          ..quadraticBezierTo(w * 0.76, h * 0.56, w * 0.7, h * 0.76)
          ..quadraticBezierTo(w * 0.6, h * 0.9, w * 0.5, h * 0.78)
          ..quadraticBezierTo(w * 0.4, h * 0.9, w * 0.3, h * 0.76)
          ..quadraticBezierTo(w * 0.24, h * 0.56, w * 0.5, h * 0.5)
          ..close();
        canvas.drawPath(pad, fill);
        for (final c in [
          Offset(w * 0.22, h * 0.44),
          Offset(w * 0.4, h * 0.24),
          Offset(w * 0.62, h * 0.24),
          Offset(w * 0.8, h * 0.44),
        ]) {
          canvas.drawOval(Rect.fromCenter(center: c, width: w * 0.16, height: h * 0.19), fill);
        }
      case RisoGlyphKind.play:
        final triangle = Path()
          ..moveTo(w * 0.32, h * 0.2)
          ..lineTo(w * 0.78, h * 0.5)
          ..lineTo(w * 0.32, h * 0.8)
          ..close();
        canvas.drawPath(triangle, fill);
      case RisoGlyphKind.stop:
        final box = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.5, h * 0.5), width: w * 0.46, height: h * 0.46), Radius.circular(w * 0.06));
        canvas.drawRRect(box, fill);
      case RisoGlyphKind.info:
        canvas.drawCircle(Offset(w * 0.5, h * 0.5), w * 0.38, stroke);
        canvas.drawCircle(Offset(w * 0.5, h * 0.3), w * 0.055, fill);
        canvas.drawLine(Offset(w * 0.5, h * 0.44), Offset(w * 0.5, h * 0.72), stroke);
      case RisoGlyphKind.sound:
        final speaker = Path()
          ..moveTo(w * 0.14, h * 0.38)
          ..lineTo(w * 0.32, h * 0.38)
          ..lineTo(w * 0.52, h * 0.22)
          ..lineTo(w * 0.52, h * 0.78)
          ..lineTo(w * 0.32, h * 0.62)
          ..lineTo(w * 0.14, h * 0.62)
          ..close();
        canvas.drawPath(speaker, stroke);
        canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.52, h * 0.5), radius: w * 0.16), -0.9, 1.8, false, stroke);
        canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.52, h * 0.5), radius: w * 0.3), -0.9, 1.8, false, stroke);
      case RisoGlyphKind.back:
        final p = Path()
          ..moveTo(w * 0.72, h * 0.22)
          ..lineTo(w * 0.32, h * 0.5)
          ..lineTo(w * 0.72, h * 0.78);
        canvas.drawPath(p, stroke);
      case RisoGlyphKind.refresh:
        canvas.drawArc(Rect.fromCircle(center: Offset(w * 0.5, h * 0.5), radius: w * 0.3), -math.pi * 0.35, math.pi * 1.55, false, stroke);
        final arrow = Path()
          ..moveTo(w * 0.68, h * 0.14)
          ..lineTo(w * 0.76, h * 0.34)
          ..lineTo(w * 0.55, h * 0.31);
        canvas.drawPath(arrow, stroke..strokeWidth = w * 0.075);
        stroke.strokeWidth = w * 0.085;
      case RisoGlyphKind.copy:
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.32, h * 0.2, w * 0.46, h * 0.5), Radius.circular(w * 0.08)), stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.16, h * 0.36, w * 0.46, h * 0.5), Radius.circular(w * 0.08)), stroke);
      case RisoGlyphKind.home:
        final roof = Path()
          ..moveTo(w * 0.12, h * 0.48)
          ..lineTo(w * 0.5, h * 0.16)
          ..lineTo(w * 0.88, h * 0.48);
        canvas.drawPath(roof, stroke);
        final house = Path()
          ..moveTo(w * 0.24, h * 0.46)
          ..lineTo(w * 0.24, h * 0.84)
          ..lineTo(w * 0.76, h * 0.84)
          ..lineTo(w * 0.76, h * 0.46);
        canvas.drawPath(house, stroke);
        canvas.drawLine(Offset(w * 0.44, h * 0.84), Offset(w * 0.44, h * 0.62), stroke);
        canvas.drawLine(Offset(w * 0.56, h * 0.84), Offset(w * 0.56, h * 0.62), stroke);
        canvas.drawLine(Offset(w * 0.44, h * 0.62), Offset(w * 0.56, h * 0.62), stroke);
      case RisoGlyphKind.timer:
        canvas.drawCircle(Offset(w * 0.5, h * 0.56), w * 0.3, stroke);
        canvas.drawLine(Offset(w * 0.5, h * 0.56), Offset(w * 0.5, h * 0.36), stroke);
        canvas.drawLine(Offset(w * 0.5, h * 0.56), Offset(w * 0.64, h * 0.64), stroke);
        canvas.drawLine(Offset(w * 0.38, h * 0.14), Offset(w * 0.62, h * 0.14), stroke);
        canvas.drawLine(Offset(w * 0.5, h * 0.14), Offset(w * 0.5, h * 0.24), stroke);
      case RisoGlyphKind.shop:
        final awning = Path()
          ..moveTo(w * 0.14, h * 0.38)
          ..lineTo(w * 0.22, h * 0.18)
          ..lineTo(w * 0.78, h * 0.18)
          ..lineTo(w * 0.86, h * 0.38)
          ..close();
        canvas.drawPath(awning, stroke);
        canvas.drawLine(Offset(w * 0.14, h * 0.38), Offset(w * 0.86, h * 0.38), stroke);
        canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(w * 0.22, h * 0.38, w * 0.56, h * 0.44), Radius.circular(w * 0.04)), stroke);
        canvas.drawRect(Rect.fromLTWH(w * 0.42, h * 0.6, w * 0.16, h * 0.22), stroke);
      case RisoGlyphKind.heart:
        final heart = Path()
          ..moveTo(w * 0.5, h * 0.82)
          ..cubicTo(w * 0.12, h * 0.58, w * 0.16, h * 0.24, w * 0.38, h * 0.24)
          ..cubicTo(w * 0.46, h * 0.24, w * 0.5, h * 0.32, w * 0.5, h * 0.38)
          ..cubicTo(w * 0.5, h * 0.32, w * 0.54, h * 0.24, w * 0.62, h * 0.24)
          ..cubicTo(w * 0.84, h * 0.24, w * 0.88, h * 0.58, w * 0.5, h * 0.82)
          ..close();
        canvas.drawPath(heart, fill);
      case RisoGlyphKind.link:
        final rectA = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.38, h * 0.5), width: w * 0.44, height: h * 0.26), Radius.circular(w * 0.13));
        final rectB = RRect.fromRectAndRadius(Rect.fromCenter(center: Offset(w * 0.62, h * 0.5), width: w * 0.44, height: h * 0.26), Radius.circular(w * 0.13));
        canvas.drawRRect(rectA, stroke);
        canvas.drawRRect(rectB, stroke);
      case RisoGlyphKind.fish:
        final body = Path()
          ..moveTo(w * 0.12, h * 0.5)
          ..quadraticBezierTo(w * 0.38, h * 0.22, w * 0.68, h * 0.5)
          ..quadraticBezierTo(w * 0.38, h * 0.78, w * 0.12, h * 0.5)
          ..close();
        canvas.drawPath(body, stroke);
        final tail = Path()
          ..moveTo(w * 0.68, h * 0.5)
          ..lineTo(w * 0.88, h * 0.3)
          ..lineTo(w * 0.88, h * 0.7)
          ..close();
        canvas.drawPath(tail, stroke);
        canvas.drawCircle(Offset(w * 0.3, h * 0.44), w * 0.035, fill);
    }
  }

  @override
  bool shouldRepaint(covariant _RisoGlyphPainter oldDelegate) =>
      oldDelegate.kind != kind || oldDelegate.color != color;
}

/// 全屏叠加的孔版印刷纸纹颗粒（平铺小瓦片，忽略点击）。
class PaperGrain extends StatelessWidget {
  const PaperGrain({super.key, this.opacity = 0.55});

  final double opacity;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Opacity(
        opacity: opacity,
        child: DecoratedBox(
          decoration: BoxDecoration(
            image: DecorationImage(
              image: const AssetImage(AssetManifest.v2GrainTile),
              repeat: ImageRepeat.repeat,
              filterQuality: FilterQuality.none,
            ),
          ),
          child: const SizedBox.expand(),
        ),
      ),
    );
  }
}

/// 硬边墨线卡片：纸色底、墨线描边、硬投影（无模糊）。
class InkPanel extends StatelessWidget {
  const InkPanel({
    super.key,
    required this.child,
    this.color = AppTheme.risoPaper,
    this.padding = const EdgeInsets.all(14),
    this.radius = 18,
    this.shadowOffset = const Offset(3, 4),
    this.borderColor = AppTheme.risoInk,
  });

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;
  final double radius;
  final Offset shadowOffset;
  final Color borderColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        boxShadow: [BoxShadow(color: borderColor.withValues(alpha: 0.9), offset: shadowOffset, blurRadius: 0)],
      ),
      child: Material(
        color: color,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radius),
          side: BorderSide(color: borderColor, width: 1.6),
        ),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

/// 手绘描边主按钮：主色赤陶 / 次色纸白，按下有轻压感与位移。
class PaperButton extends StatefulWidget {
  const PaperButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.primary = true,
    this.expand = false,
    this.height = 52,
    this.fontSize = 16,
    this.padding = const EdgeInsets.symmetric(horizontal: 18),
  });

  final String label;
  final VoidCallback? onPressed;
  final Widget? icon;
  final bool primary;
  final bool expand;
  final double? height;
  final double fontSize;
  final EdgeInsetsGeometry padding;

  @override
  State<PaperButton> createState() => _PaperButtonState();
}

class _PaperButtonState extends State<PaperButton> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onPressed != null;
    final bg = widget.primary ? AppTheme.risoTerracotta : AppTheme.risoPaper;
    final fg = widget.primary ? AppTheme.risoPaper : AppTheme.risoInk;
    final shadow = Offset(_pressed ? 1.5 : 3.5, _pressed ? 1.5 : 4.5);
    final offset = Offset(_pressed ? 2 : 0, _pressed ? 2 : 0);

    final content = SizedBox(
      height: widget.height,
      child: Padding(
        padding: widget.padding,
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          mainAxisSize: widget.expand ? MainAxisSize.max : MainAxisSize.min,
          children: [
            if (widget.icon != null) ...[widget.icon!, const SizedBox(width: 8)],
            Flexible(
              child: Text(
                widget.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontFamily: 'MeowSans', fontSize: widget.fontSize, fontWeight: FontWeight.w700, color: fg),
              ),
            ),
          ],
        ),
      ),
    );

    return Opacity(
      opacity: enabled ? 1 : 0.45,
      child: Transform.translate(
        offset: offset,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: enabled ? (_) => setState(() => _pressed = true) : null,
          onTapUp: enabled ? (_) => setState(() => _pressed = false) : null,
          onTapCancel: enabled ? () => setState(() => _pressed = false) : null,
          onTap: widget.onPressed,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 90),
            width: widget.expand ? double.infinity : null,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: AppTheme.risoInk, width: 1.8),
              boxShadow: [BoxShadow(color: AppTheme.risoInk, offset: shadow, blurRadius: 0)],
            ),
            child: content,
          ),
        ),
      ),
    );
  }
}

/// 圆形纸片图标按钮（顶栏昼夜切换等）。
class PaperIconButton extends StatelessWidget {
  const PaperIconButton({super.key, required this.child, required this.onPressed, this.tooltip, this.size = 42});

  final Widget child;
  final VoidCallback? onPressed;
  final String? tooltip;
  final double size;

  @override
  Widget build(BuildContext context) {
    final button = Opacity(
      opacity: onPressed == null ? 0.45 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onPressed,
        child: Container(
          width: size,
          height: size,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: AppTheme.risoPaper,
            shape: BoxShape.circle,
            border: Border.all(color: AppTheme.risoInk, width: 1.6),
            boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(2, 3), blurRadius: 0)],
          ),
          child: child,
        ),
      ),
    );
    return tooltip == null ? button : Tooltip(message: tooltip!, child: button);
  }
}

/// 可选中的纸片小胶囊（分类筛选、时长/白噪音、品种选择等）。
class RisoChip extends StatelessWidget {
  const RisoChip({super.key, required this.label, required this.selected, required this.onTap, this.icon});

  final String label;
  final bool selected;
  final VoidCallback? onTap;
  final RisoGlyphKind? icon;

  @override
  Widget build(BuildContext context) {
    final fg = selected ? AppTheme.risoPaper : AppTheme.risoInk;
    return Opacity(
      opacity: onTap == null ? 0.45 : 1,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: BoxDecoration(
            color: selected ? AppTheme.risoTerracotta : AppTheme.risoPaper,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppTheme.risoInk, width: 1.5),
            boxShadow: const [BoxShadow(color: AppTheme.risoInk, offset: Offset(1.5, 2), blurRadius: 0)],
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[RisoGlyph(icon!, size: 13, color: fg), const SizedBox(width: 4)],
              Text(
                label,
                style: TextStyle(fontFamily: 'MeowSans', fontSize: 12, fontWeight: FontWeight.w700, color: fg),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// 小巧的墨线标签胶囊。
class InkTag extends StatelessWidget {
  const InkTag({super.key, required this.child, this.color = AppTheme.risoPaper, this.padding = const EdgeInsets.symmetric(horizontal: 10, vertical: 5)});

  final Widget child;
  final Color color;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: AppTheme.risoInk, width: 1.4),
      ),
      child: child,
    );
  }
}
