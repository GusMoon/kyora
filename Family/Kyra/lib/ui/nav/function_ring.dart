import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../widgets/radial_menu.dart' show RadialEntry, ReactorSpin, entryIcon;
import '../widgets/section_motion.dart';

/// Dónde cae cada función en el **anillo de funciones**: una elipse inclinada, vista en perspectiva, centrada en la pantalla. Es solo
/// geometría (sin widgets) para poder probarla.
///
/// Las funciones forman una **lista sin fin** (scroll infinito): la posición `n` (cualquier entero) muestra la función `n mod count`, y el
/// anillo enseña las [slots] posiciones más cercanas a [offset] (el desplazamiento, sin límites). El **frente** es la parte de abajo de la
/// elipse: ahí la opción se ve grande y nítida; por detrás, pequeña y tenue. Si un día hay más funciones, solo crece [count].
class RingGeometry {
  RingGeometry({required this.count, required this.size})
    : slots = math.max(count, minSlots),
      center = Offset(size.width / 2, size.height * 0.5),
      rx = size.width * 0.42 {
    ry = rx * flatten;
  }

  /// Lo mínimo de posiciones del anillo (con pocas funciones, se repiten para llenarlo).
  static const minSlots = 8;

  /// Lo aplastada que se ve la elipse (alto entre ancho): un aro inclinado.
  static const flatten = 0.38;

  /// El lado de una opción en el frente.
  static const item = 56.0;

  /// El radio del núcleo del centro.
  static const hub = 54.0;

  final int count;
  final Size size;
  final int slots;
  final Offset center;
  final double rx;
  late final double ry;

  /// El ángulo (rad) entre dos posiciones seguidas.
  double get step => 2 * math.pi / slots;

  /// La función que muestra la posición [n].
  int entryOf(int n) => count == 0 ? 0 : n % count;

  /// El ángulo de la posición [n] con el desplazamiento [offset]: el frente (abajo) es `π/2`.
  double angleOf(int n, double offset) => math.pi / 2 + (n - offset) * step;

  /// Dónde se ve la posición [n], lo cerca que está del frente ([depth]: 1 delante, 0 detrás) y su escala.
  ({Offset position, double depth, double scale}) place(int n, double offset) {
    final a = angleOf(n, offset);
    final depth = (math.sin(a) + 1) / 2;
    return (position: center + Offset(rx * math.cos(a), ry * math.sin(a)), depth: depth, scale: 0.5 + 0.5 * depth);
  }

  /// Las posiciones que se ven con el desplazamiento [offset] (una vuelta entera alrededor de él).
  Iterable<int> visible(double offset) sync* {
    final from = (offset - slots / 2).ceil();
    for (var n = from; n < from + slots; n++) {
      yield n;
    }
  }

  /// La posición que está en el frente.
  int frontOf(double offset) => offset.round();

  /// La función del frente.
  int frontEntry(double offset) => entryOf(frontOf(offset));

  /// Cuánto se desplaza el anillo al arrastrar [dx] px de lado (en el frente, el aro sigue al dedo).
  double offsetForDrag(double dx) => dx / (rx * step);

  /// La posición que toca [point], la más al frente de las que caen bajo él, o `null`.
  int? hit(Offset point, double offset) {
    int? best;
    var bestDepth = -1.0;
    for (final n in visible(offset)) {
      final p = place(n, offset);
      if ((p.position - point).distance <= item * p.scale / 2 + 6 && p.depth > bestDepth) {
        best = n;
        bestDepth = p.depth;
      }
    }
    return best;
  }

  /// ¿El punto cae en el núcleo del centro?
  bool inHub(Offset point) => (point - center).distance <= hub;

  /// ¿El punto cae dentro del anillo (o cerca)?
  bool contains(Offset point) {
    final d = point - center;
    final x = d.dx / (rx + item), y = d.dy / (ry + item);
    return x * x + y * y <= 1;
  }
}

/// El **anillo de funciones** (se abre con un pellizco): un reactor holográfico en perspectiva —tres elipses finas, una corona de marcas y una
/// red de partículas— con las funciones de Kyra (las secciones y la Configuración) repartidas por el aro, **sin fin**: arrastrando de lado se
/// recorren una y otra vez, y al soltar se asienta en una. En el núcleo, la del frente.
///
/// Tocar una opción (o el núcleo, que es la del frente) la abre ([onPick]); tocar fuera lo cierra ([onClose]). Con [closing] se deshace y
/// después avisa con [onClosed]. Las decoraciones giran solas con [ReactorSpin.enabled].
class FunctionRing extends StatefulWidget {
  const FunctionRing({super.key, required this.entries, this.currentId, required this.onPick, required this.onClose, this.closing = false, this.onClosed});

  final List<RadialEntry> entries;

  /// La sección en la que se está (se marca).
  final String? currentId;

  /// Se elige la función [index] de [entries].
  final ValueChanged<int> onPick;
  final VoidCallback onClose;
  final bool closing;
  final VoidCallback? onClosed;

  /// Lo que tarda en materializarse y en deshacerse.
  static const appear = Duration(milliseconds: 420);

