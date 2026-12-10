/// La sección Control: el teclado curvo que maneja la PC por la Wi-Fi. A la izquierda el abanico de comandos (ventanas, apps, volumen,
/// brillo, Ctrl/Alt/Esc/Tab/Supr y lo que se hace con una ventana); a la derecha las filas de caracteres, que escriben en la PC al
/// momento. En el hueco del abanico se ve si hay conexión y sobre qué ventana actúan las teclas de ventana.
library;

import 'package:flutter/material.dart';

import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';
import '../widgets/edge_motion.dart';
import '../widgets/hack_text.dart';
import 'arc_keyboard.dart';
import 'arc_layout.dart';
import 'control_panels.dart';

enum _Panel { windows, apps }

enum _Shift { off, once, lock }

class ControlSection extends StatefulWidget {
  const ControlSection({super.key, required this.control});

  final ControlController control;

  /// Cuánto sube o baja el volumen y el brillo cada pulsación (y cada repetición al mantener).
  static const volumeStep = 4, brightnessStep = 5;

  @override
  State<ControlSection> createState() => _ControlSectionState();
}

class _ControlSectionState extends State<ControlSection> {
  CharPage _page = CharPage.letters;
  _Shift _shift = _Shift.off;
  _Panel? _panel;

  ControlController get _c => widget.control;

  @override
  void initState() {
    super.initState();
    _c.attach();
  }

  @override
  void dispose() {
    _c.detach();
    super.dispose();
  }

  void _toggle(_Panel panel) {
    setState(() => _panel = _panel == panel ? null : panel);
    if (_panel == _Panel.windows) _c.refreshWindows();
    if (_panel == _Panel.apps && !_c.appsLoaded) _c.loadApps();
  }

  void _onKey(ArcKey k, {bool alternate = false}) {
    final c = _c;
    switch (k.action) {
      case ArcAction.char:
        var text = alternate ? (arcAlternates[k.value] ?? k.value) : k.value;
        if (_shift != _Shift.off) text = text.toUpperCase();
        c.type(text);
        if (_shift == _Shift.once) setState(() => _shift = _Shift.off);
      case ArcAction.space:
        c.type(' ');
      case ArcAction.backspace:
        c.key('backspace');
      case ArcAction.enter:
        c.key('enter');
      case ArcAction.left:
        c.key('left');
      case ArcAction.right:
        c.key('right');
      case ArcAction.up:
        c.key('up');
      case ArcAction.down:
        c.key('down');
      case ArcAction.esc:
        c.key('esc');
      case ArcAction.tab:
        c.key('tab');
      case ArcAction.delete:
        c.key('delete');
      case ArcAction.shift:
        setState(() => _shift = _Shift.values[(_shift.index + 1) % _Shift.values.length]);
      case ArcAction.page:
        setState(() {
          _page = _page == CharPage.letters ? CharPage.symbols : CharPage.letters;
          _shift = _Shift.off;
        });
      case ArcAction.ctrl:
        c.toggleMod(ControlMod.ctrl);
      case ArcAction.alt:
        c.toggleMod(ControlMod.alt);
      case ArcAction.windows:
        _toggle(_Panel.windows);
      case ArcAction.apps:
        _toggle(_Panel.apps);
      case ArcAction.volumeDown:
        c.changeVolume(-ControlSection.volumeStep);
      case ArcAction.volumeUp:
        c.changeVolume(ControlSection.volumeStep);
      case ArcAction.mute:
        c.toggleMute();
      case ArcAction.brightnessDown:
        c.changeBrightness(-ControlSection.brightnessStep);
      case ArcAction.brightnessUp:
        c.changeBrightness(ControlSection.brightnessStep);
      case ArcAction.focus:
        c.focusTarget();
      case ArcAction.minimize:
        c.minimizeTarget();
      case ArcAction.maximize:
        c.placeTarget('max');
      case ArcAction.placeLeft:
        c.placeTarget('left');
      case ArcAction.placeRight:
        c.placeTarget('right');
      case ArcAction.close:
        c.closeTarget();
      case ArcAction.deskPrev:
        c.moveTarget(-1);
      case ArcAction.deskNew:
        c.moveTarget(null);
      case ArcAction.deskNext:
        c.moveTarget(1);
    }
  }

