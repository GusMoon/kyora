import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../holo/holo3d.dart';
import '../holo/holo_floor.dart';
import '../holo/model_parts.dart';

/// El **árbol de Navidad** del inicio, el mismo que el del escritorio (`Platform/Desktop/kyora/ui/desk_models.py`): conos de alambre verdes
/// apilados, una guirnalda roja y otra dorada en espiral, esferas rojas y doradas, la estrella y, abajo, el proyector del holograma con el
/// tronco y la maceta. Gira solo, despacio (una vuelta cada 20 s), y se puede girar con el dedo.

/// Se mira casi de frente, un poco desde arriba.
const treePitch = 14.0;

/// Cada piso: (altura de la base, radio, altura de la punta).
const treeTiers = [(0.55, 1.62, 2.55), (1.72, 1.32, 3.55), (2.82, 1.02, 4.5), (3.82, 0.7, 5.35)];

/// Los picos del borde de cada piso.
const treeRim = 20;

/// La altura de la estrella.
const treeTop = 5.62;

/// Los colores del árbol (lo único que no va en el color del holograma: es Navidad).
enum TreeInk {
  green(Color(0xFF3FDC8E)),
  red(Color(0xFFFF4D5E)),
  gold(Color(0xFFFFD36B));

  const TreeInk(this.color);
  final Color color;
}

/// Una línea del árbol: sus puntos, su color, su opacidad (0..255, como en el escritorio) y si brilla.
class TreeStroke {
  const TreeStroke(this.points, this.ink, this.alpha, this.glow);

  final List<P3> points;
  final TreeInk ink;
  final double alpha;
  final bool glow;
}

/// El borde dentado de un piso: picos (en el radio) y huecos (más adentro y algo más altos).
List<P3> treeRimPoints(double base, double radius) => [
  for (var i = 0; i <= treeRim; i++)
    (
      (i.isEven ? radius : radius * 0.78) * math.cos(2 * math.pi * i / treeRim),
      base + (i.isEven ? 0.0 : 0.18),
      (i.isEven ? radius : radius * 0.78) * math.sin(2 * math.pi * i / treeRim),
    ),
];

/// El radio del árbol a la altura `y`, por fuera.
double _silhouette(double y) {
  final base = treeTiers.first.$1, top = treeTiers.last.$3;
  return treeTiers.first.$2 * ((top - y) / (top - base)).clamp(0.0, 1.0);
}

/// Una guirnalda que sube dando vueltas pegada a los conos.
List<P3> _spiral(double turns, double start, double end, {double phase = 0, int steps = 120}) => [
  for (var k = 0; k <= steps; k++)
    () {
      final t = k / steps;
      final y = start + (end - start) * t;
      final r = _silhouette(y) * 0.96 + 0.04;
      final a = 2 * math.pi * turns * t + phase;
      return (r * math.cos(a), y, r * math.sin(a));
    }(),
];

/// Las líneas del árbol, en coordenadas del modelo (el eje es x = z = 0): ramas en verde, una guirnalda roja y otra dorada más fina.
final List<TreeStroke> treeStrokes = () {
  final out = <TreeStroke>[];
  for (final (base, radius, tip) in treeTiers) {
    final rim = treeRimPoints(base, radius);
    out.add(TreeStroke(rim, TreeInk.green, 220, true));
    for (var i = 0; i < treeRim; i += 2) {
      final a = 2 * math.pi * i / treeRim + 0.35;
      out.add(TreeStroke([rim[i], (radius * 0.22 * math.cos(a), tip - 0.18, radius * 0.22 * math.sin(a))], TreeInk.green, 95, false));
    }
  }
  out.add(const TreeStroke([(0.0, 0.55, 0.0), (0.0, treeTop - 0.3, 0.0)], TreeInk.green, 60, false));
  out.add(TreeStroke(_spiral(4.5, 0.85, 4.75), TreeInk.red, 235, true));
  out.add(TreeStroke(_spiral(4.5, 1.05, 4.95, phase: math.pi), TreeInk.gold, 170, false));
  return out;
}();

