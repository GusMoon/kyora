/// La consola de la **PC** (una de las pantallas del Control, ver `control_hub.dart`): maneja la PC por la Wi-Fi, con botones grandes y un
/// dial (como las consolas de las referencias). Al abrirla se conecta sola a la PC (si está en línea) y ocupa casi toda la pantalla.
///
/// - Arriba, el riel de pestañas: **INICIO** (los 4 niveles del escritorio de Kyora, tus apps favoritas y lo básico de las ventanas),
///   el **programa de delante** (sus botones: EDGE, CODE, NOTEPAD…), **APPS**, **VENTANAS** y **TECLAS**.
/// - A la derecha, el **dial** (scroll de la PC; el centro lo cambia a volumen o brillo) y Esc, Tab y Enter.
/// - Abajo, la barra «Escribir en la PC»: abre el teclado de Kyora y lo que se teclea se ve en la PC al instante.
library;

import 'package:flutter/material.dart';

import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../widgets/edge_motion.dart';
import '../widgets/hack_text.dart';
import 'console_pages.dart';
import 'context_panel.dart';
import 'control_buttons.dart';
import 'control_panels.dart';
import 'dial.dart';
import 'type_bar.dart';
import 'window_grid.dart';

enum _Tab { home, app, apps, windows, keys }

class PcConsole extends StatefulWidget {
  const PcConsole({super.key, required this.control, this.onExit});

  final ControlController control;

  /// Vuelve a la cuadrícula de dispositivos («‹ PC» del riel y «atrás» desde INICIO). Sin esto, «atrás» sale de la sección.
  final VoidCallback? onExit;

  @override
  State<PcConsole> createState() => _PcConsoleState();
}

class _PcConsoleState extends State<PcConsole> {
  _Tab _tab = _Tab.home;

  /// El nivel del escritorio abierto en INICIO (null: la cuadrícula de INICIO).
  int? _level;

  /// La ventana que se está acomodando en la cuadrícula (null = no hay cuadrícula).
  PcWindow? _gridWindow;

  final _typeBar = GlobalKey<ControlTypeBarState>();
  DateTime? _launchedAt;
  String _lastApp = '';

  ControlController get _c => widget.control;

  @override
  void initState() {
    super.initState();
    _lastApp = _c.context.app;
    _c.addListener(_onControl);
    _c.attach();
  }

  @override
  void dispose() {
    _c.removeListener(_onControl);
    _c.detach();
    super.dispose();
  }

  /// Si se abrió una app desde el móvil y la PC ya la tiene delante, se pasa a su pestaña: ahí están sus botones.
  void _onControl() {
    final app = _c.context.app;
    final recent = _launchedAt != null && DateTime.now().difference(_launchedAt!) < const Duration(seconds: 8);
    if (app != _lastApp && app.isNotEmpty && recent && mounted && _tab != _Tab.app) {
      _launchedAt = null;
      setState(() {
        _tab = _Tab.app;
        _gridWindow = null;
      });
    }
    _lastApp = app;
  }

  void _launched() => _launchedAt = DateTime.now();

  void _go(_Tab tab) {
    setState(() {
      _tab = tab;
      _gridWindow = null;
    });
    if (tab == _Tab.windows) _c.refreshWindows();
    if (tab == _Tab.apps && !_c.appsLoaded) _c.loadApps();
  }

  void _openLevel(int level) {
    setState(() => _level = level);
    _c.openLevel(level, _c.levels.level(level)?.cards.firstOrNull?.key);
  }

  void _closeLevel() {
    setState(() => _level = null);
    _c.closeLevel();
  }

  bool get _canLeave => _gridWindow == null && _level == null && _tab == _Tab.home;

