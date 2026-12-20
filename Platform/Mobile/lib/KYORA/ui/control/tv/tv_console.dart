/// La consola de una **televisión** (una de las pantallas del Control, ver `control_hub.dart`): el mismo estilo que la de la PC (riel de
/// pestañas, botones grandes, dial a la derecha y barra de escribir abajo), pero con el mando de la tele.
///
/// - Riel: **‹ TV**, **MANDO · APPS · CANALES · PRESENTAR** y cómo va la conexión.
/// - Dial: gira el **volumen**; tocar el centro lo cambia a **canal**. Debajo, Atrás, Inicio y OK.
/// - Abajo: «Escribir en la tele» (el teclado de Kyora manda el texto a la caja de texto que la tele tenga delante).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../../data/tv/screen_cast.dart';
import '../../../data/tv/tv_device.dart';
import '../../../state/control_controller.dart';
import '../../../state/tv_controller.dart';
import '../../../theme.dart';
import '../../holo/holo.dart';
import '../../widgets/edge_motion.dart';
import '../../widgets/hack_text.dart';
import '../control_buttons.dart';
import '../dial.dart';
import 'tv_pages.dart';

enum _TvTab { remote, apps, channels, present }

class TvConsole extends StatefulWidget {
  const TvConsole({super.key, required this.control, required this.cast, required this.onExit});

  final TvController control;
  final ScreenCast cast;

  /// «‹ TV» y «atrás» desde MANDO: vuelve a los dispositivos.
  final VoidCallback onExit;

  @override
  State<TvConsole> createState() => _TvConsoleState();
}

class _TvConsoleState extends State<TvConsole> {
  _TvTab _tab = _TvTab.remote;
  bool _mirroring = false;
  String _status = '';

  TvController get _c => widget.control;

  @override
  void initState() {
    super.initState();
    _c.attach();
    widget.cast.mirroring().then((on) {
      if (mounted && on) setState(() => _mirroring = true);
    });
  }

  @override
  void dispose() {
    _c.detach();
    super.dispose();
  }

  void _go(_TvTab tab) {
    setState(() => _tab = tab);
    if (tab == _TvTab.apps && !_c.appsLoaded) _c.loadApps();
    if (tab == _TvTab.channels) {
      if (!_c.channelsLoaded) _c.loadChannels();
      if (_c.inputs.isEmpty) _c.loadInputs();
    }
  }

  void _back() {
    if (_tab != _TvTab.remote) {
      _go(_TvTab.remote);
    } else {
      widget.onExit();
    }
  }

  Future<void> _cast() async {
    await _c.openScreenShare();
    final ok = await widget.cast.openCastPanel();
    if (!mounted) return;
    setState(() => _status = ok ? 'Elige tu tele en la lista de «Transmitir» del móvil.' : 'Este teléfono no ofrece «Transmitir». Prueba el espejo de Kyora.');
  }

  Future<void> _mirror() async {
    if (_mirroring) {
      await widget.cast.mirrorStop();
      await _c.button(TvButton.home);
      if (mounted) {
        setState(() {
          _mirroring = false;
          _status = '';
        });
      }
      return;
    }
    setState(() => _status = 'Pidiendo permiso para capturar la pantalla…');
    final url = await widget.cast.mirrorStart();
    if (!mounted) return;
    if (url == null) {
      setState(() => _status = 'No se pudo iniciar el espejo (¿diste el permiso de captura de pantalla?).');
      return;
    }
    await _c.openUrl(url);
    if (mounted) {
      setState(() {
        _mirroring = true;
        _status = '';
      });
    }
  }

