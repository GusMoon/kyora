/// Los botones rectangulares del escenario del Control (acciones del contexto, teclas, cancelar…), con el mismo trazo que el arco.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../holo/holo.dart';

/// Un botón del escenario. Con `repeat` actúa al apoyar el dedo y sigue mientras se mantenga (flechas, borrar); sin él, al soltar.
class ControlButton extends StatefulWidget {
  const ControlButton({super.key, required this.label, required this.onTap, this.repeat = false, this.active = false, this.enabled = true, this.icon});

  final String label;
  final VoidCallback onTap;
  final bool repeat;
  final bool active;
  final bool enabled;
  final IconData? icon;

  static const holdDelay = Duration(milliseconds: 380);
  static const repeatEvery = Duration(milliseconds: 70);

  @override
  State<ControlButton> createState() => _ControlButtonState();
}

class _ControlButtonState extends State<ControlButton> {
  bool _down = false;
  Timer? _hold;
  Timer? _again;

  void _stop() {
    _hold?.cancel();
    _again?.cancel();
    _hold = _again = null;
  }

  void _press() {
    if (!widget.enabled) return;
    setState(() => _down = true);
    unawaited(HapticFeedback.selectionClick());
    if (widget.repeat) {
      widget.onTap();
      _hold = Timer(ControlButton.holdDelay, () => _again = Timer.periodic(ControlButton.repeatEvery, (_) => widget.onTap()));
    }
  }

  void _release({required bool fire}) {
    final was = _down;
    _stop();
    if (mounted) setState(() => _down = false);
    if (was && fire && !widget.repeat) widget.onTap();
  }

  @override
  void dispose() {
    _stop();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final lit = _down || widget.active;
    final off = !widget.enabled;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) => _press(),
      onPointerUp: (_) => _release(fire: true),
      onPointerCancel: (_) => _release(fire: false),
      child: Container(
        constraints: const BoxConstraints(minHeight: 34, minWidth: 38),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(8),
          color: c.accent.withValues(alpha: off ? 0.03 : (_down ? 0.34 : (widget.active ? 0.2 : 0.07))),
          border: Border.all(color: c.accent.withValues(alpha: off ? 0.2 : (lit ? 0.95 : 0.55))),
        ),
        // Centrado, pero del tamaño de su contenido cuando el hueco es holgado (en un Wrap no se estira a todo el ancho).
        child: Align(
          widthFactor: 1,
          heightFactor: 1,
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (widget.icon != null) ...[Icon(widget.icon, size: 15, color: off ? c.dim : c.ink), const SizedBox(width: 5)],
              Flexible(
                child: Text(
                  widget.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: Holo.label(size: 9.5, color: off ? c.dim.withValues(alpha: 0.5) : c.ink, glow: false, spacing: 1.1),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
