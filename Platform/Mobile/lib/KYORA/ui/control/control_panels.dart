/// Lo que se abre a la derecha del arco: las apps de la PC (las favoritas primero), sus ventanas (tocar una la trae al frente y
/// mantenerla abre la cuadrícula para acomodarla) y las teclas que no caben en el arco. El panel del contexto está en `context_panel.dart`.
library;

import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import 'control_buttons.dart';
import '../widgets/hack_text.dart';

class ControlFrame extends StatelessWidget {
  const ControlFrame({super.key, required this.title, required this.child, this.trailing});

  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        color: c.accent.withValues(alpha: 0.05),
        border: Border.all(color: c.accent.withValues(alpha: 0.5)),
      ),
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: HackText(title, style: Holo.label(size: 10.5, color: c.ink, glow: false, spacing: 1.6))),
              ?trailing,
            ],
          ),
          const SizedBox(height: 6),
          Expanded(child: child),
        ],
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag(this.text, {this.strong = false});

  final String text;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(4),
        border: Border.all(color: c.accent.withValues(alpha: strong ? 0.8 : 0.35)),
      ),
      child: Text(text, style: Holo.label(size: 7.5, color: strong ? c.ink : c.dim, glow: false, spacing: 1)),
    );
  }
}

/// Las ventanas de la PC, escritorio por escritorio.
class ControlWindowsPanel extends StatelessWidget {
  const ControlWindowsPanel({super.key, required this.control, required this.onGrid});

  final ControlController control;

  /// Mantener una ventana: abrir la cuadrícula para acomodarla.
  final void Function(PcWindow window) onGrid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = control.allWindows.length;
    final has = control.target != null;
    ControlButton button(String key, String label, VoidCallback tap) => ControlButton(key: Key(key), label: label, enabled: has, onTap: tap);
    final frame = ControlFrame(
      title: 'VENTANAS: $total · MANTENER = ACOMODAR',
      trailing: GestureDetector(
        key: const Key('control-refresh'),
        behavior: HitTestBehavior.opaque,
        onTap: control.refreshWindows,
        child: Padding(padding: const EdgeInsets.all(4), child: Icon(Icons.refresh_rounded, size: 16, color: c.accent)),
      ),
      child: total == 0
          ? Center(child: Text('No hay ventanas abiertas en la PC', style: Holo.text(size: 12, color: c.dim)))
          : ListView(
              key: const Key('control-windows'),
              padding: EdgeInsets.zero,
              children: [
                for (final desk in control.desktops) ...[
                  Padding(
                    padding: const EdgeInsets.only(top: 4, bottom: 3),
                    child: Text(
                      'ESCRITORIO ${desk.name}${desk.active ? ' - A LA VISTA' : ''}',
                      style: Holo.label(size: 8, color: desk.active ? c.accent : c.dim, glow: false, spacing: 1.4),
                    ),
                  ),
                  for (final w in desk.windows) _WindowRow(window: w, desktop: desk, control: control, onGrid: onGrid),
                ],
              ],
            ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: frame),
        const SizedBox(height: 6),
        SizedBox(
          height: 36,
          child: ListView(
            key: const Key('window-buttons'),
            scrollDirection: Axis.horizontal,
            children: [
              for (final b in [
                button('wb-min', 'MÍN', control.minimizeTarget),
                button('wb-max', 'MÁX', () => control.placeTarget('max')),
                button('wb-left', 'IZQ', () => control.placeTarget('left')),
                button('wb-right', 'DER', () => control.placeTarget('right')),
                button('wb-close', 'CERRAR', control.closeTarget),
                button('wb-desk-prev', '‹ ESCR', () => control.moveTarget(-1)),
                button('wb-desk-new', 'ESCR NUEVO', () => control.moveTarget(null)),
                button('wb-desk-next', 'ESCR ›', () => control.moveTarget(1)),
              ])
                Padding(padding: const EdgeInsets.only(right: 6), child: b),
            ],
          ),
        ),
      ],
    );
  }
}

class _WindowRow extends StatelessWidget {
  const _WindowRow({required this.window, required this.desktop, required this.control, required this.onGrid});

