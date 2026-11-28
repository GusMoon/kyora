import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

import '../../theme.dart';
import '../cyber/cyber_occupancy.dart';
import 'section_motion.dart';

/// El **crecer de la ficha** de Merida (su *View Transition*): al elegir una sección, lo que se ve crece desde el rectángulo de la ficha
/// elegida ([from]) hasta llenar toda la pantalla en [SectionMotion.morph] (260 ms) con la curva `cubic-bezier(0.2, 0.8, 0.2, 1)`.
///
/// Igual que en Merida, **el contenido no se estira**: va a tamaño completo, anclado arriba a la izquierda, y lo único que crece es la
/// ventana que lo recorta (con los puntitos de sus esquinas). Sin [from] o con la animación completa no hace nada y deja pasar [child] tal cual.
class TileMorph extends StatefulWidget {
  const TileMorph({super.key, required this.animation, required this.from, required this.child});

  final Animation<double> animation;

  /// La ficha de la que sale, en las coordenadas de este widget. Sin ella no hay crecimiento.
  final Rect? from;
  final Widget child;

  @override
  State<TileMorph> createState() => _TileMorphState();
}

class _TileMorphState extends State<TileMorph> {
  /// La ventana que se ve, en pantalla, para los cuadros del fondo (`OccupancyClip`): así no se encienden fuera de ella mientras crece.
  final ValueNotifier<Rect?> _window = ValueNotifier(null);

  @override
  void dispose() {
    _window.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final animation = widget.animation;
    return OccupancyClip(
      screenRect: _window,
      child: AnimatedBuilder(
        animation: animation,
        child: widget.child,
        builder: (context, body) {
          final from = widget.from;
          // siempre la misma estructura (si cambiara a mitad, la sección perdería su estado)
          if (from == null || animation.value >= 1) {
            _window.value = null;
            return ClipRect(clipper: const _MorphClip(null), child: body);
          }
          final t = SectionMotion.morphCurve.transform(animation.value.clamp(0.0, 1.0));
          return LayoutBuilder(
            builder: (context, box) {
              final rect = Rect.lerp(from, Offset.zero & box.biggest, t)!;
              return Stack(
                fit: StackFit.expand,
                children: [
                  _WindowReporter(rect: rect, window: _window, child: ClipRect(clipper: _MorphClip(rect), child: body)),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

/// Apunta en [window], al pintarse, dónde queda [rect] en la pantalla.
class _WindowReporter extends SingleChildRenderObjectWidget {
  const _WindowReporter({required this.rect, required this.window, super.child});

  final Rect rect;
  final ValueNotifier<Rect?> window;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderWindowReporter(rect, window);

  @override
  void updateRenderObject(BuildContext context, _RenderWindowReporter renderObject) {
    renderObject
      ..rect = rect
      ..window = window;
  }
}

class _RenderWindowReporter extends RenderProxyBox {
  _RenderWindowReporter(this._rect, this.window);

  Rect _rect;
  Rect get rect => _rect;
  set rect(Rect value) {
    if (value == _rect) return;
    _rect = value;
    markNeedsPaint();
  }

  ValueNotifier<Rect?> window;

  @override
  void paint(PaintingContext context, Offset offset) {
    window.value = MatrixUtils.transformRect(getTransformTo(null), rect);
    super.paint(context, offset);
  }
}

class _MorphClip extends CustomClipper<Rect> {
  const _MorphClip(this.rect);

  final Rect? rect;

  @override
  Rect getClip(Size size) => rect ?? Offset.zero & size;

  @override
  bool shouldReclip(covariant _MorphClip old) => old.rect != rect;
}
