import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/elexis_brand.dart';
import 'elexis_brand_illustration.dart';

/// Pantalla de carga E-LEXIS (diseño unificado de arranque).
class ElexisSplashScreen extends StatefulWidget {
  final String message;

  const ElexisSplashScreen({super.key, this.message = 'Iniciando...'});

  static const Color background = ElexisBrand.mintBackground;
  static const Color brandGreen = ElexisBrand.green;
  static const Color brandOrange = ElexisBrand.orange;
  static const Color accentGreen = ElexisBrand.greenLight;

  @override
  State<ElexisSplashScreen> createState() => _ElexisSplashScreenState();
}

class _ElexisSplashScreenState extends State<ElexisSplashScreen>
    with TickerProviderStateMixin {
  late final AnimationController _floatIn;
  late final AnimationController _fadeUp;
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _floatIn = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..forward();

    _fadeUp = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 500),
    )..forward();

    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _floatIn.dispose();
    _fadeUp.dispose();
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);

    return ColoredBox(
      color: ElexisSplashScreen.background,
      child: Stack(
        fit: StackFit.expand,
        children: [
          _BgCircle(
            diameter: math.min(size.width * 0.7, 360),
            color: const Color(0xFFB2E0D2).withValues(alpha: 0.55),
            top: -size.height * 0.1,
            left: -size.width * 0.1,
          ),
          _BgCircle(
            diameter: math.min(size.width * 0.45, 220),
            color: const Color(0xFFF7C17B).withValues(alpha: 0.28),
            bottom: size.height * 0.08,
            right: -size.width * 0.06,
          ),
          _BgCircle(
            diameter: math.min(size.width * 0.3, 150),
            color: const Color(0xFFE37A4C).withValues(alpha: 0.13),
            top: size.height * 0.18,
            right: size.width * 0.08,
          ),
          Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _floatIn,
                  builder: (context, child) {
                    final t = Curves.easeOutCubic.transform(_floatIn.value);
                    return Opacity(
                      opacity: t,
                      child: Transform.translate(
                        offset: Offset(0, 30 * (1 - t)),
                        child: child,
                      ),
                    );
                  },
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      SizedBox(
                        width: math.min(size.width * 0.36, 150),
                        height: math.min(size.width * 0.36, 150),
                        child: CustomPaint(painter: ElexisPencilPlantPainter()),
                      ),
                      SizedBox(height: size.width * 0.05),
                      const _BrandTitle(),
                      const SizedBox(height: 10),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 20),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(
                            'APRENDIENDO A TRAZAR EL FUTURO',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 1.8,
                              color: ElexisSplashScreen.accentGreen,
                              decoration: TextDecoration.none,
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                SizedBox(height: size.height * 0.14),
                FadeTransition(
                  opacity: CurvedAnimation(
                    parent: _fadeUp,
                    curve: Curves.easeOut,
                  ),
                  child: SlideTransition(
                    position:
                        Tween<Offset>(
                          begin: const Offset(0, 0.08),
                          end: Offset.zero,
                        ).animate(
                          CurvedAnimation(
                            parent: _fadeUp,
                            curve: Curves.easeOut,
                          ),
                        ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        _LoadingDots(animation: _pulse),
                        const SizedBox(height: 14),
                        Text(
                          widget.message,
                          style: TextStyle(
                            fontSize: math
                                .min(size.width * 0.035, 16.0)
                                .clamp(13.0, 16.0)
                                .toDouble(),
                            color: ElexisSplashScreen.accentGreen.withValues(
                              alpha: 0.75,
                            ),
                            letterSpacing: 0.5,
                            decoration: TextDecoration.none,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _BgCircle extends StatelessWidget {
  final double diameter;
  final Color color;
  final double? top;
  final double? left;
  final double? right;
  final double? bottom;

  const _BgCircle({
    required this.diameter,
    required this.color,
    this.top,
    this.left,
    this.right,
    this.bottom,
  });

  @override
  Widget build(BuildContext context) {
    return Positioned(
      top: top,
      left: left,
      right: right,
      bottom: bottom,
      child: Container(
        width: diameter,
        height: diameter,
        decoration: BoxDecoration(shape: BoxShape.circle, color: color),
      ),
    );
  }
}

class _BrandTitle extends StatelessWidget {
  const _BrandTitle();

  @override
  Widget build(BuildContext context) {
    final fontSize = math
        .min(MediaQuery.sizeOf(context).width * 0.12, 54.0)
        .clamp(36.0, 54.0)
        .toDouble();

    return DefaultTextStyle(
      style: const TextStyle(decoration: TextDecoration.none),
      child: RichText(
        textAlign: TextAlign.center,
        text: TextSpan(
          style: const TextStyle(decoration: TextDecoration.none, height: 1),
          children: [
            TextSpan(
              text: 'E',
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                color: ElexisSplashScreen.brandOrange,
                letterSpacing: -1,
              ),
            ),
            TextSpan(
              text: '-',
              style: TextStyle(
                fontSize: fontSize * 0.85,
                fontWeight: FontWeight.w400,
                color: ElexisSplashScreen.brandOrange,
              ),
            ),
            TextSpan(
              text: 'LEXIS',
              style: TextStyle(
                fontSize: fontSize,
                fontWeight: FontWeight.w900,
                color: ElexisSplashScreen.brandGreen,
                letterSpacing: -1,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LoadingDots extends StatelessWidget {
  final Animation<double> animation;

  const _LoadingDots({required this.animation});

  @override
  Widget build(BuildContext context) {
    final dotSize = math
        .min(MediaQuery.sizeOf(context).width * 0.022, 10.0)
        .clamp(7.0, 10.0)
        .toDouble();

    return AnimatedBuilder(
      animation: animation,
      builder: (context, _) {
        return Row(
          mainAxisSize: MainAxisSize.min,
          children: List<Widget>.generate(3, (index) {
            final phase = (animation.value + index * 0.2) % 1.0;
            final opacity = 0.25 + (0.75 * (1 - (phase - 0.5).abs() * 2));
            final scale = 0.9 + (0.25 * (1 - (phase - 0.5).abs() * 2));
            return Padding(
              padding: EdgeInsets.only(right: index < 2 ? 10 : 0),
              child: Transform.scale(
                scale: scale,
                child: Container(
                  width: dotSize,
                  height: dotSize,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: ElexisSplashScreen.accentGreen.withValues(
                      alpha: opacity.clamp(0.25, 1.0),
                    ),
                  ),
                ),
              ),
            );
          }),
        );
      },
    );
  }
}
