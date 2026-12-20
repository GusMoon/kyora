/// La pestaña del programa que la PC tiene delante (EDGE, CODE, NOTEPAD…): sus **botones** (los atajos propios: nueva pestaña, abrir
/// carpeta, guardar…), si la PC lee la ventana (el navegador) la **lista** de lo que se puede elegir (pestañas, resultados, perfiles) y,
/// abajo, los botones que valen en cualquier programa (copiar, pegar, deshacer, guardar…). Lo que se escribe va en la barra de abajo.
library;

import 'package:flutter/material.dart';

import '../../models/pc_context.dart';
import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import 'control_buttons.dart';
import 'tile_grid.dart';

class ControlAppPage extends StatelessWidget {
  const ControlAppPage({super.key, required this.control, required this.onAsk, required this.onType});

  final ControlController control;

  /// Se pidió algo desde el móvil (si la PC responde con una caja de texto, se abre el teclado).
  final VoidCallback onAsk;

  /// Un botón que pide escribir: abrir el teclado ya.
  final VoidCallback onType;

  void _press(PcContextAction a) {
    onAsk();
    control.act(a);
    if (a.type) onType();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctx = control.context;
    final hasList = ctx.items.isNotEmpty;
    final tiles = [
      for (final a in ctx.actions) ControlTile(key: Key('action-${a.id}'), label: a.label, icon: a.type ? Icons.edit_outlined : null, kind: TileKind.action, onTap: () => _press(a)),
    ];
    final body = tiles.isEmpty && !hasList
        ? Center(
            child: Text(
              ctx.app.isEmpty ? 'Abre un programa en la PC y aquí salen sus botones.' : '${ctx.app}: la PC aún no tiene botones propios para este programa. Abajo están los de siempre; el dial hace scroll.',
              key: const Key('context-empty'),
              textAlign: TextAlign.center,
              style: Holo.text(size: 12, color: c.dim, height: 1.3),
            ),
          )
        : Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (hasList) ...[
                Expanded(flex: 5, child: _Items(control: control, onAsk: onAsk)),
                const SizedBox(width: 8),
              ],
              Expanded(flex: hasList ? 4 : 1, child: TileGrid(tiles: tiles, columns: hasList ? 2 : 4, rows: hasList ? 3 : 2)),
            ],
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: body),
        if (ctx.common.isNotEmpty) ...[
          const SizedBox(height: 6),
          SizedBox(
            height: 36,
            child: ListView(
              key: const Key('control-common'),
              scrollDirection: Axis.horizontal,
              children: [
                for (final a in ctx.common)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: ControlButton(key: Key('action-${a.id}'), label: a.label.toUpperCase(), onTap: () => control.act(a)),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

/// La lista de lo que se puede elegir en la PC, con un título por grupo («Pestañas», «Página»…).
class _Items extends StatelessWidget {
  const _Items({required this.control, required this.onAsk});

  final ControlController control;
  final VoidCallback onAsk;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final ctx = control.context;
    return Container(
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), color: c.accent.withValues(alpha: 0.04), border: Border.all(color: c.accent.withValues(alpha: 0.35))),
      padding: const EdgeInsets.fromLTRB(6, 2, 6, 4),
      child: ListView(
        key: const Key('control-context-items'),
        padding: EdgeInsets.zero,
        children: [
          for (final group in ctx.groups) ...[
            if (group.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6, bottom: 3, left: 2),
                child: Text(group.toUpperCase(), style: Holo.label(size: 8, color: c.accent, glow: false, spacing: 1.4)),
              ),
            for (final item in ctx.group(group))
              GestureDetector(
                key: Key('ctx-${item.id}'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  onAsk();
                  control.pick(item);
                },
                child: Container(
                  margin: const EdgeInsets.only(bottom: 3),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(7),
                    color: c.accent.withValues(alpha: item.sub.isNotEmpty ? 0.16 : 0.04),
                    border: Border.all(color: c.accent.withValues(alpha: item.sub.isNotEmpty ? 0.8 : 0.22)),
                  ),
                  child: Row(
                    children: [
                      Expanded(child: Text(item.label, maxLines: 2, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12, color: c.ink, height: 1.15))),
                      if (item.sub.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Text(item.sub.toUpperCase(), style: Holo.label(size: 7.5, color: c.dim, glow: false, spacing: 1)),
                      ],
                    ],
                  ),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
