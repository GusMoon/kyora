import 'package:flutter/material.dart';

import '../../theme.dart';
import '../widgets/hack_text.dart';
import '../widgets/pixel_glyph.dart';

/// Un panel del estilo Cyber que es **un cuadro más del fondo**: un velo negro plano (deja ver la exposición de la celda de debajo), un filo
/// de 1 px del mismo tono que la retícula —algo más vivo— y una crucecita `+` en cada esquina, justo sobre los cruces de la retícula. **Sin
/// marcas en «L»** ni degradados. Con [active] (de 0 a 1) se enciende una barra del acento arriba y el filo toma el acento.
class CyberCell extends StatelessWidget {
  const CyberCell({super.key, required this.child, this.active = 0});

  final Widget child;
  final double active;

  /// Lo que oscurece el velo del panel (sobre la celda, ya oscurecida por el fondo).
  static const veil = 0.5;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    return CustomPaint(
      painter: CyberCellPainter(accent: accent, active: active),
      foregroundPainter: CyberCornersPainter(accent: accent, active: active),
      child: child,
    );
  }
}

/// El velo y el filo de un `CyberCell` (para quien quiera el mismo fondo sin el widget).
class CyberCellPainter extends CustomPainter {
  const CyberCellPainter({required this.accent, required this.active});

  final Color accent;
  final double active;

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    // el velo: plano, con un poquito del acento
    canvas.drawRect(r, Paint()..color = Color.alphaBlend(accent.withValues(alpha: 0.05 + 0.05 * active), Colors.black.withValues(alpha: CyberCell.veil)));
    // el filo: el de la retícula, más vivo
    final edge = Color.lerp(Colors.white.withValues(alpha: 0.16), accent.withValues(alpha: 0.7), active)!;
    canvas.drawRect(r.deflate(0.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = edge);
    if (active > 0) canvas.drawRect(Rect.fromLTWH(0, 0, size.width, 2), Paint()..color = accent.withValues(alpha: active));
  }

  @override
  bool shouldRepaint(covariant CyberCellPainter old) => old.accent != accent || old.active != active;
}

/// Las crucecitas de las cuatro esquinas, centradas en el vértice (sobre el cruce de la retícula).
class CyberCornersPainter extends CustomPainter {
  const CyberCornersPainter({required this.accent, required this.active});

  final Color accent;
  final double active;

  static const arm = 4.0;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..strokeWidth = 1..color = Color.lerp(Colors.white.withValues(alpha: 0.55), accent, 0.5 + 0.5 * active)!;
    for (final o in [Offset.zero, Offset(size.width, 0), Offset(0, size.height), Offset(size.width, size.height)]) {
      canvas.drawLine(o.translate(-arm, 0), o.translate(arm, 0), p);
      canvas.drawLine(o.translate(0, -arm), o.translate(0, arm), p);
    }
  }

  @override
  bool shouldRepaint(covariant CyberCornersPainter old) => old.accent != accent || old.active != active;
}

/// La cabecera de un panel Cyber: el índice (`/01`) en el acento, el código técnico en mono con las letras separadas y, a la derecha, el
/// icono (opcional).
class CyberHeader extends StatelessWidget {
  const CyberHeader({super.key, required this.index, required this.code, this.glyph, this.trailing});

  /// El número del panel, sin la barra (`01`).
  final String index;

  /// El código (`SYS.TIME`).
  final String code;

  final PixelGlyph? glyph;

  /// Algo en lugar del icono (un punto de estado…).
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final mono = TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 1.4, height: 1.2);
    return Row(
      children: [
        Text('/$index', style: mono.copyWith(color: c.accent, letterSpacing: 0.6)),
        const SizedBox(width: 8),
        Expanded(child: HackText(code, maxLines: 1, overflow: TextOverflow.clip, style: mono.copyWith(color: c.ink.withValues(alpha: 0.86)))),
        if (trailing != null) trailing! else if (glyph != null) PixelIcon(glyph!, size: 18, color: c.accent),
      ],
    );
  }
}

/// El número de la sección en la que se está (`01`, `02`…), para las cabeceras CyberKyora (`/03 FINANZAS`). Lo pone `SectionHost` alrededor
/// de cada sección; fuera de una (una pantalla empujada, una prueba suelta) la cabecera lleva `//`.
class SectionIndex extends InheritedWidget {
  const SectionIndex({super.key, required this.number, required super.child});

  /// Empieza en 1.
  final int number;

  /// El número de la sección de [context] en dos cifras, o `/` si no hay (así la cabecera dice `//`).
  static String labelOf(BuildContext context) {
    final n = context.dependOnInheritedWidgetOfExactType<SectionIndex>()?.number;
    return n == null ? '/' : n.toString().padLeft(2, '0');
  }

  @override
  bool updateShouldNotify(SectionIndex old) => old.number != number;
}

/// El fondo de una barra (pestañas, segmentos) con el estilo CyberKyora: un velo translúcido (se ve el cuadro de debajo) y el filo de la
/// retícula, más vivo.
Decoration cyberBarDecoration() => BoxDecoration(color: Colors.black.withValues(alpha: 0.3), border: Border.all(color: Colors.white.withValues(alpha: 0.18)));