  @override
  State<FunctionRing> createState() => _FunctionRingState();
}

class _FunctionRingState extends State<FunctionRing> with TickerProviderStateMixin {
  late final AnimationController _open = AnimationController(vsync: this, duration: FunctionRing.appear);
  late final AnimationController _spin = AnimationController(vsync: this, duration: ReactorSpin.period * 2);
  late final AnimationController _snap = AnimationController(vsync: this, duration: const Duration(milliseconds: 360));
  double _offset = 0;
  double _snapFrom = 0, _snapTo = 0;
  int? _lastFront;

  @override
  void initState() {
    super.initState();
    unawaited(_open.forward());
    if (ReactorSpin.enabled) unawaited(_spin.repeat());
    _snap.addListener(() => _setOffset(_snapFrom + (_snapTo - _snapFrom) * Curves.easeOutCubic.transform(_snap.value)));
  }

  @override
  void didUpdateWidget(FunctionRing old) {
    super.didUpdateWidget(old);
    if (widget.closing && !old.closing) {
      unawaited(_open.reverse().whenComplete(() {
        if (mounted) widget.onClosed?.call();
      }));
    }
  }

  @override
  void dispose() {
    _open.dispose();
    _spin.dispose();
    _snap.dispose();
    super.dispose();
  }

  void _setOffset(double value) {
    final front = value.round();
    if (_lastFront != null && front != _lastFront) unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
    _lastFront = front;
    setState(() => _offset = value);
  }

  void _settle(RingGeometry g, double velocity) {
    _snapFrom = _offset;
    _snapTo = (_offset + g.offsetForDrag(velocity) * 0.25).roundToDouble();
    unawaited(_snap.forward(from: 0));
  }

