import 'dart:async';

import 'package:flutter/widgets.dart';

/// Reconoce lo que hacen **dos dedos que cambian de distancia**: juntarse (un **pellizco**, como para «minimizar») o separarse (un **zoom**,
/// como para «agrandar»). Es solo cuentas, sin widgets, para poder probarlo: se le da la posición de los dos dedos cada vez que se mueven y
/// avisa **una vez** cuando ya se juntaron (o separaron) bastante, con el punto medio entre ellos.
class PinchTracker {
  /// Lo que tiene que encogerse la distancia entre los dedos (la final entre la inicial) para que cuente.
  static const ratio = 0.6;

  /// La distancia inicial mínima (px): dos dedos casi juntos no son un pellizco.
  static const minStart = 80.0;

  double? _start;
  bool _done = false;

  /// Se olvida todo (se levantó un dedo o se puso otro).
  void reset() {
    _start = null;
    _done = false;
  }

  /// Los dos dedos están en [a] y [b]. Devuelve el punto medio si con esto el pellizco ya está hecho (solo la primera vez).
  Offset? add(Offset a, Offset b) {
    final d = (a - b).distance;
    final start = _start ??= d;
    if (_done || start < minStart) return null;
    if (d / start > ratio) return null;
    _done = true;
    return (a + b) / 2;
  }
}

/// Como [PinchTracker], pero para dos dedos que **se separan** (el zoom que abre las apps).
class ZoomTracker {
  /// Lo que tiene que crecer la distancia entre los dedos (la final entre la inicial) para que cuente.
  static const ratio = 1.6;

  /// Lo que tienen que separarse como mínimo (px): un temblor de dos dedos juntos no es un zoom.
  static const minGrowth = 70.0;

  double? _start;
  bool _done = false;

  void reset() {
    _start = null;
    _done = false;
  }

  /// Los dos dedos están en [a] y [b]. Devuelve el punto medio si con esto el zoom ya está hecho (solo la primera vez).
  Offset? add(Offset a, Offset b) {
    final d = (a - b).distance;
    final start = _start ??= d;
    if (_done || d - start < minGrowth || d / start < ratio) return null;
    _done = true;
    return (a + b) / 2;
  }
}

/// Mira, sin quitarle los toques a nadie (solo escucha), los gestos de navegación de **dos dedos** sobre [child]: juntarlos ([onPinch]: las
/// funciones), separarlos ([onZoom]: las apps) y **dejarlos quietos** un momento ([onHold]: los comandos de voz). Cada gesto avisa una sola
/// vez por toque; con tres dedos o más no se mira nada. Con [enabled] en `false` no hace nada.
class NavGestureDetector extends StatefulWidget {
  const NavGestureDetector({super.key, required this.child, this.onPinch, this.onZoom, this.onHold, this.enabled = true});

  final Widget child;
  final ValueChanged<Offset>? onPinch;
  final ValueChanged<Offset>? onZoom;
  final ValueChanged<Offset>? onHold;
  final bool enabled;

  /// Lo que hay que dejar quietos los dos dedos, y lo que se pueden mover sin dejar de estar «quietos» (px).
  static const hold = Duration(milliseconds: 450);
  static const holdSlop = 12.0;

  @override
  State<NavGestureDetector> createState() => _NavGestureDetectorState();
}

class _NavGestureDetectorState extends State<NavGestureDetector> {
  final _pinch = PinchTracker();
  final _zoom = ZoomTracker();

  /// Dónde está cada dedo puesto y dónde se puso.
  final _down = <int, Offset>{};
  final _from = <int, Offset>{};

  /// Ya avisó de algo en este toque (no se avisa de otro gesto con los mismos dedos).
  bool _done = false;
  Timer? _holding;

  void _reset() {
    _pinch.reset();
    _zoom.reset();
    _holding?.cancel();
    _holding = null;
  }

  void _fire(ValueChanged<Offset>? callback, Offset at) {
    if (callback == null || _done) return;
    _done = true;
    _reset();
    callback(at);
  }

  Offset get _middle {
    final points = _down.values.toList();
    return (points[0] + points[1]) / 2;
  }

  void _start(PointerDownEvent e) {
    _down[e.pointer] = e.position;
    _from[e.pointer] = e.position;
    _reset();
    if (_down.length == 1) _done = false;
    if (!widget.enabled || _down.length != 2 || _done) return;
    if (widget.onHold != null) {
      _holding = Timer(NavGestureDetector.hold, () {
        if (mounted && widget.enabled && _down.length == 2) _fire(widget.onHold, _middle);
      });
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_down.containsKey(e.pointer)) return;
    _down[e.pointer] = e.position;
    if (!widget.enabled || _down.length != 2 || _done) return;
    // si un dedo se movió, ya no están quietos
    if ((e.position - _from[e.pointer]!).distance > NavGestureDetector.holdSlop) {
      _holding?.cancel();
      _holding = null;
    }
    final points = _down.values.toList();
    final pinched = _pinch.add(points[0], points[1]);
    if (pinched != null) return _fire(widget.onPinch, pinched);
    final zoomed = _zoom.add(points[0], points[1]);
    if (zoomed != null) _fire(widget.onZoom, zoomed);
  }

  void _end(PointerEvent e) {
    _down.remove(e.pointer);
    _from.remove(e.pointer);
    _reset();
  }

  @override
  void dispose() {
    _holding?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Listener(
    behavior: HitTestBehavior.translucent,
    onPointerDown: _start,
    onPointerMove: _move,
    onPointerUp: _end,
    onPointerCancel: _end,
    child: widget.child,
  );
}
