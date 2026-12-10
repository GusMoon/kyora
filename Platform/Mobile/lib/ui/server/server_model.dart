import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo3d.dart';
import '../holo/holo_icons.dart';
import '../holo/model_parts.dart';

/// El modelo del **servidor**, el mismo que en el escritorio (`Platform/Desktop/kyora/ui/server_model.py`): una torre abierta en piezas
/// sobre un proyector de anillos, con **cuatro módulos, uno por categoría** (Imágenes, Audio, Videos, Documentos) separados para que se vea lo
/// que llevan dentro, unidos por cables y rieles, y cada uno con su rótulo (nombre, cuántos archivos y cuánto ocupan). En la escena se mira
/// siempre desde el mismo sitio; de fondo (con algo abierto) da vueltas despacio (`spin`). Al entrar, los módulos salen juntos y se separan
/// (`spread`). Tocar un módulo (o su rótulo) lo elige.
///
/// La geometría (encaje, contorno de cada módulo, qué hay bajo el dedo) son funciones puras: se prueban sin pantalla.
enum ServerModule { images, audio, video, docs }

const serverModuleName = {ServerModule.images: 'Imágenes', ServerModule.audio: 'Audio', ServerModule.video: 'Videos', ServerModule.docs: 'Documentos'};
const serverModuleCode = {ServerModule.images: 'IMG-01', ServerModule.audio: 'AUD-02', ServerModule.video: 'VID-03', ServerModule.docs: 'DOC-04'};
const serverModuleGlyph = {ServerModule.images: HoloGlyph.image, ServerModule.audio: HoloGlyph.audio, ServerModule.video: HoloGlyph.video, ServerModule.docs: HoloGlyph.file};

/// Lo que guarda un módulo: cuántos archivos, cuántos bytes y qué parte del total.
typedef ModuleStats = ({int count, int bytes, double share});

/// Desde dónde se mira (grados), como en el escritorio.
const serverYaw = -34.0, serverPitch = 22.0;

const _w = 3.0, _d = 1.9, _h = 0.42;
const _first = 0.72, _step = 1.3;
const _railX = 1.68, _railZ = 1.12;
const _cables = [(-0.75, -0.35), (-0.45, -0.35), (0.45, -0.35), (0.75, -0.35)];
const _ring = 2.5;
const _bays = 10;
const _segments = 12;
const _frontSize = Size(300, 46), _sideSize = Size(220, 46), _topSize = Size(300, 220);

/// Arriba del todo (donde acaban los rieles).
const serverTopY = _first + 3 * _step + _h / 2;

/// El alto de un rótulo.
const serverLabelHeight = 44.0;

/// El centro de un módulo: Imágenes arriba del todo.
double moduleY(ServerModule m) => _first + (ServerModule.values.length - 1 - m.index) * _step;

/// Las 8 esquinas de un módulo centrado en (0, cy, 0).
Map<Corner, P3> moduleCorners(double cy) => {
  for (final sx in const [-1, 1])
    for (final sy in const [-1, 1])
      for (final sz in const [-1, 1]) (sx, sy, sz): (sx * _w / 2, cy + sy * _h / 2, sz * _d / 2),
};

List<P3> ringPoints(double radius, {double y = 0, int count = 96}) => [
  for (var i = 0; i < count; i++) (radius * math.cos(2 * math.pi * i / count), y, radius * math.sin(2 * math.pi * i / count)),
];

Offset _project(P3 p, double scale, Offset origin, [double yaw = serverYaw]) => project3(p, scale, origin, yaw, serverPitch);

final List<P3> _outline = [
  ...ringPoints(_ring),
  for (final sx in const [-1, 1])
    for (final sz in const [-1, 1]) (sx * _railX, serverTopY + 0.12, sz * _railZ),
];

/// Hasta dónde llega todo el modelo ya girado (en unidades). Con `spin`, lo que ocupa en cualquier giro.
({double left, double right, double bottom, double top}) serverBounds({double yaw = serverYaw, bool spin = false}) =>
    spin ? spinExtent3(_outline, serverPitch) : extent3(_outline, yaw, serverPitch);

/// El ancho de los rótulos en un hueco de `width`.
double serverLabelWidth(double width) => math.min(math.max(width * 0.27, 118.0), 176.0);

