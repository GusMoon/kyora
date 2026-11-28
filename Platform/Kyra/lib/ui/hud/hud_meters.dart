import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../theme.dart';
import 'hud_tokens.dart';

/// Una **barra segmentada** con marcas de regla debajo (las «progress bars» de la referencia): [value] de 0 a 1, en [segments] trozos; los
/// encendidos del acento (o de [color]) y los demás solo con su filo. Con [mark] pinta una muesca (un límite, p. ej. el 80 %).
class HudBar extends StatelessWidget {
  const HudBar({super.key, required this.value, this.segments = 20, this.color, this.mark, this.height = 10, this.ticks = true});

  final double value;
  final int segments;
  final Color? color;
  final double? mark;
  final double height;
  final bool ticks;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return CustomPaint(
      size: Size(double.infinity, height + (ticks ? 7 : 0)),
      painter: HudBarPainter(value: value.clamp(0, 1), segments: segments, color: color ?? c.accent, mark: mark, barHeight: height, ticks: ticks, warn: c.warn),
    );
  }
}

class HudBarPainter extends CustomPainter {
  const HudBarPainter({required this.value, required this.segments, required this.color, this.mark, this.barHeight = 10, this.ticks = true, required this.warn});

  final double value;
  final int segments;
  final Color color;
  final double? mark;
  final double barHeight;
  final bool ticks;
  final Color warn;

  @override
  void paint(Canvas canvas, Size size) {
    const gap = 2.0;
    final w = (size.width - gap * (segments - 1)) / segments;
    final lit = (value * segments).round();
    for (var i = 0; i < segments; i++) {
      final r = Rect.fromLTWH(i * (w + gap), 0, w, barHeight);
      if (i < lit) {
        canvas.drawRect(r, Paint()..color = color);
      } else {
        canvas.drawRect(r.deflate(0.5), Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Hud.lineStrong);
      }
    }
    if (ticks) {
      final p = Paint()..strokeWidth = 1..color = Hud.lineStrong;
      for (var i = 0; i <= segments; i++) {
        final x = (i == segments ? size.width - 0.5 : i * (w + gap)).toDouble();
        final long = i % 5 == 0;
        canvas.drawLine(Offset(x, barHeight + 2), Offset(x, barHeight + (long ? 7 : 4)), p);
      }
    }
    final m = mark;
    if (m != null) {
      final x = size.width * m.clamp(0, 1);
      canvas.drawLine(Offset(x, -3), Offset(x, barHeight + 3), Paint()..strokeWidth = 2..color = warn);
    }
  }

  @override
  bool shouldRepaint(covariant HudBarPainter old) =>
      old.value != value || old.segments != segments || old.color != color || old.mark != mark || old.barHeight != barHeight || old.ticks != ticks || old.warn != warn;
}

/// Un **deslizador** con la barra segmentada: se arrastra o se toca para elegir un valor entre [min] y [max] (en pasos de [step]). Enseña el
/// valor a la derecha con [format].
class HudSlider extends StatelessWidget {
  const HudSlider({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.onChanged,
    this.onChangeEnd,
    this.step = 1,
    this.format,
    this.label,
  });

  final double value;
  final double min;
  final double max;
  final double step;
  final ValueChanged<double>? onChanged;
  final ValueChanged<double>? onChangeEnd;
  final String Function(double value)? format;
  final String? label;

  double _at(double dx, double width) {
    final t = (dx / width).clamp(0.0, 1.0);
    final raw = min + (max - min) * t;
    return ((raw / step).round() * step).clamp(min, max).toDouble();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final text = format?.call(value) ?? value.round().toString();
    final enabled = onChanged != null;
    return Semantics(
      slider: true,
      label: label,
      value: text,
      enabled: enabled,
      increasedValue: format?.call(math.min(max, value + step)),
      decreasedValue: format?.call(math.max(min, value - step)),
      onIncrease: enabled ? () => onChangeEnd?.call(math.min(max, value + step)) : null,
      onDecrease: enabled ? () => onChangeEnd?.call(math.max(min, value - step)) : null,
      child: Row(
        children: [
          Expanded(
            child: LayoutBuilder(
              builder: (context, box) {
                void update(Offset local, {bool end = false}) {
                  final next = _at(local.dx, box.maxWidth);
                  if (next != value) HapticFeedback.selectionClick().catchError((Object _) {});
                  onChanged?.call(next);
                  if (end) onChangeEnd?.call(next);
                }

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapUp: enabled ? (d) => update(d.localPosition, end: true) : null,
                  onHorizontalDragUpdate: enabled ? (d) => update(d.localPosition) : null,
                  onHorizontalDragEnd: enabled ? (_) => onChangeEnd?.call(value) : null,
                  child: SizedBox(
                    height: 48,
                    child: Center(child: HudBar(value: max == min ? 0 : (value - min) / (max - min), segments: 24, color: enabled ? c.accent : c.dim)),
                  ),
                );
              },
            ),
          ),
          const SizedBox(width: 12),
          SizedBox(width: 64, child: Text(text, textAlign: TextAlign.right, style: Hud.mono(color: c.ink, weight: FontWeight.w600))),
        ],
      ),
    );
  }
}

