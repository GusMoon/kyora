/// El dibujo de la sala (la pared, el mueble, la tele, una planta y una lámpara): encabeza la sección TV y la ficha del Inicio.
library;

import 'package:flutter/material.dart';

import '../../theme/widgets.dart';

class TvRoom extends StatelessWidget {
  const TvRoom({super.key, required this.on, this.height = 120, this.radius = 18});

  /// ¿Hay una tele respondiendo? (la pantalla del dibujo se enciende).
  final bool on;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(radius),
    child: SizedBox(height: height, width: double.infinity, child: CustomPaint(painter: _RoomPainter(on: on, palette: Hc.palette))),
  );
}

class _RoomPainter extends CustomPainter {
  const _RoomPainter({required this.on, required this.palette});

  final bool on;
  final HeraPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    final night = palette.brightness == Brightness.dark;
    final paint = Paint();
    RRect box(double x, double y, double bw, double bh, [double r = 4]) => RRect.fromRectAndRadius(Rect.fromLTWH(x, y, bw, bh), Radius.circular(r));

    canvas.drawRect(Offset.zero & size, paint..color = palette.sand);
    canvas.drawRect(Rect.fromLTWH(0, h * 0.86, w, h * 0.14), paint..color = palette.sandLine);

    // la tele (su marco es oscuro en los dos modos)
    final tv = Rect.fromLTWH(w * 0.27, h * 0.1, w * 0.46, h * 0.52);
    final frame = night ? const Color(0xFF080403) : const Color(0xFF221714);
    canvas.drawRRect(RRect.fromRectAndRadius(tv, const Radius.circular(6)), paint..color = frame);
    final screen = tv.deflate(tv.height * 0.07);
    if (on) {
      paint.shader = LinearGradient(colors: [palette.wine, const Color(0xFFC0566A)], begin: Alignment.bottomLeft, end: Alignment.topRight).createShader(screen);
    } else {
      paint.color = night ? const Color(0xFF17100C) : const Color(0xFF1B1A04);
    }
    canvas.drawRRect(RRect.fromRectAndRadius(screen, const Radius.circular(3)), paint);
    paint.shader = null;
    canvas.drawRect(Rect.fromLTWH(w * 0.48, tv.bottom, w * 0.04, h * 0.06), paint..color = frame);

    // el mueble
    canvas.drawRRect(box(w * 0.18, h * 0.67, w * 0.64, h * 0.19, 6), paint..color = palette.wine);
    for (var i = 1; i < 3; i++) {
      canvas.drawRect(Rect.fromLTWH(w * (0.18 + 0.64 * i / 3), h * 0.69, 1.5, h * 0.15), paint..color = palette.sandLine);
    }

    // la planta
    canvas.drawRRect(box(w * 0.07, h * 0.66, w * 0.06, h * 0.2), paint..color = palette.surface);
    paint.color = palette.ok;
    for (final (dx, dy, r) in const [(0.10, 0.50, 0.11), (0.075, 0.58, 0.085), (0.128, 0.60, 0.085)]) {
      canvas.drawCircle(Offset(w * dx, h * dy), h * r, paint);
    }

    // la lámpara (de noche, encendida)
    canvas.drawRect(Rect.fromLTWH(w * 0.898, h * 0.32, 2.5, h * 0.54), paint..color = palette.muted);
    final shade = Path()
      ..moveTo(w * 0.875, h * 0.2)
      ..lineTo(w * 0.928, h * 0.2)
      ..lineTo(w * 0.95, h * 0.38)
      ..lineTo(w * 0.853, h * 0.38)
      ..close();
    canvas.drawPath(shade, paint..color = night ? const Color(0xFFF2D9A6) : palette.pink);
  }

  @override
  bool shouldRepaint(_RoomPainter old) => old.on != on || !identical(old.palette, palette);
}
