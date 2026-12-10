/// El teclado curvo del Control: dibuja [ArcLayout] escalado al hueco que tenga y atiende los dedos.
///
/// Como el teclado dividido: la tecla se enciende y vibra **al apoyar el dedo** y actúa al levantarlo; las que se repiten (borrar,
/// flechas, volumen, brillo) actúan ya al apoyar y siguen mientras se mantenga. Mantener una vocal da su acento. Cada dedo lleva su
/// tecla: se puede escribir con los dos pulgares a la vez. No usa ningún campo de texto, así que no sale el teclado del móvil.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import '../holo/holo.dart';
import 'arc_layout.dart';

/// Los acentos al mantener una tecla.
const arcAlternates = {'a': 'á', 'e': 'é', 'i': 'í', 'o': 'ó', 'u': 'ú', 'n': 'ñ', '?': '¿', '!': '¡', 'c': 'ç', ',': ';', '.': ':'};

class ArcKeyboard extends StatefulWidget {
  const ArcKeyboard({
    super.key,
    required this.layout,
    required this.onKey,
    this.uppercase = false,
    this.active = const {},
    this.disabled = const {},
    this.showChars = true,
    this.enabled = true,
    this.volume,
    this.brightness,
  });

  final ArcLayout layout;

  /// Se pulsó una tecla (`alternate`: con el dedo mantenido, su acento).
  final void Function(ArcKey key, {bool alternate}) onKey;
  final bool uppercase;

  /// Teclas encendidas (Ctrl puesto, Shift, el panel abierto…).
  final Set<String> active;

  /// Teclas que ahora no hacen nada (se ven apagadas).
  final Set<String> disabled;

  /// Con un panel abierto, las filas de caracteres no se dibujan ni se tocan.
  final bool showChars;

  /// Sin conexión: todo se ve apagado y no responde.
  final bool enabled;
  final int? volume;
  final int? brightness;

  static const holdDelay = Duration(milliseconds: 380);
  static const repeatEvery = Duration(milliseconds: 60);
  static const levelEvery = Duration(milliseconds: 140);

  static const _repeating = {
    ArcAction.backspace,
    ArcAction.left,
    ArcAction.right,
    ArcAction.up,
    ArcAction.down,
    ArcAction.delete,
    ArcAction.volumeDown,
    ArcAction.volumeUp,
    ArcAction.brightnessDown,
    ArcAction.brightnessUp,
  };

  static bool repeats(ArcKey key) => _repeating.contains(key.action);

  /// Dónde se ve el centro de la tecla `id` dentro de un teclado de tamaño `size` (para las pruebas y la ayuda).
  static Offset? centerOf(ArcLayout layout, String id, Size size) {
    final key = layout.byId(id);
    return key == null ? null : ArcFit(size).toLocal(key.mid);
  }

  @override
  State<ArcKeyboard> createState() => _ArcKeyboardState();
}

/// Cómo cabe el lienzo de diseño en el tamaño real: misma escala en los dos ejes, centrado.
class ArcFit {
  ArcFit(Size size)
    : scale = math.min(size.width / ArcLayout.design.width, size.height / ArcLayout.design.height),
      offset = Offset(
        (size.width - ArcLayout.design.width * math.min(size.width / ArcLayout.design.width, size.height / ArcLayout.design.height)) / 2,
        (size.height - ArcLayout.design.height * math.min(size.width / ArcLayout.design.width, size.height / ArcLayout.design.height)) / 2,
      );

  final double scale;
  final Offset offset;

  Offset toDesign(Offset local) => (local - offset) / scale;
  Offset toLocal(Offset design) => design * scale + offset;
  Rect rectToLocal(Rect design) => Rect.fromPoints(toLocal(design.topLeft), toLocal(design.bottomRight));
}

class _Press {
  _Press(this.key);

  final ArcKey key;
  Timer? hold;
  Timer? repeat;
  bool alternated = false;
  bool fired = false;

  void cancel() {
    hold?.cancel();
    repeat?.cancel();
  }
}

class _ArcKeyboardState extends State<ArcKeyboard> {
  final Map<int, _Press> _presses = {};
  ArcFit? _fit;

  bool _usable(ArcKey k) => widget.enabled && !widget.disabled.contains(k.id) && (k.command || widget.showChars);

