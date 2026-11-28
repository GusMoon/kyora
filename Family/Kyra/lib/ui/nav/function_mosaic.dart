import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../hud/hud_frame.dart' show paintHatch;
import '../cyber/cyber_cell.dart';
import '../cyber/cyber_grid.dart';
import '../widgets/radial_menu.dart' show RadialEntry, entryIcon;

/// Una opción del mosaico: la función y si va en un cuadro pequeño (1 × 1) o en uno ancho (2 columnas).
class MosaicEntry {
  const MosaicEntry(this.entry, {this.small = false});

  final RadialEntry entry;
  final bool small;
}

/// Dónde cae una opción del mosaico: su número en la lista y sus cuadros (columna, fila, ancho y alto en cuadros).
typedef MosaicPlace = ({int entry, int col, int row, int cols, int rows});

/// Cómo se arma el **mosaico** de funciones: solo cuentas (sin widgets) para poder probarlas.
///
/// Las 4 columnas se parten en **dos mitades** de 2. Cada mitad es una pila de **bloques** de su ancho: una opción ancha (2 columnas) o
/// dos pequeñas una al lado de la otra. Los bloques se reparten entre las dos mitades para que queden parejas y, después, **se estiran**
/// (por turnos, primero los más importantes) hasta llenar exactamente todas las filas: ni huecos ni solapes, con cuadros de distintos
/// tamaños. La opción [featured] (la sección en la que se está) empieza con 2 filas.
abstract final class MosaicLayout {
  static List<MosaicPlace> place(List<bool> small, {required int rows, int? featured}) {
    if (small.isEmpty) return const [];
    // los bloques: primero la destacada, después las anchas, y las pequeñas de dos en dos (una que se quede sola, ancha)
    final blocks = <_Block>[];
    if (featured != null && featured >= 0 && featured < small.length) {
      blocks.add(_Block([featured], min: 2, wide: true));
    }
    for (var i = 0; i < small.length; i++) {
      if (i != featured && !small[i]) {
        blocks.add(_Block([i], min: 1, wide: true));
      }
    }
    final smalls = [
      for (var i = 0; i < small.length; i++)
        if (i != featured && small[i]) i,
    ];
    for (var k = 0; k < smalls.length; k += 2) {
      blocks.add(k + 1 < smalls.length ? _Block([smalls[k], smalls[k + 1]], min: 1, wide: false) : _Block([smalls[k]], min: 1, wide: true));
    }
    // se reparten entre las dos mitades: cada bloque, a la que menos lleva
    final halves = [<_Block>[], <_Block>[]];
    final load = [0, 0];
    for (final b in blocks) {
      final h = load[0] <= load[1] ? 0 : 1;
      halves[h].add(b);
      load[h] += b.min;
    }
    // las dos mitades miden lo mismo: las filas de la pantalla o, si no caben, lo que pida la más larga
    final height = math.max(rows, math.max(load[0], load[1]));
    final out = <MosaicPlace>[];
    for (var h = 0; h < 2; h++) {
      final half = halves[h];
      if (half.isEmpty) continue;
      for (final b in half) {
        b.rows = b.min;
      }
      // se estiran por turnos (en el orden de importancia) hasta llenar la mitad
      var sum = load[h];
      while (sum < height) {
        for (final b in half) {
          if (sum >= height) break;
          b.rows++;
          sum++;
        }
      }
      var row = 0;
      for (final b in half) {
        if (b.wide) {
          out.add((entry: b.entries.single, col: h * 2, row: row, cols: 2, rows: b.rows));
        } else {
          out.add((entry: b.entries[0], col: h * 2, row: row, cols: 1, rows: b.rows));
          out.add((entry: b.entries[1], col: h * 2 + 1, row: row, cols: 1, rows: b.rows));
        }
        row += b.rows;
      }
    }
    // si una mitad quedó vacía (una sola opción), la otra ocupa todo el ancho
    if (halves[1].isEmpty) {
      return [for (final p in out) p.cols == 2 ? (entry: p.entry, col: 0, row: p.row, cols: 4, rows: p.rows) : p];
    }
    out.sort((a, b) => a.entry.compareTo(b.entry));
    return out;
  }
}

class _Block {
  _Block(this.entries, {required this.min, required this.wide});

  final List<int> entries;
  final int min;
  final bool wide;
  int rows = 1;
}

/// El **mosaico de funciones** con el estilo CyberKyora (se abre con un pellizco): **toda la pantalla** hecha de cuadros de la retícula de
/// distintos tamaños, uno por función —las secciones, la Configuración y sus fichas, el Wi-Fi, el Bluetooth, la voz…—. La sección en la que
/// se está va en el cuadro grande, con el filo del acento. Llega con el holograma de Merida. Tocar un cuadro elige su función ([onPick], con su `id`); «atrás» cierra.
class FunctionMosaic extends StatelessWidget {
  const FunctionMosaic({super.key, required this.entries, this.currentId, required this.onPick, required this.onClose});

  final List<MosaicEntry> entries;
  final String? currentId;