  Widget _page() => switch (_tab) {
    _TvTab.remote => TvRemotePage(control: _c),
    _TvTab.apps => TvAppsPage(control: _c),
    _TvTab.channels => TvChannelsPage(control: _c),
    _TvTab.present => TvPresentPage(control: _c, mirroring: _mirroring, status: _status, onCast: _cast, onMirror: _mirror),
  };

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _c,
      builder: (context, _) => PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop) _back();
        },
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 4, 10, 2),
          child: _c.snapshot.link == TvLink.code ? _TvCode(control: _c, onExit: widget.onExit) : LayoutBuilder(builder: _body),
        ),
      ),
    );
  }

  Widget _body(BuildContext context, BoxConstraints box) {
    final c = _c;
    final colors = context.colors;
    final online = c.online;
    final snap = c.snapshot;
    final dialWidth = (box.maxWidth * 0.27).clamp(150.0, 230.0);
    return Stack(
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  EdgeSlot(
                    child: _TvRail(control: c, tab: _tab, mirroring: _mirroring, onTab: _go, onExit: widget.onExit),
                  ),
                  const SizedBox(height: 6),
                  Expanded(
                    child: online
                        ? EdgeSlot(child: KeyedSubtree(key: ValueKey('tv-page-$_tab'), child: _page()))
                        : Padding(padding: const EdgeInsets.all(6), child: _TvOffline(control: c)),
                  ),
                  const SizedBox(height: 6),
                  EdgeSlot(child: _TvTypeBar(control: c)),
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
                      child: ControlDial(
                        mode: c.dial == TvDial.volume ? DialMode.volume : DialMode.scroll,
                        name: c.dial == TvDial.channel ? 'CANAL' : null,
                        level: c.dial == TvDial.volume ? snap.volume : null,
                        caption: appCaption(snap.appId),
                        enabled: online,
                        onTurn: (steps) => c.turnDial(steps.round()),
                        onCycle: c.cycleDial,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        for (final (id, label, button) in [('back', 'ATRÁS', TvButton.back), ('home', 'INICIO', TvButton.home), ('ok', 'OK', TvButton.enter)]) ...[
                          Expanded(
                            child: ControlButton(key: Key('dial-$id'), label: label, enabled: online, onTap: () => c.button(button)),
                          ),
                          if (id != 'ok') const SizedBox(width: 6),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        if (online && c.note.isNotEmpty)
          Positioned(
            left: 0,
            right: dialWidth + 10,
            bottom: 50,
            child: Center(
              child: GestureDetector(
                onTap: c.dismissNote,
                child: Container(
                  key: const Key('tv-note'),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                  decoration: BoxDecoration(
                    color: colors.background.withValues(alpha: 0.92),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(color: colors.warn.withValues(alpha: 0.7)),
                  ),
                  child: Text(c.note, maxLines: 2, overflow: TextOverflow.ellipsis, style: Holo.text(size: 11.5, color: colors.ink)),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

/// El riel de arriba: volver a los dispositivos, las pestañas y cómo va la conexión con la tele.
class _TvRail extends StatelessWidget {
  const _TvRail({required this.control, required this.tab, required this.mirroring, required this.onTab, required this.onExit});

  final TvController control;
  final _TvTab tab;
  final bool mirroring;
  final void Function(_TvTab) onTab;
  final VoidCallback onExit;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final (status, color) = switch (control.snapshot.link) {
      TvLink.online => ('EN LÍNEA', c.accent),
      TvLink.connecting || TvLink.idle => ('CONECTANDO', c.dim),
      TvLink.pairing => ('ACEPTA EN TV', c.warn),
      TvLink.code => ('PON EL CÓDIGO', c.warn),
      TvLink.offline => (control.waking ? 'ENCENDIENDO' : 'SIN CONEXIÓN', control.waking ? c.accent : c.warn),
      TvLink.refused => ('RECHAZADA', c.warn),
    };
    Widget tabButton(_TvTab t, String label, String id, {bool lit = false}) {
      final on = t == tab;
      return Padding(
        padding: const EdgeInsets.only(right: 4),
        child: GestureDetector(
          key: Key('tvtab-$id'),
          behavior: HitTestBehavior.opaque,
          onTap: () => onTab(t),
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 7),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(8),
              color: c.accent.withValues(alpha: on ? 0.22 : 0.05),
              border: Border.all(color: c.accent.withValues(alpha: on ? 0.95 : 0.35)),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                // el punto de «presentando»: se ve desde cualquier pestaña
                if (lit) ...[Container(key: const Key('tv-mirroring'), width: 6, height: 6, decoration: BoxDecoration(shape: BoxShape.circle, color: c.accent)), const SizedBox(width: 5)],
                Text(label.toUpperCase(), maxLines: 1, style: Holo.label(size: 9.5, color: on ? c.ink : c.dim, glow: false, spacing: 1.3)),
              ],
            ),
          ),
        ),
      );
    }

    return SizedBox(
      height: 34,
      child: Row(
        children: [
          Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ControlButton(key: const Key('tv-exit'), label: '‹ TV', onTap: onExit),
          ),
          tabButton(_TvTab.remote, 'Mando', 'remote'),
          tabButton(_TvTab.apps, 'Apps', 'apps'),
          // una Google TV no da lista de canales ni admite presentar: ahí solo se ofrece lo que funciona
          if (control.features.channelList) tabButton(_TvTab.channels, 'Canales', 'channels'),
          if (control.features.present) tabButton(_TvTab.present, 'Presentar', 'present', lit: mirroring),
          const Spacer(),
          Container(width: 7, height: 7, decoration: BoxDecoration(shape: BoxShape.circle, color: color)),
          const SizedBox(width: 5),
          Flexible(
            child: HackText(status, textKey: const Key('tv-status'), maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.label(size: 8.5, color: color, glow: false, spacing: 1.4)),
          ),
        ],
      ),
    );
  }
}

/// La tele no está en línea: por qué, y encenderla o reintentar.
class _TvOffline extends StatelessWidget {
  const _TvOffline({required this.control});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final name = control.device.name;
    final (title, text) = switch (control.snapshot.link) {
      TvLink.pairing => ('ACEPTA EN LA TELE', 'La tele te preguntó «¿Permitir?». Acéptalo con su mando para que el móvil la pueda manejar (solo la primera vez).'),
      TvLink.refused => ('LA TELE NO ACEPTÓ AL MÓVIL', control.note.isNotEmpty ? control.note : 'Vuelve a intentarlo y acepta «Permitir» en su pantalla.'),
      TvLink.offline => (
        control.waking ? 'ENCENDIENDO LA TELE' : 'LA TELE NO CONTESTA',
        control.note.isNotEmpty ? control.note : '¿Está encendida y en la misma Wi-Fi que el móvil? Si está apagada, enciéndela desde aquí.',
      ),
      _ => ('CONECTANDO CON LA TELE', 'Buscando $name en la Wi-Fi…'),
    };
    final link = control.snapshot.link;
    final waiting = link == TvLink.connecting || link == TvLink.idle || link == TvLink.pairing;
    return Container(
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
      decoration: BoxDecoration(
        color: c.background.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.accent.withValues(alpha: 0.35)),
      ),
      child: Column(
        key: const Key('tv-offline'),
        mainAxisSize: MainAxisSize.min,
        children: [
          HackText(title, style: Holo.label(size: 11, color: waiting || control.waking ? c.ink : c.warn, glow: false, spacing: 1.6), textAlign: TextAlign.center),
          const SizedBox(height: 8),
          Text(text, textAlign: TextAlign.center, style: Holo.text(size: 12, color: c.dim, height: 1.3)),
          if (!waiting) ...[
            const SizedBox(height: 12),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (link == TvLink.offline) ...[
                  ControlButton(key: const Key('tv-wake'), label: 'ENCENDER', enabled: !control.waking, onTap: control.powerOn),
                  const SizedBox(width: 10),
                ],
                ControlButton(key: const Key('tv-retry'), label: 'REINTENTAR', onTap: control.reconnect),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

/// La Google TV enseña un código: se escribe aquí y queda emparejada. Ocupa toda la consola para que quepa con el teclado abierto.
class _TvCode extends StatefulWidget {
  const _TvCode({required this.control, required this.onExit});

  final TvController control;
  final VoidCallback onExit;

  @override
  State<_TvCode> createState() => _TvCodeState();
}

class _TvCodeState extends State<_TvCode> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    void send() => unawaited(widget.control.submitCode(_code.text));
    return ListView(
      key: const Key('tv-code'),
      padding: const EdgeInsets.all(8),
      children: [
        Row(
          children: [
            ControlButton(key: const Key('tv-exit'), label: '‹ TV', onTap: widget.onExit),
            const SizedBox(width: 12),
            Expanded(child: Text('ESCRIBE EL CÓDIGO DE LA TELE', style: Holo.label(size: 11, color: c.ink, glow: false, spacing: 1.6))),
          ],
        ),
        const SizedBox(height: 8),
        Text('${widget.control.device.name} está enseñando 6 letras y números. Solo se pide la primera vez.', style: Holo.text(size: 12, color: c.dim)),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: const Key('tv-code-field'),
                controller: _code,
                autocorrect: false,
                enableSuggestions: false,
                textCapitalization: TextCapitalization.characters,
                maxLength: 6,
                onSubmitted: (_) => send(),
                style: Holo.text(size: 18, color: c.ink),
                decoration: const InputDecoration(isDense: true, counterText: '', hintText: 'A1B2C3'),
              ),
            ),
            const SizedBox(width: 10),
            ControlButton(key: const Key('tv-code-send'), label: 'EMPAREJAR', onTap: send),
          ],
        ),
        if (widget.control.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 6), child: Text(widget.control.note, style: Holo.text(size: 12, color: c.warn))),
      ],
    );
  }
}