  final PcWindow window;
  final PcDesktop desktop;
  final ControlController control;
  final void Function(PcWindow window) onGrid;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final chosen = control.isChosen(window);
    final target = control.target?.hwnd == window.hwnd;
    final (tag, strong) = switch (window) {
      PcWindow(focused: true) => ('AL FRENTE', true),
      PcWindow(minimized: true) => ('MINIMIZADA', false),
      _ when !desktop.active => ('OCULTA', false),
      _ => ('VISIBLE', false),
    };
    return GestureDetector(
      key: Key('win-${window.hwnd}'),
      behavior: HitTestBehavior.opaque,
      onTap: () => control.bringToFront(window),
      onLongPress: () => onGrid(window),
      child: AnimatedContainer(
        duration: Holo.fast,
        margin: const EdgeInsets.only(bottom: 3),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(7),
          color: c.accent.withValues(alpha: chosen ? 0.22 : 0.04),
          border: Border.all(color: c.accent.withValues(alpha: chosen ? 0.95 : (target ? 0.5 : 0.18))),
        ),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(window.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, color: c.ink)),
                  if (window.app.isNotEmpty && window.app != window.label)
                    Text(window.app, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 10, color: c.dim)),
                ],
              ),
            ),
            const SizedBox(width: 6),
            _Tag(tag, strong: strong),
          ],
        ),
      ),
    );
  }
}

/// Las aplicaciones de la PC: tocar una la abre allí.
class ControlAppsPanel extends StatefulWidget {
  const ControlAppsPanel({super.key, required this.control, this.onLaunched});

  final ControlController control;

  /// Se abrió una app desde la lista.
  final VoidCallback? onLaunched;

  static const rowHeight = 30.0;

  @override
  State<ControlAppsPanel> createState() => _ControlAppsPanelState();
}

class _ControlAppsPanelState extends State<ControlAppsPanel> {
  final _scroll = ScrollController();

  static const _letters = '#ABCDEFGHIJKLMNOPQRSTUVWXYZ';

  static String _initial(String name) {
    final first = name.trim().isEmpty ? '#' : name.trim()[0].toUpperCase();
    const plain = {'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U', 'Ñ': 'N'};
    final letter = plain[first] ?? first;
    return _letters.contains(letter) && letter != '#' ? letter : '#';
  }

  /// Las filas: un título «FAVORITAS» con las favoritas (si hay), un título «TODAS» y las demás. Cada una es un título (String) o una app.
  List<Object> _rows(ControlController control) {
    final favs = [for (final id in control.favorites) ...control.apps.where((a) => a.id == id)];
    final rest = [for (final a in control.apps) if (!control.favorites.contains(a.id)) a];
    return [if (favs.isNotEmpty) ...['FAVORITAS', ...favs, 'TODAS'], ...rest];
  }