  /// Se tocó un cuadro: su `id` y dónde está en la pantalla (de él sale la sección elegida).
  final void Function(String id, Rect tile) onPick;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final grid = CyberGrid.of(context);
    final media = MediaQuery.of(context);
    final rows = grid.rowsIn(media.size.height, bottom: media.padding.bottom);
    final current = entries.indexWhere((e) => e.entry.id == currentId);
    final places = MosaicLayout.place([for (final e in entries) e.small], rows: rows, featured: current < 0 ? null : current);
    final height = places.fold<int>(0, (h, p) => math.max(h, p.row + p.rows));
    final cells = Stack(
      children: [
        for (final p in places)
          Positioned.fromRect(
            rect: grid.rect(p.col, p.row, cols: p.cols, rows: p.rows).shift(Offset(0, -grid.top)),
            child: MosaicTile(
              key: Key('mosaic-${entries[p.entry].entry.id}'),
              entry: entries[p.entry].entry,
              cols: p.cols,
              rows: p.rows,
              current: p.entry == current,
              onTap: (tile) => onPick(entries[p.entry].entry.id, tile),
            ),
          ),
      ],
    );
    return GestureDetector(
      key: const Key('function-mosaic'),
      behavior: HitTestBehavior.opaque,
      onTap: onClose,
      child: Padding(
        padding: EdgeInsets.only(top: grid.top),
        // si las opciones no caben (pantalla muy baja), se desplaza; si caben, la llenan justo
        child: SingleChildScrollView(
          physics: height > rows ? const ClampingScrollPhysics() : const NeverScrollableScrollPhysics(),
          child: SizedBox(height: height * grid.cell, child: cells),
        ),
      ),
    );
  }
}

/// Un cuadro del mosaico (lo usan también los ajustes). **Es un cuadro más de la retícula, igual que los bloques de Inicio**: sin caja ni
/// borde propios (`CyberCell` en la retícula: el fondo pinta ahí su contenedor). Según su tamaño: el grande con el icono arriba y el nombre en
/// grande abajo; el ancho, icono y nombre en línea; el pequeño, icono y nombre corto centrados. El elegido va en el acento.
class MosaicTile extends StatelessWidget {
  const MosaicTile({
    super.key,
    required this.entry,
    required this.cols,
    required this.rows,
    required this.current,
    required this.onTap,
    this.order = 0,
    this.arrow = false,
  });

  final RadialEntry entry;
  final int cols;
  final int rows;
  final bool current;
  final ValueChanged<Rect> onTap;

  /// Su turno en la transición (el de su `FlyIn`), para encender sus cuadros con él.
  final int order;

  /// Con una flechita arriba (abre una pantalla entera, no se despliega).
  final bool arrow;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tone = current ? c.accent : c.ink;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        unawaited(HapticFeedback.selectionClick().catchError((Object _) {}));
        final box = context.findRenderObject() as RenderBox;
        onTap(box.localToGlobal(Offset.zero) & box.size);
      },
      child: CyberCell(
        inGrid: true,
        order: order,
        // ronda 18 (HUD): la sección en la que estás, rayada en diagonal como el botón activo de la referencia
        child: CustomPaint(
          painter: current ? _CurrentHatch(c.accent) : null,
          child: LayoutBuilder(
            builder: (context, box) {
              final side = box.biggest.shortestSide;
              // pequeño (1 × 1 o un poco más): icono y nombre centrados
              if (cols == 1) {
                return Stack(
                  children: [
                    Positioned.fill(
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            entryIcon(entry, side * 0.32, tone),
                            SizedBox(height: side * 0.07),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                entry.label.toUpperCase(),
                                maxLines: 1,
                                style: TextStyle(fontFamily: monoFont, fontSize: 10, letterSpacing: 1.2, color: tone),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              }
              // ancho de una fila: icono y nombre en línea
              if (rows == 1) {
                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Row(
                    children: [
                      entryIcon(entry, side * 0.42, tone),
                      const SizedBox(width: 12),
                      Expanded(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: Text(entry.label.toUpperCase(), maxLines: 1, style: display(size: 26, color: tone)),
                        ),
                      ),
                    ],
                  ),
                );
              }
              // grande: icono arriba y el nombre en grande abajo
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Align(alignment: Alignment.topRight, child: entryIcon(entry, math.min(side * 0.3, 54), tone)),
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.bottomLeft,
                      child: Text(
                        entry.label.toUpperCase(),
                        maxLines: 1,
                        style: display(size: rows >= 3 ? 46 : 36, color: tone),
                      ),
                    ),
                    if (current)
                      Text(
                        'ACTIVA',
                        style: TextStyle(fontFamily: monoFont, fontSize: 9, letterSpacing: 1.6, color: c.accent),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}

/// El rayado diagonal tenue de la ficha de la sección en la que estás.
class _CurrentHatch extends CustomPainter {
  const _CurrentHatch(this.accent);

  final Color accent;

  @override
  void paint(Canvas canvas, Size size) => paintHatch(canvas, Offset.zero & size, color: accent.withValues(alpha: 0.16), gap: 7);

  @override
  bool shouldRepaint(covariant _CurrentHatch old) => old.accent != accent;
}