/// «Escribir en la tele»: lo que se teclea se escribe en la caja de texto que la tele tenga delante (buscador de Netflix, YouTube…).
class _TvTypeBar extends StatefulWidget {
  const _TvTypeBar({required this.control});

  final TvController control;

  @override
  State<_TvTypeBar> createState() => _TvTypeBarState();
}

class _TvTypeBarState extends State<_TvTypeBar> {
  final _focus = FocusNode();
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    _focus.addListener(() {
      if (_focus.hasFocus) _text.clear();
    });
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final online = widget.control.online;
    return SizedBox(
      height: 38,
      child: TextField(
        key: const Key('tv-type-field'),
        focusNode: _focus,
        controller: _text,
        enabled: online,
        // cada cambio reemplaza lo que hay en la caja de la tele: se ve al instante, también al borrar
        onChanged: (value) => widget.control.text(value, replace: true),
        onSubmitted: (_) {
          widget.control.enter();
          _text.clear();
          _focus.unfocus();
        },
        textInputAction: TextInputAction.send,
        autocorrect: false,
        enableSuggestions: false,
        style: Holo.text(size: 13, color: c.ink),
        cursorColor: c.accent,
        decoration: InputDecoration(
          isDense: true,
          prefixIcon: Icon(Icons.keyboard_alt_outlined, size: 18, color: online ? c.accent : c.dim),
          prefixIconConstraints: const BoxConstraints(minWidth: 36, minHeight: 20),
          hintText: 'Escribir en la tele (buscador de una app…)',
          hintStyle: Holo.text(size: 12, color: c.dim),
          contentPadding: const EdgeInsets.symmetric(horizontal: 6, vertical: 9),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent.withValues(alpha: 0.45))),
          disabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent.withValues(alpha: 0.18))),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(10), borderSide: BorderSide(color: c.accent)),
        ),
      ),
    );
  }
}