/// Dónde cae cada cosa del modelo en un hueco: la escala, el origen, el contorno de cada módulo, de dónde sale la línea de su rótulo y el
/// rótulo (que alternan de lado). Sin rótulos (`labels: false`), el modelo ocupa todo el hueco.
class ServerPlan {
  const ServerPlan({
    required this.scale,
    required this.origin,
    required this.shapes,
    required this.anchors,
    required this.labels,
    required this.right,
    required this.withLabels,
    this.yaw = serverYaw,
  });

  final double scale;
  final Offset origin;
  final Map<ServerModule, List<Offset>> shapes;
  final Map<ServerModule, Offset> anchors;
  final Map<ServerModule, Rect> labels;
  final Map<ServerModule, bool> right;
  final bool withLabels;

  /// Desde dónde se mira (grados).
  final double yaw;

  Offset at(P3 p) => _project(p, scale, origin, yaw);
}

/// Con `spin`, el encaje sirve para cualquier giro (el modelo da vueltas sin cambiar de tamaño ni de sitio).
ServerPlan serverPlan(Size size, {bool labels = true, double yaw = serverYaw, bool spin = false}) {
  final e = serverBounds(yaw: yaw, spin: spin);
  final wide = labels ? serverLabelWidth(size.width) : 0.0;
  final room = labels ? size.width - wide * 1.35 : size.width - 16;
  final scale = math.max(math.min(room / (e.right - e.left), (size.height - 12) / (e.top - e.bottom)), 1.0);
  final origin = Offset(size.width / 2 - (e.left + e.right) / 2 * scale, size.height / 2 + (e.top + e.bottom) / 2 * scale);
  final shapes = <ServerModule, List<Offset>>{}, anchors = <ServerModule, Offset>{}, rects = <ServerModule, Rect>{}, right = <ServerModule, bool>{};
  for (final m in ServerModule.values) {
    final y = moduleY(m);
    shapes[m] = hull([for (final p in moduleCorners(y).values) _project(p, scale, origin, yaw)]);
    final onRight = m.index.isEven;
    final anchor = _project(onRight ? (_w / 2, y, -_d / 4) : (-_w / 2, y, _d / 2), scale, origin, yaw);
    final top = (anchor.dy - serverLabelHeight * 0.7).clamp(0.0, math.max(size.height - serverLabelHeight, 0.0)).toDouble();
    rects[m] = Rect.fromLTWH(onRight ? size.width - wide : 0, top, wide, serverLabelHeight);
    anchors[m] = anchor;
    right[m] = onRight;
  }
  return ServerPlan(scale: scale, origin: origin, shapes: shapes, anchors: anchors, labels: rects, right: right, withLabels: labels, yaw: yaw);
}

/// El módulo (o el rótulo) bajo `pos`, o `null`. El de arriba tapa al de abajo.
ServerModule? pickModule(ServerPlan plan, Offset pos) {
  for (final m in ServerModule.values) {
    if ((plan.withLabels && plan.labels[m]!.contains(pos)) || insideConvex(plan.shapes[m]!, pos)) return m;
  }
  return null;
}

/// Cuánto baja en pantalla un módulo mientras se despliega (0 ya desplegado): todos salen del de abajo, casi juntos, y suben a su sitio.
double gatherOffset(ServerPlan plan, ServerModule m, double spread) {
  final lowest = moduleY(ServerModule.values.last);
  final packed = lowest + (moduleY(m) - lowest) * 0.42;
  final here = plan.at((0, moduleY(m), 0)).dy;
  final there = plan.at((0, packed, 0)).dy;
  return (there - here) * (1 - spread);
}

/// Cuántos compartimentos se encienden para una parte (0..1) de `n`: con algo, al menos uno.
int litSegments(double share, int n) => share <= 0 ? 0 : (share * n).round().clamp(1, n);

/// Pinta el servidor. `spread` (si se da) lo despliega; `selected` enciende un módulo y apaga los demás; `spin` (de 0 a 1, una vuelta) lo
/// hace girar, sin rótulos.
class ServerModelPainter extends CustomPainter {
  ServerModelPainter({
    required this.color,
    required this.text,
    this.stats = const {},
    this.selected,
    this.spread,
    this.labels = true,
    this.spin,
  }) : super(repaint: Listenable.merge([?spread, ?spin]));

  final Color color;

  /// El color de las letras de los rótulos.
  final Color text;
  final Map<ServerModule, ModuleStats> stats;
  final ServerModule? selected;
  final Animation<double>? spread;
  final bool labels;
  final Animation<double>? spin;

