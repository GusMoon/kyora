import 'dart:async';

import 'package:flutter/material.dart';

import '../../state/dock_controller.dart';
import '../../theme.dart';
import '../hud/hud_button.dart';
import '../hud/hud_tokens.dart';
import '../apps/app_grid.dart';
import '../holo/app_icon_view.dart';
import 'form_page.dart';

/// Elige la app del lugar [slot] de la barra de apps: el buscador y la lista de apps, a pantalla completa. Si la ranura tiene una, también
/// se puede vaciar.
Future<void> showQuickAppPicker(BuildContext context, DockController dock, int slot) =>
    showFormPage<void>(context, title: 'Barra de apps · ${slot + 1}', builder: (_) => _QuickAppPicker(dock: dock, slot: slot));

class _QuickAppPicker extends StatefulWidget {
  const _QuickAppPicker({required this.dock, required this.slot});

  final DockController dock;
  final int slot;

  @override
  State<_QuickAppPicker> createState() => _QuickAppPickerState();
}

class _QuickAppPickerState extends State<_QuickAppPicker> {
  String _query = '';

  @override
  void initState() {
    super.initState();
    if (!widget.dock.loaded) unawaited(widget.dock.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      key: const Key('apps-picker'),
      listenable: widget.dock,
      builder: (context, _) {
        final current = widget.dock.slots[widget.slot];
        final apps = searchApps(widget.dock.alphabetical, _query);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: TextField(
                key: const Key('apps-picker-search'),
                onChanged: (value) => setState(() => _query = value),
                style: TextStyle(fontFamily: bodyFont, color: c.ink, fontSize: 16),
                decoration: InputDecoration(hintText: 'Buscar app', isDense: true, prefixIcon: Icon(Icons.search_rounded, color: c.dim)),
              ),
            ),
            if (current != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
                child: HudButton(
                  key: const Key('apps-picker-clear'),
                  label: 'Dejar vacía',
                  icon: Icons.close_rounded,
                  expand: true,
                  onTap: () async {
                    await widget.dock.clearSlot(widget.slot);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              ),
            Expanded(
              child: !widget.dock.loaded
                  ? Center(child: Text('Buscando apps…', style: lcdStatus(color: c.dim)))
                  : apps.isEmpty
                  ? Center(child: Text('No hay apps con ese nombre.', style: lcdStatus(color: c.dim)))
                  : ListView.builder(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                      itemCount: apps.length,
                      itemExtent: 56,
                      itemBuilder: (context, i) {
                        final app = apps[i];
                        final picked = app.package == current?.package;
                        return InkWell(
                          key: Key('apps-picker-${app.package}'),
                          onTap: () async {
                            await widget.dock.setSlot(widget.slot, app.package);
                            if (context.mounted) Navigator.of(context).pop();
                          },
                          child: Row(
                            children: [
                              AppIconView(package: app.package, label: app.label, bytes: app.icon, size: 30),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Text(app.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: appFont, fontSize: 20, color: picked ? c.accent : c.ink)),
                              ),
                              if (picked) Icon(Icons.check_rounded, color: c.accent),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        );
      },
    );
  }
}

/// Config → **Barra de apps**: los 6 lugares (cada una abre el buscador para cambiarla) y «Rellenar solo» (vuelven las de siempre).
class QuickAppsRows extends StatefulWidget {
  const QuickAppsRows({super.key, required this.dock});

  final DockController dock;

  @override
  State<QuickAppsRows> createState() => _QuickAppsRowsState();
}

class _QuickAppsRowsState extends State<QuickAppsRows> {
  @override
  void initState() {
    super.initState();
    if (!widget.dock.loaded) unawaited(widget.dock.refresh());
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: widget.dock,
      builder: (context, _) {
        final slots = widget.dock.slots;
        return Column(
          key: const Key('quick-apps-rows'),
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Text(
                'Las 6 apps de la barra de abajo. También puedes mantener una app de la barra o de la cuadrícula de apps (desliza hacia arriba).',
                style: TextStyle(fontFamily: bodyFont, color: c.dim, fontSize: 15),
              ),
            ),
            for (var i = 0; i < slots.length; i++)
              InkWell(
                key: Key('dock-slot-$i'),
                onTap: () => unawaited(showQuickAppPicker(context, widget.dock, i)),
                child: SizedBox(
                  height: 56,
                  child: Row(
                    children: [
                      SizedBox(width: 32, child: Text('${i + 1}'.padLeft(2, '0'), style: Hud.mono(color: c.accent, weight: FontWeight.w700))),
                      SizedBox.square(
                        dimension: 30,
                        child: slots[i] == null ? Icon(Icons.add_rounded, color: c.dim) : AppIconView(package: slots[i]!.package, label: slots[i]!.label, bytes: slots[i]!.icon, size: 30),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Text(slots[i]?.label ?? 'Vacía', maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(fontFamily: appFont, fontSize: 18, color: slots[i] == null ? c.dim : c.ink)),
                      ),
                      Icon(Icons.chevron_right_rounded, color: c.dim),
                    ],
                  ),
                ),
              ),
            const SizedBox(height: 12),
            HudButton(
              key: const Key('dock-auto'),
              label: widget.dock.automatic ? 'Se rellenan solas' : 'Rellenar solas',
              state: widget.dock.automatic ? HudButtonState.active : HudButtonState.normal,
              icon: Icons.auto_awesome_outlined,
              expand: true,
              onTap: widget.dock.automatic ? null : () => unawaited(widget.dock.reset()),
            ),
          ],
        );
      },
    );
  }
}
