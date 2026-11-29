import 'package:flutter/material.dart';

import '../rules/rust_rules.dart';

/// Hand-drawn style illustrations for the farmer build: crop stages (so the
/// farmer picks by sight, not by name) and the five-step rust scale.

/// A wheat plant at [stage], drawn in a 100 x 86 box.
class StageIllustration extends StatelessWidget {
  final CropStage stage;
  final double width;
  const StageIllustration(this.stage, {super.key, this.width = 84});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: width,
        height: width * 0.86,
        child: CustomPaint(painter: _StagePainter(stage)),
      );
}

class _StagePainter extends CustomPainter {
  final CropStage stage;
  _StagePainter(this.stage);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 100, size.height / 86);
    final ground = Paint()
      ..color = const Color(0xFF8A6A45)
      ..strokeWidth = 3;
    canvas.drawLine(const Offset(5, 82), const Offset(95, 82), ground);

    Paint line(Color c) => Paint()
      ..color = c
      ..strokeWidth = 3.4
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round;
    Paint fill(Color c) => Paint()..color = c;

    void leaf(Canvas cv, Offset base, double dx, Paint p) {
      cv.drawPath(
        Path()
          ..moveTo(base.dx, base.dy)
          ..quadraticBezierTo(base.dx + dx * 0.5, base.dy - 6, base.dx + dx, base.dy),
        p,
      );
    }

    void ear(Offset c, double rx, double ry, Color color, {double angle = 0}) {
      canvas.save();
      canvas.translate(c.dx, c.dy);
      canvas.rotate(angle);
      canvas.drawOval(Rect.fromCenter(center: Offset.zero, width: rx * 2, height: ry * 2), fill(color));
      canvas.restore();
    }

    switch (stage) {
      case CropStage.unknown:
        break;
      case CropStage.tillering:
        final p = line(const Color(0xFF4E8A33));
        for (final end in const [Offset(26, 54), Offset(72, 52), Offset(44, 44), Offset(60, 46), Offset(20, 66)]) {
          canvas.drawPath(
            Path()
              ..moveTo(50, 82)
              ..quadraticBezierTo((50 + end.dx) / 2, end.dy + 12, end.dx, end.dy),
            p,
          );
        }
      case CropStage.jointing:
        const c = Color(0xFF2E6B36);
        final p = line(c);
        canvas.drawLine(const Offset(40, 82), const Offset(40, 30), p);
        canvas.drawLine(const Offset(60, 82), const Offset(60, 34), p);
        leaf(canvas, const Offset(40, 60), -20, p);
        leaf(canvas, const Offset(40, 44), 18, p);
        leaf(canvas, const Offset(60, 62), 20, p);
        leaf(canvas, const Offset(60, 48), -18, p);
        for (final n in const [Offset(40, 60), Offset(40, 44), Offset(60, 62), Offset(60, 48)]) {
          canvas.drawCircle(n, 2.8, fill(c));
        }
      case CropStage.flagLeaf:
        final p = line(const Color(0xFF3F7D2A));
        canvas.drawLine(const Offset(42, 82), const Offset(42, 18), p);
        canvas.drawLine(const Offset(58, 82), const Offset(58, 22), p);
        canvas.drawPath(Path()..moveTo(42, 26)..quadraticBezierTo(58, 14, 76, 20), p);
        canvas.drawPath(Path()..moveTo(58, 30)..quadraticBezierTo(42, 18, 24, 24), p);
        leaf(canvas, const Offset(42, 56), -20, p);
        leaf(canvas, const Offset(58, 58), 20, p);
      case CropStage.heading:
        final p = line(const Color(0xFF3F7D2A));
        canvas.drawLine(const Offset(40, 82), const Offset(40, 26), p);
        canvas.drawLine(const Offset(60, 82), const Offset(60, 30), p);
        leaf(canvas, const Offset(40, 50), -20, p);
        leaf(canvas, const Offset(60, 54), 20, p);
        ear(const Offset(40, 16), 5, 12, const Color(0xFF7FAF45));
        ear(const Offset(60, 20), 5, 12, const Color(0xFF7FAF45));
      case CropStage.grainFill:
        final p = line(const Color(0xFF7A8F2E));
        canvas.drawLine(const Offset(40, 82), const Offset(40, 28), p);
        canvas.drawLine(const Offset(60, 82), const Offset(60, 32), p);
        ear(const Offset(40, 17), 7, 13, const Color(0xFFB9B44A));
        ear(const Offset(60, 21), 7, 13, const Color(0xFFB9B44A));
      case CropStage.ripening:
        final p = line(const Color(0xFFC9A24A));
        canvas.drawPath(Path()..moveTo(40, 82)..lineTo(40, 34)..quadraticBezierTo(40, 22, 50, 20), p);
        canvas.drawPath(Path()..moveTo(62, 82)..lineTo(62, 38)..quadraticBezierTo(62, 26, 72, 24), p);
        ear(const Offset(54, 24), 6, 12, const Color(0xFFDDB45A), angle: 0.87);
        ear(const Offset(76, 28), 6, 12, const Color(0xFFDDB45A), angle: 0.87);
    }
  }

  @override
  bool shouldRepaint(_StagePainter old) => old.stage != stage;
}

/// One step of the rust scale: a leaf with 0..4 levels of rust stripes.
class RustLeaf extends StatelessWidget {
  final int level;
  final double size;
  const RustLeaf(this.level, {super.key, this.size = 40});

  @override
  Widget build(BuildContext context) =>
      SizedBox.square(dimension: size, child: CustomPaint(painter: _RustLeafPainter(level)));
}

class _RustLeafPainter extends CustomPainter {
  final int level;
  _RustLeafPainter(this.level);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 40);
    const leafColors = [Color(0xFF7FB04A), Color(0xFF7FB04A), Color(0xFF7FB04A), Color(0xFF9CA851), Color(0xFFC99A3A)];
    final leaf = Path()
      ..moveTo(4, 36)
      ..cubicTo(10, 20, 22, 10, 36, 4)
      ..cubicTo(34, 18, 24, 30, 4, 36)
      ..close();
    canvas.drawPath(leaf, Paint()..color = leafColors[level.clamp(0, 4)]);
    final stripe = Paint()
      ..color = level >= 4 ? const Color(0xFFC4520F) : const Color(0xFFE07B1A)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    const spots = [
      <double>[],
      [20],
      [12, 20, 27],
      [9, 14, 19, 24, 29],
      [7, 11, 15, 19, 23, 27, 31],
    ];
    for (final num x in spots[level.clamp(0, 4)]) {
      final y = 40 - x;
      canvas.drawLine(Offset(x.toDouble(), y.toDouble()), Offset(x + 3.0, y - 2.0), stripe);
    }
  }

  @override
  bool shouldRepaint(_RustLeafPainter old) => old.level != level;
}

/// Which of the five scale steps a rust percentage falls in.
int rustScaleStep(double percent) {
  if (percent <= 0) return 0;
  if (percent < 10) return 1;
  if (percent < 40) return 2;
  if (percent < 60) return 3;
  return 4;
}