  void _tap(RingGeometry g, Offset point) {
    if (widget.closing || widget.entries.isEmpty) return;
    final n = g.inHub(point) ? g.frontOf(_offset) : g.hit(point, _offset);
    if (n != null) {
      widget.onPick(g.entryOf(n));
    } else if (!g.contains(point)) {
      widget.onClose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final g = RingGeometry(count: widget.entries.length, size: box.biggest);
        final entries = widget.entries;
        // las opciones, de atrás hacia delante; cada función lleva su clave en la posición más al frente
        final shown = [for (final n in g.visible(_offset)) (n: n, p: g.place(n, _offset))]..sort((a, b) => a.p.depth.compareTo(b.p.depth));
        final keyed = <int, int>{}; // función → la posición más al frente que la muestra
        for (final s in shown) {
          keyed[g.entryOf(s.n)] = s.n;
        }
        final front = entries.isEmpty ? null : entries[g.frontEntry(_offset)];
        return AnimatedBuilder(
          animation: Listenable.merge([_open, _spin]),
          builder: (context, _) {
            final t = Curves.easeOutCubic.transform(_open.value);
            return Opacity(
              opacity: SectionMotion.glitchOpacity(_open.value, 7).clamp(0.0, 1.0),
              child: Transform.scale(
                scale: 0.86 + 0.14 * t,
                child: GestureDetector(
                  key: const Key('function-ring'),
                  behavior: HitTestBehavior.opaque,
                  onTapUp: (d) => _tap(g, d.localPosition),
                  onHorizontalDragStart: (_) => _snap.stop(),
                  // en el frente (abajo) el aro sigue al dedo: arrastrar a la derecha lo lleva a la derecha
                  onHorizontalDragUpdate: (d) => _setOffset(_offset + g.offsetForDrag(d.delta.dx)),
                  onHorizontalDragEnd: (d) => _settle(g, d.velocity.pixelsPerSecond.dx),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CustomPaint(painter: RingPainter(geometry: g, offset: _offset, spin: _spin.value, accent: c.accent)),
                      for (final s in shown)
                        if (entries.isNotEmpty)
                          Positioned(
                            left: s.p.position.dx - RingGeometry.item * s.p.scale / 2,
                            top: s.p.position.dy - RingGeometry.item * s.p.scale / 2,
                            width: RingGeometry.item * s.p.scale,
                            height: RingGeometry.item * s.p.scale,
                            child: _RingOption(
                              key: keyed[g.entryOf(s.n)] == s.n ? Key('ring-${entries[g.entryOf(s.n)].id}') : ValueKey('ring-slot-${s.n}'),
                              entry: entries[g.entryOf(s.n)],
                              depth: s.p.depth,
                              front: s.n == g.frontOf(_offset),
                              current: entries[g.entryOf(s.n)].id == widget.currentId,
                            ),
                          ),
                      // el núcleo: la función del frente
                      if (front != null)
                        Positioned(
                          left: g.center.dx - RingGeometry.hub,
                          top: g.center.dy - RingGeometry.hub,
                          width: RingGeometry.hub * 2,
                          height: RingGeometry.hub * 2,
                          child: IgnorePointer(
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                entryIcon(front, 26, c.accent),
                                const SizedBox(height: 4),
                                Padding(
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: FittedBox(
                                    fit: BoxFit.scaleDown,
                                    child: Text(front.label.toUpperCase(), key: const Key('ring-front'), maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 13, letterSpacing: 1.2, color: c.ink)),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }
}

/// Una opción del anillo: su icono, más nítido cuanto más al frente; la del frente, encendida con el acento; la sección actual, con un filo.
class _RingOption extends StatelessWidget {
  const _RingOption({super.key, required this.entry, required this.depth, required this.front, required this.current});

  final RadialEntry entry;
  final double depth;
  final bool front;
  final bool current;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Opacity(
      opacity: (0.2 + 0.8 * depth).clamp(0.0, 1.0),
      child: Container(
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.35 * depth),
          border: Border.all(color: front ? c.accent : (current ? c.ink.withValues(alpha: 0.6) : c.accent.withValues(alpha: 0.25)), width: front ? 1.5 : 1),
        ),
        child: Center(child: FractionallySizedBox(widthFactor: 0.56, heightFactor: 0.56, child: FittedBox(child: entryIcon(entry, 30, front ? c.accent : c.ink)))),
      ),
    );
  }
}

/// El cuerpo del anillo: tres elipses finas, una corona de marcas que gira, una red de partículas dentro del aro (puntos fijos unidos con
/// líneas cortas) que se mueve con el desplazamiento, y el filo del núcleo.
class RingPainter extends CustomPainter {
  RingPainter({required this.geometry, required this.offset, required this.spin, required this.accent});

  final RingGeometry geometry;
  final double offset;
  final double spin;
  final Color accent;

  /// La red de partículas: (radio relativo, ángulo) fijos, y qué pares van unidos.
  static final List<(double, double)> _points = () {
    final r = math.Random(41);
    return [for (var i = 0; i < 220; i++) (0.62 + r.nextDouble() * 0.5, r.nextDouble() * 2 * math.pi)];
  }();
  static final List<(int, int)> _links = () {
    final out = <(int, int)>[];
    for (var i = 0; i < _points.length; i++) {
      for (var j = i + 1; j < _points.length; j++) {
        final a = _points[i], b = _points[j];
        final da = (a.$2 - b.$2).abs();
        if ((a.$1 - b.$1).abs() < 0.07 && math.min(da, 2 * math.pi - da) < 0.07) out.add((i, j));
      }
    }
    return out;
  }();

  @override
  void paint(Canvas canvas, Size size) {
    final g = geometry;
    Rect ellipse(double k) => Rect.fromCenter(center: g.center, width: g.rx * 2 * k, height: g.ry * 2 * k);
    final thin = Paint()..style = PaintingStyle.stroke..strokeWidth = 1;
    canvas.drawOval(ellipse(1.0), thin..color = accent.withValues(alpha: 0.38));
    canvas.drawOval(ellipse(1.16), thin..color = accent.withValues(alpha: 0.18));
    canvas.drawOval(ellipse(0.70), thin..color = accent.withValues(alpha: 0.14));

    // la corona de marcas, por fuera, girando despacio
    final tick = Paint()..strokeWidth = 1..color = Colors.white.withValues(alpha: 0.22);
    const ticks = 120;
    for (var k = 0; k < ticks; k++) {
      final a = 2 * math.pi * (k / ticks + spin);
      final long = k % 10 == 0;
      final p1 = g.center + Offset(g.rx * 1.22 * math.cos(a), g.ry * 1.22 * math.sin(a));
      final p2 = g.center + Offset(g.rx * (long ? 1.30 : 1.26) * math.cos(a), g.ry * (long ? 1.30 : 1.26) * math.sin(a));
      canvas.drawLine(p1, p2, tick);
    }

    // la red de partículas: gira con el desplazamiento (y un poco sola), más viva por delante
    final turn = -offset * g.step - spin * 2 * math.pi * 0.5;
    Offset at(int i) {
      final (r, a) = _points[i];
      return g.center + Offset(g.rx * r * math.cos(a + turn), g.ry * r * math.sin(a + turn));
    }

    double front(int i) => (math.sin(_points[i].$2 + turn) + 1) / 2;
    final link = Paint()..strokeWidth = 0.6;
    for (final (i, j) in _links) {
      link.color = Colors.white.withValues(alpha: 0.05 + 0.18 * front(i));
      canvas.drawLine(at(i), at(j), link);
    }
    final dot = Paint();
    for (var i = 0; i < _points.length; i++) {
      final f = front(i);
      dot.color = Color.lerp(Colors.white, accent, 0.4)!.withValues(alpha: 0.15 + 0.6 * f);
      canvas.drawCircle(at(i), 0.6 + 1.0 * f, dot);
    }

    // el filo del núcleo
    canvas.drawCircle(g.center, RingGeometry.hub, Paint()..style = PaintingStyle.stroke..strokeWidth = 1.2..color = accent.withValues(alpha: 0.6));
    canvas.drawCircle(g.center, RingGeometry.hub, Paint()..color = Colors.black.withValues(alpha: 0.35));
  }

  @override
  bool shouldRepaint(covariant RingPainter old) => old.offset != offset || old.spin != spin || old.accent != accent || old.geometry.size != geometry.size || old.geometry.count != geometry.count;
}
