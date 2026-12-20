import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import 'deck_math.dart';

/// Dónde cayó un toque en el disco de delante: el tercio izquierdo, el centro o el tercio derecho.
enum DiscZone { left, center, right }

/// La **ruleta de discos** de Music: los álbumes en un **anillo horizontal en 3D**. El de delante, grande y de frente; los demás se van a
/// los lados y hacia atrás, más pequeños, inclinados y en sombra. Deslizar a los lados gira el anillo (con inercia, y se detiene en un
/// disco); tocar un disco de atrás lo trae delante. Los toques en el disco de delante se reparten por zonas ([DiscZone]).
class DiscRing extends StatefulWidget {
  const DiscRing({
    super.key,
    required this.count,
    required this.front,
    required this.discBuilder,
    required this.onFront,
    required this.onTapFront,
    required this.onLongPressFront,
    this.speed = 1,
  });

  final int count;

  /// El disco que debe quedar delante (si cambia desde fuera, el anillo gira hasta él).
  final int front;

  /// El disco `index`, de lado `size` (`front`: es el de delante).
  final Widget Function(BuildContext context, int index, double size, bool front) discBuilder;

  /// Quedó delante otro disco.
  final ValueChanged<int> onFront;
  final ValueChanged<DiscZone> onTapFront;
  final VoidCallback onLongPressFront;

  /// La sensibilidad al arrastrar (Config › Música): 1 es lo normal.
  final double speed;

  @override
  State<DiscRing> createState() => _DiscRingState();
}

class _DiscRingState extends State<DiscRing> with SingleTickerProviderStateMixin {
  late double _pos = widget.front.toDouble();
  late final AnimationController _settle = AnimationController.unbounded(vsync: this)..addListener(() => setState(() => _pos = _settle.value));
  bool _dragging = false;

  int get _n => widget.count;
  int get _frontNow => DeckMath.frontOf(_pos, _n);

  @override
  void didUpdateWidget(DiscRing old) {
    super.didUpdateWidget(old);
    if (_n == 0) return;
    if (widget.front != _frontNow && !_dragging && !_settle.isAnimating) _goTo(widget.front);
  }

  @override
  void dispose() {
    _settle.dispose();
    super.dispose();
  }

  /// Gira hasta el disco `index` por el camino más corto.
  void _goTo(int index) {
    var away = (index - _pos) % _n;
    if (away > _n / 2) away -= _n;
    _animate(_pos + away);
  }

  void _animate(double target) {
    _settle.value = _pos;
    _settle.animateTo(target.roundToDouble(), duration: Holo.medium, curve: Curves.easeOutCubic).whenComplete(() {
      if (!mounted) return;
      final front = _frontNow;
      if (front != widget.front) widget.onFront(front);
    });
  }

  double get _pixels => DeckMath.pixelsFor(widget.speed.clamp(0.3, 3.0));

