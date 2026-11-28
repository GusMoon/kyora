import 'dart:math' as math;
import 'dart:ui' show PointMode;

import 'package:flutter/material.dart';

/// El **ambiente** del fondo HUD (ronda 19): una **trama de puntos en toda la pantalla** —sin líneas ni curvas— y una **viñeta** suave que
/// hunde los bordes. Los puntos van cada [pitch] px a partir de [origin] (la esquina de un cuadro de la retícula), así los de cada
/// [majorEvery] caen exactamente en las **intersecciones de la retícula** y se pintan algo mayores y más claros. Es pintura quieta: no se
/// mueve, no parpadea y no recibe toques.
class HudAmbient extends StatelessWidget {
  const HudAmbient({super.key, required this.pitch, this.origin = Offset.zero, this.majorEvery = 4});

  final double pitch;
  final Offset origin;
  final int majorEvery;

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: RepaintBoundary(
      child: CustomPaint(key: const Key('hud-ambient'), painter: HudAmbientPainter(pitch: pitch, origin: origin, majorEvery: majorEvery), size: Size.infinite),
    ),
  );
}

class HudAmbientPainter extends CustomPainter {
  const HudAmbientPainter({required this.pitch, this.origin = Offset.zero, this.majorEvery = 4});

  final double pitch;
  final Offset origin;
  final int majorEvery;

  /// Lo opacos que son los puntos pequeños y los de las intersecciones, y su tamaño.
  static const minorAlpha = 0.16;
  static const majorAlpha = 0.42;
  static const minorSize = 1.4;
  static const majorSize = 2.6;

  /// Lo que se hunden los bordes en la viñeta.
  static const vignetteAlpha = 0.35;

  /// Dónde caen los puntos (pequeños y de intersección) en una pantalla de [size]: todos los de la trama que se ven, sin pegarse al borde.
  static ({List<Offset> minor, List<Offset> major}) lattice(Size size, double pitch, Offset origin, int majorEvery) {
    final minor = <Offset>[], major = <Offset>[];
    if (pitch < 4 || size.isEmpty) return (minor: minor, major: major);
    const edge = 2.0;
    final c0 = ((edge - origin.dx) / pitch).ceil(), c1 = ((size.width - edge - origin.dx) / pitch).floor();
    final r0 = ((edge - origin.dy) / pitch).ceil(), r1 = ((size.height - edge - origin.dy) / pitch).floor();
    for (var r = r0; r <= r1; r++) {
      for (var c = c0; c <= c1; c++) {
        final p = Offset(origin.dx + c * pitch, origin.dy + r * pitch);
        (c % majorEvery == 0 && r % majorEvery == 0 ? major : minor).add(p);
      }
    }
    return (minor: minor, major: major);
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final dots = lattice(size, pitch, origin, majorEvery);
    void draw(List<Offset> points, double w, double alpha) {
      if (points.isEmpty) return;
      canvas.drawPoints(
        PointMode.points,
        points,
        Paint()
          ..strokeWidth = w
          ..strokeCap = StrokeCap.round
          ..color = Colors.white.withValues(alpha: alpha),
      );
    }

    draw(dots.minor, minorSize, minorAlpha);
    draw(dots.major, majorSize, majorAlpha);
    final r = Offset.zero & size;
    canvas.drawRect(
      r,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.9 * math.max(1, size.height / size.width),
          colors: [Colors.transparent, Colors.black.withValues(alpha: vignetteAlpha)],
          stops: const [0.55, 1],
        ).createShader(r),
    );
  }

  @override
  bool shouldRepaint(covariant HudAmbientPainter old) => old.pitch != pitch || old.origin != origin || old.majorEvery != majorEvery;
}
