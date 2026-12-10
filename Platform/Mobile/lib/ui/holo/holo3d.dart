import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

/// Los modelos del holograma en 3D (el árbol, el servidor, el cel): la misma proyección **ortográfica** que el escritorio
/// (`Platform/Desktop/kyora/ui/iso3d.py`), para que se vean iguales en los dos. x a la derecha, **y arriba**, z hacia ti; el modelo se mira
/// desde `yaw` (giro alrededor del eje vertical) y `pitch` (cuánto desde arriba), en grados. Todo es puro: se prueba sin pantalla.

/// Un punto del modelo.
typedef P3 = (double, double, double);

/// El punto visto desde `yaw` y `pitch` (grados).
P3 rotate3(P3 point, double yaw, double pitch) {
  final (x0, y0, z0) = point;
  final a = yaw * math.pi / 180, b = pitch * math.pi / 180;
  final x1 = x0 * math.cos(a) + z0 * math.sin(a);
  final z1 = -x0 * math.sin(a) + z0 * math.cos(a);
  final y2 = y0 * math.cos(b) - z1 * math.sin(b);
  final z2 = y0 * math.sin(b) + z1 * math.cos(b);
  return (x1, y2, z2);
}

/// Dónde cae en pantalla un punto del modelo (`origin` es el punto (0, 0, 0)).
Offset project3(P3 point, double scale, Offset origin, double yaw, double pitch) {
  final (x, y, _) = rotate3(point, yaw, pitch);
  return Offset(origin.dx + x * scale, origin.dy - y * scale);
}

/// Hasta dónde llegan unos puntos ya girados, en unidades del modelo.
({double left, double right, double bottom, double top}) extent3(Iterable<P3> points, double yaw, double pitch) {
  var left = double.infinity, right = -double.infinity, bottom = double.infinity, top = -double.infinity;
  for (final p in points) {
    final (x, y, _) = rotate3(p, yaw, pitch);
    left = math.min(left, x);
    right = math.max(right, x);
    bottom = math.min(bottom, y);
    top = math.max(top, y);
  }
  return (left: left, right: right, bottom: bottom, top: top);
}

/// La escala y el origen para que los puntos quepan centrados en `size`, con `pad` de aire.
({double scale, Offset origin}) fit3(Iterable<P3> points, Size size, double yaw, double pitch, {double pad = 12}) {
  final e = extent3(points, yaw, pitch);
  final scale = math.max(
    math.min((size.width - 2 * pad) / math.max(e.right - e.left, 1e-6), (size.height - 2 * pad) / math.max(e.top - e.bottom, 1e-6)),
    1.0,
  );
  return (scale: scale, origin: Offset(size.width / 2 - (e.left + e.right) / 2 * scale, size.height / 2 + (e.top + e.bottom) / 2 * scale));
}

/// Hasta dónde llegan unos puntos **en cualquier giro** (cada 15°): para un modelo que da vueltas sin cambiar de tamaño ni de sitio.
({double left, double right, double bottom, double top}) spinExtent3(Iterable<P3> points, double pitch) {
  final all = points.toList();
  var left = double.infinity, right = -double.infinity, bottom = double.infinity, top = -double.infinity;
  for (var yaw = 0.0; yaw < 360; yaw += 15) {
    final e = extent3(all, yaw, pitch);
    left = math.min(left, e.left);
    right = math.max(right, e.right);
    bottom = math.min(bottom, e.bottom);
    top = math.max(top, e.top);
  }
  return (left: left, right: right, bottom: bottom, top: top);
}

/// Como [fit3], pero para que quepa en cualquier giro (ver [spinExtent3]).
({double scale, Offset origin}) fitSpin3(Iterable<P3> points, Size size, double pitch, {double pad = 12}) {
  final e = spinExtent3(points, pitch);
  final scale = math.max(
    math.min((size.width - 2 * pad) / math.max(e.right - e.left, 1e-6), (size.height - 2 * pad) / math.max(e.top - e.bottom, 1e-6)),
    1.0,
  );
  return (scale: scale, origin: Offset(size.width / 2 - (e.left + e.right) / 2 * scale, size.height / 2 + (e.top + e.bottom) / 2 * scale));
}

/// Una esquina de una caja: los signos (-1 o 1) en x, y, z.
typedef Corner = (int, int, int);

/// Las 8 esquinas de una caja con su esquina menor en (x, y, z).
Map<Corner, P3> boxCorners(double x, double y, double z, double w, double h, double d) => {
  for (final sx in const [-1, 1])
    for (final sy in const [-1, 1])
      for (final sz in const [-1, 1]) (sx, sy, sz): (x + (sx > 0 ? w : 0), y + (sy > 0 ? h : 0), z + (sz > 0 ? d : 0)),
};

/// Cada cara: sus 4 esquinas en orden (arriba izquierda, arriba derecha, abajo derecha, abajo izquierda).
const boxFaces = <String, List<Corner>>{
  'front': [(-1, 1, 1), (1, 1, 1), (1, -1, 1), (-1, -1, 1)],
  'back': [(1, 1, -1), (-1, 1, -1), (-1, -1, -1), (1, -1, -1)],
  'right': [(1, 1, 1), (1, 1, -1), (1, -1, -1), (1, -1, 1)],
  'left': [(-1, 1, -1), (-1, 1, 1), (-1, -1, 1), (-1, -1, -1)],
  'top': [(-1, 1, -1), (1, 1, -1), (1, 1, 1), (-1, 1, 1)],
  'bottom': [(-1, -1, 1), (1, -1, 1), (1, -1, -1), (-1, -1, -1)],
};

