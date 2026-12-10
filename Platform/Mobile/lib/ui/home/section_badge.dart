import 'package:flutter/material.dart';

import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_panel.dart';

/// La ficha de una sección en el inicio, como una insignia: arriba un recuadro con el icono **en blanco** y, separada debajo, una **banda**
/// con el nombre (con las esquinas redondeadas, como las fichas de antes). Se pinta con un solo `CustomPaint`: sin sombras
/// difuminadas, para que el inicio vaya fluido.
class SectionBadge extends StatelessWidget {
  const SectionBadge({super.key, required this.glyph, required this.label, required this.onTap, this.width = 92, this.height = 120});

  final HoloGlyph glyph;
  final String label;
  final VoidCallback onTap;
  final double width;
  final double height;

  /// El alto de la banda del nombre y el hueco entre ella y el recuadro.
  static const bandHeight = 22.0;
  static const gap = 5.0;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final box = height - bandHeight - gap;
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _BadgePainter(accent: c.accent, pressed: pressed, box: box),
          child: Column(
            children: [
              SizedBox(
                height: box,
                child: Center(child: HoloIcon(glyph, size: (box * 0.5).clamp(20.0, 54.0), color: Colors.white, stroke: 1.4, glow: false)),
              ),
              const SizedBox(height: gap),
              SizedBox(
                height: bandHeight,
                child: Center(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(label.toUpperCase(), maxLines: 1, style: Holo.label(size: 10.5, color: Colors.white, spacing: 1.6, glow: false)),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BadgePainter extends CustomPainter {
  _BadgePainter({required this.accent, required this.pressed, required this.box});

  final Color accent;
  final bool pressed;
  final double box;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    // el recuadro del icono, con las esquinas redondeadas (como las fichas de antes)
    final frame = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTWH(0, 0, w, box), const Radius.circular(16)));
    canvas.drawPath(
      frame,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: pressed ? 0.30 : 0.16), accent.withValues(alpha: pressed ? 0.12 : 0.04)],
        ).createShader(Rect.fromLTWH(0, 0, w, box)),
    );
    final edge = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = accent.withValues(alpha: pressed ? 1 : 0.6);
    canvas.drawPath(frame, edge);
    // un brillo ancho y tenue en el filo (sin difuminar)
    canvas.drawPath(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = accent.withValues(alpha: pressed ? 0.22 : 0.08),
    );
    // la raya de luz bajo el icono
    canvas.drawLine(Offset(w * 0.22, box - 6), Offset(w * 0.78, box - 6), Paint()..color = accent.withValues(alpha: 0.5)..strokeWidth = 1);
    // la banda del nombre, separada y también redondeada
    final top = box + SectionBadge.gap;
    final band = Path()..addRRect(RRect.fromRectAndRadius(Rect.fromLTRB(0, top, w, size.height), const Radius.circular(9)));
    canvas.drawPath(band, Paint()..color = accent.withValues(alpha: pressed ? 0.55 : 0.32));
    canvas.drawPath(band, edge);
  }

  @override
  bool shouldRepaint(covariant _BadgePainter old) => old.accent != accent || old.pressed != pressed || old.box != box;
}
