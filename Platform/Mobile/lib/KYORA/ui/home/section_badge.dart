import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_background.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_panel.dart';
import '../widgets/edge_motion.dart';
import '../widgets/hack_text.dart';

/// La ficha de una función en el inicio, como las de la referencia: **un recuadro transparente** de esquinas redondeadas (solo su filo
/// luminoso: se ve el fondo) con **el icono** en blanco y, a lo largo del borde de abajo, **una banda con su propio fondo** donde va **el
/// nombre**. Las **líneas de barrido** del fondo pasan por encima de todo (el filo, el icono y la banda) **menos del nombre**, que queda
/// limpio para leerse. En un cambio de pantalla se va hacia su borde y el nombre se descifra al volver.
class SectionBadge extends StatelessWidget {
  const SectionBadge({super.key, required this.glyph, required this.label, this.onTap, this.width = 110, this.height = 96});

  final HoloGlyph glyph;
  final String label;

  /// Sin esto la ficha se ve pero no abre nada (solo responde al dedo).
  final VoidCallback? onTap;
  final double width;
  final double height;

  /// El radio de las esquinas.
  static const radius = 12.0;

  /// La parte del alto que ocupa la banda del nombre.
  static const band = 0.26;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final bandHeight = height * band;
    final icon = ((height - bandHeight) * 0.56).clamp(18.0, 44.0);
    return EdgeSlot(
      child: HoloTap(
        onTap: onTap ?? () {},
        builder: (context, pressed) => SizedBox(
          width: width,
          height: height,
          child: Stack(
            children: [
              // el filo y la banda del nombre
              Positioned.fill(child: CustomPaint(painter: _BadgePainter(accent: c.accent, pressed: pressed, band: bandHeight))),
              // el icono, en la parte de arriba
              Positioned(
                left: 0,
                right: 0,
                top: 0,
                bottom: bandHeight,
                child: Center(child: HoloIcon(glyph, size: icon, color: Colors.white, stroke: 1.4)),
              ),
              // las líneas de barrido por encima del filo, el icono y la banda…
              const Positioned.fill(child: _Scanlines(radius: radius)),
              // …pero no del nombre
              Positioned(
                left: 6,
                right: 6,
                bottom: 0,
                height: bandHeight,
                child: Center(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: HackText(label.toUpperCase(), maxLines: 1, style: Holo.label(size: 9.5, color: Colors.white, spacing: 1.2, glow: false)),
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
  _BadgePainter({required this.accent, required this.pressed, required this.band});

  final Color accent;
  final bool pressed;
  final double band;

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final frame = RRect.fromRectAndRadius(rect.deflate(0.75), const Radius.circular(SectionBadge.radius));
    final light = Color.lerp(accent, Colors.white, 0.35)!;
    // dentro, transparente: solo un velo al pulsar
    if (pressed) canvas.drawRRect(frame, Paint()..color = accent.withValues(alpha: 0.16));
    // la banda del nombre, con su propio fondo, recortada por las esquinas de abajo
    canvas.save();
    canvas.clipRRect(frame);
    final top = size.height - band;
    canvas.drawRect(
      Rect.fromLTRB(rect.left, top, rect.right, rect.bottom),
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [accent.withValues(alpha: pressed ? 0.6 : 0.42), accent.withValues(alpha: pressed ? 0.48 : 0.3)],
        ).createShader(Rect.fromLTRB(rect.left, top, rect.right, rect.bottom)),
    );
    canvas.drawLine(Offset(rect.left, top), Offset(rect.right, top), Paint()..color = light.withValues(alpha: 0.5)..strokeWidth = 1);
    canvas.restore();
    // el halo ancho y tenue del filo (sin difuminar) y el filo
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = accent.withValues(alpha: pressed ? 0.3 : 0.14),
    );
    canvas.drawRRect(
      frame,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = light.withValues(alpha: pressed ? 1 : 0.85),
    );
  }

  @override
  bool shouldRepaint(covariant _BadgePainter old) => old.accent != accent || old.pressed != pressed || old.band != band;
}

/// Las líneas de barrido del fondo, repetidas encima de la ficha y **alineadas con las del fondo** (cada `HoloBackgroundPainter.pitch` px de la
/// pantalla), así parece que el fondo pasa por delante del recuadro, el icono y la banda.
class _Scanlines extends LeafRenderObjectWidget {
  const _Scanlines({required this.radius});

  final double radius;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderScanlines(radius);

  @override
  void updateRenderObject(BuildContext context, _RenderScanlines renderObject) => renderObject.radius = radius;
}

class _RenderScanlines extends RenderBox {
  _RenderScanlines(this._radius);

  double _radius;
  set radius(double value) {
    if (value == _radius) return;
    _radius = value;
    markNeedsPaint();
  }

  @override
  bool get sizedByParent => true;

  @override
  Size computeDryLayout(covariant BoxConstraints constraints) => constraints.biggest;

  @override
  bool hitTest(BoxHitTestResult result, {required Offset position}) => false;

  @override
  void paint(PaintingContext context, Offset offset) {
    final canvas = context.canvas;
    final rect = offset & size;
    // dónde cae esta caja en la pantalla: las líneas van donde las del fondo
    final globalTop = localToGlobal(Offset.zero).dy;
    const pitch = HoloBackgroundPainter.pitch;
    var y = 0.5 - globalTop % pitch;
    if (y < 0) y += pitch;
    final dark = Path();
    final light = Path();
    for (; y < size.height; y += pitch) {
      dark
        ..moveTo(rect.left, rect.top + y)
        ..lineTo(rect.right, rect.top + y);
      light
        ..moveTo(rect.left, rect.top + y + 1)
        ..lineTo(rect.right, rect.top + y + 1);
    }
    canvas.save();
    canvas.clipRRect(RRect.fromRectAndRadius(rect, Radius.circular(_radius)));
    canvas.drawPath(dark, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.black.withValues(alpha: 0.4));
    canvas.drawPath(light, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.03));
    canvas.restore();
  }
}