  static const _windowKeys = {
    'cmd-focus',
    'cmd-min',
    'cmd-max',
    'cmd-close',
    'cmd-place-left',
    'cmd-place-right',
    'cmd-desk-prev',
    'cmd-desk-new',
    'cmd-desk-next',
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => PopScope(
        // «atrás» primero cierra la lista abierta; sin lista, vuelve al inicio
        canPop: _panel == null,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _panel != null) setState(() => _panel = null);
        },
        child: Padding(padding: const EdgeInsets.fromLTRB(10, 4, 10, 2), child: LayoutBuilder(builder: _body)),
      ),
    );
  }

  Widget _body(BuildContext context, BoxConstraints box) {
    final c = _c;
    final colors = context.colors;
    final size = box.biggest;
    final fit = ArcFit(size);
    final layout = ArcLayout.of(_page);
    final online = c.online;
    final target = c.target;
    final panelRect = fit.rectToLocal(layout.panel);
    // el hueco del abanico: lo que se ve de él dentro del lienzo
    const hub = ArcLayout.fanCenter;
    final hubRect = fit.rectToLocal(Rect.fromLTRB(hub.dx - 66, hub.dy - 70, hub.dx + 66, ArcLayout.design.height - 4));
    return Stack(
      children: [
        Positioned.fill(
          child: HoloMaterialize(
            child: ArcKeyboard(
              key: const Key('control-keyboard'),
              layout: layout,
              onKey: _onKey,
              enabled: online,
              showChars: _panel == null,
              uppercase: _shift != _Shift.off && _page == CharPage.letters,
              volume: c.volume,
              brightness: c.brightness,
              active: {
                if (c.mods.contains(ControlMod.ctrl)) 'cmd-ctrl',
                if (c.mods.contains(ControlMod.alt)) 'cmd-alt',
                if (_shift != _Shift.off) 'key-shift',
                if (c.muted) 'cmd-mute',
                if (_panel == _Panel.windows) 'cmd-windows',
                if (_panel == _Panel.apps) 'cmd-apps',
              },
              disabled: {
                if (target == null) ..._windowKeys,
                if (c.brightness == null) ...{'cmd-bright-down', 'cmd-bright-up'},
              },
            ),
          ),
        ),
        Positioned.fromRect(
          rect: hubRect,
          child: IgnorePointer(child: _Hub(control: c, target: target)),
        ),
        if (!online)
          Positioned.fromRect(rect: panelRect.deflate(16), child: _Offline(control: c))
        else if (_panel != null)
          Positioned.fromRect(
            rect: panelRect,
            child: EdgeSlot(
              child: switch (_panel!) {
                _Panel.windows => ControlWindowsPanel(control: c),
                _Panel.apps => ControlAppsPanel(control: c),
              },
            ),
          ),
        if (c.notice != null)
          Positioned(
            left: panelRect.left,
            right: size.width - panelRect.right,
            bottom: 0,
            child: Center(
              child: Container(
                key: const Key('control-notice'),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: colors.background.withValues(alpha: 0.9),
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

/// El centro del abanico: el estado de la conexión y la ventana sobre la que actúan las teclas de ventana.
class _Hub extends StatelessWidget {
  const _Hub({required this.control, required this.target});

  final ControlController control;
  final PcWindow? target;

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
    final detail = !control.online ? '' : (target == null ? 'sin ventana elegida' : target!.label);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        HackText(status, textKey: const Key('control-status'), style: Holo.label(size: 9, color: color, glow: false, spacing: 1.6)),
        const SizedBox(height: 3),
        Text(
          detail,
          key: const Key('control-target'),
          maxLines: 2,
          textAlign: TextAlign.center,
          overflow: TextOverflow.ellipsis,
          style: Holo.text(size: 9.5, color: c.dim, height: 1.15),
        ),
      ],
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