  @override
  Widget build(BuildContext context) {
    if (_n == 0) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, box) {
        final size = math.min(box.maxHeight * 0.80, box.maxWidth * 0.56);
        final radius = math.min(DeckMath.radiusFor(_n, size), box.maxWidth * 0.40);
        final center = Offset(box.maxWidth / 2, box.maxHeight / 2 + size * 0.04);
        final front = _frontNow;
        final ring = GestureScope.of(context);
        // de atrás hacia delante
        final order = [for (var i = 0; i < _n; i++) i]..sort((a, b) => math.cos(DeckMath.angleOf(a, _pos, _n)).compareTo(math.cos(DeckMath.angleOf(b, _pos, _n))));
        return GestureDetector(
          key: const Key('music-ring'),
          behavior: HitTestBehavior.opaque,
          onHorizontalDragStart: !ring.isOn(Gesture.ringSwipe)
              ? null
              : (_) {
                  _settle.stop();
                  _dragging = true;
                },
          onHorizontalDragUpdate: !ring.isOn(Gesture.ringSwipe) ? null : (d) => setState(() => _pos -= d.delta.dx / _pixels),
          onHorizontalDragEnd: !ring.isOn(Gesture.ringSwipe)
              ? null
              : (d) {
                  _dragging = false;
                  _animate(DeckMath.settleAt(_pos, d.primaryVelocity ?? 0, pixels: _pixels));
                },
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              for (final i in order)
                () {
                  final a = DeckMath.angleOf(i, _pos, _n);
                  final depth = (math.cos(a) + 1) / 2; // 1 delante, 0 detrás
                  final scale = 0.5 + 0.5 * depth;
                  final side = size * scale;
                  final x = center.dx + math.sin(a) * radius - side / 2;
                  final y = center.dy - (1 - depth) * size * 0.16 - side / 2;
                  final isFront = i == front && !_dragging && !_settle.isAnimating;
                  final disc = widget.discBuilder(context, i, side, i == front);
                  return Positioned(
                    key: ValueKey('disc-slot-$i'),
                    left: x,
                    top: y,
                    width: side,
                    height: side,
                    child: Transform(
                      alignment: Alignment.center,
                      transform: Matrix4.identity()
                        ..setEntry(3, 2, 0.0012)
                        ..rotateY(-a.clamp(-1.1, 1.1) * 0.75),
                      child: GestureDetector(
                        key: Key('disc-$i'),
                        behavior: HitTestBehavior.opaque,
                        onTapUp: (d) {
                          if (!isFront) {
                            if (ring.isOn(Gesture.ringSwipe)) _goTo(i);
                            return;
                          }
                          final third = side / 3;
                          widget.onTapFront(d.localPosition.dx < third ? DiscZone.left : (d.localPosition.dx > side - third ? DiscZone.right : DiscZone.center));
                        },
                        onLongPress: isFront && ring.isOn(Gesture.discHold) ? widget.onLongPressFront : null,
                        child: CustomPaint(foregroundPainter: _ShadePainter((1 - depth) * 0.72), child: disc),
                      ),
                    ),
                  );
                }(),
            ],
          ),
        );
      },
    );
  }
}

/// La sombra de un disco lejos de delante: un círculo negro translúcido encima.
class _ShadePainter extends CustomPainter {
  _ShadePainter(this.fade);

  final double fade;

  @override
  void paint(Canvas canvas, Size size) {
    if (fade <= 0.01) return;
    canvas.drawCircle(size.center(Offset.zero), size.shortestSide / 2, Paint()..color = Colors.black.withValues(alpha: fade));
  }

  @override
  bool shouldRepaint(_ShadePainter old) => old.fade != fade;
}

/// Un **disco** con el estilo de Kyora: vinilo oscuro con surcos finos del acento, el canto luminoso y, en el centro, la etiqueta redonda con
/// la portada del álbum y el agujero del eje. Con [spin] gira (la etiqueta y los surcos; el brillo de encima se queda quieto). Con
/// [progress], el arco del avance de la canción por fuera del canto.
class HoloDisc extends StatelessWidget {
  const HoloDisc({super.key, required this.size, this.file, this.url, this.spin, this.position, this.total = Duration.zero, this.playing = false});

  final double size;
  final String? file;
  final String? url;

  /// Las vueltas (0 → 1 = una vuelta); `null` = quieto.
  final Animation<double>? spin;

  /// Por dónde va la canción (de [total]); `null` = sin arco.
  final ValueListenable<Duration>? position;
  final Duration total;

  /// Es el álbum que suena (el canto brilla más).
  final bool playing;

