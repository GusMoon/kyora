/// Las piezas del mando de la tele en HERA: el estado de la conexión (y el código de la TCL), la cruceta, la ruleta del volumen, las
/// flechas del canal y las filas de botones.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../kyora/data/tv/tvDevice.dart';
import '../../../kyora/state/tvController.dart';
import '../../theme/widgets.dart';

/// El nombre corto de la marca, para las filas y los filtros.
String tvBrandName(String brand) => brand == 'androidtv' ? 'TCL · Google TV' : 'LG webOS';

/// Cómo se enseña una tele: el nombre que le puso la persona o, si no, solo la marca (nunca el modelo).
String tvLabel(TvDevice tv) => tv.renamed ? tv.name : 'Tele ${tv.brand == 'androidtv' ? 'TCL' : 'LG'}';

/// El nombre original de una tele a la que se le puso otro (para enseñarlo pequeño), o `null`.
String? tvOriginal(TvDevice tv) => tv.renamed && tv.original != tv.name ? tv.original : null;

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
      _ => (Icons.cast_connected_rounded, 'Conectando…', 'Buscando ${tvLabel(control.device)} en la Wi-Fi.'),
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

/// La cruceta, de botones cuadrados y grandes: arriba y abajo a todo lo ancho, izquierda, OK y derecha; y debajo Atrás y Opciones.
class TvDpad extends StatelessWidget {
  const TvDpad(this.control, {super.key, this.keyHeight = 76});

  final TvController control;

  /// El alto de las teclas.
  final double keyHeight;