  void _jump(String letter) {
    final control = widget.control;
    final rows = _rows(control);
    final index = rows.indexWhere((r) => r is PcApp && !control.isFavorite(r) && (letter == '#' ? _initial(r.name) == '#' : _initial(r.name).compareTo(letter) >= 0 && _initial(r.name) != '#'));
    if (index < 0 || !_scroll.hasClients) return;
    _scroll.jumpTo((index * ControlAppsPanel.rowHeight).clamp(0, _scroll.position.maxScrollExtent));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final control = widget.control;
    final apps = control.apps;
    final rows = _rows(control);
    return ControlFrame(
      title: 'APPS DE LA PC: ${apps.length}',
      child: !control.appsLoaded
          ? Center(child: Text('Pidiendo la lista a la PC…', style: Holo.text(size: 12, color: c.dim)))
          : apps.isEmpty
          ? Center(child: Text('La PC aún no tiene la lista de apps', style: Holo.text(size: 12, color: c.dim)))
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: ListView.builder(
                    key: const Key('control-apps'),
                    controller: _scroll,
                    padding: EdgeInsets.zero,
                    itemExtent: ControlAppsPanel.rowHeight,
                    itemCount: rows.length,
                    itemBuilder: (context, i) {
                      final row = rows[i];
                      if (row is String) {
                        return Align(
                          alignment: Alignment.bottomLeft,
                          child: Padding(
                            padding: const EdgeInsets.only(left: 6, bottom: 3),
                            child: Text(row, style: Holo.label(size: 8, color: c.accent, glow: false, spacing: 1.4)),
                          ),
                        );
                      }
                      final app = row as PcApp;
                      final fav = control.isFavorite(app);
                      return Container(
                        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.accent.withValues(alpha: 0.12)))),
                        child: Row(
                          children: [
                            Expanded(
                              child: GestureDetector(
                                key: Key('app-${app.id}'),
                                behavior: HitTestBehavior.opaque,
                                onTap: () {
                                  control.launch(app);
                                  widget.onLaunched?.call();
                                },
                                child: Container(
                                  alignment: Alignment.centerLeft,
                                  padding: const EdgeInsets.symmetric(horizontal: 6),
                                  child: Text(app.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, color: c.ink)),
                                ),
                              ),
                            ),
                            GestureDetector(
                              key: Key('fav-${app.id}'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => control.toggleFavorite(app),
                              child: SizedBox(
                                width: 34,
                                height: ControlAppsPanel.rowHeight,
                                child: Icon(fav ? Icons.star_rounded : Icons.star_outline_rounded, size: 18, color: fav ? c.accent : c.dim),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 4),
                // el índice: una columna de letras que salta a la primera app (no favorita) que empieza así
                SizedBox(
                  width: 18,
                  child: LayoutBuilder(
                    builder: (context, box) {
                      final each = box.maxHeight / _letters.length;
                      final slide = GestureScope.of(context).isOn(Gesture.controlLetterSlide);
                      return GestureDetector(
                        behavior: HitTestBehavior.opaque,
                        onVerticalDragUpdate: slide ? (d) => _jump(_letters[(d.localPosition.dy / each).floor().clamp(0, _letters.length - 1)]) : null,
                        onTapDown: slide ? (d) => _jump(_letters[(d.localPosition.dy / each).floor().clamp(0, _letters.length - 1)]) : null,
                        child: Column(
                          children: [
                            for (final l in _letters.split(''))
                              SizedBox(
                                height: each,
                                child: Center(
                                  child: FittedBox(child: Text(l, style: Holo.label(size: 7.5, color: c.dim, glow: false, spacing: 0))),
                                ),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
    );
  }
}

/// Las teclas que no caben en el arco: flechas, borrar, Supr, inicio/fin, página y Mayús. Las flechas y borrar se repiten al mantenerlas.
class ControlKeysPanel extends StatelessWidget {
  const ControlKeysPanel({super.key, required this.control});

  final ControlController control;

  @override
  Widget build(BuildContext context) {
    ControlButton key(String label, String name, {bool repeat = false, IconData? icon, Key? k}) =>
        ControlButton(key: k ?? Key('key-$name'), label: label, icon: icon, repeat: repeat, onTap: () => control.key(name));
    return ControlFrame(
      title: 'TECLAS DE LA PC',
      child: LayoutBuilder(
        builder: (context, box) => SingleChildScrollView(
          child: ConstrainedBox(
            constraints: BoxConstraints(minHeight: box.maxHeight),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    key('↑', 'up', repeat: true),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [key('←', 'left', repeat: true), const SizedBox(width: 6), key('↓', 'down', repeat: true), const SizedBox(width: 6), key('→', 'right', repeat: true)],
                    ),
                  ],
                ),
                const SizedBox(width: 18),
                Flexible(
                  child: Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      key('BORRAR', 'backspace', repeat: true),
                      key('SUPR', 'delete', repeat: true),
                      key('INICIO', 'home'),
                      key('FIN', 'end'),
                      key('RE PÁG', 'pageup', repeat: true),
                      key('AV PÁG', 'pagedown', repeat: true),
                      for (final (mod, label) in [(ControlMod.ctrl, 'CTRL'), (ControlMod.alt, 'ALT'), (ControlMod.shift, 'MAYÚS')])
                        ControlButton(key: Key('key-${mod.name}'), label: label, active: control.mods.contains(mod), onTap: () => control.toggleMod(mod)),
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
