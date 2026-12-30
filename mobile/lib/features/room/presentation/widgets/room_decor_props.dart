import 'dart:math' as math;

// Defer standalone material_ui migration until plugin ecosystem stabilizes.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Decorations are deliberately independent from the cat mesh and its rewards.
/// The stage decides how the cat reacts; tapping a prop only animates that prop.
enum RoomDecorEffect { feather, stars, window, bed }

class RoomDecorProp extends StatefulWidget {
  const RoomDecorProp({
    super.key,
    required this.effect,
    required this.label,
    required this.onEngage,
    required this.child,
  });

  final RoomDecorEffect effect;
  final String label;
  final VoidCallback onEngage;
  final Widget child;

  @override
  State<RoomDecorProp> createState() => _RoomDecorPropState();
}

class _RoomDecorPropState extends State<RoomDecorProp>
    with SingleTickerProviderStateMixin {
  late final AnimationController _play = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1050),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _play.stop();
      _play.value = 0;
    }
  }

  void _engage() {
    widget.onEngage();
    if (!MediaQuery.disableAnimationsOf(context)) {
      _play.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _play.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: widget.label,
      onTap: _engage,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        excludeFromSemantics: true,
        onTap: _engage,
        child: AnimatedBuilder(
          animation: _play,
          child: widget.child,
          builder: (_, child) {
            final t = _play.value;
            final active = _play.isAnimating;
            if (widget.effect == RoomDecorEffect.feather) {
              final swing =
                  active ? math.sin(t * math.pi * 5) * (1 - t) * 0.24 : 0.0;
              return Transform.rotate(
                angle: -0.25,
                child: Transform.rotate(
                  alignment: Alignment.bottomLeft,
                  angle: swing,
                  child: child,
                ),
              );
            }

            // At rest there is no additional paint for bed/tapestry. Window
            // retains a light treatment so owning it changes the actual room.
            return CustomPaint(
              foregroundPainter: _DecorLightPainter(
                widget.effect,
                active ? t : 0,
              ),
              child: child,
            );
          },
        ),
      ),
    );
  }
}

class _DecorLightPainter extends CustomPainter {
  const _DecorLightPainter(this.effect, this.time);

  final RoomDecorEffect effect;
  final double time;

  static const _honey = Color(0xFFF8DA89);
  static const _cream = Color(0xFFFFF2C9);

  @override
  void paint(Canvas canvas, Size size) {
    final phase = math.sin(time * math.pi).clamp(0.0, 1.0).toDouble();
    Offset point(double x, double y) => Offset(size.width * x, size.height * y);
    if (effect == RoomDecorEffect.window) {
      // An integrated warm light patch rather than a second pasted-on window.
      // Its clipped silhouette follows the scene's existing window opening.
      final glow = Rect.fromLTWH(0, 0, size.width, size.height);
      canvas.save();
      canvas.clipPath(Path()
        ..addRect(Rect.fromLTWH(0, 0, size.width, size.height * 0.445))
        ..addRect(Rect.fromLTWH(
            0, size.height * 0.50, size.width, size.height * 0.50)));
      final glassPaint = Paint()
        ..shader = LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            _honey.withValues(alpha: 0.26 + phase * 0.14),
            _cream.withValues(alpha: 0.12 + phase * 0.08),
            Colors.transparent,
          ],
          stops: const [0, 0.58, 1],
        ).createShader(glow);
      canvas.drawRect(glow, glassPaint);
      for (final x in [0.04, 0.24, 0.48]) {
        final path = Path()
          ..moveTo(size.width * x, 0)
          ..lineTo(size.width * (x + 0.18), 0)
          ..lineTo(size.width * (x + 0.74), size.height)
          ..lineTo(size.width * (x + 0.52), size.height)
          ..close();
        canvas.drawPath(
          path,
          Paint()..color = _cream.withValues(alpha: 0.10 + phase * 0.065),
        );
      }
      canvas.restore();
    }
    if (phase <= 0) return;
    if (effect == RoomDecorEffect.stars) {
      final paint = Paint()..color = _cream.withValues(alpha: 0.88 * phase);
      for (final center in [
        point(0.30, 0.44),
        point(0.26, 0.70),
        point(0.61, 0.69)
      ]) {
        final r = size.width * (0.025 + 0.05 * phase);
        final twinkle = Path()
          ..moveTo(center.dx, center.dy - r)
          ..quadraticBezierTo(
              center.dx + r * 0.18, center.dy, center.dx + r, center.dy)
          ..quadraticBezierTo(
              center.dx, center.dy + r * 0.18, center.dx, center.dy + r)
          ..quadraticBezierTo(
              center.dx - r * 0.18, center.dy, center.dx - r, center.dy)
          ..quadraticBezierTo(
              center.dx, center.dy - r * 0.18, center.dx, center.dy - r)
          ..close();
        canvas.drawPath(twinkle, paint);
      }
    } else if (effect == RoomDecorEffect.bed) {
      // Soft gleam only on the front rim; never deform or cover the cat.
      final paint = Paint()
        ..color = _cream.withValues(alpha: 0.8 * phase)
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..strokeWidth = 4;
      final path = Path()
        ..moveTo(size.width * 0.30, size.height * 0.45)
        ..quadraticBezierTo(size.width * 0.50, size.height * 0.72,
            size.width * 0.70, size.height * 0.45);
      canvas.drawPath(path, paint);
    }
  }

  @override
  bool shouldRepaint(covariant _DecorLightPainter oldDelegate) =>
      oldDelegate.effect != effect || oldDelegate.time != time;
}
