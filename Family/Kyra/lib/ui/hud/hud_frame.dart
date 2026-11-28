import 'package:flutter/material.dart';

import '../../theme.dart';
import 'hud_tokens.dart';

/// El **marco HUD** (ronda 20): **sin borde, sin velo y sin puntos** —se funde con el fondo—; si se da, un rótulo mono pegado arriba a la
/// izquierda (`SAT·01`, `/03 MÚSICA`), del acento con [active]. Un [veil] (por defecto, ninguno) solo hace falta en lo que flota sobre otra cosa.
class HudFrame extends StatelessWidget {
  const HudFrame({super.key, required this.child, this.label, this.active = false, this.veil = Hud.veil, this.padding = EdgeInsets.zero});

  final Widget child;
  final String? label;
  final bool active;
  final Color veil;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    Widget body = Padding(padding: padding, child: child);
    final label = this.label;
    if (label != null) {
      final inner = body;
      // a lo ancho si tiene un ancho que llenar; si no (un panel flotante), del ancho de lo de dentro
      body = LayoutBuilder(
        builder: (context, box) => Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: box.hasBoundedWidth ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
              child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Hud.mono(color: active ? c.accent : c.dim, spacing: 1.6)),
            ),
            Flexible(fit: FlexFit.loose, child: inner),
          ],
        ),
      );
    }
    return CustomPaint(painter: HudFramePainter(veil: veil), child: body);
  }
}

/// El velo de un [HudFrame] (nada, salvo que se pida uno).
class HudFramePainter extends CustomPainter {
  const HudFramePainter({this.veil = Hud.veil});

  final Color veil;

  @override
  void paint(Canvas canvas, Size size) {
    if (veil.a > 0) canvas.drawRect(Offset.zero & size, Paint()..color = veil);
  }

  @override
  bool shouldRepaint(covariant HudFramePainter old) => old.veil != veil;
}

/// Pinta los corchetes de las esquinas de [r] (nunca más largos que un tercio del lado más corto).
void paintBrackets(Canvas canvas, Rect r, {required Color color, double length = Hud.bracket, double width = 1.4}) {
  if (r.width < 4 || r.height < 4 || color.a == 0) return;
  final l = length.clamp(2.0, r.shortestSide / 3);
  final inset = width / 2;
  final a = r.deflate(inset);
  final p = Paint()..style = PaintingStyle.stroke..strokeWidth = width..strokeCap = StrokeCap.square..color = color;
  final path = Path()
    ..moveTo(a.left, a.top + l)
    ..lineTo(a.left, a.top)
    ..lineTo(a.left + l, a.top)
    ..moveTo(a.right - l, a.top)
    ..lineTo(a.right, a.top)
    ..lineTo(a.right, a.top + l)
    ..moveTo(a.right, a.bottom - l)
    ..lineTo(a.right, a.bottom)
    ..lineTo(a.right - l, a.bottom)
    ..moveTo(a.left + l, a.bottom)
    ..lineTo(a.left, a.bottom)
    ..lineTo(a.left, a.bottom - l);
  canvas.drawPath(path, p);
}

/// Un rayado diagonal (el relleno del botón activo de la referencia) dentro de [r].
void paintHatch(Canvas canvas, Rect r, {required Color color, double gap = 6, double width = 1}) {
  canvas.save();
  canvas.clipRect(r);
  final p = Paint()..strokeWidth = width..color = color;
  for (var x = r.left - r.height; x < r.right; x += gap) {
    canvas.drawLine(Offset(x, r.bottom), Offset(x + r.height, r.top), p);
  }
  canvas.restore();
}
