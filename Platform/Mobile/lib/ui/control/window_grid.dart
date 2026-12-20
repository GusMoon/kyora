/// La cuadrícula para acomodar una ventana de la PC: un recuadro que representa la pantalla, dividido en [gridCols]×[gridRows] celdas.
/// Mientras el dedo pasa por las celdas la PC marca el mismo rectángulo en su pantalla (en tiempo real); al soltar, la ventana se coloca
/// ahí. Con un solo toque se elige una celda. «CANCELAR» (o salir) cierra la cuadrícula de la PC sin mover nada.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import 'control_buttons.dart';
import 'control_panels.dart';

/// Las celdas (columna, fila) que cubre un dedo que empezó en `a` y está en `b`, de la esquina de arriba a la de abajo.
({int c0, int r0, int c1, int r1}) cellsBetween((int, int) a, (int, int) b) =>
    (c0: math.min(a.$1, b.$1), r0: math.min(a.$2, b.$2), c1: math.max(a.$1, b.$1), r1: math.max(a.$2, b.$2));

class WindowGrid extends StatefulWidget {
  const WindowGrid({super.key, required this.control, required this.window, required this.onClose});

  final ControlController control;
  final PcWindow window;
  final VoidCallback onClose;

  @override
  State<WindowGrid> createState() => _WindowGridState();
}

class _WindowGridState extends State<WindowGrid> {
  Rect _area = Rect.zero;
  (int, int)? _start;
  (int, int)? _now;
  bool _finished = false;

  @override
  void initState() {
    super.initState();
    // avisa a la PC después de dibujar (abrir cambia el estado del controlador y no se puede en mitad de un dibujo)
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) widget.control.gridOpen(widget.window);
    });
  }

  @override
  void dispose() {
    if (!_finished) widget.control.gridCancel();
    super.dispose();
  }

  (int, int) _cellAt(Offset p) {
    final col = ((p.dx - _area.left) / _area.width * gridCols).floor().clamp(0, gridCols - 1);
    final row = ((p.dy - _area.top) / _area.height * gridRows).floor().clamp(0, gridRows - 1);
    return (col, row);
  }

  void _down(PointerDownEvent e) {
    if (!_area.contains(e.localPosition)) return;
    unawaited(HapticFeedback.selectionClick());
    final cell = _cellAt(e.localPosition);
    setState(() => _start = _now = cell);
    final r = cellsBetween(cell, cell);
    widget.control.gridHover(r.c0, r.r0, r.c1, r.r1);
  }

  void _move(PointerMoveEvent e) {
    final start = _start;
    if (start == null) return;
    final cell = _cellAt(e.localPosition);
    if (cell == _now) return;
    unawaited(HapticFeedback.selectionClick());
    setState(() => _now = cell);
    final r = cellsBetween(start, cell);
    widget.control.gridHover(r.c0, r.r0, r.c1, r.r1);
  }

  void _up(PointerUpEvent e) {
    final start = _start, now = _now;
    if (start == null || now == null) return;
    final r = cellsBetween(start, now);
    _finished = true;
    widget.control.gridDrop(widget.window, r.c0, r.r0, r.c1, r.r1);
    widget.onClose();
  }

  void _cancel() {
    _finished = true;
    widget.control.gridCancel();
    widget.onClose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ControlFrame(
      title: 'ACOMODAR: ${widget.window.label}',
      trailing: ControlButton(key: const Key('grid-cancel'), label: 'CANCELAR', onTap: _cancel),
      child: LayoutBuilder(
        builder: (context, box) {
          // el recuadro tiene la forma de una pantalla (16:9) y cabe entero en el hueco
          final w = math.min(box.maxWidth, box.maxHeight * 16 / 9);
          final h = w * 9 / 16;
          _area = Rect.fromLTWH((box.maxWidth - w) / 2, (box.maxHeight - h) / 2, w, h);
          final sel = (_start == null || _now == null) ? null : cellsBetween(_start!, _now!);
          return Listener(
            key: const Key('window-grid'),
            behavior: HitTestBehavior.opaque,
            onPointerDown: _down,
            onPointerMove: _move,
            onPointerUp: _up,
            onPointerCancel: (_) => setState(() => _start = _now = null),
            child: CustomPaint(
              size: box.biggest,
              painter: _GridPainter(area: _area, selected: sel, accent: c.accent, ink: c.ink, dim: c.dim),
            ),
          );
        },
      ),
    );
  }
}

class _GridPainter extends CustomPainter {
  _GridPainter({required this.area, required this.selected, required this.accent, required this.ink, required this.dim});

  final Rect area;
  final ({int c0, int r0, int c1, int r1})? selected;
  final Color accent, ink, dim;

  @override
  void paint(Canvas canvas, Size size) {
    final cw = area.width / gridCols, ch = area.height / gridRows;
    final line = Paint()
      ..color = accent.withValues(alpha: 0.4)
      ..strokeWidth = 1;
    canvas.drawRect(area, Paint()..color = accent.withValues(alpha: 0.04));
    for (var i = 1; i < gridCols; i++) {
      canvas.drawLine(Offset(area.left + cw * i, area.top), Offset(area.left + cw * i, area.bottom), line);
    }
    for (var i = 1; i < gridRows; i++) {
      canvas.drawLine(Offset(area.left, area.top + ch * i), Offset(area.right, area.top + ch * i), line);
    }
    final pick = selected;
    if (pick != null) {
      final r = Rect.fromLTRB(area.left + cw * pick.c0, area.top + ch * pick.r0, area.left + cw * (pick.c1 + 1), area.top + ch * (pick.r1 + 1));
      canvas.drawRect(r.deflate(1.5), Paint()..color = accent.withValues(alpha: 0.3));
      canvas.drawRect(
        r.deflate(1.5),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = accent,
      );
    } else {
      final hint = TextPainter(
        text: TextSpan(text: 'ARRASTRA SOBRE LAS CELDAS', style: Holo.label(size: 10, color: dim, glow: false, spacing: 1.6)),
        textDirection: TextDirection.ltr,
      )..layout();
      hint.paint(canvas, area.center - Offset(hint.width / 2, hint.height / 2));
    }
    canvas.drawRect(
      area,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4
        ..color = accent.withValues(alpha: 0.9),
    );
  }

  @override
  bool shouldRepaint(_GridPainter old) => old.selected != selected || old.area != area || old.accent != accent;
}
