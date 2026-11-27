import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';

/// Fondo animado global: malla de color, orbes difuminados y trazos orgánicos.
class AppCreativeBackdrop extends StatefulWidget {
  final ColorScheme scheme;

  const AppCreativeBackdrop({super.key, required this.scheme});

  @override
  State<AppCreativeBackdrop> createState() => _AppCreativeBackdropState();
}

class _AppCreativeBackdropState extends State<AppCreativeBackdrop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _drift;

  @override
  void initState() {
    super.initState();
    _drift = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 16),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _drift.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final scheme = widget.scheme;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return RepaintBoundary(
      child: AnimatedBuilder(
        animation: _drift,
        builder: (context, _) {
          final t = _drift.value;
          final w = MediaQuery.sizeOf(context).width;
          final h = MediaQuery.sizeOf(context).height;
          final short = math.min(w, h);

          final a = t * math.pi * 2;
          final bob1 = Offset(math.sin(a) * 0.04 * w, math.cos(a * 0.9) * 0.035 * h);
          final bob2 = Offset(math.cos(a * 1.1 + 1) * 0.045 * w, math.sin(a * 0.85 + 0.5) * 0.04 * h);
          final bob3 = Offset(math.sin(a * 0.7 + 2) * 0.03 * w, -math.cos(a * 1.05) * 0.032 * h);

          final c1 = Color.lerp(scheme.primary, scheme.tertiary, 0.35)!;
          final c2 = Color.lerp(scheme.secondaryContainer, scheme.primaryContainer, 0.5)!;
          final c3 = Color.lerp(scheme.tertiary, scheme.secondary, 0.4)!;

          return Stack(
            fit: StackFit.expand,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment(-0.85 + 0.15 * math.sin(a), -1),
                    end: Alignment(0.9 + 0.1 * math.cos(a * 0.8), 1.1),
                    colors: isDark
                        ? [
                            Color.lerp(scheme.surface, scheme.primary, 0.08)!,
                            Color.lerp(scheme.surfaceContainerLow, scheme.tertiary, 0.12)!,
                            scheme.surface,
                          ]
                        : [
                            Color.lerp(scheme.surface, scheme.primaryContainer, 0.35)!,
                            Color.lerp(scheme.surfaceContainerHighest, scheme.secondaryContainer, 0.25)!,
                            scheme.surface,
                          ],
                    stops: const [0.0, 0.48, 1.0],
                  ),
                ),
              ),
              CustomPaint(
                painter: _AppBackdropVeinsPainter(
                  color: scheme.primary.withValues(alpha: isDark ? 0.12 : 0.08),
                  t: t,
                ),
                child: const SizedBox.expand(),
              ),
              Positioned(
                left: -short * 0.35 + bob1.dx,
                top: -short * 0.2 + bob1.dy,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 72, sigmaY: 72),
                  child: Container(
                    width: short * 0.95,
                    height: short * 0.95,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          c1.withValues(alpha: isDark ? 0.42 : 0.28),
                          c1.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                right: -short * 0.4 + bob2.dx,
                top: h * 0.15 + bob2.dy,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 64, sigmaY: 88),
                  child: Container(
                    width: short * 0.85,
                    height: short * 1.0,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: RadialGradient(
                        colors: [
                          c2.withValues(alpha: isDark ? 0.38 : 0.22),
                          c2.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              Positioned(
                left: w * 0.1 + bob3.dx,
                bottom: -short * 0.25 + bob3.dy,
                child: ImageFiltered(
                  imageFilter: ImageFilter.blur(sigmaX: 80, sigmaY: 70),
                  child: Container(
                    width: short * 1.05,
                    height: short * 0.75,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(short * 0.5),
                      gradient: RadialGradient(
                        colors: [
                          c3.withValues(alpha: isDark ? 0.35 : 0.2),
                          c3.withValues(alpha: 0),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              CustomPaint(
                painter: _AppBackdropDotsPainter(
                  color: scheme.onSurface.withValues(alpha: isDark ? 0.045 : 0.06),
                  t: t,
                ),
                child: const SizedBox.expand(),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _AppBackdropVeinsPainter extends CustomPainter {
  _AppBackdropVeinsPainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;

    final w = size.width;
    final h = size.height;
    final shift = t * 40;

    Path wave(double y0, double amp, double freq) {
      final p = Path();
      p.moveTo(0, y0);
      for (double x = 0; x <= w; x += 6) {
        final y = y0 + math.sin((x + shift) * freq) * amp;
        p.lineTo(x, y);
      }
      return p;
    }

    canvas.drawPath(wave(h * 0.22, 14, 0.012), paint);
    paint.color = color.withValues(alpha: color.a * 0.65);
    canvas.drawPath(wave(h * 0.78, 18, 0.009), paint);

    final arc = Path()
      ..addOval(Rect.fromCenter(center: Offset(w * 0.88, h * 0.12), width: w * 0.9, height: w * 0.55));
    paint.color = color.withValues(alpha: color.a * 0.4);
    paint.style = PaintingStyle.stroke;
    canvas.drawPath(arc, paint);
  }

  @override
  bool shouldRepaint(covariant _AppBackdropVeinsPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.t != t;
  }
}

class _AppBackdropDotsPainter extends CustomPainter {
  _AppBackdropDotsPainter({required this.color, required this.t});

  final Color color;
  final double t;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = color;
    const step = 28.0;
    final ox = t * 18;
    final oy = t * 12;
    for (double x = -step; x < size.width + step; x += step) {
      for (double y = -step; y < size.height + step; y += step) {
        final stagger = ((x / step).floor() + (y / step).floor()) % 2 == 0 ? 0.0 : step * 0.5;
        final cx = x + ox % step;
        final cy = y + stagger + oy % step;
        canvas.drawCircle(Offset(cx, cy), 1.1, paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _AppBackdropDotsPainter oldDelegate) {
    return oldDelegate.color != color || oldDelegate.t != t;
  }
}