  Color _ink(double alpha255, [double strength = 1]) => color.withValues(alpha: (alpha255 * strength / 255).clamp(0.0, 1.0));

  Paint _stroke(Color c, [double width = 1]) => Paint()
    ..style = PaintingStyle.stroke
    ..strokeWidth = width
    ..color = c;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final turning = spin != null;
    final plan = serverPlan(size, labels: labels && !turning, yaw: turning ? serverYaw + 360 * spin!.value : serverYaw, spin: turning);
    final s = spread?.value ?? 1.0;
    _projector(canvas, plan);
    final whole = s >= 0.999;
    if (whole) _rails(canvas, plan, front: false);
    var below = 0.0;
    for (final m in ServerModule.values.reversed) {
      if (whole) {
        _cablesBetween(canvas, plan, below, moduleY(m) - _h / 2);
        _module(canvas, plan, m);
      } else {
        canvas.save();
        canvas.translate(0, gatherOffset(plan, m, s));
        _module(canvas, plan, m);
        canvas.restore();
      }
      below = moduleY(m) + _h / 2;
    }
    if (whole) {
      _rails(canvas, plan, front: true);
      _scan(canvas, plan);
    }
    if (plan.withLabels && s > 0.6) {
      final fade = ((s - 0.6) / 0.4).clamp(0.0, 1.0);
      for (final m in ServerModule.values) {
        _label(canvas, plan, m, fade);
      }
    }
  }

  // ---------- el proyector ----------

  void _projector(Canvas canvas, ServerPlan plan) {
    final at = plan.at;
    final outer = [for (final p in ringPoints(_ring)) at(p)];
    final box = Rect.fromPoints(
      Offset(outer.map((o) => o.dx).reduce(math.min), outer.map((o) => o.dy).reduce(math.min)),
      Offset(outer.map((o) => o.dx).reduce(math.max), outer.map((o) => o.dy).reduce(math.max)),
    );
    canvas.drawOval(
      box,
      Paint()..shader = RadialGradient(colors: [_ink(80), _ink(24), _ink(0)], stops: const [0, 0.65, 1]).createShader(box),
    );
    final top = at((0, serverTopY, 0)).dy;
    final inset = box.width * 0.16;
    final beam = Path()
      ..moveTo(box.left + inset, box.center.dy)
      ..lineTo(box.right - inset, box.center.dy)
      ..lineTo(box.right - inset * 1.8, top)
      ..lineTo(box.left + inset * 1.8, top)
      ..close();
    canvas.drawPath(beam, Paint()..shader = LinearGradient(begin: Alignment.bottomCenter, end: Alignment.topCenter, colors: [_ink(34), _ink(0)]).createShader(Rect.fromLTRB(box.left, top, box.right, box.center.dy)));
    canvas.drawPath(polyPath(outer, closed: true), _stroke(_ink(150)));
    // las marcas del anillo: largas cada 5, más fuertes cada 10
    final ticks = ringPoints(_ring - 0.07, count: 120), long = ringPoints(_ring - 0.18, count: 120), short = ringPoints(_ring - 0.12, count: 120);
    final strong = Path(), faint = Path();
    for (var i = 0; i < 120; i++) {
      final a = at(ticks[i]), b = at(i % 5 == 0 ? long[i] : short[i]);
      (i % 10 == 0 ? strong : faint)
        ..moveTo(a.dx, a.dy)
        ..lineTo(b.dx, b.dy);
    }
    canvas.drawPath(strong, _stroke(_ink(150)));
    canvas.drawPath(faint, _stroke(_ink(60)));
    final dashed = [for (final p in ringPoints(_ring - 0.42)) at(p)];
    final dashes = Path();
    for (var i = 0; i < dashed.length; i += 4) {
      dashes
        ..moveTo(dashed[i].dx, dashed[i].dy)
        ..lineTo(dashed[(i + 2) % dashed.length].dx, dashed[(i + 2) % dashed.length].dy);
    }
    canvas.drawPath(dashes, _stroke(_ink(100)));
    canvas.drawPath(polyPath([for (final p in ringPoints(_ring - 0.8)) at(p)], closed: true), _stroke(_ink(100)));
    final arc = [for (final p in ringPoints(_ring + 0.09)) at(p)];
    final arcs = Path();
    for (final start in const [6, 38, 70]) {
      arcs.addPath(polyPath(arc.sublist(start, start + 11)), Offset.zero);
    }
    canvas.drawPath(arcs, _stroke(_ink(220), 2.4)..strokeCap = StrokeCap.round);
  }

  // ---------- rieles y cables ----------

  void _rails(Canvas canvas, ServerPlan plan, {required bool front}) {
    final line = _stroke(_ink(front ? 80 : 54));
    final node = Paint()..color = _ink(front ? 190 : 120);
    for (final sx in const [-1, 1]) {
      for (final sz in const [-1, 1]) {
        if ((rotate3((sx * _railX, 0, sz * _railZ), plan.yaw, serverPitch).$3 > 0) != front) continue;
        final foot = plan.at((sx * _railX, 0, sz * _railZ));
        final head = plan.at((sx * _railX, serverTopY + 0.12, sz * _railZ));
        _dashed(canvas, foot, head, line);
        for (final m in ServerModule.values) {
          final n = plan.at((sx * _railX, moduleY(m), sz * _railZ));
          canvas.drawRect(Rect.fromCenter(center: n, width: 3, height: 3), node);
        }
      }
    }
  }

  static void _dashed(Canvas canvas, Offset a, Offset b, Paint paint, {double dash = 4, double gap = 3}) {
    final length = (b - a).distance;
    if (length <= 0) return;
    final dir = (b - a) / length;
    final path = Path();
    for (var t = 0.0; t < length; t += dash + gap) {
      final from = a + dir * t, to = a + dir * math.min(t + dash, length);
      path
        ..moveTo(from.dx, from.dy)
        ..lineTo(to.dx, to.dy);
    }
    canvas.drawPath(path, paint);
  }

  void _cablesBetween(Canvas canvas, ServerPlan plan, double bottom, double top) {
    final line = _stroke(_ink(74));
    final knot = Paint()..color = _ink(180);
    for (final (x, z) in _cables) {
      final a = plan.at((x, bottom, z)), b = plan.at((x, top, z));
      canvas.drawLine(a, b, line);
      final mid = (a + b) / 2;
      canvas.drawRect(Rect.fromCenter(center: mid, width: 3, height: 5), knot);
    }
  }

  // ---------- los módulos ----------

  double _strength(ServerModule m) => m == selected ? 1.2 : (selected != null ? 0.55 : 0.82);

  /// Cada cara que se puede ver: qué se dibuja en ella (el frente, un lado con rejillas o el interior, arriba), su tamaño en su plano y su
  /// relleno. Detrás va como un lado.
  static const _faces = <String, (String, Size, double)>{
    'front': ('front', _frontSize, 30),
    'back': ('side', _frontSize, 22),
    'right': ('side', _sideSize, 18),
    'left': ('side', _sideSize, 18),
    'top': ('top', _topSize, 24),
  };

  void _module(Canvas canvas, ServerPlan plan, ServerModule m) {
    final strength = _strength(m);
    Color ink(double a) => _ink(a, strength);
    final pts = {for (final e in moduleCorners(moduleY(m)).entries) e.key: plan.at(e.value)};
    final faces = [for (final name in visibleFaces(plan.yaw, serverPitch)) if (_faces.containsKey(name)) name];
    final seen = <(Corner, Corner)>{};
    for (final name in faces) {
      final quad = boxFaces[name]!;
      for (var i = 0; i < 4; i++) {
        seen.add(_ordered(quad[i], quad[(i + 1) % 4]));
      }
    }
    // las aristas de detrás, apenas
    final hidden = Path();
    for (final (a, b) in boxEdges()) {
      if (seen.contains(_ordered(a, b))) continue;
      hidden
        ..moveTo(pts[a]!.dx, pts[a]!.dy)
        ..lineTo(pts[b]!.dx, pts[b]!.dy);
    }
    canvas.drawPath(hidden, _stroke(ink(50)));
    for (final name in faces) {
      final quad = boxFaces[name]!;
      final (kind, faceSize, fill) = _faces[name]!;
      final polygon = polyPath([for (final s in quad) pts[s]!], closed: true);
      canvas.drawPath(polygon, Paint()..color = const Color(0x70000000));
      canvas.drawPath(polygon, Paint()..color = ink(fill * (m == selected ? 2.2 : 1)));
      final t = faceTransform(pts[quad[0]]!, pts[quad[1]]!, pts[quad[3]]!, faceSize);
      canvas.save();
      canvas.transform(t);
      _details(canvas, m, kind, faceSize, 1 / transformScale(t), ink);
      canvas.restore();
    }
    glowSegments(canvas, [for (final (a, b) in seen) (pts[a]!, pts[b]!)], color, strength: strength);
    final dot = Paint()..color = ink(255);
    for (final c in {for (final (a, b) in seen) ...[a, b]}) {
      canvas.drawCircle(pts[c]!, 1.4, dot);
    }
  }

  static (Corner, Corner) _ordered(Corner a, Corner b) {
    int cmp(Corner x, Corner y) => x.$1 != y.$1 ? x.$1 - y.$1 : (x.$2 != y.$2 ? x.$2 - y.$2 : x.$3 - y.$3);
    return cmp(a, b) <= 0 ? (a, b) : (b, a);
  }

  /// Lo dibujado en el plano de una cara (`px`: lo que mide un píxel de pantalla en ese plano, para que las líneas salgan finas).
  void _details(Canvas canvas, ServerModule m, String face, Size size, double px, Color Function(double) ink) {
    Paint line(double alpha, [double width = 1]) => _stroke(ink(alpha), width * px);
    canvas.drawRect(Rect.fromLTWH(6, 5, size.width - 12, size.height - 10), line(60));
    switch (face) {
      case 'side':
        final vents = Path();
        for (var x = 18.0; x < size.width - 60; x += 11) {
          vents
            ..moveTo(x, size.height - 11)
            ..lineTo(x + 9, 11);
        }
        canvas.drawPath(vents, line(90));
        canvas.drawRect(Rect.fromLTWH(size.width - 46, 12, 14, size.height - 24), line(90));
        canvas.drawRect(Rect.fromLTWH(size.width - 26, 12, 14, size.height - 24), line(90));
      case 'top':
        _inside(canvas, m, line, ink);
      default:
        _front(canvas, m, line, ink);
    }
  }

  void _inside(Canvas canvas, ServerModule m, Paint Function(double, [double]) line, Color Function(double) ink) {
    switch (m) {
      case ServerModule.images:
        for (var col = 0; col < 6; col++) {
          for (var row = 0; row < 3; row++) {
            final chip = Rect.fromLTWH(30 + col * 42.0, 34 + row * 56.0, 30, 38);
            canvas.drawRect(chip, line(120));
            canvas.drawRect(chip.deflate(9), Paint()..color = ink(46));
          }
        }
        for (var row = 0; row < 3; row++) {
          canvas.drawLine(Offset(14, 53 + row * 56.0), Offset(286, 53 + row * 56.0), line(70));
        }
      case ServerModule.audio:
        for (final cx in const [72.0, 228.0]) {
          final center = Offset(cx, 110);
          for (final (radius, alpha) in const [(58.0, 190.0), (44.0, 90.0), (26.0, 150.0)]) {
            canvas.drawCircle(center, radius, line(alpha));
          }
          canvas.drawCircle(center, 9, Paint()..color = ink(90));
        }
        canvas.drawPath(
          polyPath([for (var i = 0; i < 13; i++) Offset(132 + i * 3.0, 110 + math.sin(i * 1.15) * (6 + 30 * math.pow(math.sin(math.pi * i / 12), 2)))]),
          line(200, 1.2),
        );
      case ServerModule.video:
        for (final cx in const [82.0, 218.0]) {
          final center = Offset(cx, 110);
          canvas.drawCircle(center, 64, line(190));
          canvas.drawCircle(center, 52, line(80));
          final spokes = Path();
          for (var i = 0; i < 6; i++) {
            final a = math.pi * i / 3;
            spokes
              ..moveTo(cx + 16 * math.cos(a), 110 + 16 * math.sin(a))
              ..lineTo(cx + 52 * math.cos(a), 110 + 52 * math.sin(a));
          }
          canvas.drawPath(spokes, line(80));
          canvas.drawCircle(center, 16, line(170));
        }
        canvas.drawLine(const Offset(82, 46), const Offset(218, 46), line(150));
        canvas.drawLine(const Offset(82, 174), const Offset(218, 174), line(150));
      case ServerModule.docs:
        for (var i = 0; i < 5; i++) {
          final plate = Rect.fromLTWH(34 + i * 10.0, 22 + i * 37.0, 206, 28);
          canvas.drawRect(plate, Paint()..color = ink(22 + i * 5.0));
          canvas.drawRect(plate, line(180));
          canvas.drawLine(Offset(plate.left + 14, plate.center.dy), Offset(plate.right - 60, plate.center.dy), line(90));
          canvas.drawRect(Rect.fromLTWH(plate.right - 40, plate.top + 8, 26, 12), line(90));
        }
    }
  }

  /// El frente: su icono, su código y los compartimentos, encendidos según lo que ocupa.
  void _front(Canvas canvas, ServerModule m, Paint Function(double, [double]) line, Color Function(double) ink) {
    final glyph = glyphPath(serverModuleGlyph[m]!);
    canvas.save();
    canvas.translate(14, 11);
    canvas.drawPath(glyph.stroke, line(255, 1.8)..strokeCap = StrokeCap.round);
    if (glyph.fill != null) canvas.drawPath(glyph.fill!, Paint()..color = ink(255));
    canvas.restore();
    final code = TextPainter(
      text: TextSpan(text: serverModuleCode[m], style: Holo.mono(size: 15, color: ink(235), weight: FontWeight.w700, spacing: 0.4)),
      textDirection: TextDirection.ltr,
    )..layout();
    code.paint(canvas, Offset(46, 23 - code.height / 2));
    final lit = litSegments(stats[m]?.share ?? 0, _bays);
    for (var i = 0; i < _bays; i++) {
      final bay = Rect.fromLTWH(118 + i * 17.0, 10, 12, 26);
      if (i < lit) canvas.drawRect(Rect.fromLTRB(bay.left + 2, bay.top + 8, bay.right - 2, bay.bottom - 2), Paint()..color = ink(210));
      canvas.drawRect(bay, line(i < lit ? 190 : 90));
      canvas.drawRect(Rect.fromLTWH(bay.left + 4, bay.top + 3, 4, 3), Paint()..color = ink(i < lit ? 255 : 80));
    }
  }

  // ---------- el barrido y los rótulos ----------

  void _scan(Canvas canvas, ServerPlan plan) {
    final shape = Path();
    for (final polygon in plan.shapes.values) {
      shape.addPolygon(polygon, true);
    }
    final box = shape.getBounds();
    canvas.save();
    canvas.clipPath(shape);
    final lines = Path();
    for (var y = box.top; y < box.bottom; y += 4) {
      lines
        ..moveTo(box.left, y)
        ..lineTo(box.right, y);
    }
    canvas.drawPath(lines, _stroke(_ink(30)));
    canvas.restore();
  }

  void _label(Canvas canvas, ServerPlan plan, ServerModule m, double fade) {
    final lit = m == selected;
    final strength = (lit ? 1.2 : (selected != null ? 0.6 : 0.9)) * fade;
    Color ink(double a) => _ink(a, strength);
    final rect = plan.labels[m]!, anchor = plan.anchors[m]!, onRight = plan.right[m]!;
    final near = onRight ? rect.left : rect.right;
    final lineY = rect.top + serverLabelHeight * 0.7;
    final elbow = onRight ? math.max(near - 14, anchor.dx) : math.min(near + 14, anchor.dx);
    canvas.drawPath(polyPath([anchor, Offset(elbow, lineY), Offset(near, lineY)]), _stroke(ink(200)));
    canvas.drawCircle(anchor, 3, _stroke(ink(200)));
    if (lit) {
      final shape = RRect.fromRectAndRadius(rect, const Radius.circular(8));
      canvas.drawRRect(shape, Paint()..color = ink(52));
      canvas.drawRRect(shape, _stroke(ink(210)));
    }
    final inner = rect.deflate(7);
    final align = onRight ? TextAlign.left : TextAlign.right;
    final stats = this.stats[m];
    final count = stats?.count ?? 0;
    void write(String value, TextStyle style, double top) {
      final painter = TextPainter(text: TextSpan(text: value, style: style), textDirection: TextDirection.ltr, textAlign: align, maxLines: 1, ellipsis: '…')
        ..layout(minWidth: inner.width, maxWidth: inner.width);
      painter.paint(canvas, Offset(inner.left, top));
    }

    final nameColor = (lit ? text : color).withValues(alpha: fade.clamp(0.0, 1.0));
    write(serverModuleName[m]!.toUpperCase(), Holo.label(size: 10, color: nameColor, spacing: 1.2, glow: false), inner.top - 1);
    write(
      '$count ${count == 1 ? 'ARCHIVO' : 'ARCHIVOS'} · ${humanSize(stats?.bytes ?? 0)}',
      Holo.mono(size: 9.5, color: text.withValues(alpha: (lit ? 0.92 : 0.78) * fade)),
      inner.top + 13,
    );
    final width = math.min(inner.width, 110.0);
    final left = onRight ? inner.left : inner.right - width;
    final bars = litSegments(stats?.share ?? 0, _segments);
    final step = width / _segments;
    for (var i = 0; i < _segments; i++) {
      canvas.drawRect(Rect.fromLTWH(left + i * step, inner.bottom - 3, step - 2, 3), Paint()..color = ink(i < bars ? 235 : 60));
    }
  }

  @override
  bool shouldRepaint(covariant ServerModelPainter old) =>
      old.color != color ||
      old.text != text ||
      old.selected != selected ||
      old.labels != labels ||
      old.spread != spread ||
      old.spin != spin ||
      !_sameStats(old.stats, stats);

  static bool _sameStats(Map<ServerModule, ModuleStats> a, Map<ServerModule, ModuleStats> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);
}

