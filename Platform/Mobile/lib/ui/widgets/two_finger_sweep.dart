import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Selección con dos dedos: si hay dos dedos en la pantalla y se mueven sobre una lista, avisa de cada fila por la que pasan (con
/// [onSweep]). Cada fila se marca con [SweepRow]; el índice es el que se le dio ahí.
///
/// Solo mira: no quita los toques ni el deslizamiento de la lista (un dedo sigue moviendo la lista como siempre). Con [enabled] en
/// `false` no hace nada.
class TwoFingerSweep extends StatefulWidget {
  const TwoFingerSweep({super.key, required this.child, required this.onSweep, this.enabled = true, this.onEnd});

  final Widget child;
  final bool enabled;

  /// Una vez por fila que pasan los dedos (en esa pasada).
  final ValueChanged<int> onSweep;

  /// Cuando se levanta el segundo dedo.
  final VoidCallback? onEnd;

  @override
  State<TwoFingerSweep> createState() => _TwoFingerSweepState();
}

class _TwoFingerSweepState extends State<TwoFingerSweep> {
  final _pointers = <int, Offset>{};
  final _seen = <int>{};
  bool _sweeping = false;

  void _down(PointerDownEvent e) {
    _pointers[e.pointer] = e.position;
    if (widget.enabled && _pointers.length == 2) {
      _sweeping = true;
      _seen.clear();
      for (final at in _pointers.values) {
        _visit(at);
      }
    }
  }

  void _move(PointerMoveEvent e) {
    if (!_pointers.containsKey(e.pointer)) return;
    _pointers[e.pointer] = e.position;
    if (_sweeping) _visit(e.position);
  }

  void _up(PointerEvent e) {
    _pointers.remove(e.pointer);
    if (_sweeping && _pointers.length < 2) {
      _sweeping = false;
      _seen.clear();
      widget.onEnd?.call();
    }
  }

  void _visit(Offset at) {
    final index = _rowAt(at);
    if (index != null && _seen.add(index)) widget.onSweep(index);
  }

  /// La fila (su índice) cuyo rectángulo en pantalla contiene ese punto, o `null`. Mira las filas marcadas con [SweepRow] que hay dentro
  /// de este widget (no por el camino del toque: una lista con deslizamiento no lo deja ver así).
  int? _rowAt(Offset global) {
    int? found;
    void walk(RenderObject node) {
      if (found != null) return;
      if (node is RenderMetaData && node.metaData is int && node.hasSize) {
        final rect = node.localToGlobal(Offset.zero) & node.size;
        if (rect.contains(global)) {
          found = node.metaData as int;
          return;
        }
      }
      node.visitChildren(walk);
    }

    final root = context.findRenderObject();
    if (root != null) walk(root);
    return found;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _down,
      onPointerMove: _move,
      onPointerUp: _up,
      onPointerCancel: _up,
      child: widget.child,
    );
  }
}

/// Marca una fila con su índice para [TwoFingerSweep]. Va por fuera de la fila (no le quita nada).
class SweepRow extends StatelessWidget {
  const SweepRow({super.key, required this.index, required this.child});

  final int index;
  final Widget child;

  @override
  Widget build(BuildContext context) => MetaData(metaData: index, behavior: HitTestBehavior.translucent, child: child);
}
