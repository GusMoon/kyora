import 'package:flutter/material.dart';

import '../../theme.dart';
import '../../util/agenda.dart';
import '../cyber/cyber_cell.dart';
import '../cyber/cyber_grid.dart';
import 'pixel_glyph.dart';

/// El icono de cada clase de cosa del calendario.
IconData agendaKindIcon(AgendaKind kind) => switch (kind) {
      AgendaKind.event => Icons.event_outlined,
      AgendaKind.task => Icons.check_box_outlined,
      AgendaKind.reminder => Icons.notifications_none_rounded,
      AgendaKind.habit => Icons.repeat_rounded,
    };

/// La etiqueta corta de cada clase (cabe en una columna de la retícula).
const agendaKindTag = {
  AgendaKind.event: 'EVENTO',
  AgendaKind.task: 'TAREA',
  AgendaKind.reminder: 'RECORD.',
  AgendaKind.habit: 'HÁBITO',
};

/// El color de algo del calendario: el suyo (los eventos) o el de su clase.
Color itemColor(BuildContext context, AgendaItem item) {
  final c = context.colors;
  return switch (item.kind) {
    AgendaKind.event => Color(colorValue(item.colorHex)),
    AgendaKind.task => c.tasks,
    AgendaKind.reminder => c.reminders,
    AgendaKind.habit => c.habits,
  };
}

/// Lo que hay que deslizar (px) o lo rápido (px/s) para que cuente como deslizar.
const _swipeDistance = 40.0;
const _swipeSpeed = 300.0;

/// Lo que tarda en abrirse o cerrarse una tarjeta.
const agendaResize = Duration(milliseconds: 240);

/// Una zona que **se abre o se cierra al tocarla o al deslizarla de lado**.
class _SwipeToggle extends StatefulWidget {
  const _SwipeToggle({super.key, required this.label, required this.expanded, required this.onToggle, required this.child});

  final String label;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget child;

  @override
  State<_SwipeToggle> createState() => _SwipeToggleState();
}

class _SwipeToggleState extends State<_SwipeToggle> {
  double _dragged = 0;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      expanded: widget.expanded,
      label: widget.label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onToggle,
        onHorizontalDragStart: (_) => _dragged = 0,
        onHorizontalDragUpdate: (d) => _dragged += d.delta.dx,
        onHorizontalDragEnd: (d) {
          if (_dragged.abs() >= _swipeDistance || (d.primaryVelocity ?? 0).abs() >= _swipeSpeed) widget.onToggle();
          _dragged = 0;
        },
        child: widget.child,
      ),
    );
  }
}

/// Una **tarjeta de un bloque** de la lista del calendario (un día, SIN FECHA o TERMINADOS) con el estilo CyberKyora, **colocada en la
/// retícula del fondo**: mide cuadros enteros y reparte su contenido por columnas (columna 1: el icono que abre y cierra; columnas 2 y 3: el
/// título; columna 4: la cuenta). Tocarla o deslizarla de lado enseña u oculta sus [rows] (las filas, de [AgendaRow]).
class AgendaDayCard extends StatelessWidget {
  const AgendaDayCard({
    super.key,
    required this.cell,
    required this.title,
    required this.subtitle,
    required this.count,
    required this.countLabel,
    required this.tone,
    required this.expanded,
    required this.onToggle,
    required this.rows,
    this.headKey,
    this.order = 0,
  });

  /// El lado de un cuadro de la retícula.
  final double cell;
  final String title;
  final String subtitle;
  final String count;
  final String countLabel;
  final Color tone;
  final bool expanded;
  final VoidCallback onToggle;
  final List<Widget> rows;
  final Key? headKey;

