/// Lo que ocupa el sitio de los caracteres al tocar VENTANAS o APPS: la lista de ventanas de la PC (por escritorio, las que se ven y las
/// que no) o las aplicaciones del Menú Inicio con un índice A–Z. Elegir una ventana hace que las teclas de ventana (FOCO, MIN, MAX,
/// CERRAR, IZQUIERDA, DERECHA y la tira de escritorios) actúen sobre ella.
library;

import 'package:flutter/material.dart';

import '../../data/gesture_settings.dart';
import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../widgets/hack_text.dart';

class _Frame extends StatelessWidget {
  const _Frame({required this.title, required this.child, this.trailing});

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
  const ControlWindowsPanel({super.key, required this.control});

  final ControlController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final total = control.allWindows.length;
    return _Frame(
      title: 'VENTANAS: $total',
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
                  for (final w in desk.windows) _WindowRow(window: w, desktop: desk, control: control),
                ],
              ],
            ),
    );
  }
}

class _WindowRow extends StatelessWidget {
  const _WindowRow({required this.window, required this.desktop, required this.control});

  final PcWindow window;
  final PcDesktop desktop;
  final ControlController control;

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
      onTap: () => control.choose(window),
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
  const ControlAppsPanel({super.key, required this.control});

  final ControlController control;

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

  void _jump(String letter) {
    final apps = widget.control.apps;
    final index = apps.indexWhere((a) => letter == '#' ? _initial(a.name) == '#' : _initial(a.name).compareTo(letter) >= 0 && _initial(a.name) != '#');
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
    return _Frame(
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
                    itemCount: apps.length,
                    itemBuilder: (context, i) {
                      final app = apps[i];
                      return GestureDetector(
                        key: Key('app-${app.id}'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => control.launch(app),
                        child: Container(
                          alignment: Alignment.centerLeft,
                          padding: const EdgeInsets.symmetric(horizontal: 6),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: c.accent.withValues(alpha: 0.12)))),
                          child: Text(app.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 12.5, color: c.ink)),
                        ),
                      );
                    },
                  ),
                ),
                const SizedBox(width: 4),
                // el índice: una columna de letras que salta a la primera app que empieza así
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
