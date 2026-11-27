import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/elexis_brand.dart';

/// Ilustración lápiz + planta (misma familia visual que el splash).
class ElexisBrandIllustration extends StatelessWidget {
  final double size;

  const ElexisBrandIllustration({super.key, this.size = 120});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(painter: ElexisPencilPlantPainter()),
    );
  }
}

class ElexisPencilPlantPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final double scale = size.width / 120;
    canvas.save();
    canvas.scale(scale);

    void drawRotated(void Function(Canvas canvas) draw) {
      canvas.save();
      canvas.translate(60, 70);
      canvas.rotate(-20 * math.pi / 180);
      canvas.translate(-60, -70);
      draw(canvas);
      canvas.restore();
    }

    drawRotated((c) {
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(30, 40, 36, 60),
          const Radius.circular(6),
        ),
        Paint()..color = ElexisBrand.orangeLight,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(30, 40, 36, 14),
          const Radius.circular(4),
        ),
        Paint()..color = ElexisBrand.orange,
      );
      c.drawRRect(
        RRect.fromRectAndRadius(
          const Rect.fromLTWH(30, 38, 36, 7),
          const Radius.circular(3),
        ),
        Paint()..color = const Color(0xFFD45B5B),
      );
      c.save();
      c.translate(-4, 0);
      c.drawPath(
        Path()
          ..moveTo(48, 102)
          ..lineTo(56, 102)
          ..lineTo(52, 115)
          ..close(),
        Paint()..color = const Color(0xFFF9D6A0),
      );
      c.drawPath(
        Path()
          ..moveTo(50, 108)
          ..lineTo(54, 108)
          ..lineTo(52, 115)
          ..close(),
        Paint()..color = const Color(0xFF4D3020),
      );
      c.restore();
    });

    canvas.drawPath(
      Path()
        ..moveTo(52, 28)
        ..quadraticBezierTo(38, 14, 44, 6)
        ..quadraticBezierTo(46, 20, 56, 26)
        ..close(),
      Paint()..color = ElexisBrand.greenLight,
    );
    canvas.drawPath(
      Path()
        ..moveTo(64, 24)
        ..quadraticBezierTo(80, 10, 74, 2)
        ..quadraticBezierTo(72, 16, 62, 22)
        ..close(),
      Paint()..color = ElexisBrand.greenSoft,
    );
    canvas.drawPath(
      Path()
        ..moveTo(58, 30)
        ..quadraticBezierTo(56, 14, 60, 8)
        ..quadraticBezierTo(64, 14, 62, 30)
        ..close(),
      Paint()..color = ElexisBrand.green,
    );
    canvas.drawCircle(
      const Offset(60, 7),
      4,
      Paint()..color = ElexisBrand.peach,
    );
    canvas.drawCircle(
      const Offset(57, 4),
      2.5,
      Paint()..color = ElexisBrand.orangeLight,
    );
    canvas.drawCircle(
      const Offset(63, 4),
      2.5,
      Paint()..color = ElexisBrand.orangeLight,
    );
    canvas.drawCircle(
      const Offset(60, 7),
      2,
      Paint()..color = const Color(0x99FFFFFF),
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
