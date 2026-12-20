/// Los botones de la consola del Control: recuadros con icono y nombre, como las pantallas de las referencias (Loupedeck): una franja de
/// color arriba, el icono en el centro y el nombre abajo. [TileGrid] los reparte en filas y columnas iguales.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';

/// De qué familia es un botón (cambia el color de su franja): niveles, apps, ventanas, acciones de un programa.
enum TileKind { level, app, window, action, quiet }

class ControlTile extends StatefulWidget {
  const ControlTile({
    super.key,
    required this.label,
    this.glyph,
    this.icon,
    this.sub = '',
    this.kind = TileKind.action,
    this.active = false,
    this.enabled = true,
    this.empty = false,
    this.onTap,
    this.onLongPress,
  });

  final String label;
  final HoloGlyph? glyph;
  final IconData? icon;

  /// Una nota pequeña bajo el nombre («ahora», «encendida»…).
  final String sub;
  final TileKind kind;

  /// Encendido (el nivel abierto, la sección activa, el modificador puesto…).
  final bool active;
  final bool enabled;

  /// Un hueco para algo que aún no se eligió (una favorita libre): trazo discontinuo y sin franja.
  final bool empty;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  State<ControlTile> createState() => _ControlTileState();
}

class _ControlTileState extends State<ControlTile> {
  bool _down = false;

  Color _stripe(KyoraColors c) => switch (widget.kind) {
    TileKind.level => c.accent,
    TileKind.app => c.ok,
    TileKind.window => c.habits,
    TileKind.action => c.tasks,
    TileKind.quiet => c.dim.withValues(alpha: 0.5),
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final off = !widget.enabled;
    final lit = _down || widget.active;
    final ink = off ? c.dim.withValues(alpha: 0.5) : c.ink;
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (_) {
        if (!widget.enabled) return;
        setState(() => _down = true);
        unawaited(HapticFeedback.selectionClick());
      },
      onPointerUp: (_) => setState(() => _down = false),
      onPointerCancel: (_) => setState(() => _down = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.enabled ? widget.onTap : null,
        onLongPress: widget.enabled ? widget.onLongPress : null,
        child: AnimatedContainer(
          duration: Holo.fast,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(10),
            color: c.accent.withValues(alpha: widget.empty ? 0.02 : (_down ? 0.3 : (widget.active ? 0.2 : (off ? 0.03 : 0.08)))),
            border: Border.all(color: c.accent.withValues(alpha: off ? 0.16 : (lit ? 0.95 : (widget.empty ? 0.25 : 0.5)))),
          ),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(9),
            child: Stack(
              children: [
                if (!widget.empty) Positioned(left: 0, right: 0, top: 0, height: 4, child: ColoredBox(color: off ? c.dim.withValues(alpha: 0.25) : _stripe(c))),
                Padding(
                  padding: const EdgeInsets.fromLTRB(4, 8, 4, 4),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      if (widget.glyph != null) HoloIcon(widget.glyph!, size: 24, color: ink, glow: false) else if (widget.icon != null) Icon(widget.icon, size: 24, color: ink),
                      if (widget.glyph != null || widget.icon != null) const SizedBox(height: 5),
                      Flexible(
                        child: Text(
                          widget.label,
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: Holo.label(size: 9, color: widget.empty ? c.dim : ink, glow: false, spacing: 1.0).copyWith(height: 1.15),
                        ),
                      ),
                      if (widget.sub.isNotEmpty) Text(widget.sub.toUpperCase(), maxLines: 1, style: Holo.label(size: 7, color: c.dim, glow: false, spacing: 1)),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Reparte los botones en `columns` columnas de igual ancho y filas de igual alto que llenan el hueco (las que no caben se desplazan).
class TileGrid extends StatelessWidget {
  const TileGrid({super.key, required this.tiles, this.columns = 5, this.rows = 3, this.gap = 6});

  final List<Widget> tiles;
  final int columns;

  /// Cuántas filas se ven a la vez: el alto de cada botón sale de ahí. Con más botones de los que caben, la cuadrícula se desplaza.
  final int rows;
  final double gap;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final width = (box.maxWidth - gap * (columns - 1)) / columns;
        final height = (box.maxHeight - gap * (rows - 1)) / rows;
        return GridView.count(
          crossAxisCount: columns,
          mainAxisSpacing: gap,
          crossAxisSpacing: gap,
          childAspectRatio: width / height,
          padding: EdgeInsets.zero,
          physics: const ClampingScrollPhysics(),
          children: tiles,
        );
      },
    );
  }
}
