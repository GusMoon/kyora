import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../widgets/edge_motion.dart';

/// El **suelo del holograma**: una rejilla en perspectiva que se pierde hacia el horizonte (más tenue cuanto más lejos) y un halo de luz
/// donde se apoya el modelo. Da profundidad a los modelos (el teléfono y el servidor) y se pinta una sola vez: no se mueve.
class HoloFloor extends StatelessWidget {
  const HoloFloor({super.key, this.anchor = const Alignment(0, 0.62), this.horizon = 0.42, this.color, this.child});

  /// Dónde se apoya el modelo (ahí va el halo y hacia ahí miran las líneas).
  final Alignment anchor;

  /// A qué altura queda el horizonte (0 arriba, 1 abajo).
  final double horizon;
  final Color? color;

  /// El modelo, encima del suelo.
  final Widget? child;

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.accent;
    // en un cambio de pantalla, el suelo y su modelo se proyectan como un holograma
    return HoloMaterialize(
      child: RepaintBoundary(
        child: CustomPaint(
          key: const Key('holo-floor'),
          painter: HoloFloorPainter(color: c, anchor: anchor, horizon: horizon),
          child: child ?? const SizedBox.expand(),
        ),
      ),
    );
  }
}

class HoloFloorPainter extends CustomPainter {
  const HoloFloorPainter({required this.color, this.anchor = const Alignment(0, 0.62), this.horizon = 0.42});

  final Color color;
  final Alignment anchor;
  final double horizon;

  /// Las filas hacia el fondo y las líneas a cada lado del centro.
  static const rows = 14;
  static const sides = 9;

  /// Lo lejos que llegan las líneas hacia el horizonte (en «profundidades»: 1 es el borde de abajo).
  static const far = 9.0;

  /// Las líneas de la rejilla en pantalla, de dos en dos puntos (pura: se prueba sin pantalla). Las de profundidad se juntan hacia el
  /// horizonte (a 1/z), y las de los lados van todas hacia el punto de fuga.
  static List<(Offset, Offset)> gridLines(Size size, {Alignment anchor = const Alignment(0, 0.62), double horizon = 0.42}) {
    final top = size.height * horizon;
    final depth = size.height - top;
    final vx = (anchor.x + 1) / 2 * size.width;
    // a la profundidad z, una unidad de lado mide `unit / z`
    final unit = size.width / (sides * 1.1);
    double y(double z) => top + depth / z;
    final out = <(Offset, Offset)>[];
    final halfWidthNear = unit * sides;
    for (var k = 0; k < rows; k++) {
      final z = 1 + k * (far - 1) / (rows - 1); // en pantalla se apiñan solas hacia el fondo (a 1/z), como en la referencia
      final half = halfWidthNear / z;
      out.add((Offset(vx - half, y(z)), Offset(vx + half, y(z))));
    }
    for (var i = -sides; i <= sides; i++) {
      out.add((Offset(vx + i * unit, y(1)), Offset(vx + i * unit / far, y(far))));
    }
    return out;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final top = size.height * horizon;
    final floor = Rect.fromLTRB(0, top, size.width, size.height);
    // la rejilla: un solo trazo, con un degradado que la apaga hacia el horizonte y hacia los lados
    final path = Path();
    for (final (a, b) in gridLines(size, anchor: anchor, horizon: horizon)) {
      path
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    canvas.save();
    canvas.clipRect(floor);
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..shader = RadialGradient(
          center: anchor,
          radius: 0.95,
          colors: [color.withValues(alpha: 0.42), color.withValues(alpha: 0.16), color.withValues(alpha: 0)],
          stops: const [0, 0.55, 1],
        ).createShader(Offset.zero & size),
    );
    canvas.restore();
    // la línea del horizonte, muy tenue
    canvas.drawLine(
      Offset(size.width * 0.08, top),
      Offset(size.width * 0.92, top),
      Paint()
        ..strokeWidth = 1
        ..shader = LinearGradient(colors: [color.withValues(alpha: 0), color.withValues(alpha: 0.25), color.withValues(alpha: 0)])
            .createShader(Rect.fromLTWH(0, top - 1, size.width, 2)),
    );
    // el halo donde se apoya el modelo: una elipse de luz aplastada como el suelo
    final at = anchor.alongSize(size);
    final rx = math.min(size.width * 0.3, 220.0), ry = rx * 0.22;
    canvas.save();
    canvas.translate(at.dx, at.dy);
    canvas.scale(1, ry / rx);
    canvas.drawCircle(
      Offset.zero,
      rx,
      Paint()
        ..shader = RadialGradient(colors: [color.withValues(alpha: 0.30), color.withValues(alpha: 0.08), color.withValues(alpha: 0)], stops: const [0, 0.5, 1])
            .createShader(Rect.fromCircle(center: Offset.zero, radius: rx)),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant HoloFloorPainter old) => old.color != color || old.anchor != anchor || old.horizon != horizon;
}
