import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';

/// Un **medidor circular** del estilo CyberKyora (batería, memoria, almacenamiento): un aro de pista tenue y, encima, un arco del acento con lo
/// que marca ([value], de 0 a 1) que empieza arriba y avanza en el sentido del reloj; dentro, el número grande ([text]) con su unidad pequeña
/// ([unit]) y debajo la etiqueta en mono ([label]). Sin valor (`null`) no hay arco. Llena el sitio que le den (cuadrado), con un margen.
class CyberGauge extends StatelessWidget {
  const CyberGauge({super.key, required this.value, required this.text, this.unit = '', required this.label, this.textKey});

  final double? value;
  final String text;
  final String unit;
  final String label;

  /// La clave del número (para las pruebas).
  final Key? textKey;

  /// El margen entre el aro y el borde del cuadro, y el grosor del aro.
  static const inset = 8.0;
  static const stroke = 3.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.all(inset),
      child: AspectRatio(
        aspectRatio: 1,
        child: CustomPaint(
          painter: GaugePainter(value: value, accent: c.accent, track: Colors.white.withValues(alpha: 0.12)),
          child: Padding(
            padding: const EdgeInsets.all(stroke + 6),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Text(text, key: textKey, maxLines: 1, style: display(size: 26, color: c.ink, weight: FontWeight.w500).copyWith(height: 1)),
                      if (unit.isNotEmpty) Text(unit, style: TextStyle(fontFamily: monoFont, fontSize: 11, color: c.dim)),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(label, maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 10, letterSpacing: 1.4, color: c.dim)),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El aro de un [CyberGauge]: la pista entera y el arco de lo que marca.
class GaugePainter extends CustomPainter {
  const GaugePainter({required this.value, required this.accent, required this.track});

  final double? value;
  final Color accent;
  final Color track;

  @override
  void paint(Canvas canvas, Size size) {
    // ronda 18 (HUD): un dial de brújula: marcas de regla alrededor (cada 6°, más largas cada 30°), la pista fina y el arco del acento con
    // una aguja corta en su punta
    final side = math.min(size.width, size.height);
    final center = size.center(Offset.zero);
    final outer = side / 2 - 0.5;
    final tick = Paint()..strokeWidth = 1..color = track;
    final longTick = Paint()..strokeWidth = 1.2..color = track.withValues(alpha: math.min(1, track.a * 3));
    for (var i = 0; i < 60; i++) {
      final a = -math.pi / 2 + i * math.pi / 30;
      final dir = Offset(math.cos(a), math.sin(a));
      final long = i % 5 == 0;
      canvas.drawLine(center + dir * (outer - (long ? 6 : 3)), center + dir * outer, long ? longTick : tick);
    }
    final radius = outer - 9 - CyberGauge.stroke / 2;
    final rect = Rect.fromCircle(center: center, radius: radius);
    canvas.drawOval(rect, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = track);
    final v = value;
    if (v == null || v <= 0) return;
    final sweep = 2 * math.pi * v.clamp(0.0, 1.0);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, Paint()..style = PaintingStyle.stroke..strokeWidth = CyberGauge.stroke..strokeCap = StrokeCap.butt..color = accent);
    final end = -math.pi / 2 + sweep;
    final dir = Offset(math.cos(end), math.sin(end));
    canvas.drawLine(center + dir * (radius - 5), center + dir * (outer + 0.5), Paint()..strokeWidth = 2..color = accent);
  }

  @override
  bool shouldRepaint(covariant GaugePainter old) => old.value != value || old.accent != accent || old.track != track;
}
