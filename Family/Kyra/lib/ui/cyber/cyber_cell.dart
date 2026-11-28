import 'package:flutter/material.dart';

import '../../theme.dart';
import '../hud/hud_frame.dart';
import '../hud/hud_tokens.dart';
import '../widgets/hack_text.dart';
import '../widgets/pixel_glyph.dart';
import 'cyber_occupancy.dart';

/// Un panel del estilo Cyber que es **parte del fondo** (ronda 20): **sin velo oscuro, sin borde, sin corchetes y sin puntos** —se funde con
/// los cuadros de debajo—. Solo lo que flota sobre otra cosa (sin fondo detrás) lleva un velo
/// casi opaco ([solidVeil]) para leerse.
///
/// Con [inGrid] (un panel medido y colocado en cuadros enteros de la retícula) **no pinta nada**: apunta lo que ocupa (`CellOccupant`) y es
/// el propio fondo quien pinta lo de debajo.
class CyberCell extends StatelessWidget {
  const CyberCell({super.key, required this.child, this.veil = defaultVeil, this.inGrid = false, this.order = 0});

  final Widget child;

  /// Lo que oscurece el velo del panel (0 a 1). Por defecto, nada: se ve la celda de debajo; un panel flotante (sin fondo oscuro detrás) lo
  /// lleva casi opaco ([solidVeil]) para leerse sobre cualquier cosa.
  final double veil;

  /// El panel va sobre los cuadros de la retícula: su contenedor lo pinta el fondo (si hay un `CellOccupancyScope` encima; si no, se pinta
  /// como siempre).
  final bool inGrid;

  /// Su turno en la transición (el de su `FlyIn`), para encender sus cuadros con él. Solo con [inGrid].
  final int order;

  static const defaultVeil = 0.0;
  static const solidVeil = 0.9;

  @override
  Widget build(BuildContext context) {
    if (inGrid && CellOccupancyScope.maybeOf(context) != null) return CellOccupant(order: order, child: child);
    final accent = context.colors.accent;
    return CustomPaint(
      painter: CyberCellPainter(accent: accent, veil: veil),
      child: child,
    );
  }
}

/// El velo (si lo hay) de un `CyberCell` (para quien quiera lo mismo sin el widget).
class CyberCellPainter extends CustomPainter {
  const CyberCellPainter({required this.accent, this.veil = CyberCell.defaultVeil});

  final Color accent;
  final double veil;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    if (veil > 0) canvas.drawRect(r, Paint()..color = Colors.black.withValues(alpha: veil));
  }

  @override
  bool shouldRepaint(covariant CyberCellPainter old) => old.accent != accent || old.veil != veil;
}

/// La cabecera de un panel Cyber: el código técnico en mono con las letras separadas y, a la derecha, el icono (opcional).
class CyberHeader extends StatelessWidget {
  const CyberHeader({super.key, required this.code, this.glyph, this.trailing});

  /// El código (`SYS.TIME`).
  final String code;

  final PixelGlyph? glyph;

  /// Algo en lugar del icono (un punto de estado…).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // ronda 18 (HUD): el código como los títulos de la referencia, en mono mayúscula y muy separado, con una marca del acento delante
    final mono = TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 2.2, height: 1.2);
    return Row(
      children: [
        Container(width: 3, height: 14, margin: const EdgeInsets.only(right: 8), color: c.accent),
        Expanded(child: HackText(code.toUpperCase(), maxLines: 1, overflow: TextOverflow.clip, style: mono.copyWith(color: c.ink.withValues(alpha: 0.86)))),
        if (trailing != null) trailing! else if (glyph != null) PixelIcon(glyph!, size: 18, color: c.accent),
      ],
    );
  }
}

/// El fondo de una barra (pestañas, segmentos) con el estilo CyberKyora (ronda 19): ninguno, se funde con el fondo.
Decoration cyberBarDecoration() => const BoxDecoration();