// ---------------------------------------------------------------- el teléfono

/// Desde dónde se mira el teléfono (la vista de la PC y el servidor pequeño del escritorio).
const phoneYaw = -32.0, phonePitch = 20.0;

/// El **teléfono** en piezas (las del escritorio): de pie sobre una base, con la pantalla, sus filas de apps, el altavoz y la cámara, y tres
/// carpetas flotando a su lado unidas a la pantalla.
final List<ModelPart> phoneParts = () {
  const f = 0.15; // la cara de la pantalla
  final parts = <ModelPart>[
    // las carpetas, detrás y a la derecha (se pintan primero)
    for (var i = 2; i >= 0; i--) ...[
      Box(1.35, 0.75 + i * 0.9, -0.75, 1.05, 0.1, 0.8, fill: 20, edge: 0.8),
      Box(1.35, 0.85 + i * 0.9, -0.75, 0.42, 0.07, 0.32, fill: 26, edge: 0.7),
      Line([(0.86, 1.6 + i * 0.55, 0.0), (1.35, 0.8 + i * 0.9, -0.35)], alpha: 110),
    ],
    const Box(-1.35, -0.14, -0.8, 2.7, 0.14, 1.6, fill: 16), // la base
    const Box(-0.85, 0.0, -0.14, 1.7, 3.5, 0.28, fill: 26), // el cuerpo
    const Line([(-0.72, 0.36, f), (0.72, 0.36, f), (0.72, 3.1, f), (-0.72, 3.1, f)], closed: true, alpha: 200, glow: true),
    for (var r = 0; r < 4; r++)
      for (var col = 0; col < 3; col++)
        Line(
          [
            (-0.55 + col * 0.42, 2.85 - r * 0.5, f),
            (-0.25 + col * 0.42, 2.85 - r * 0.5, f),
            (-0.25 + col * 0.42, 2.55 - r * 0.5, f),
            (-0.55 + col * 0.42, 2.55 - r * 0.5, f),
          ],
          closed: true,
          alpha: 130,
        ),
    const Line([(-0.25, 3.3, f), (0.25, 3.3, f)], alpha: 170),
    const Line([(-0.3, 0.2, f), (0.3, 0.2, f)], alpha: 140),
    const Dots([(0.5, 3.3, f)], radius: 1.8),
  ];
  return parts;
}();

/// Pinta el teléfono encajado en su hueco (más fuerte si está elegido). Con `spin` (de 0 a 1, una vuelta) da vueltas sobre su base.
class PhoneModelPainter extends CustomPainter {
  PhoneModelPainter({required this.color, this.active = false, this.spin}) : super(repaint: spin);

  final Color color;
  final bool active;
  final Animation<double>? spin;

  static final List<P3> _points = partPoints(phoneParts);

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final turning = spin;
    final yaw = turning == null ? phoneYaw : phoneYaw + 360 * turning.value;
    final (:scale, :origin) = turning == null ? fitParts(phoneParts, size, phoneYaw, phonePitch, pad: 10) : fitSpin3(_points, size, phonePitch, pad: 10);
    paintParts(canvas, phoneParts, (p) => project3(p, scale, origin, yaw, phonePitch), color, yaw, phonePitch, strength: active ? 1.2 : 0.85);
  }

  @override
  bool shouldRepaint(covariant PhoneModelPainter old) => old.color != color || old.active != active || old.spin != spin;
}
