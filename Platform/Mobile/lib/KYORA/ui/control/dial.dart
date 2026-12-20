/// El dial del Control: un círculo grande a la derecha que **siempre está**. Girar el dedo alrededor lo hace girar y mueve lo que toque
/// (la rueda del ratón de la PC, el volumen o el brillo: lo dice el centro); tocar el centro cambia de modo. Como el dial de las referencias.
library;

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../state/control_controller.dart';
import '../../theme.dart';
import '../holo/holo.dart';

class ControlDial extends StatefulWidget {
  const ControlDial({super.key, required this.mode, required this.onTurn, required this.onCycle, this.level, this.enabled = true, this.caption = '', this.name});

  final DialMode mode;

  /// El dial giró `steps` pasos (positivo: en el sentido de las agujas del reloj).
  final void Function(double steps) onTurn;

  /// Se tocó el centro: cambiar de modo.
  final VoidCallback onCycle;

  /// El volumen o el brillo de ahora (0-100), si el modo es uno de ellos.
  final int? level;
  final bool enabled;

  /// Lo que se ve bajo el nombre del modo (la app de delante).
  final String caption;

  /// Otro nombre para el modo (el dial de la tele dice «CANAL»).
  final String? name;

  /// Lo que hay que girar para dar un paso (radianes): unos 17°, como un clic de rueda.
  static const stepAngle = 0.3;

  /// Dentro de este radio (de 0 a 1 del dial) el dedo no gira nada: es el botón del centro.
  static const hub = 0.42;

  static String nameOf(DialMode mode) => switch (mode) {
    DialMode.scroll => 'SCROLL',
    DialMode.volume => 'VOLUMEN',
    DialMode.brightness => 'BRILLO',
  };

  @override
  State<ControlDial> createState() => _ControlDialState();
}

class _ControlDialState extends State<ControlDial> {
  double _angle = 0; // lo que se ve girado (radianes)
  double _carry = 0; // lo que falta para el siguiente paso
  double? _last; // el ángulo del dedo en la última lectura
  double _velocity = 0; // radianes por segundo
  int _lastMicros = 0;
  Timer? _glide;
  bool _spun = false; // el dedo hizo girar el dial desde que se apoyó
  bool _onHubAtStart = false;

  Offset _center = Offset.zero;
  double _radius = 1;

  bool _inside(Offset p) => (p - _center).distance <= _radius;
  bool _onHub(Offset p) => (p - _center).distance < _radius * ControlDial.hub;

  void _spin(double delta) {
    _spun = true;
    _angle += delta;
    _carry += delta;
    final steps = (_carry / ControlDial.stepAngle).truncate();
    if (steps != 0) {
      _carry -= steps * ControlDial.stepAngle;
      unawaited(HapticFeedback.selectionClick());
      widget.onTurn(steps.toDouble());
    }
    setState(() {});
  }

  void _start(Offset p) {
    _glide?.cancel();
    _spun = false;
    _onHubAtStart = _onHub(p);
    _last = (_onHub(p) || !_inside(p)) ? null : _angleOf(p);
    _velocity = 0;
    _lastMicros = DateTime.now().microsecondsSinceEpoch;
  }

  double _angleOf(Offset p) => math.atan2(p.dy - _center.dy, p.dx - _center.dx);

  void _move(Offset p) {
    if (!widget.enabled) return;
    if (_onHub(p)) {
      _last = null;
      return;
    }
    final a = _angleOf(p);
    final before = _last;
    _last = a;
    if (before == null) return;
    var delta = a - before;
    if (delta > math.pi) delta -= 2 * math.pi;
    if (delta < -math.pi) delta += 2 * math.pi;
    final now = DateTime.now().microsecondsSinceEpoch;
    final dt = (now - _lastMicros) / 1e6;
    _lastMicros = now;
    if (dt > 0) _velocity = _velocity * 0.6 + (delta / dt) * 0.4;
    _spin(delta);
  }