  void _down(PointerDownEvent e) {
    final fit = _fit;
    if (fit == null) return;
    final key = widget.layout.hit(fit.toDesign(e.localPosition));
    if (key == null || !_usable(key)) return;
    final press = _Press(key);
    _presses[e.pointer] = press;
    unawaited(HapticFeedback.selectionClick());
    if (ArcKeyboard.repeats(key)) {
      press.fired = true;
      widget.onKey(key);
      final every = key.command ? ArcKeyboard.levelEvery : ArcKeyboard.repeatEvery;
      press.hold = Timer(ArcKeyboard.holdDelay, () => press.repeat = Timer.periodic(every, (_) => widget.onKey(key)));
    } else if (key.action == ArcAction.char && arcAlternates.containsKey(key.value)) {
      press.hold = Timer(ArcKeyboard.holdDelay, () {
        if (!mounted || !_presses.containsValue(press)) return;
        unawaited(HapticFeedback.mediumImpact());
        setState(() => press.alternated = true);
      });
    }
    setState(() {});
  }

  void _up(PointerUpEvent e) {
    final press = _presses.remove(e.pointer);
    if (press == null) return;
    press.cancel();
    if (!press.fired) widget.onKey(press.key, alternate: press.alternated);
    setState(() {});
  }

  void _cancel(PointerCancelEvent e) {
    _presses.remove(e.pointer)?.cancel();
    setState(() {});
  }

  @override
  void didUpdateWidget(ArcKeyboard old) {
    super.didUpdateWidget(old);
    if (!widget.enabled || !widget.showChars) {
      _presses.removeWhere((_, p) {
        final drop = !_usable(p.key);
        if (drop) p.cancel();
        return drop;
      });
    }
  }

  @override
  void dispose() {
    for (final p in _presses.values) {
      p.cancel();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = constraints.biggest;
        _fit = ArcFit(size);
        return Listener(
          behavior: HitTestBehavior.translucent,
          onPointerDown: _down,
          onPointerUp: _up,
          onPointerCancel: _cancel,
          child: CustomPaint(
            size: size,
            painter: ArcKeyboardPainter(
              layout: widget.layout,
              fit: _fit!,
              accent: c.accent,
              ink: c.ink,
              dim: c.dim,
              pressed: {for (final p in _presses.values) p.key.id: p.alternated},
              active: widget.active,
              disabled: {
                ...widget.disabled,
                if (!widget.enabled) for (final k in widget.layout.keys) k.id,
              },
              showChars: widget.showChars,
              uppercase: widget.uppercase,
              volume: widget.volume,
              brightness: widget.brightness,
            ),
          ),
        );
      },
    );
  }
}

class ArcKeyboardPainter extends CustomPainter {
  ArcKeyboardPainter({
    required this.layout,
    required this.fit,
    required this.accent,
    required this.ink,
    required this.dim,
    required this.pressed,
    required this.active,
    required this.disabled,
    required this.showChars,
    required this.uppercase,
    this.volume,
    this.brightness,
  });

  final ArcLayout layout;
  final ArcFit fit;
  final Color accent, ink, dim;

  /// Teclas bajo un dedo → si ya muestran su acento.
  final Map<String, bool> pressed;
  final Set<String> active;
  final Set<String> disabled;
  final bool showChars;
  final bool uppercase;
  final int? volume;
  final int? brightness;

