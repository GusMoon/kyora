/// Las piezas del mando de la tele en HERA: el estado de la conexión (y el código de la TCL), la cruceta, los diales y las filas de botones.
library;

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../KYORA/data/tv/tv_device.dart';
import '../../../KYORA/state/tv_controller.dart';
import '../../theme/widgets.dart';

/// El nombre corto de la marca, para las filas y los filtros.
String tvBrandName(String brand) => brand == 'androidtv' ? 'TCL · Google TV' : 'LG webOS';

/// La pulsación de un botón del mando: se nota en el dedo.
void tvTap(VoidCallback action) {
  unawaited(HapticFeedback.lightImpact());
  action();
}

/// Lo que hay que saber de la conexión. No ocupa nada cuando todo va bien.
class TvStatusCard extends StatelessWidget {
  const TvStatusCard(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final link = control.snapshot.link;
    if (link == TvLink.online) {
      if (control.note.isEmpty) return const SizedBox.shrink();
      return Padding(
        padding: const EdgeInsets.only(bottom: 10),
        child: HeraCard(key: const Key('tv-note'), sand: true, onTap: control.dismissNote, child: Text(control.note, style: hBody(12))),
      );
    }
    if (link == TvLink.code) return Padding(padding: const EdgeInsets.only(bottom: 10), child: _CodeCard(control));
    final (icon, title, text) = switch (link) {
      TvLink.pairing => (Icons.back_hand_rounded, 'Acepta en la tele', 'La tele te pregunta «¿Permitir?». Acéptalo con su mando (solo la primera vez).'),
      TvLink.refused => (Icons.block_rounded, 'La tele no aceptó', control.note.isEmpty ? 'Vuelve a intentarlo y acepta en su pantalla.' : control.note),
      TvLink.offline => (
        Icons.tv_off_rounded,
        control.waking ? 'Encendiendo…' : 'La tele no contesta',
        control.note.isEmpty ? '¿Está encendida y en la misma Wi-Fi que el teléfono?' : control.note,
      ),
      _ => (Icons.cast_connected_rounded, 'Conectando…', 'Buscando ${control.device.name} en la Wi-Fi.'),
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: HeraCard(
        key: const Key('tv-offline'),
        sand: true,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            HeraRow(leading: HeraIconBox(icon), title: title, subtitle: null),
            Text(text, style: hBody(12, color: Hc.muted)),
            if (link == TvLink.offline || link == TvLink.refused) ...[
              const SizedBox(height: 8),
              Wrap(
                spacing: 8,
                children: [
                  if (link == TvLink.offline) HeraButton(key: const Key('tv-wake'), label: 'Encender', small: true, onTap: control.waking ? null : () => unawaited(control.powerOn())),
                  HeraButton(key: const Key('tv-retry'), label: 'Reintentar', small: true, soft: true, onTap: control.reconnect),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _CodeCard extends StatefulWidget {
  const _CodeCard(this.control);

  final TvController control;

  @override
  State<_CodeCard> createState() => _CodeCardState();
}

class _CodeCardState extends State<_CodeCard> {
  final _code = TextEditingController();

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  void _send() => unawaited(widget.control.submitCode(_code.text));

  @override
  Widget build(BuildContext context) => HeraCard(
    key: const Key('tv-code'),
    sand: true,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Escribe el código de la tele', style: hTitle(16)),
        const SizedBox(height: 4),
        Text('La tele está enseñando 6 letras y números. Solo se pide la primera vez.', style: hBody(12, color: Hc.muted)),
        const SizedBox(height: 10),
        TextField(
          key: const Key('tv-code-field'),
          controller: _code,
          autocorrect: false,
          enableSuggestions: false,
          textCapitalization: TextCapitalization.characters,
          textAlign: TextAlign.center,
          inputFormatters: [LengthLimitingTextInputFormatter(6)],
          style: hMono(22, color: Hc.ink, weight: FontWeight.w600),
          onSubmitted: (_) => _send(),
          decoration: const InputDecoration(hintText: 'A1B2C3'),
        ),
        const SizedBox(height: 10),
        HeraButton(key: const Key('tv-code-send'), label: 'Emparejar', expand: true, onTap: _send),
        if (widget.control.note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 8), child: Text(widget.control.note, style: hBody(12, color: Hc.danger))),
      ],
    ),
  );
}

/// El botón de encendido (también sirve con la tele apagada).
class TvPowerButton extends StatelessWidget {
  const TvPowerButton(this.control, {super.key, this.size = 44});

  final TvController control;
  final double size;

  @override
  Widget build(BuildContext context) => HeraRoundButton(
    key: const Key('tv-power'),
    icon: Icons.power_settings_new_rounded,
    filled: true,
    size: size,
    tooltip: control.online ? 'Apagar' : 'Encender',
    onTap: () => tvTap(() => unawaited(control.togglePower())),
  );
}

/// Entrada, silencio, menú e inicio de la tele.
class TvShortcuts extends StatelessWidget {
  const TvShortcuts(this.control, {super.key});

  final TvController control;

  Future<void> _input(BuildContext context) async {
    await control.loadInputs();
    if (!context.mounted || control.inputs.isEmpty) return;
    if (control.inputs.length == 1) return control.switchInput(control.inputs.first.id);
    final picked = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Hc.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            for (final input in control.inputs)
              HeraRow(key: Key('tv-input-${input.id}'), leading: const HeraIconBox(Icons.settings_input_hdmi_rounded), title: input.label, onTap: () => Navigator.pop(context, input.id)),
          ],
        ),
      ),
    );
    if (picked != null) await control.switchInput(picked);
  }