  /// Su turno en la transición (el de su `FlyIn`): con él se encienden los cuadros del fondo que ocupa.
  final int order;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    // sus cuadros del fondo son su contenedor (sin caja propia)
    return CyberCell(
      inGrid: true,
      order: order,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SwipeToggle(
            key: headKey,
            label: title,
            expanded: expanded,
            onToggle: onToggle,
            child: GridSnap(
              cell: cell,
              child: Row(
                children: [
                  SizedBox(width: cell, child: Center(child: AnimatedRotation(turns: expanded ? 0.5 : 0, duration: agendaResize, child: Icon(Icons.expand_more_rounded, size: 26, color: tone)))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(title, maxLines: 1, style: display(size: 24, color: tone))),
                          FittedBox(fit: BoxFit.scaleDown, alignment: Alignment.centerLeft, child: Text(subtitle, maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 0.8, color: c.dim))),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: cell,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          FittedBox(fit: BoxFit.scaleDown, child: Text(count, style: display(size: 24, color: c.ink))),
                          FittedBox(fit: BoxFit.scaleDown, child: Text(countLabel, maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 0.2, color: c.dim))),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          AnimatedSize(
            duration: agendaResize,
            curve: Curves.easeOutCubic,
            alignment: Alignment.topCenter,
            child: expanded ? Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: rows) : const SizedBox(width: double.infinity),
          ),
        ],
      ),
    );
  }
}

/// Una **fila** de una tarjeta de día, también sobre la retícula: mide cuadros enteros y va por columnas: la casilla (o el icono de su clase,
/// si no se puede marcar) en la primera, el título y la hora en la segunda y tercera y, en la cuarta, la etiqueta de su clase. **Tocarla o
/// deslizarla de lado** enseña [details] (sus datos y acciones), que también ocupan cuadros enteros. Lo hecho va tachado.
class AgendaRow extends StatelessWidget {
  const AgendaRow({super.key, required this.item, required this.tone, required this.cell, required this.expanded, required this.onToggle, this.check, this.details});

  final AgendaItem item;
  final Color tone;
  final double cell;
  final bool expanded;
  final VoidCallback onToggle;
  final Widget? check;

  /// Lo que se ve con la fila abierta.
  final Widget? details;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final kind = item.kind.name;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SwipeToggle(
          label: item.title,
          expanded: expanded,
          onToggle: onToggle,
          child: GridSnap(
            cell: cell,
            child: DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: Colors.white.withValues(alpha: 0.10)))),
              child: Row(
                children: [
                  SizedBox(width: cell, child: Center(child: check ?? Icon(agendaKindIcon(item.kind), size: 22, color: tone))),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            item.title,
                            maxLines: expanded ? 4 : 2,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontFamily: bodyFont,
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                              height: 1.25,
                              color: item.done ? c.dim : c.ink,
                              decoration: item.done ? TextDecoration.lineThrough : null,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(item.time.toUpperCase(), key: Key('card-time-$kind-${item.id}'), maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 0.8, color: c.dim)),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(
                    width: cell,
                    child: Center(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(border: Border.all(color: tone.withValues(alpha: 0.6))),
                            child: Text(agendaKindTag[item.kind]!, key: Key('card-tag-$kind-${item.id}'), maxLines: 1, style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 0.2, color: tone)),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedSize(
          duration: agendaResize,
          curve: Curves.easeOutCubic,
          alignment: Alignment.topCenter,
          child: expanded && details != null ? GridSnap(cell: cell, child: details!) : const SizedBox(width: double.infinity),
        ),
      ],
    );
  }
}

/// Una casilla cuadrada: vacía, o rellena con ✓. Sin `onTap` queda apagada (un día que todavía no llega). Con [color] va del color de su tipo
/// (recordatorio, tarea, hábito); sin él, del acento.
class SquareCheck extends StatelessWidget {
  const SquareCheck({super.key, required this.done, required this.onTap, this.label, this.color, this.alignment = Alignment.centerRight});

  final bool done;
  final VoidCallback? onTap;
  final String? label;
  final Color? color;

  /// Dónde cae dentro de su zona táctil de 44 × 44.
  final Alignment alignment;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final enabled = onTap != null;
    final tone = color ?? c.accent;
    final on = tone.computeLuminance() > 0.18 ? const Color(0xFF0A0B0D) : const Color(0xFFFFFFFF);
    return Semantics(
      button: true,
      checked: done,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 44,
          height: 44,
          child: Align(
            alignment: alignment,
            child: Container(
              width: 24,
              height: 24,
              decoration: BoxDecoration(
                color: done ? tone : tone.withValues(alpha: enabled ? 0.08 : 0),
                border: Border.all(color: done ? tone : (enabled ? tone.withValues(alpha: 0.75) : c.edge), width: 1.5),
              ),
              child: done ? LcdIcon(Icons.check_rounded, size: 18, color: on) : null,
            ),
          ),
        ),
      ),
    );
  }
}
