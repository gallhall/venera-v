import 'package:flutter/material.dart';
import 'package:phosphoricons_flutter/phosphoricons_flutter.dart';

/// Two staggered rows of moving comments. A neutral icon represents the
/// settings category, where there is no playback state to display.
class DanmakuIcon extends StatelessWidget {
  const DanmakuIcon({
    super.key,
    this.enabled = true,
    this.settings = false,
    this.size = 24,
    this.color,
  });

  final bool? enabled;
  final bool settings;
  final double size;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final ink =
        color ??
        IconTheme.of(context).color ??
        Theme.of(context).colorScheme.onSurface;
    final box = CustomPaint(
      size: Size.square(settings ? size * .8 : size),
      painter: _DanmakuPainter(ink, settings ? null : enabled),
    );
    if (!settings) return box;
    return SizedBox.square(
      dimension: size,
      child: Stack(
        children: [
          box,
          Positioned(
            right: 0,
            bottom: 0,
            child: Icon(PhosphorIconsBold.gearSix, size: size * .5, color: ink),
          ),
        ],
      ),
    );
  }
}

class _DanmakuPainter extends CustomPainter {
  const _DanmakuPainter(this.color, this.enabled);

  final Color color;
  final bool? enabled;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 256, size.height / 256);
    final paint = Paint()
      ..color = color
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 16;
    if (enabled == true) {
      // Cut through the fill so the video shows through the comment lines.
      final shape = Path()
        ..fillType = PathFillType.evenOdd
        ..addRRect(const RRect.fromLTRBXY(16, 40, 240, 216, 32, 32))
        ..addRect(const Rect.fromLTWH(48, 88, 88, 22))
        ..addRect(const Rect.fromLTWH(160, 88, 48, 22))
        ..addRect(const Rect.fromLTWH(48, 146, 40, 22))
        ..addRect(const Rect.fromLTWH(112, 146, 96, 22));
      canvas.drawPath(shape, paint);
    } else {
      paint.style = PaintingStyle.stroke;
      canvas.drawRRect(
        const RRect.fromLTRBXY(24, 48, 232, 208, 26, 26),
        paint,
      );
      canvas.drawLine(const Offset(56, 100), const Offset(128, 100), paint);
      canvas.drawLine(const Offset(168, 100), const Offset(200, 100), paint);
      canvas.drawLine(const Offset(56, 156), const Offset(80, 156), paint);
      canvas.drawLine(const Offset(120, 156), const Offset(200, 156), paint);
      if (enabled == false) {
        canvas.drawLine(
          const Offset(32, 32),
          const Offset(224, 224),
          paint..strokeWidth = 22,
        );
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_DanmakuPainter oldDelegate) =>
      color != oldDelegate.color || enabled != oldDelegate.enabled;
}