  /// Lo que ocupa la etiqueta, del diámetro del disco.
  static const label = 0.42;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final labelSide = size * label * 0.86;
    final placeholder = DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(colors: [c.accent.withValues(alpha: 0.55), Holo.deep]),
      ),
      child: Center(child: HoloIcon(HoloGlyph.music, size: labelSide * 0.4, color: c.ink.withValues(alpha: 0.85), glow: false)),
    );
    final cache = (labelSide * 2.5).round().clamp(64, 512);
    final image = file != null
        ? Image.file(File(file!), fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: cache, errorBuilder: (_, _, _) => placeholder)
        : url != null
        ? Image.network(url!, fit: BoxFit.cover, gaplessPlayback: true, cacheWidth: cache, errorBuilder: (_, _, _) => placeholder)
        : placeholder;
    final record = Stack(
      alignment: Alignment.center,
      children: [
        CustomPaint(size: Size.square(size), painter: _GroovesPainter(accent: c.accent)),
        SizedBox(width: labelSide, height: labelSide, child: ClipOval(child: image)),
      ],
    );
    final turning = spin;
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        foregroundPainter: _GlossPainter(accent: c.accent, playing: playing),
        child: Stack(
          alignment: Alignment.center,
          children: [
            turning == null ? record : RotationTransition(turns: turning, child: record),
            if (position != null)
              Positioned.fill(
                child: RepaintBoundary(
                  child: ValueListenableBuilder<Duration>(
                    valueListenable: position!,
                    builder: (context, at, _) => CustomPaint(
                      key: const Key('disc-progress'),
                      painter: _ProgressPainter(value: total.inMilliseconds <= 0 ? 0 : at.inMilliseconds / total.inMilliseconds, accent: c.accent),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// El vinilo: el disco oscuro y sus surcos (anillos finos del acento, con alguna banda más marcada entre pistas).
class _GroovesPainter extends CustomPainter {
  _GroovesPainter({required this.accent});

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 * 0.94;
    canvas.drawCircle(
      center,
      r,
      Paint()..shader = RadialGradient(colors: [const Color(0xFF0B1424), const Color(0xFF05080F), Color.lerp(const Color(0xFF05080F), accent, 0.10)!], stops: const [0.0, 0.8, 1.0]).createShader(Rect.fromCircle(center: center, radius: r)),
    );
    final groove = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.7;
    final inner = r * HoloDisc.label / 0.94 * 0.55;
    var i = 0;
    for (var g = inner; g < r - 2; g += math.max(2.2, r / 46)) {
      final band = i % 9 == 8;
      groove.color = accent.withValues(alpha: band ? 0.26 : (i.isEven ? 0.10 : 0.05));
      canvas.drawCircle(center, g, groove);
      i++;
    }
    // una marca en la etiqueta para que se note el giro
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: inner * 0.98),
      -0.4,
      0.8,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = accent.withValues(alpha: 0.6),
    );
  }

  @override
  bool shouldRepaint(_GroovesPainter old) => old.accent != accent;
}

/// Lo que no gira: el canto luminoso, el brillo de la luz y el agujero del eje.
class _GlossPainter extends CustomPainter {
  _GlossPainter({required this.accent, required this.playing});

  final Color accent;
  final bool playing;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 * 0.94;
    final rect = Rect.fromCircle(center: center, radius: r);
    // el brillo: dos gajos de luz en diagonal
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..shader = SweepGradient(
          colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.10), Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: 0.07), Colors.white.withValues(alpha: 0)],
          stops: const [0.05, 0.13, 0.22, 0.55, 0.63, 0.72],
        ).createShader(rect),
    );
    // el canto
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = playing ? 7 : 5
        ..color = accent.withValues(alpha: playing ? 0.35 : 0.18)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 5),
    );
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: playing ? 0.95 : 0.6),
    );
    // el eje
    canvas.drawCircle(center, r * 0.045, Paint()..color = Holo.deep);
    canvas.drawCircle(
      center,
      r * 0.045,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = accent.withValues(alpha: 0.7),
    );
  }

  @override
  bool shouldRepaint(_GlossPainter old) => old.accent != accent || old.playing != playing;
}

/// El avance de la canción: un arco fino por fuera del canto, con un punto en la cabeza.
class _ProgressPainter extends CustomPainter {
  _ProgressPainter({required this.value, required this.accent});

  final double value;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final r = size.shortestSide / 2 * 0.985;
    final rect = Rect.fromCircle(center: center, radius: r);
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = accent.withValues(alpha: 0.14),
    );
    if (value <= 0) return;
    final sweep = 2 * math.pi * value.clamp(0.0, 1.0);
    canvas.drawArc(
      rect,
      -math.pi / 2,
      sweep,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4
        ..strokeCap = StrokeCap.round
        ..color = accent,
    );
    final head = center + Offset(math.cos(-math.pi / 2 + sweep), math.sin(-math.pi / 2 + sweep)) * r;
    canvas.drawCircle(head, 4, Paint()..color = accent.withValues(alpha: 0.3));
    canvas.drawCircle(head, 2.3, Paint()..color = Colors.white);
  }

  @override
  bool shouldRepaint(_ProgressPainter old) => old.value != value || old.accent != accent;
}
