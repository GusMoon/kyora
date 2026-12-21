import 'package:clock/clock.dart';
import 'package:flutter/widgets.dart';

/// Mira, **sin quitarle los toques a nadie** (solo escucha: no retrasa los toques de lo de dentro como haría un reconocedor de doble toque),
/// si se toca dos veces seguidas casi en el mismo sitio sobre [child], y avisa con [onDoubleTap] y dónde fue (en la pantalla). Un arrastre,
/// un toque largo o dos dedos no cuentan. Con [enabled] en `false` no hace nada.
class DoubleTapListener extends StatefulWidget {
  const DoubleTapListener({super.key, required this.child, required this.onDoubleTap, this.enabled = true});

  final Widget child;
  final ValueChanged<Offset> onDoubleTap;
  final bool enabled;

  /// Lo que puede pasar entre los dos toques, lo que puede durar cada uno y lo que se puede mover el dedo (y separarse los dos toques).
  static const between = Duration(milliseconds: 300);
  static const press = Duration(milliseconds: 250);
  static const slop = 24.0;

  @override
  State<DoubleTapListener> createState() => _DoubleTapListenerState();
}

class _DoubleTapListenerState extends State<DoubleTapListener> {
  final _down = <int, (Offset, DateTime)>{};

  /// El primer toque (dónde y cuándo se levantó), si lo hay.
  (Offset, DateTime)? _first;

  /// Cuándo (con `clock`: en las pruebas es el reloj falso).
  DateTime get _now => clock.now();

  /// Dónde va el dedo: si se mueve más de la cuenta, ya no es un toque.
  void _onMove(PointerMoveEvent e) {
    final down = _down[e.pointer];
    if (down != null && (e.position - down.$1).distance > DoubleTapListener.slop) _down.remove(e.pointer);
  }

  void _onDown(PointerDownEvent e) {
    _down[e.pointer] = (e.position, _now);
    if (_down.length > 1) _first = null; // dos dedos: no es un doble toque
  }

  void _onUp(PointerUpEvent e) {
    final down = _down.remove(e.pointer);
    if (down == null) {
      _first = null; // fue un arrastre
      return;
    }
    if (!widget.enabled || _down.isNotEmpty) return;
    final (at, since) = down;
    final now = _now;
    final tap = (e.position - at).distance <= DoubleTapListener.slop && now.difference(since) <= DoubleTapListener.press;
    if (!tap) {
      _first = null;
      return;
    }
    final first = _first;
    if (first != null && now.difference(first.$2) <= DoubleTapListener.between + DoubleTapListener.press && (e.position - first.$1).distance <= DoubleTapListener.slop * 2) {
      _first = null;
      widget.onDoubleTap(e.position);
    } else {
      _first = (e.position, now);
    }
  }

  void _onCancel(PointerCancelEvent e) {
    _down.remove(e.pointer);
    _first = null;
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _onDown,
    onPointerMove: _onMove,
    onPointerUp: _onUp,
    onPointerCancel: _onCancel,
    child: widget.child,
  );
}