  @override
  Widget build(BuildContext context) {
    final on = control.online;
    void press(TvButton button) => tvTap(() => unawaited(control.button(button)));
    Widget pad(String id, TvButton button, Widget child, {double? height, bool primary = false}) => _PadKey(
      key: Key('tv-$id'),
      height: height ?? keyHeight,
      primary: primary,
      onTap: on ? () => press(button) : null,
      child: child,
    );
    Widget arrow(IconData icon) => Icon(icon, size: keyHeight * 0.52, color: Hc.wine);
    Widget small(IconData icon, String label) => Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 20, color: Hc.wine),
        const SizedBox(width: 6),
        Text(label, style: hBody(14, weight: 700)),
      ],
    );
    const gap = SizedBox(width: 8, height: 8);

    // arrastrar sobre la cruceta no cambia de sección: el gesto se queda aquí
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onHorizontalDragStart: (_) {},
      child: Opacity(
        opacity: on ? 1 : 0.45,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            pad('up', TvButton.up, arrow(Icons.keyboard_arrow_up_rounded)),
            gap,
            Row(
              children: [
                Expanded(child: pad('left', TvButton.left, arrow(Icons.keyboard_arrow_left_rounded), height: keyHeight * 1.2)),
                gap,
                Expanded(child: pad('ok', TvButton.enter, Text('OK', style: hTitle(24, color: Hc.onWine)), height: keyHeight * 1.2, primary: true)),
                gap,
                Expanded(child: pad('right', TvButton.right, arrow(Icons.keyboard_arrow_right_rounded), height: keyHeight * 1.2)),
              ],
            ),
            gap,
            pad('down', TvButton.down, arrow(Icons.keyboard_arrow_down_rounded)),
            gap,
            Row(
              children: [
                Expanded(child: pad('back', TvButton.back, small(Icons.undo_rounded, 'Atrás'), height: 52)),
                gap,
                Expanded(child: pad('options', TvButton.info, small(Icons.more_horiz_rounded, 'Opciones'), height: 52)),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Una tecla cuadrada del mando.
class _PadKey extends StatelessWidget {
  const _PadKey({super.key, required this.height, required this.onTap, required this.child, this.primary = false});

  final double height;
  final VoidCallback? onTap;
  final Widget child;
  final bool primary;

  @override
  Widget build(BuildContext context) => Material(
    color: primary ? Hc.wine : Hc.sand,
    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: primary ? Hc.wine : Hc.sandLine)),
    clipBehavior: Clip.antiAlias,
    child: InkWell(onTap: onTap, child: SizedBox(height: height, child: Center(child: child))),
  );
}

/// El volumen en una ruleta y el canal en dos flechas.
class TvDials extends StatelessWidget {
  const TvDials(this.control, {super.key});

  final TvController control;

  @override
  Widget build(BuildContext context) {
    final on = control.online;
    final volume = control.snapshot.volume;
    Widget channel(String id, IconData icon, Future<void> Function() action) => _PadKey(
      key: Key('tv-ch-$id'),
      height: 70,
      onTap: on ? () => tvTap(() => unawaited(action())) : null,
      child: Icon(icon, size: 38, color: Hc.wine),
    );
    return Opacity(
      opacity: on ? 1 : 0.45,
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              flex: 3,
              child: HeraCard(
                padding: const EdgeInsets.all(8),
                child: Center(
                  child: TvWheel(
                    value: control.snapshot.muted ? 'Mudo' : (volume == null ? '–' : '$volume'),
                    enabled: on,
                    up: control.volumeUp,
                    down: control.volumeDown,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              flex: 2,
              child: HeraCard(
                padding: const EdgeInsets.all(8),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    channel('up', Icons.keyboard_arrow_up_rounded, control.channelUp),
                    Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text('Canal', textAlign: TextAlign.center, style: hBody(12, color: Hc.muted, weight: 700))),
                    channel('down', Icons.keyboard_arrow_down_rounded, control.channelDown),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// La ruleta del volumen: se gira con el dedo (a la derecha sube, a la izquierda baja); cada muesca es un paso.
class TvWheel extends StatefulWidget {
  const TvWheel({super.key, required this.value, required this.enabled, required this.up, required this.down, this.size = 164});

  final String value;
  final bool enabled;
  final Future<void> Function() up;
  final Future<void> Function() down;
  final double size;

  /// Cuánto hay que girar para un paso.
  static const stepAngle = math.pi / 9;

  @override
  State<TvWheel> createState() => _TvWheelState();
}

class _TvWheelState extends State<TvWheel> {
  double? _last;
  double _turned = 0;
  double _knob = -math.pi / 2;

  double _angle(Offset at) => math.atan2(at.dy - widget.size / 2, at.dx - widget.size / 2);

  void _move(Offset at) {
    final last = _last;
    final now = _angle(at);
    _last = now;
    if (last == null) return;
    var delta = now - last;
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    setState(() => _knob += delta);
    _turned += delta;
    while (_turned.abs() >= TvWheel.stepAngle) {
      final up = _turned > 0;
      tvTap(() => unawaited(up ? widget.up() : widget.down()));
      _turned += up ? -TvWheel.stepAngle : TvWheel.stepAngle;
    }
  }

  void _end() {
    _last = null;
    _turned = 0;
  }

  @override
  Widget build(BuildContext context) => RawGestureDetector(
    key: const Key('tv-vol-wheel'),
    behavior: HitTestBehavior.opaque,
    // la ruleta se queda con el dedo desde que la toca: ni la lista se desliza ni se cambia de sección
    gestures: {
      _WheelDrag: GestureRecognizerFactoryWithHandlers<_WheelDrag>(_WheelDrag.new, (drag) {
        drag
          ..onDown = widget.enabled ? (d) => _last = _angle(d.localPosition) : null
          ..onUpdate = widget.enabled ? (d) => _move(d.localPosition) : null
          ..onEnd = ((_) => _end())
          ..onCancel = _end;
      }),
    },
    child: Semantics(
      label: 'Volumen ${widget.value}',
      onIncrease: widget.enabled ? () => unawaited(widget.up()) : null,
      onDecrease: widget.enabled ? () => unawaited(widget.down()) : null,
      child: SizedBox(
        width: widget.size,
        height: widget.size,
        child: CustomPaint(
          painter: _WheelPainter(knob: _knob, palette: Hc.palette),
          child: Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(widget.value, key: const Key('tv-vol-value'), style: hTitle(30, color: Hc.wine)),
                Text('Volumen', style: hBody(11, color: Hc.muted, weight: 700)),
              ],
            ),
          ),
        ),
      ),
    ),
  );
}

/// Acepta el dedo nada más tocar, para ganarle a la lista y a las secciones.
class _WheelDrag extends PanGestureRecognizer {
  @override
  void addAllowedPointer(PointerDownEvent event) {
    super.addAllowedPointer(event);
    resolve(GestureDisposition.accepted);
  }
}

class _WheelPainter extends CustomPainter {
  const _WheelPainter({required this.knob, required this.palette});

  final double knob;
  final HeraPalette palette;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2;
    Offset at(double angle, double r) => center + Offset(math.cos(angle), math.sin(angle)) * r;

    canvas.drawCircle(center, radius, Paint()..color = palette.sand);
    canvas.drawCircle(center, radius * 0.66, Paint()..color = palette.surface);
    canvas.drawCircle(
      center,
      radius * 0.66,
      Paint()
        ..color = palette.sandLine
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5,
    );
    // las muescas giran con el dedo
    final tick = Paint()
      ..color = palette.muted.withValues(alpha: 0.55)
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (var i = 0; i < 24; i++) {
      final a = knob + i * math.pi / 12;
      canvas.drawLine(at(a, radius * 0.76), at(a, radius * 0.9), tick);
    }
    canvas.drawCircle(at(knob, radius * 0.83), radius * 0.11, Paint()..color = palette.wine);
  }

  @override
  bool shouldRepaint(_WheelPainter old) => old.knob != knob || !identical(old.palette, palette);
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