/// Las esferas: en los huecos de cada piso, alternando rojo y dorado.
final List<(P3, TreeInk)> treeBaubles = () {
  final out = <(P3, TreeInk)>[];
  for (var n = 0; n < treeTiers.length; n++) {
    final (base, radius, _) = treeTiers[n];
    final rim = treeRimPoints(base, radius);
    var k = 0;
    for (var i = 1 + n % 2; i < treeRim; i += 4) {
      final (x, y, z) = rim[i];
      out.add(((x * 1.12, y - 0.12, z * 1.12), (k + n).isEven ? TreeInk.red : TreeInk.gold));
      k++;
    }
  }
  return out;
}();

/// El tronco y la maceta (dorados).
const treeBase = <ModelPart>[Box(-0.2, 0.0, -0.2, 0.4, 0.58, 0.4, fill: 30), Box(-0.6, -0.42, -0.6, 1.2, 0.42, 1.2, fill: 18, edge: 0.8)];

/// Un cilindro que envuelve el árbol gire como gire: encajarlo en el hueco hace que el árbol nunca se salga.
final List<P3> _fitRing = [
  for (var i = 0; i < 16; i++)
    for (final y in const [-0.6, treeTop + 0.5]) (1.75 * math.cos(2 * math.pi * i / 16), y, 1.75 * math.sin(2 * math.pi * i / 16)),
];

/// La escala y el origen del árbol en un hueco de `size` (no depende del giro).
({double scale, Offset origin}) treeFit(Size size) => fit3(_fitRing, size, 0, treePitch, pad: 10);

/// ¿Está `point` del lado que mira hacia ti con el árbol girado `yaw` grados?
bool treeFront(P3 point, double yaw) => rotate3(point, yaw, treePitch).$3 >= 0;

/// Los tramos del árbol, agrupados por cómo se pintan (mismo color, opacidad y brillo): así cada fotograma son pocos trazos.
final List<({TreeInk ink, double alpha, bool glow, List<(P3, P3, P3)> segments})> _groups = () {
  final byKey = <(TreeInk, double, bool), List<(P3, P3, P3)>>{};
  for (final s in treeStrokes) {
    final list = byKey.putIfAbsent((s.ink, s.alpha, s.glow), () => []);
    for (var i = 0; i + 1 < s.points.length; i++) {
      final a = s.points[i], b = s.points[i + 1];
      list.add((a, b, ((a.$1 + b.$1) / 2, (a.$2 + b.$2) / 2, (a.$3 + b.$3) / 2)));
    }
  }
  return [for (final e in byKey.entries) (ink: e.key.$1, alpha: e.key.$2, glow: e.key.$3, segments: e.value)];
}();

/// Cuántos tramos tiene el árbol (las pruebas lo comparan con el escritorio).
int get treeSegmentCount => _groups.fold(0, (n, g) => n + g.segments.length);

/// Pinta el árbol en `size` girado `yaw` grados: lo de atrás tenue y sin brillo, lo de delante encendido. `holo` es el color del proyector.
void paintTree(Canvas canvas, Size size, double yaw, Color holo) {
  if (size.isEmpty) return;
  final (:scale, :origin) = treeFit(size);
  Offset at(P3 p) => project3(p, scale, origin, yaw, treePitch);
  _paintBase(canvas, scale, origin, holo);
  for (final front in const [false, true]) {
    for (final g in _groups) {
      final path = Path();
      var any = false;
      for (final (a, b, mid) in g.segments) {
        if (treeFront(mid, yaw) != front) continue;
        final pa = at(a), pb = at(b);
        path
          ..moveTo(pa.dx, pa.dy)
          ..lineTo(pb.dx, pb.dy);
        any = true;
      }
      if (!any) continue;
      final alpha = g.alpha / 255;
      if (front && g.glow) {
        glowPath(canvas, path, g.ink.color, passes: [(5.0, alpha * 0.1), (2.4, alpha * 0.24), (1.15, alpha)]);
      } else {
        canvas.drawPath(
          path,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1
            ..color = g.ink.color.withValues(alpha: alpha * (front ? 1.0 : 0.35)),
        );
      }
    }
    final radius = math.max(scale * 0.075, 2.2);
    for (final (point, ink) in treeBaubles) {
      if (treeFront(point, yaw) != front) continue;
      final c = at(point);
      final a = front ? 1.0 : 0.35;
      canvas.drawCircle(c, radius * 2.4, Paint()..color = ink.color.withValues(alpha: 0.25 * a));
      canvas.drawCircle(c, radius, Paint()..color = ink.color.withValues(alpha: a));
    }
  }
  _paintStar(canvas, at((0.0, treeTop, 0.0)), math.max(scale * 0.36, 8.0), TreeInk.gold.color);
}

