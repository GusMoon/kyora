import 'package:flutter/material.dart';

import '../../theme.dart';
import 'holo.dart';

/// El fondo de toda la app: un **degradado azul marino** (más claro arriba en el centro, casi negro en los bordes), teñido muy levemente con el
/// acento, con **líneas de barrido** finas por encima y un viñeteado. No hay fondo de pantalla: siempre es este. Es pintura, no recibe toques.
class HoloBackground extends StatelessWidget {
  const HoloBackground({super.key});

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    // sin fundido: el fondo ocupa toda la pantalla y animarlo la repinta entera en cada fotograma
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(key: const Key('holo-background'), painter: HoloBackgroundPainter(accent), size: Size.infinite),
      ),
    );
  }
}

class HoloBackgroundPainter extends CustomPainter {
  const HoloBackgroundPainter(this.tint);

  /// El acento con el que se tiñe el azul marino.
  final Color tint;

  /// Cada cuántos píxeles va una línea de barrido.
  static const pitch = 3.0;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final navy = Color.lerp(Holo.navy, tint, 0.16)!;
    final deep = Color.lerp(Holo.deep, tint, 0.04)!;
    // el degradado: un halo arriba en el centro que se apaga hacia los bordes
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(0, -0.55),
          radius: 1.25,
          colors: [navy, Color.lerp(navy, deep, 0.55)!, deep],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
    // un velo del acento a lo largo del borde de abajo (donde va la barra de apps), como el reflejo de la referencia
    canvas.drawRect(
      Rect.fromLTWH(0, size.height * 0.72, size.width, size.height * 0.28),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [tint.withValues(alpha: 0), tint.withValues(alpha: 0.07)],
        ).createShader(Rect.fromLTWH(0, size.height * 0.72, size.width, size.height * 0.28)),
    );
    // las líneas de barrido: una raya oscura y un hilo de luz muy tenue (todas en un solo trazo por color: cientos de líneas sueltas pesan)
    final darkLines = Path();
    final lightLines = Path();
    for (var y = 0.5; y < size.height; y += pitch) {
      darkLines
        ..moveTo(0, y)
        ..lineTo(size.width, y);
      lightLines
        ..moveTo(0, y + 1)
        ..lineTo(size.width, y + 1);
    }
    canvas.drawPath(
      darkLines,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = Colors.black.withValues(alpha: 0.22),
    );
    canvas.drawPath(
      lightLines,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = tint.withValues(alpha: 0.035),
    );
    // el viñeteado
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          radius: 1.0,
          colors: [Colors.transparent, Colors.black.withValues(alpha: 0.45)],
          stops: const [0.6, 1],
        ).createShader(rect),
    );
  }

  @override
  bool shouldRepaint(covariant HoloBackgroundPainter old) => old.tint != tint;
}