  void _back() {
    if (_gridWindow != null) {
      setState(() => _gridWindow = null);
    } else if (_level != null) {
      _closeLevel();
    } else if (_tab != _Tab.home) {
      _go(_Tab.home);
    }
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => PopScope(
        // «atrás» primero cierra la cuadrícula, luego el nivel y luego vuelve a INICIO; ahí, a los dispositivos (o, sin ellos, sale)
        canPop: _canLeave && widget.onExit == null,
        onPopInvokedWithResult: (didPop, _) {
          if (didPop) return;
          if (_canLeave) {
            widget.onExit?.call();
          } else {
            _back();
          }
        },
        child: Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 2), child: LayoutBuilder(builder: _body)),
      ),
    );
  }

  Widget _page() {
    final c = _c;
    final grid = _gridWindow;
    switch (_tab) {
      case _Tab.home:
        final level = _level;
        if (level != null) return ControlLevelPage(key: ValueKey('level-page-$level'), control: c, level: level, onBack: _closeLevel);
        return ControlHomePage(control: c, onLevel: _openLevel, onApps: () => _go(_Tab.apps), onLaunched: _launched);
      case _Tab.app:
        return ControlAppPage(control: c, onAsk: () => _typeBar.currentState?.expectKeyboard(), onType: () => _typeBar.currentState?.focus());
      case _Tab.apps:
        return ControlAppsPanel(control: c, onLaunched: _launched);
      case _Tab.windows:
        if (grid != null) return WindowGrid(key: ValueKey('grid-${grid.hwnd}'), control: c, window: grid, onClose: () => setState(() => _gridWindow = null));
        return ControlWindowsPanel(control: c, onGrid: (w) => setState(() => _gridWindow = w));
      case _Tab.keys:
        return ControlKeysPanel(control: c);
    }
  }

  Widget _body(BuildContext context, BoxConstraints box) {
    final c = _c;
    final colors = context.colors;
    final online = c.online;
    final ctx = c.context;
    // si el programa de delante se fue (o no hay), la pestaña de programa se esconde y se vuelve a INICIO
    final appTab = online && ctx.app.isNotEmpty;
    final tab = (_tab == _Tab.app && !appTab) ? _Tab.home : _tab;
    final dialWidth = (box.maxWidth * 0.27).clamp(150.0, 230.0);
    final level = switch (c.dialMode) {
      DialMode.volume => c.volume,
      DialMode.brightness => c.brightness,
      DialMode.scroll => null,
    };
    final page = tab == _tab ? _page() : ControlHomePage(control: c, onLevel: _openLevel, onApps: () => _go(_Tab.apps), onLaunched: _launched);
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EdgeSlot(child: _Rail(control: c, tab: tab, appLabel: appTab ? ctx.name : null, onTab: _go, onExit: widget.onExit)),
                  const SizedBox(height: 6),
                  Expanded(
                    child: !online
                        ? Padding(padding: const EdgeInsets.all(10), child: _Offline(control: c))
                        : EdgeSlot(child: KeyedSubtree(key: ValueKey('page-$tab-$_level-${_gridWindow?.hwnd}'), child: page)),
                  ),
                  const SizedBox(height: 6),
                  EdgeSlot(child: ControlTypeBar(key: _typeBar, control: c)),
                ],
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              width: dialWidth,
              child: HoloMaterialize(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(
                      child: ControlDial(mode: c.dialMode, enabled: online, level: level, caption: ctx.app, onTurn: c.turnDial, onCycle: c.cycleDial),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final (id, label, key) in [('esc', 'ESC', 'esc'), ('tab', 'TAB', 'tab'), ('enter', 'ENTER', 'enter')]) ...[
                          Expanded(child: ControlButton(key: Key('dial-$id'), label: label, enabled: online, onTap: () => c.key(key))),
                          if (id != 'enter') const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (c.notice != null)
          Positioned(
            left: 0,
            right: dialWidth + 10,
            bottom: 50,
            child: Center(
              child: Container(
                key: const Key('control-notice'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.92),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: colors.accent.withValues(alpha: 0.6)),
                ),
                child: Text(c.notice!, style: Holo.text(size: 11.5, color: colors.ink)),
              ),
            ),
          ),
      ],
    );
  }
}

/// El riel de pestañas de arriba y, a la derecha, cómo va la conexión (y sobre qué ventana actúan los botones de ventana).
class _Rail extends StatelessWidget {
  const _Rail({required this.control, required this.tab, required this.appLabel, required this.onTab, this.onExit});