  void _end() {
    _last = null;
    var v = _velocity;
    _glide?.cancel();
    if (v.abs() < 4) return; // un dedo lento no lanza el dial
    _glide = Timer.periodic(const Duration(milliseconds: 40), (t) {
      _spin(v * 0.04);
      v *= 0.84;
      if (v.abs() < 1.2) t.cancel();
    });
  }

  @override
  void dispose() {
    _glide?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return LayoutBuilder(
      builder: (context, box) {
        final side = math.min(box.maxWidth, box.maxHeight);
        _center = Offset(box.maxWidth / 2, box.maxHeight / 2);
        _radius = side / 2;
        return Listener(
          key: const Key('control-dial'),
          behavior: HitTestBehavior.opaque,
          onPointerDown: (e) => _start(e.localPosition),
          onPointerMove: (e) => _move(e.localPosition),
          onPointerUp: (e) {
            final tapped = _onHubAtStart && !_spun && _onHub(e.localPosition);
            _end();
            if (tapped && widget.enabled) {
              unawaited(HapticFeedback.mediumImpact());
              widget.onCycle();
            }
          },
          onPointerCancel: (_) => _end(),
          child: CustomPaint(
            size: box.biggest,
            painter: _DialPainter(
              angle: _angle,
              accent: widget.enabled ? c.accent : c.dim,
              ink: c.ink,
              dim: c.dim,
              mode: widget.mode,
              name: widget.name,
              level: widget.level,
              caption: widget.caption,
            ),
          ),
        );
      },
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.angle, required this.accent, required this.ink, required this.dim, required this.mode, required this.level, required this.caption, this.name});

  final double angle;
  final Color accent, ink, dim;
  final DialMode mode;
  final String? name;
  final int? level;
  final String caption;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final r = math.min(size.width, size.height) / 2 - 3;
    // el cuerpo
    canvas.drawCircle(center, r, Paint()..color = accent.withValues(alpha: 0.06));
    canvas.drawCircle(
      center,
      r,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = accent.withValues(alpha: 0.9),
    );
    // las marcas giran con el dedo
    const ticks = 48;
    final tick = Paint()
      ..strokeWidth = 1.2
      ..color = accent.withValues(alpha: 0.55);
    for (var i = 0; i < ticks; i++) {
      final a = angle + i * 2 * math.pi / ticks;
      final long = i % 4 == 0;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (r - (long ? 14 : 8)), center + dir * (r - 3), tick);
    }
    // el nivel de volumen o brillo, en el anillo de dentro
    final ring = Rect.fromCircle(center: center, radius: r * 0.62);
    canvas.drawArc(
      ring,
      -math.pi * 0.75,
      math.pi * 1.5,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3
        ..strokeCap = StrokeCap.round
        ..color = accent.withValues(alpha: 0.18),
    );
    if (mode != DialMode.scroll && level != null) {
      canvas.drawArc(
        ring,
        -math.pi * 0.75,
        math.pi * 1.5 * (level!.clamp(0, 100) / 100),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3
          ..strokeCap = StrokeCap.round
          ..color = accent,
      );
    }
    // el centro: el modo (y el nivel o la app)
    canvas.drawCircle(center, r * ControlDial.hub, Paint()..color = accent.withValues(alpha: 0.12));
    canvas.drawCircle(
      center,
      r * ControlDial.hub,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = accent.withValues(alpha: 0.7),
    );
    final title = _text(name ?? ControlDial.nameOf(mode), Holo.label(size: 10, color: ink, glow: false, spacing: 1.4));
    final second = mode == DialMode.scroll ? caption : (level == null ? '' : '$level %');
    final sub = second.isEmpty ? null : _text(second, Holo.text(size: 9.5, color: dim));
    final total = title.height + (sub == null ? 0 : sub.height + 2);
    title.paint(canvas, center + Offset(-title.width / 2, -total / 2));
    sub?.paint(canvas, center + Offset(-sub.width / 2, -total / 2 + title.height + 2));
  }

  TextPainter _text(String text, TextStyle style) => TextPainter(text: TextSpan(text: text, style: style), textDirection: TextDirection.ltr, maxLines: 1, ellipsis: '…')..layout(maxWidth: 74);

  @override
  bool shouldRepaint(_DialPainter old) => true;
}
