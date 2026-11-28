import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../data/dock_store.dart';
import '../../data/installed_apps.dart';
import '../../state/dock_controller.dart';
import '../../theme.dart';
import '../hud/hud_button.dart';
import '../hud/hud_frame.dart';
import '../hud/hud_tokens.dart';
import '../nav/app_list.dart';
import 'form_page.dart';

/// El **botón invisible** de las apps rápidas (ronda 18): un cuadro de [size] px en la esquina de abajo a la derecha que no se ve ni tapa nada,
/// pero al tocarlo abre las 8 apps rápidas ([onOpen]). Lo pone `SectionHost` encima de todas las secciones.
class QuickAppsCorner extends StatelessWidget {
  const QuickAppsCorner({super.key, required this.onOpen});

  final VoidCallback onOpen;

  static const size = 72.0;

  @override
  Widget build(BuildContext context) => Semantics(
    button: true,
    label: 'Apps rápidas',
    child: GestureDetector(
      key: const Key('quick-apps-corner'),
      behavior: HitTestBehavior.opaque,
      onTap: () {
        unawaited(HapticFeedback.lightImpact().catchError((Object _) {}));
        onOpen();
      },
      child: const SizedBox.square(dimension: size),
    ),
  );
}

/// Las **8 apps rápidas**: un marco HUD anclado a la esquina de abajo a la derecha (donde está el botón invisible), con las apps en dos
/// columnas de cuatro, su icono y su nombre. Tocar una la abre ([onOpen], con su ranura); una ranura vacía lleva a elegir app ([onEmpty]).
/// Tocar fuera o «atrás» lo cierra ([onClose]).
class QuickAppsPanel extends StatelessWidget {
  const QuickAppsPanel({super.key, required this.dock, required this.onOpen, required this.onEmpty, required this.onClose});

  final DockController dock;
  final ValueChanged<int> onOpen;
  final ValueChanged<int> onEmpty;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) {
    final padding = MediaQuery.paddingOf(context);
    return Stack(
      key: const Key('quick-apps'),
      children: [
        Positioned.fill(
          child: GestureDetector(
            key: const Key('quick-apps-outside'),
            behavior: HitTestBehavior.opaque,
            onTap: onClose,
            child: ColoredBox(color: Colors.black.withValues(alpha: 0.35)),
          ),
        ),
        Positioned(
          right: 12,
          bottom: 12 + padding.bottom,
          child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: Hud.quick,
            curve: Curves.easeOutCubic,
            builder: (context, t, child) => Opacity(
              opacity: t,
              child: Transform.scale(scale: 0.92 + 0.08 * t, alignment: Alignment.bottomRight, child: child),
            ),
            child: HudFrame(
              label: 'APPS RÁPIDAS',
              active: true,
              veil: Hud.solidVeil,
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
              child: ListenableBuilder(
                listenable: dock,
                builder: (context, _) {
                  final slots = dock.slots;
                  return Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      for (var row = 0; row < dockSlots ~/ 2; row++)
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            for (var col = 0; col < 2; col++)
                              _QuickTile(
                                index: row * 2 + col,
                                app: slots[row * 2 + col],
                                onTap: () {
                                  final i = row * 2 + col;
                                  if (slots[i] == null) {
                                    onEmpty(i);
                                  } else {
                                    onOpen(i);
                                  }
                                },
                              ),
                          ],
                        ),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _QuickTile extends StatelessWidget {
  const _QuickTile({required this.index, required this.app, required this.onTap});

  final int index;
  final InstalledApp? app;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final app = this.app;
    return Semantics(
      button: true,
      label: app?.label ?? 'Ranura ${index + 1} vacía',
      excludeSemantics: true,
      child: GestureDetector(
        key: Key('quick-app-$index'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: SizedBox(
          width: 108,
          height: 84,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox.square(
                dimension: 38,
                child: app == null
                    ? Icon(Icons.add_rounded, color: c.dim, size: 20)
                    : Image.memory(app.icon, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
              ),
              const SizedBox(height: 6),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Text(
                  app?.label ?? 'VACÍA',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: Hud.mono(color: app == null ? c.dim : c.ink, spacing: 0.4),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Elige la app de la ranura [slot] de las apps rápidas: el buscador y la lista de apps, a pantalla completa. Si la ranura tiene una, también
/// se puede vaciar.
Future<void> showQuickAppPicker(BuildContext context, DockController dock, int slot) =>
    showFormPage<void>(context, title: 'App rápida ${slot + 1}', builder: (_) => _QuickAppPicker(dock: dock, slot: slot));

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
        final apps = AppList.search(widget.dock.alphabetical, _query);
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
                              SizedBox.square(dimension: 30, child: Image.memory(app.icon, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink())),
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

/// Pone [app] en una de las 8 ranuras de las apps rápidas (al mantenerla en la lista de apps): se elige la ranura, y la app que hubiera ahí se
/// sustituye.
Future<void> showQuickSlotChooser(BuildContext context, DockController dock, InstalledApp app) => showFormPage<void>(
  context,
  title: 'Apps rápidas',
  builder: (context) {
    final c = context.colors;
    return ListenableBuilder(
      listenable: dock,
      builder: (context, _) {
        final slots = dock.slots;
        return ListView(
          key: const Key('quick-slot-chooser'),
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
          children: [
            Text('¿En qué lugar va ${app.label}?', style: TextStyle(fontFamily: bodyFont, color: c.ink, fontSize: 16)),
            const SizedBox(height: 12),
            for (var i = 0; i < slots.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: HudButton(
                  key: Key('quick-slot-$i'),
                  label: '${i + 1} · ${slots[i]?.label ?? 'vacía'}',
                  state: slots[i]?.package == app.package ? HudButtonState.active : HudButtonState.normal,
                  expand: true,
                  onTap: () async {
                    await dock.setSlot(i, app.package);
                    if (context.mounted) Navigator.of(context).pop();
                  },
                ),
              ),
          ],
        );
      },
    );
  },
);

/// Configuración → **Apps rápidas**: las 8 ranuras (cada una abre el buscador para cambiarla) y «Rellenar solo» (vuelven las de siempre).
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
                'Toca la esquina de abajo a la derecha de cualquier pantalla para abrirlas. También puedes mantener una app en la lista de todas las apps.',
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
                        child: slots[i] == null ? Icon(Icons.add_rounded, color: c.dim) : Image.memory(slots[i]!.icon, gaplessPlayback: true, errorBuilder: (_, _, _) => const SizedBox.shrink()),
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