const faceNormals = <String, P3>{
  'front': (0, 0, 1),
  'back': (0, 0, -1),
  'right': (1, 0, 0),
  'left': (-1, 0, 0),
  'top': (0, 1, 0),
  'bottom': (0, -1, 0),
};

/// Las caras de una caja que miran hacia ti desde esta vista.
List<String> visibleFaces(double yaw, double pitch) => [
  for (final MapEntry(key: name, value: normal) in faceNormals.entries)
    if (rotate3(normal, yaw, pitch).$3 > 1e-6) name,
];

/// Las 12 aristas de una caja, como pares de esquinas.
List<(Corner, Corner)> boxEdges() {
  const signs = [-1, 1];
  final corners = [for (final x in signs) for (final y in signs) for (final z in signs) (x, y, z)];
  final out = <(Corner, Corner)>[];
  for (var i = 0; i < corners.length; i++) {
    for (var j = i + 1; j < corners.length; j++) {
      final a = corners[i], b = corners[j];
      final diff = (a.$1 != b.$1 ? 1 : 0) + (a.$2 != b.$2 ? 1 : 0) + (a.$3 != b.$3 ? 1 : 0);
      if (diff == 1) out.add((a, b));
    }
  }
  return out;
}

/// El contorno convexo de unos puntos de pantalla (cadena monótona), en orden.
List<Offset> hull(Iterable<Offset> points) {
  final pts = points.toSet().toList()..sort((a, b) => a.dx != b.dx ? a.dx.compareTo(b.dx) : a.dy.compareTo(b.dy));
  if (pts.length < 3) return pts;
  double cross(Offset o, Offset a, Offset b) => (a.dx - o.dx) * (b.dy - o.dy) - (a.dy - o.dy) * (b.dx - o.dx);
  List<Offset> half(Iterable<Offset> seq) {
    final out = <Offset>[];
    for (final p in seq) {
      while (out.length > 1 && cross(out[out.length - 2], out.last, p) <= 0) {
        out.removeLast();
      }
      out.add(p);
    }
    return out..removeLast();
  }

  return [...half(pts), ...half(pts.reversed)];
}

/// ¿Está `point` dentro del polígono convexo `polygon` (en el orden de [hull])?
bool insideConvex(List<Offset> polygon, Offset point) {
  if (polygon.length < 3) return false;
  var sign = 0;
  for (var i = 0; i < polygon.length; i++) {
    final a = polygon[i], b = polygon[(i + 1) % polygon.length];
    final c = (b.dx - a.dx) * (point.dy - a.dy) - (b.dy - a.dy) * (point.dx - a.dx);
    final s = c > 0 ? 1 : (c < 0 ? -1 : 0);
    if (s == 0) continue;
    if (sign == 0) sign = s;
    if (s != sign) return false;
  }
  return true;
}

/// La matriz (para `canvas.transform`) que lleva el plano de una cara, de (0, 0) a `size`, a su paralelogramo en pantalla: así lo que va
/// dibujado en una cara (rejillas, ranuras) se pinta en plano y queda inclinado como ella.
Float64List faceTransform(Offset topLeft, Offset topRight, Offset bottomLeft, Size size) {
  final m11 = (topRight.dx - topLeft.dx) / size.width, m12 = (topRight.dy - topLeft.dy) / size.width;
  final m21 = (bottomLeft.dx - topLeft.dx) / size.height, m22 = (bottomLeft.dy - topLeft.dy) / size.height;
  return Float64List.fromList([m11, m12, 0, 0, m21, m22, 0, 0, 0, 0, 1, 0, topLeft.dx, topLeft.dy, 0, 1]);
}

/// Cuánto agranda de media una [faceTransform]: para que un trazo dibujado en el plano de la cara salga del mismo grosor en pantalla.
double transformScale(Float64List m) => math.sqrt((m[0] * m[0] + m[1] * m[1] + m[4] * m[4] + m[5] * m[5]) / 2).clamp(1e-6, double.infinity);

/// Una pasada del brillo: el grosor del trazo y su opacidad (0..1).
typedef GlowPass = (double width, double alpha);

/// Las pasadas de siempre: un halo ancho y tenue, otro medio y la arista nítida (las del escritorio).
const glowPasses = <GlowPass>[(6.0, 0.09), (3.0, 0.2), (1.1, 0.92)];

/// Traza unos segmentos con su brillo: **todos a la vez en cada pasada** (un solo trazo), sin difuminados, que es lo que cuesta.
void glowSegments(Canvas canvas, Iterable<(Offset, Offset)> segments, Color color, {List<GlowPass> passes = glowPasses, double strength = 1}) {
  final path = Path();
  for (final (a, b) in segments) {
    path
      ..moveTo(a.dx, a.dy)
      ..lineTo(b.dx, b.dy);
  }
  glowPath(canvas, path, color, passes: passes, strength: strength);
}

/// Lo mismo con un trazo ya hecho.
void glowPath(Canvas canvas, Path path, Color color, {List<GlowPass> passes = glowPasses, double strength = 1}) {
  for (final (width, alpha) in passes) {
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..strokeCap = StrokeCap.round
        ..strokeJoin = StrokeJoin.round
        ..color = color.withValues(alpha: (alpha * strength).clamp(0.0, 1.0)),
    );
  }
}

/// Un trazo por unos puntos (abierto o cerrado).
Path polyPath(List<Offset> points, {bool closed = false}) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  for (final p in points.skip(1)) {
    path.lineTo(p.dx, p.dy);
  }
  if (closed) path.close();
  return path;
}