/// Un **dial de brújula**: un anillo con marcas (cada 6°, más largas cada 30°), un arco del acento hasta [value] (0 a 1) y una aguja; en
/// medio, [child] (la lectura).
class HudDial extends StatelessWidget {
  const HudDial({super.key, required this.value, this.child, this.size = 120, this.color, this.needle = true});

  final double value;
  final Widget? child;
  final double size;
  final Color? color;
  final bool needle;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return SizedBox.square(
      dimension: size,
      child: CustomPaint(
        painter: HudDialPainter(value: value.clamp(0, 1), color: color ?? c.accent, ink: c.ink, needle: needle),
        child: Center(child: child),
      ),
    );
  }
}

class HudDialPainter extends CustomPainter {
  const HudDialPainter({required this.value, required this.color, required this.ink, this.needle = true});

  final double value;
  final Color color;
  final Color ink;
  final bool needle;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - 2;
    final tick = Paint()..strokeWidth = 1..color = Hud.lineStrong;
    for (var i = 0; i < 60; i++) {
      final a = -math.pi / 2 + i * math.pi / 30;
      final long = i % 5 == 0;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (radius - (long ? 8 : 4)), center + dir * radius, long ? (Paint()..strokeWidth = 1.2..color = ink.withValues(alpha: 0.5)) : tick);
    }
    final inner = radius - 12;
    canvas.drawCircle(center, inner, Paint()..style = PaintingStyle.stroke..strokeWidth = 1..color = Hud.line);
    if (value > 0) {
      canvas.drawArc(Rect.fromCircle(center: center, radius: inner), -math.pi / 2, value * 2 * math.pi, false, Paint()..style = PaintingStyle.stroke..strokeWidth = 2.5..color = color);
    }
    if (needle) {
      final a = -math.pi / 2 + value * 2 * math.pi;
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(center + dir * (inner - 6), center + dir * (radius + 1), Paint()..strokeWidth = 2..color = color);
    }
    // la cruz del centro de la referencia (fina, solo un trozo)
    final cross = Paint()..strokeWidth = 1..color = Hud.line;
    canvas.drawLine(center.translate(-inner, 0), center.translate(-inner + 10, 0), cross);
    canvas.drawLine(center.translate(inner - 10, 0), center.translate(inner, 0), cross);
  }

  @override
  bool shouldRepaint(covariant HudDialPainter old) => old.value != value || old.color != color || old.ink != ink || old.needle != needle;
}

/// Unas **barras de onda** (el «waveform» de la segunda referencia): [values] de 0 a 1, de izquierda a derecha.
class HudWave extends StatelessWidget {
  const HudWave({super.key, required this.values, this.height = 32, this.color});

  final List<double> values;
  final double height;
  final Color? color;

  @override
  Widget build(BuildContext context) =>
      CustomPaint(size: Size(double.infinity, height), painter: HudWavePainter(values: values, color: color ?? context.colors.accent));
}

class HudWavePainter extends CustomPainter {
  const HudWavePainter({required this.values, required this.color});

  final List<double> values;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    if (values.isEmpty) return;
    final w = size.width / values.length;
    final p = Paint()..color = color;
    for (var i = 0; i < values.length; i++) {
      final h = math.max(1.0, values[i].clamp(0.0, 1.0) * size.height);
      canvas.drawRect(Rect.fromLTWH(i * w, size.height - h, math.max(1, w - 1.5), h), p);
    }
    canvas.drawLine(Offset(0, size.height - 0.5), Offset(size.width, size.height - 0.5), Paint()..strokeWidth = 1..color = Hud.lineStrong);
  }

  @override
  bool shouldRepaint(covariant HudWavePainter old) => old.color != color || !_same(old.values, values);

  static bool _same(List<double> a, List<double> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

/// Una **regla**: una línea con marcas cada [step] px (más largas cada 5) y, si se da, el rótulo de los extremos.
class HudRuler extends StatelessWidget {
  const HudRuler({super.key, this.step = 8, this.start, this.end});

  final double step;
  final String? start;
  final String? end;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        CustomPaint(size: const Size(double.infinity, 8), painter: _RulerPainter(step: step)),
        if (start != null || end != null)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Row(
              children: [
                Text(start ?? '', style: Hud.mono(color: c.dim)),
                const Spacer(),
                Text(end ?? '', style: Hud.mono(color: c.dim)),
              ],
            ),
          ),
      ],
    );
  }
}

class _RulerPainter extends CustomPainter {
  const _RulerPainter({required this.step});

  final double step;

  @override
  void paint(Canvas canvas, Size size) {
    final p = Paint()..strokeWidth = 1..color = Hud.lineStrong;
    canvas.drawLine(Offset(0, 0.5), Offset(size.width, 0.5), p);
    var i = 0;
    for (var x = 0.5; x <= size.width; x += step, i++) {
      canvas.drawLine(Offset(x, 0), Offset(x, i % 5 == 0 ? size.height : size.height / 2), p);
    }
  }

  @override
  bool shouldRepaint(covariant _RulerPainter old) => old.step != step;
}
