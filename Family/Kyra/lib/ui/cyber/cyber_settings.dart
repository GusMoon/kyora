import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../nav/function_mosaic.dart' show MosaicLayout, MosaicTile;
import '../settings_mosaic.dart' show MosaicEntry;
import '../widgets/radial_menu.dart' show RadialEntry;
import '../widgets/section_motion.dart';
import 'cyber_cell.dart';
import 'cyber_grid.dart';

/// Configuración con el estilo CyberKyora, **igual que el mosaico de funciones**: **toda la pantalla** hecha de cuadros de la retícula de
/// distintos tamaños (`MosaicLayout`), uno por ajuste, con el mismo cuadro que Inicio y Funciones (`MosaicTile`: sin caja ni borde propios,
/// el fondo pinta ahí su contenedor). Los ajustes de una columna van en cuadros pequeños y los demás en cuadros anchos que se estiran hasta
/// llenar todas las filas.
///
/// Al tocar un cuadro, **el ajuste se abre a pantalla completa** (su cabecera con la X y debajo sus filas, del alto de su contenido
/// redondeado a cuadros enteros); la X (o «atrás», que lo lleva `SettingsPage`) vuelve al mosaico. Los ajustes que son una pantalla entera
/// (Nube, Contraseñas, Mejoras) no se abren aquí: su cuadro la abre (`MosaicEntry.onOpen`).
///
/// Se desplaza sola si no cabe en la pantalla (parando siempre sobre una línea de la retícula).
class CyberSettingsGrid extends StatelessWidget {
  const CyberSettingsGrid({super.key, required this.entries, required this.expandedId, required this.onExpand, this.bottom = 0});

  final List<MosaicEntry> entries;

  /// El ajuste abierto, o `null`.
  final String? expandedId;

  /// Se pide abrir un ajuste (`id`) o cerrarlo (`null`).
  final ValueChanged<String?> onExpand;

  /// Lo que se deja libre abajo (la barra de gestos).
  final double bottom;

  /// Lo que tarda el ajuste abierto en materializarse.
  static const resize = Duration(milliseconds: 260);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cell = box.maxWidth / CyberGrid.defaultColumns;
        final open = entries.where((e) => e.id == expandedId && e.onOpen == null).firstOrNull;
        if (open != null) {
          return SingleChildScrollView(
            key: const Key('settings-scroll'),
            physics: GridScrollPhysics(cell: cell),
            padding: EdgeInsets.only(bottom: bottom + 24),
            child: _Detail(key: ValueKey('cyber-cfg-detail-${open.id}'), entry: open, cell: cell, onClose: () => onExpand(null)),
          );
        }
        // los cuadros: los de una columna, pequeños; los demás, anchos; se estiran hasta llenar las filas que caben
        final rows = math.max(1, ((box.maxHeight - bottom) / cell).floor());
        final places = MosaicLayout.place([for (final e in entries) e.colSpan == 1], rows: rows);
        final height = places.fold<int>(0, (h, p) => math.max(h, p.row + p.rows));
        final tiles = Stack(
          children: [
            for (final p in places)
              Positioned.fromRect(
                rect: Rect.fromLTWH(p.col * cell, p.row * cell, p.cols * cell, p.rows * cell),
                child: _Tile(
                  entry: entries[p.entry],
                  cols: p.cols,
                  rows: p.rows,
                  order: ((p.row ~/ 2) + 1).clamp(0, SectionMotion.maxOrder),
                  active: entries[p.entry].id == expandedId,
                  onTap: () {
                    final entry = entries[p.entry];
                    final open = entry.onOpen;
                    open != null ? open() : onExpand(entry.id);
                  },
                ),
              ),
          ],
        );
        return SingleChildScrollView(
          key: const Key('settings-scroll'),
          // si no caben (pantalla muy baja), se desplaza; si caben, las llenan justo
          physics: height > rows ? GridScrollPhysics(cell: cell) : const NeverScrollableScrollPhysics(),
          padding: EdgeInsets.only(bottom: bottom),
          child: SizedBox(key: const Key('cyber-settings'), height: height * cell, child: tiles),
        );
      },
    );
  }
}

/// Un cuadro de Configuración: el `MosaicTile` de Funciones (con su nombre y su icono) con su turno en la transición. Los que abren una
/// pantalla llevan una flechita.
class _Tile extends StatelessWidget {
  const _Tile({required this.entry, required this.cols, required this.rows, required this.order, required this.active, required this.onTap});

  final MosaicEntry entry;
  final int cols;
  final int rows;
  final int order;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      selected: active,
      label: entry.title,
      child: Tooltip(
        message: entry.title,
        child: FlyIn(
          key: Key('cyber-cfg-${entry.id}'),
          edge: MotionEdge.top,
          order: order,
          child: Stack(
            fit: StackFit.expand,
            children: [
              MosaicTile(
                key: Key('mosaic-tile-${entry.id}'), // la misma clave que la ficha del mosaico de siempre
                entry: RadialEntry(id: entry.id, icon: entry.icon, label: entry.title),
                cols: cols,
                rows: rows,
                current: active,
                order: order,
                onTap: (_) => onTap(),
              ),
              if (entry.onOpen != null) Positioned(right: 6, bottom: 6, child: IgnorePointer(child: Icon(Icons.north_east_rounded, size: 16, color: c.dim))),
            ],
          ),
        ),
      ),
    );
  }
}

/// El ajuste abierto: a todo el ancho y **del alto de su contenido**, redondeado a cuadros enteros de la retícula (los cuadros del fondo que
/// ocupa son su contenedor) — su cabecera (su nombre y la X) y debajo sus filas. Aparece con el glitch de holograma de Merida.
class _Detail extends StatelessWidget {
  const _Detail({super.key, required this.entry, required this.cell, required this.onClose});

  final MosaicEntry entry;

  /// El lado de un cuadro de la retícula.
  final double cell;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = c.accent;
    return HologramIn(
      seed: 23,
      child: CyberCell(
        key: Key('mosaic-detail-${entry.id}'),
        inGrid: true,
        child: GridSnap(
          cell: cell,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 8, 4, 0),
                child: Row(
                  children: [
                    Expanded(child: CyberHeader(code: entry.title.toUpperCase())),
                    IconButton(key: const Key('mosaic-close'), tooltip: 'Cerrar', visualDensity: VisualDensity.compact, onPressed: onClose, icon: Icon(Icons.close_rounded, color: c.ink)),
                  ],
                ),
              ),
              Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14), color: accent.withValues(alpha: 0.35)),
              Material(type: MaterialType.transparency, child: entry.detail!(context)),
            ],
          ),
        ),
      ),
    );
  }
}