/// El proyector bajo el árbol (anillos del holograma) y el tronco con su maceta, en dorado. No gira.
void _paintBase(Canvas canvas, double scale, Offset origin, Color holo) {
  Offset at(P3 p) => project3(p, scale, origin, 0, treePitch);
  List<Offset> ring(double radius) => [for (var i = 0; i < 72; i++) at((radius * math.cos(2 * math.pi * i / 72), -0.42, radius * math.sin(2 * math.pi * i / 72)))];
  for (final (radius, alpha) in const [(2.0, 150.0), (1.6, 70.0), (1.15, 110.0)]) {
    canvas.drawPath(
      polyPath(ring(radius), closed: true),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = holo.withValues(alpha: alpha / 255),
    );
  }
  paintParts(canvas, treeBase, at, TreeInk.gold.color, 0, treePitch);
}

void _paintStar(Canvas canvas, Offset c, double r, Color color) {
  final points = [
    for (var i = 0; i < 10; i++)
      Offset(c.dx + (i.isEven ? r : r * 0.42) * math.sin(math.pi * i / 5), c.dy - (i.isEven ? r : r * 0.42) * math.cos(math.pi * i / 5)),
  ];
  final star = polyPath(points, closed: true);
  canvas.drawPath(star, Paint()..color = color.withValues(alpha: 90 / 255));
  glowPath(canvas, star, color, passes: const [(7.0, 0.12), (3.0, 0.31), (1.3, 1.0)]);
}

/// El árbol sobre el suelo del holograma. Gira solo (salvo con las animaciones del teléfono apagadas, o con [autoSpin] en `false`: las
/// pruebas) y se puede girar arrastrando a los lados. Con el inicio tapado por una sección deja de girar (lo para el `TickerMode` del
/// contenedor).
class HomeTree extends StatefulWidget {
  const HomeTree({super.key});

  /// Si gira solo. Las pruebas lo apagan para toda la suite (`test/flutter_test_config.dart`): algo que no para nunca no deja «asentarse»
  /// a la pantalla.
  static bool autoSpin = true;

  /// Una vuelta entera (la misma velocidad que en el escritorio).
  static const period = Duration(seconds: 20);

  /// Lo que gira por cada píxel arrastrado (grados).
  static const degreesPerPixel = 0.6;

  /// El giro con el que empieza.
  static const startYaw = 20.0;

  @override
  State<HomeTree> createState() => HomeTreeState();
}

class HomeTreeState extends State<HomeTree> with SingleTickerProviderStateMixin {
  late final AnimationController _spin = AnimationController(vsync: this, duration: HomeTree.period);
  final ValueNotifier<double> _dragged = ValueNotifier(0);

  /// El giro del árbol ahora (grados).
  double get yaw => HomeTree.startYaw + _spin.value * 360 + _dragged.value;

  /// Si está girando solo.
  bool get spinning => _spin.isAnimating;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (HomeTree.autoSpin && !still) {
      if (!_spin.isAnimating) _spin.repeat();
    } else {
      _spin.stop();
    }
  }

  @override
  void dispose() {
    _spin.dispose();
    _dragged.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final holo = context.colors.accent;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragUpdate: (d) => _dragged.value += d.delta.dx * HomeTree.degreesPerPixel,
      child: HoloFloor(
        anchor: const Alignment(0, 0.66),
        horizon: 0.5,
        child: RepaintBoundary(
          child: CustomPaint(
            key: const Key('home-tree'),
            painter: _TreePainter(this, holo, Listenable.merge([_spin, _dragged])),
            size: Size.infinite,
          ),
        ),
      ),
    );
  }
}

class _TreePainter extends CustomPainter {
  _TreePainter(this.state, this.holo, Listenable repaint) : super(repaint: repaint);

  final HomeTreeState state;
  final Color holo;

  /// Lo alto del hueco del árbol: su base cae sobre el halo del suelo (a 0,83 del alto, el `anchor` del suelo).
  static const height = 0.9;

  @override
  void paint(Canvas canvas, Size size) => paintTree(canvas, Size(size.width, size.height * height), state.yaw, holo);

  @override
  bool shouldRepaint(covariant _TreePainter old) => old.holo != holo || old.state != state;
}