  static final Map<String, TextPainter> _labels = {};

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.translate(fit.offset.dx, fit.offset.dy);
    canvas.scale(fit.scale);
    _decor(canvas);
    for (final k in layout.keys) {
      if (!k.command && !showChars) continue;
      _key(canvas, k);
    }
    canvas.restore();
  }

  /// La regla por fuera del abanico (con el volumen y el brillo marcados) y el arco del hueco.
  void _decor(Canvas canvas) {
    const c = ArcLayout.fanCenter;
    final a0 = ArcLayout.fanStart * math.pi / 180, a1 = ArcLayout.fanEnd * math.pi / 180;
    final (rIn, rOut) = ArcLayout.ruler;
    final thin = Paint()
      ..color = accent.withValues(alpha: 0.38)
      ..strokeWidth = 1;
    const ticks = 60;
    for (var i = 0; i <= ticks; i++) {
      final a = a0 + (a1 - a0) * i / ticks;
      final dir = Offset(math.cos(a), math.sin(a));
      final long = i % 5 == 0;
      canvas.drawLine(c + dir * rIn, c + dir * (long ? rOut : rIn + 4), thin);
    }
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..color = accent.withValues(alpha: 0.3)
      ..strokeWidth = 1;
    canvas.drawArc(Rect.fromCircle(center: c, radius: rIn - 1.5), a0, a1 - a0, false, arc);
    canvas.drawArc(Rect.fromCircle(center: c, radius: ArcLayout.hollow), a0, _deg(ArcLayout.stripEnd) - a0, false, arc);
    // el nivel: el volumen llena la mitad izquierda de la regla y el brillo la derecha
    final half = (a1 - a0) / 2;
    final level = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    final ring = Rect.fromCircle(center: c, radius: rOut + 3);
    if (volume != null) {
      canvas.drawArc(ring, a0, half * (volume!.clamp(0, 100) / 100), false, level..color = accent.withValues(alpha: 0.85));
    }
    if (brightness != null) {
      canvas.drawArc(ring, a0 + half + 0.02, (half - 0.02) * (brightness!.clamp(0, 100) / 100), false, level..color = accent.withValues(alpha: 0.55));
    }
  }

  void _key(Canvas canvas, ArcKey k) {
    final down = pressed.containsKey(k.id);
    final on = active.contains(k.id);
    final off = disabled.contains(k.id) && !down;
    final path = k.path();
    final fill = down ? 0.34 : (on ? 0.2 : (k.command ? 0.07 : 0.05));
    canvas.drawPath(path, Paint()..color = accent.withValues(alpha: off ? fill * 0.4 : fill));
    if (down || on) {
      canvas.drawPath(
        path,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 5
          ..color = accent.withValues(alpha: down ? 0.3 : 0.16),
      );
    }
    canvas.drawPath(
      path,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = down || on ? 1.5 : 1.1
        ..color = accent.withValues(alpha: off ? 0.22 : (down || on ? 0.95 : 0.6)),
    );
    _label(canvas, k, down: down, on: on, off: off);
  }

  String _face(ArcKey k) {
    if (k.action == ArcAction.char) {
      final alt = pressed[k.id] == true ? arcAlternates[k.value] : null;
      final face = alt ?? k.label;
      return uppercase ? face.toUpperCase() : face;
    }
    return switch (k.action) {
      ArcAction.space => 'ESPACIO',
      ArcAction.backspace => 'BORRAR',
      ArcAction.enter => 'ENTER',
      ArcAction.shift => 'MAYÚS',
      _ => k.label,
    };
  }

  void _label(Canvas canvas, ArcKey k, {required bool down, required bool on, required bool off}) {
    final face = _face(k);
    final color = off ? dim.withValues(alpha: 0.45) : (down || on ? ink : (k.command ? ink.withValues(alpha: 0.86) : ink));
    final word = k.command || const {ArcAction.space, ArcAction.page, ArcAction.backspace, ArcAction.enter, ArcAction.shift}.contains(k.action);
    final size = k.command ? ArcLayout.commandSize(k) : (word ? 10.0 : (k.action == ArcAction.char ? 17.0 : 16.0));
    final style = word ? Holo.label(size: size, color: color, glow: false, spacing: 1.2) : Holo.text(size: size, color: color, weight: FontWeight.w500);
    final painter = _labels.putIfAbsent('$face|$size|${color.toARGB32()}|$word', () => TextPainter(text: TextSpan(text: face, style: style), textDirection: TextDirection.ltr)..layout());
    final room = k.flow == LabelFlow.along ? k.span - 8 : (k.r1 - k.r0) - 8;
    final across = k.flow == LabelFlow.along ? (k.r1 - k.r0) - 6 : k.span - 4;
    final shrink = math.min(1.0, math.min(room / painter.width, across / painter.height));
    canvas.save();
    canvas.translate(k.mid.dx, k.mid.dy);
    canvas.rotate(k.flow == LabelFlow.along ? k.midAngle + math.pi / 2 : k.midAngle);
    canvas.scale(shrink);
    painter.paint(canvas, Offset(-painter.width / 2, -painter.height / 2));
    canvas.restore();
    // el acento que da mantener la tecla, pequeño en la esquina
    final alt = arcAlternates[k.value];
    if (k.action == ArcAction.char && alt != null && pressed[k.id] != true && showChars) {
      final small = _labels.putIfAbsent('alt|$alt|$off|$uppercase', () => TextPainter(text: TextSpan(text: uppercase ? alt.toUpperCase() : alt, style: Holo.text(size: 9, color: dim.withValues(alpha: off ? 0.3 : 0.8))), textDirection: TextDirection.ltr)..layout());
      final corner = k.center + Offset(math.cos(k.a1 - 9 / k.r1), math.sin(k.a1 - 9 / k.r1)) * (k.r1 - 9);
      canvas.save();
      canvas.translate(corner.dx, corner.dy);
      canvas.rotate(k.midAngle + math.pi / 2);
      small.paint(canvas, Offset(-small.width / 2, -small.height / 2));
      canvas.restore();
    }
  }

  static double _deg(double d) => d * math.pi / 180;

  @override
  bool shouldRepaint(ArcKeyboardPainter old) => true;
}