  @override
  Widget build(BuildContext context) {
    final on = control.online;
    return Row(
      children: [
        for (final (i, item) in [
          (id: 'input', icon: Icons.input_rounded, label: 'Entrada', tap: () => unawaited(_input(context)), active: false),
          (id: 'mute', icon: Icons.volume_off_rounded, label: 'Silencio', tap: () => unawaited(control.toggleMute()), active: control.snapshot.muted),
          (id: 'menu', icon: Icons.menu_rounded, label: 'Menú', tap: () => unawaited(control.button(TvButton.menu)), active: false),
          (id: 'home', icon: Icons.tv_rounded, label: 'Inicio TV', tap: () => unawaited(control.button(TvButton.home)), active: false),
        ].indexed) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Opacity(
              opacity: on ? 1 : 0.45,
              child: HeraCard(
                key: Key('tv-${item.id}-button'),
                color: item.active ? Hc.pink : null,
                padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 2),
                onTap: on ? () => tvTap(item.tap) : null,
                child: Column(
                  children: [
                    Icon(item.icon, color: Hc.wine, size: 20),
                    const SizedBox(height: 4),
                    Text(item.label, maxLines: 1, overflow: TextOverflow.ellipsis, style: hBody(11, weight: 700)),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

/// La cruceta redonda con «OK» en el centro, y debajo Atrás y Opciones.
class TvDpad extends StatelessWidget {
  const TvDpad(this.control, {super.key, this.size = 210});

  final TvController control;
  final double size;

  @override
  Widget build(BuildContext context) {
    final on = control.online;
    void press(TvButton button) => tvTap(() => unawaited(control.button(button)));
    Widget arrow(String id, IconData icon, TvButton button, Alignment at) => Align(
      alignment: at,
      child: Padding(
        padding: const EdgeInsets.all(6),
        child: InkResponse(
          key: Key('tv-$id'),
          radius: size * 0.17,
          onTap: on ? () => press(button) : null,
          child: SizedBox(width: size * 0.26, height: size * 0.26, child: Icon(icon, size: size * 0.18, color: Hc.wine)),
        ),
      ),
    );

    return Opacity(
      opacity: on ? 1 : 0.45,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          SizedBox(
            width: size,
            height: size,
            child: Material(
              color: Hc.sand,
              shape: const CircleBorder(side: BorderSide(color: Hc.sandLine)),
              child: Stack(
                children: [
                  arrow('up', Icons.keyboard_arrow_up_rounded, TvButton.up, Alignment.topCenter),
                  arrow('down', Icons.keyboard_arrow_down_rounded, TvButton.down, Alignment.bottomCenter),
                  arrow('left', Icons.keyboard_arrow_left_rounded, TvButton.left, Alignment.centerLeft),
                  arrow('right', Icons.keyboard_arrow_right_rounded, TvButton.right, Alignment.centerRight),
                  Center(
                    child: Material(
                      color: Hc.wine,
                      shape: const CircleBorder(),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        key: const Key('tv-ok'),
                        onTap: on ? () => press(TvButton.enter) : null,
                        child: SizedBox(width: size * 0.34, height: size * 0.34, child: Center(child: Text('OK', style: hTitle(17, color: Hc.onWine)))),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              HeraButton(key: const Key('tv-back'), label: 'Atrás', icon: Icons.undo_rounded, soft: true, small: true, onTap: on ? () => press(TvButton.back) : null),
              const SizedBox(width: 12),
              HeraButton(key: const Key('tv-options'), label: 'Opciones', icon: Icons.more_horiz_rounded, soft: true, small: true, onTap: on ? () => press(TvButton.info) : null),
            ],
          ),
        ],
      ),
    );
  }
}

/// Los dos diales: volumen y canal. Se tocan arriba y abajo, o se arrastran.
class TvDials extends StatelessWidget {
  const TvDials(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final volume = control.snapshot.volume;
    return Row(
      children: [
        Expanded(
          child: _Dial(
            id: 'vol',
            label: 'Volumen',
            value: control.snapshot.muted ? 'Mudo' : (volume == null ? '–' : '$volume'),
            enabled: control.online,
            up: control.volumeUp,
            down: control.volumeDown,
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: _Dial(id: 'ch', label: 'Canal', value: 'CH', enabled: control.online, up: control.channelUp, down: control.channelDown),
        ),
      ],
    );
  }
}

class _Dial extends StatefulWidget {
  const _Dial({required this.id, required this.label, required this.value, required this.enabled, required this.up, required this.down});

  final String id;
  final String label;
  final String value;
  final bool enabled;
  final Future<void> Function() up;
  final Future<void> Function() down;

  @override
  State<_Dial> createState() => _DialState();
}

class _DialState extends State<_Dial> {
  double _drag = 0;

  void _step(bool up) => tvTap(() => unawaited(up ? widget.up() : widget.down()));

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: widget.enabled ? 1 : 0.45,
    child: GestureDetector(
      onVerticalDragUpdate: widget.enabled
          ? (d) {
              _drag += d.delta.dy;
              // cada 22 puntos de arrastre es un paso
              while (_drag.abs() >= 22) {
                _step(_drag < 0);
                _drag += _drag < 0 ? 22 : -22;
              }
            }
          : null,
      child: HeraCard(
        padding: const EdgeInsets.symmetric(vertical: 6),
        radius: 30,
        child: Column(
          children: [
            IconButton(key: Key('tv-${widget.id}-up'), tooltip: '${widget.label} arriba', onPressed: widget.enabled ? () => _step(true) : null, icon: const Icon(Icons.add_rounded, color: Hc.wine)),
            Text(widget.value, key: Key('tv-${widget.id}-value'), style: hTitle(20, color: Hc.wine)),
            Text(widget.label, style: hBody(11, color: Hc.muted, weight: 700)),
            IconButton(key: Key('tv-${widget.id}-down'), tooltip: '${widget.label} abajo', onPressed: widget.enabled ? () => _step(false) : null, icon: const Icon(Icons.remove_rounded, color: Hc.wine)),
          ],
        ),
      ),
    ),
  );
}

/// Retroceder, reproducir, pausar, parar y avanzar.
class TvMediaRow extends StatelessWidget {
  const TvMediaRow(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) => Opacity(
    opacity: control.online ? 1 : 0.45,
    child: Row(
      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
      children: [
        for (final (id, icon, media, label) in const [
          ('rewind', Icons.fast_rewind_rounded, TvMedia.rewind, 'Retroceder'),
          ('play', Icons.play_arrow_rounded, TvMedia.play, 'Reproducir'),
          ('pause', Icons.pause_rounded, TvMedia.pause, 'Pausa'),
          ('stop', Icons.stop_rounded, TvMedia.stop, 'Parar'),
          ('forward', Icons.fast_forward_rounded, TvMedia.forward, 'Avanzar'),
        ])
          HeraRoundButton(
            key: Key('tv-media-$id'),
            icon: icon,
            filled: media == TvMedia.play,
            size: 46,
            tooltip: label,
            onTap: control.online ? () => tvTap(() => unawaited(control.media(media))) : null,
          ),
      ],
    ),
  );
}