  final ControlController control;
  final _Tab tab;

  /// El nombre del programa de delante (null: no hay pestaña de programa).
  final String? appLabel;
  final void Function(_Tab) onTab;

  /// «‹ PC»: vuelve a los dispositivos.
  final VoidCallback? onExit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (status, color) = switch (control.status) {
      ControlStatus.online => ('EN LÍNEA', c.accent),
      ControlStatus.connecting || ControlStatus.idle => ('CONECTANDO', c.dim),
      ControlStatus.noAddress => ('PC SIN CONTROL', c.warn),
      ControlStatus.unreachable => ('SIN CONEXIÓN', c.warn),
      ControlStatus.refused => ('CLAVE RECHAZADA', c.warn),
    };
    Widget tabButton(_Tab t, String label, String id) {
      final on = t == tab;
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: GestureDetector(
          key: Key('tab-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onTab(t),
          child: Container(
            constraints: const BoxConstraints(maxWidth: 120),
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: c.accent.withValues(alpha: on ? 0.22 : 0.05),
              border: Border.all(color: c.accent.withValues(alpha: on ? 0.95 : 0.35)),
            ),
            child: Text(label.toUpperCase(), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 9.5, color: on ? c.ink : c.dim, glow: false, spacing: 1.3)),
          ),
        ),
      );
    }

    return SizedBox(
      height: 34,
      child: Row(
        children: [
          if (onExit != null)
            Padding(
              padding: const EdgeInsets.only(right: 6),
              child: ControlButton(key: const Key('pc-exit'), label: '‹ PC', onTap: onExit!),
            ),
          tabButton(_Tab.home, 'Inicio', 'home'),
          if (appLabel != null) tabButton(_Tab.app, appLabel!, 'app'),
          tabButton(_Tab.apps, 'Apps', 'apps'),
          tabButton(_Tab.windows, 'Ventanas', 'windows'),
          tabButton(_Tab.keys, 'Teclas', 'keys'),
          const Spacer(),
          Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
          const SizedBox(width: 5),
          HackText(status, textKey: const Key('control-status'), style: Holo.label(size: 8.5, color: color, glow: false, spacing: 1.4)),
        ],
      ),
    );
  }
}

/// Sin conexión: por qué y qué hacer, en el sitio de los caracteres.
class _Offline extends StatelessWidget {
  const _Offline({required this.control});

  final ControlController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (title, text) = switch (control.status) {
      ControlStatus.noAddress => ('LA PC NO ANUNCIA EL CONTROL', 'Reinicia Kyora en la PC para que diga dónde encontrarla en la Wi-Fi.'),
      ControlStatus.refused => ('LA PC NO ACEPTÓ LA CLAVE', 'Espera unos segundos a que el móvil reciba la clave nueva de la PC.'),
      ControlStatus.unreachable => (
        'NO LLEGO A LA PC',
        'Conecta el móvil a la misma Wi-Fi que la PC. Si ya lo está, permite a Kyora (Python) en el firewall de Windows para redes privadas.',
      ),
      _ => ('CONECTANDO CON LA PC', 'Buscando la PC en la Wi-Fi…'),
    };
    final waiting = control.status == ControlStatus.connecting || control.status == ControlStatus.idle;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: c.background.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        key: const Key('control-offline'),
        mainAxisSize: MainAxisSize.min,
        children: [
          HackText(title, style: Holo.label(size: 11, color: waiting ? c.ink : c.warn, glow: false, spacing: 1.6), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: Holo.text(size: 12, color: c.dim, height: 1.3)),
          if (!waiting) ...[
            const SizedBox(height: 12),
            GestureDetector(
              key: const Key('control-retry'),
              behavior: HitTestBehavior.opaque,
              onTap: control.retry,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  color: c.accent.withValues(alpha: 0.1),
                  border: Border.all(color: c.accent.withValues(alpha: 0.8)),
                ),
                child: Text('REINTENTAR', style: Holo.label(size: 10, color: c.ink, glow: false, spacing: 1.6)),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
