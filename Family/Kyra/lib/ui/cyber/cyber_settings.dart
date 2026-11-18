import 'package:flutter/material.dart';

import '../../theme.dart';
import '../settings_mosaic.dart' show MosaicEntry;
import '../widgets/section_motion.dart';
import 'cyber_cell.dart';
import 'cyber_grid.dart';

/// Configuración con el estilo CyberKyora: **cada ajuste es un cuadro de la retícula** (`CyberGrid`, 4 por fila) con su **icono** y su número
/// (`/03`). Al tocar uno, el cuadro se enciende y **debajo de su fila** se abre un contenedor a todo el ancho **del alto justo de su contenido**
/// (sin alto mínimo ni relleno); las filas de abajo se recorren. Tocar otro cambia de ajuste y la X (o «atrás», que lo lleva `SettingsPage`)
/// lo cierra. Los ajustes que son una pantalla entera (Nube, Contraseñas, Mejoras) no se abren aquí: su cuadro la abre (`MosaicEntry.onOpen`).
///
/// No se desplaza por sí misma: va dentro del `SingleChildScrollView` de la página.
class CyberSettingsGrid extends StatelessWidget {
  const CyberSettingsGrid({super.key, required this.entries, required this.expandedId, required this.onExpand});

  final List<MosaicEntry> entries;

  /// El ajuste abierto, o `null`.
  final String? expandedId;

  /// Se pide abrir un ajuste (`id`) o cerrarlo (`null`).
  final ValueChanged<String?> onExpand;

  /// Lo que tarda el contenedor en ajustarse al contenido nuevo.
  static const resize = Duration(milliseconds: 260);

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, box) {
        final cell = box.maxWidth / CyberGrid.defaultColumns;
        final children = <Widget>[];
        for (var start = 0; start < entries.length; start += CyberGrid.defaultColumns) {
          final row = entries.sublist(start, (start + CyberGrid.defaultColumns).clamp(0, entries.length));
          final rowIndex = start ~/ CyberGrid.defaultColumns;
          children.add(
            SizedBox(
              height: cell,
              child: Row(
                children: [
                  for (var i = 0; i < row.length; i++)
                    SizedBox.square(
                      dimension: cell,
                      child: FlyIn(
                        edge: MotionEdge.top,
                        order: (rowIndex + 1).clamp(0, SectionMotion.maxOrder),
                        child: _IconCell(
                          entry: row[i],
                          number: start + i + 1,
                          active: row[i].id == expandedId,
                          onTap: row[i].onOpen ?? () => onExpand(row[i].id == expandedId ? null : row[i].id),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          );
          // el ajuste abierto, debajo de su fila
          final open = row.where((e) => e.id == expandedId && e.onOpen == null).firstOrNull;
          children.add(
            AnimatedSize(
              key: Key('cyber-cfg-slot-$rowIndex'),
              duration: resize,
              curve: Curves.easeOutCubic,
              alignment: Alignment.topCenter,
              child: open == null
                  ? const SizedBox(width: double.infinity)
                  : _Detail(key: ValueKey('cyber-cfg-detail-${open.id}'), entry: open, number: entries.indexOf(open) + 1, onClose: () => onExpand(null)),
            ),
          );
        }
        return Column(key: const Key('cyber-settings'), crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: children);
      },
    );
  }
}

String _two(int n) => n.toString().padLeft(2, '0');

/// Un cuadro: el número arriba y el icono en el centro (el elegido, encendido). Los que abren una pantalla llevan una flechita.
class _IconCell extends StatelessWidget {
  const _IconCell({required this.entry, required this.number, required this.active, required this.onTap});

  final MosaicEntry entry;
  final int number;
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
        child: GestureDetector(
          key: Key('cyber-cfg-${entry.id}'),
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: CyberCell(
            key: Key('mosaic-tile-${entry.id}'), // la misma clave que la ficha del mosaico de siempre
            active: active ? 1 : 0,
            child: Stack(
              children: [
                Positioned(
                  left: 8,
                  top: 6,
                  child: Text('/${_two(number)}', style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 0.6, color: active ? c.accent : c.dim)),
                ),
                if (entry.onOpen != null) Positioned(right: 6, top: 6, child: Icon(Icons.north_east_rounded, size: 16, color: c.dim)),
                Center(child: Icon(entry.icon, size: 30, color: active ? c.accent : c.ink)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// El ajuste abierto: a todo el ancho y **del alto de su contenido** — su cabecera (`/03 CLIMA` y la X) y debajo sus filas. Aparece de
/// forma continua con el holograma sutil (sin parpadeo).
class _Detail extends StatelessWidget {
  const _Detail({super.key, required this.entry, required this.number, required this.onClose});

  final MosaicEntry entry;
  final int number;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final accent = c.accent;
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0, end: 1),
      duration: CyberSettingsGrid.resize,
      curve: Curves.easeOutCubic,
      builder: (context, shown, child) => Opacity(
        opacity: shown,
        child: CustomPaint(foregroundPainter: SoftHologramPainter(amount: 1 - shown, color: accent), child: child),
      ),
      child: CyberCell(
        key: Key('mosaic-detail-${entry.id}'),
        active: 1,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 4, 0),
              child: Row(
                children: [
                  Expanded(child: CyberHeader(index: _two(number), code: entry.title.toUpperCase())),
                  IconButton(key: const Key('mosaic-close'), tooltip: 'Cerrar', visualDensity: VisualDensity.compact, onPressed: onClose, icon: Icon(Icons.close_rounded, color: c.ink)),
                ],
              ),
            ),
            Container(height: 1, margin: const EdgeInsets.symmetric(horizontal: 14), color: accent.withValues(alpha: 0.35)),
            Material(type: MaterialType.transparency, child: entry.detail!(context)),
          ],
        ),
      ),
    );
  }
}
