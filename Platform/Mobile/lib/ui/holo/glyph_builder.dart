import 'dart:math' as math;
import 'dart:ui';

/// Lo que se necesita para dibujar un icono de trazo en una cuadrícula de 24 × 24: líneas, polígonos, círculos, arcos y rectángulos
/// redondeados, más lo que va relleno (puntos y triángulos). El resultado es lo que pintan `HoloGlyphPainter` y `HoloShapePainter`.
class GlyphBuilder {
  /// El trazo.
  final Path p = Path();
  Path? _fill;

  Path get fill => _fill ??= Path();

  void rrect(double l, double t, double r, double b, [double radius = 2]) => p.addRRect(RRect.fromLTRBR(l, t, r, b, Radius.circular(radius)));

  void line(double x1, double y1, double x2, double y2) => p
    ..moveTo(x1, y1)
    ..lineTo(x2, y2);

  void poly(List<double> xy, {bool close = false}) {
    p.moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      p.lineTo(xy[i], xy[i + 1]);
    }
    if (close) p.close();
  }

  void circle(double x, double y, double r) => p.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

  void oval(double l, double t, double r, double b) => p.addOval(Rect.fromLTRB(l, t, r, b));

  /// Un punto relleno.
  void dot(double x, double y, [double r = 1.1]) => fill.addOval(Rect.fromCircle(center: Offset(x, y), radius: r));

  /// Un polígono relleno.
  void solid(List<double> xy) {
    fill.moveTo(xy[0], xy[1]);
    for (var i = 2; i < xy.length; i += 2) {
      fill.lineTo(xy[i], xy[i + 1]);
    }
    fill.close();
  }

  /// Un arco: desde `startDeg` (0 = a la derecha, 90 = abajo) y `sweepDeg` grados en el sentido de las agujas del reloj.
  void arc(double x, double y, double r, double startDeg, double sweepDeg) =>
      p.addArc(Rect.fromCircle(center: Offset(x, y), radius: r), startDeg * math.pi / 180, sweepDeg * math.pi / 180);

  ({Path stroke, Path? fill}) build() => (stroke: p, fill: _fill);
}
