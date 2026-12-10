import 'dart:ui';

import 'holo3d.dart';

/// Las piezas con las que se hacen los modelos del holograma (el cel, la base del árbol…), las mismas que en el escritorio
/// (`Platform/Desktop/kyora/ui/desk_models.py`): cajas, líneas y puntos en coordenadas del modelo.
sealed class ModelPart {
  const ModelPart();
}

/// Una caja con su esquina menor en (x, y, z). `fill` es la opacidad del relleno de sus caras (0..255, como en el escritorio) y `edge` la
/// fuerza de sus aristas.
class Box extends ModelPart {
  const Box(this.x, this.y, this.z, this.w, this.h, this.d, {this.fill = 22, this.edge = 1.0});

  final double x, y, z, w, h, d;
  final double fill;
  final double edge;

  Map<Corner, P3> get corners => boxCorners(x, y, z, w, h, d);
}

/// Una línea por unos puntos; con `glow`, con su brillo.
class Line extends ModelPart {
  const Line(this.points, {this.closed = false, this.alpha = 170, this.glow = false});

  final List<P3> points;
  final bool closed;
  final double alpha;
  final bool glow;
}

/// Unos puntos de luz (LED, esferas). Sin `color`, el del holograma.
class Dots extends ModelPart {
  const Dots(this.points, {this.radius = 1.8, this.alpha = 230, this.color});

  final List<P3> points;
  final double radius;
  final double alpha;
  final Color? color;
}

/// Todos los puntos de unas piezas (para encajarlas o saber dónde se pueden tocar).
List<P3> partPoints(Iterable<ModelPart> parts) => [
  for (final part in parts)
    ...switch (part) {
      Box() => part.corners.values,
      Line(:final points) => points,
      Dots(:final points) => points,
    },
];

/// Las pasadas del brillo de las aristas de las cajas (las del escritorio: 16, 44 y 225 sobre 255).
const _boxEdgePasses = <GlowPass>[(4.0, 0.063), (2.2, 0.17), (1.0, 0.88)];

/// Pinta unas piezas en orden: las cajas tapan lo de detrás con su cuerpo oscuro y llevan las aristas con brillo. `at` lleva un punto del
/// modelo a la pantalla y `color` es el del holograma (con `strength` de fuerza).
void paintParts(Canvas canvas, Iterable<ModelPart> parts, Offset Function(P3) at, Color color, double yaw, double pitch, {double strength = 1}) {
  Color ink(double alpha255) => color.withValues(alpha: (alpha255 / 255 * strength).clamp(0.0, 1.0));
  final faces = visibleFaces(yaw, pitch);
  for (final part in parts) {
    switch (part) {
      case Box():
        final pts = {for (final e in part.corners.entries) e.key: at(e.value)};
        final edges = <(Corner, Corner)>{};
        for (final name in faces) {
          final quad = boxFaces[name]!;
          final polygon = polyPath([for (final s in quad) pts[s]!], closed: true);
          canvas.drawPath(polygon, Paint()..color = const Color(0x82000000));
          canvas.drawPath(polygon, Paint()..color = ink(part.fill * (name == 'top' ? 1.3 : 1.0)));
          for (var i = 0; i < 4; i++) {
            final a = quad[i], b = quad[(i + 1) % 4];
            edges.add(_ordered(a, b));
          }
        }
        glowSegments(canvas, [for (final (a, b) in edges) (pts[a]!, pts[b]!)], color, passes: _boxEdgePasses, strength: strength * part.edge);
      case Line():
        final path = polyPath([for (final p in part.points) at(p)], closed: part.closed);
        if (part.glow) {
          final a = part.alpha / 255;
          glowPath(canvas, path, color, passes: [(5.0, a * 0.1), (2.4, a * 0.25), (1.1, a)], strength: strength);
        } else {
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = 1
              ..color = ink(part.alpha),
          );
        }
      case Dots():
        final base = part.color ?? color;
        for (final p in part.points) {
          final c = at(p);
          canvas.drawCircle(c, part.radius * 2.3, Paint()..color = base.withValues(alpha: (part.alpha * 0.28 / 255 * strength).clamp(0.0, 1.0)));
          canvas.drawCircle(c, part.radius, Paint()..color = base.withValues(alpha: (part.alpha / 255 * strength).clamp(0.0, 1.0)));
        }
    }
  }
}

/// Una arista con sus dos esquinas siempre en el mismo orden (para no pintarla dos veces).
(Corner, Corner) _ordered(Corner a, Corner b) {
  int cmp(Corner x, Corner y) => x.$1 != y.$1 ? x.$1 - y.$1 : (x.$2 != y.$2 ? x.$2 - y.$2 : x.$3 - y.$3);
  return cmp(a, b) <= 0 ? (a, b) : (b, a);
}

/// La escala y el origen para que unas piezas quepan centradas en `size`.
({double scale, Offset origin}) fitParts(Iterable<ModelPart> parts, Size size, double yaw, double pitch, {double pad = 8}) =>
    fit3(partPoints(parts), size, yaw, pitch, pad: pad);
