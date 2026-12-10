import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../theme.dart';
import '../widgets/edge_motion.dart';
import 'holo.dart';

/// La tarjeta del holograma: un **cuadrado de esquinas redondeadas** con un relleno translúcido del acento (más denso arriba), un **filo
/// luminoso** de 1 px y, encendida (`active`: lo elegido o lo pulsado), un halo alrededor. Sin animar y sin halo en reposo: hay muchas en
/// pantalla y el halo es un difuminado. Es un componente de su pantalla (`EdgeSlot`): al cambiar de pantalla se va hacia su borde.
class HoloPanel extends StatelessWidget {
  const HoloPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 14,
    this.active = false,
    this.glow = true,
    this.color,
    this.fill = 1,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool active;

  /// Si lleva el halo alrededor al encenderse (en listas largas se quita).
  final bool glow;

  /// El color del panel (por defecto, el acento).
  final Color? color;

  /// Cuánto relleno lleva (0 = solo el filo).
  final double fill;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? context.colors.accent;
    final shape = BorderRadius.circular(radius);
    // un componente de la pantalla: en un cambio de pantalla se va hacia su borde y vuelve desde él
    return EdgeSlot(child: Container(
      padding: padding,
      decoration: BoxDecoration(
        borderRadius: shape,
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            accent.withValues(alpha: (active ? 0.24 : 0.13) * fill),
            accent.withValues(alpha: (active ? 0.10 : 0.035) * fill),
          ],
        ),
        border: Border.all(color: accent.withValues(alpha: active ? 0.95 : 0.55), width: active ? 1.4 : 1),
        boxShadow: glow && active ? [BoxShadow(color: accent.withValues(alpha: 0.42), blurRadius: 18, spreadRadius: -2)] : null,
      ),
      child: child,
    ));
  }
}

/// Algo que se toca dentro del holograma: se enciende al pulsar (el panel pasa a `active`) y llama a [onTap] / [onLongPress].
class HoloTap extends StatefulWidget {
  const HoloTap({super.key, required this.builder, this.onTap, this.onLongPress, this.onDoubleTap});

  final Widget Function(BuildContext context, bool pressed) builder;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;
  final VoidCallback? onDoubleTap;

  @override
  State<HoloTap> createState() => _HoloTapState();
}

class _HoloTapState extends State<HoloTap> {
  bool _down = false;

  void _set(bool down) {
    if (_down != down && mounted) setState(() => _down = down);
  }

  @override
  Widget build(BuildContext context) {
    final enabled = widget.onTap != null || widget.onLongPress != null || widget.onDoubleTap != null;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTapDown: enabled ? (_) => _set(true) : null,
      onTapUp: enabled ? (_) => _set(false) : null,
      onTapCancel: enabled ? () => _set(false) : null,
      onTap: widget.onTap,
      onLongPress: widget.onLongPress,
      onDoubleTap: widget.onDoubleTap,
      child: AnimatedScale(scale: _down ? 0.96 : 1, duration: Holo.fast, child: widget.builder(context, _down)),
    );
  }
}

/// Un botón redondo de icono del holograma (los controles de la música, los de las barras): el icono con su brillo y, si `ring`, un aro fino.
class HoloIconButton extends StatelessWidget {
  const HoloIconButton({super.key, required this.icon, this.onTap, this.size = 44, this.ring = false, this.active = false, this.tooltip});

  final Widget icon;
  final VoidCallback? onTap;
  final double size;
  final bool ring;
  final bool active;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    final body = HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Container(
        width: size,
        height: size,
        alignment: Alignment.center,
        decoration: ring || active || pressed
            ? BoxDecoration(
                shape: BoxShape.circle,
                color: accent.withValues(alpha: active || pressed ? 0.18 : 0.05),
                border: Border.all(color: accent.withValues(alpha: active || pressed ? 0.9 : 0.45)),
                boxShadow: [BoxShadow(color: accent.withValues(alpha: active || pressed ? 0.4 : 0.15), blurRadius: 14, spreadRadius: -2)],
              )
            : null,
        child: Opacity(opacity: onTap == null ? 0.4 : 1, child: icon),
      ),
    );
    return tooltip == null ? body : Tooltip(message: tooltip!, child: body);
  }
}

/// Un anillo indicador (los del panel de estado y los de las fuentes del Server): el aro de fondo, el arco del valor (0 a 1) con su brillo y,
/// en el centro, lo que se dé. `value == null` dibuja solo el aro (no se sabe).
class HoloRing extends StatelessWidget {
  const HoloRing({super.key, required this.value, this.size = 64, this.stroke = 4, this.child, this.color});

  final double? value;
  final double size;
  final double stroke;
  final Widget? child;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final accent = color ?? context.colors.accent;
    return SizedBox.square(
      dimension: size,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: (value ?? 0).clamp(0.0, 1.0)),
        duration: Holo.medium,
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => CustomPaint(
          painter: _RingPainter(value: value == null ? null : v, color: accent, stroke: stroke),
          child: Center(child: child),
        ),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter({required this.value, required this.color, required this.stroke});

  final double? value;
  final Color color;
  final double stroke;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.shortestSide / 2 - stroke;
    final rect = Rect.fromCircle(center: center, radius: radius);
    // el aro de fondo y una marca fina por fuera (como los indicadores de la referencia)
    canvas.drawCircle(center, radius, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..color = color.withValues(alpha: 0.14));
    canvas.drawCircle(center, radius + stroke * 1.2, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8
      ..color = color.withValues(alpha: 0.25));
    final v = value;
    if (v == null || v <= 0) return;
    final sweep = 2 * math.pi * v;
    canvas.drawArc(rect, -math.pi / 2, sweep, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke + 3
      ..strokeCap = StrokeCap.round
      ..color = color.withValues(alpha: 0.35)
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4));
    canvas.drawArc(rect, -math.pi / 2, sweep, false, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = stroke
      ..strokeCap = StrokeCap.round
      ..color = color);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.value != value || old.color != color || old.stroke != stroke;
}

/// Una línea fina del acento que se apaga hacia los extremos (separadores, el «estante» de la barra de apps).
class HoloLine extends StatelessWidget {
  const HoloLine({super.key, this.height = 1, this.glow = true});

  final double height;
  final bool glow;

  @override
  Widget build(BuildContext context) {
    final accent = context.colors.accent;
    return Container(
      height: height,
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: [accent.withValues(alpha: 0), accent, accent.withValues(alpha: 0)]),
        boxShadow: glow ? [BoxShadow(color: accent.withValues(alpha: 0.6), blurRadius: 8)] : null,
      ),
    );
  }
}

/// El **paralelogramo** de las tarjetas de la música (y de otras fichas inclinadas): un rectángulo de esquinas algo redondeadas cuyos lados
/// verticales se inclinan [skew] (la fracción del alto que se desplaza arriba respecto de abajo).
class SkewClipper extends CustomClipper<Path> {
  const SkewClipper({this.skew = 0.12, this.radius = 10});

  final double skew;
  final double radius;

  static Path pathFor(Size size, {double skew = 0.12, double radius = 10}) {
    final dx = size.height * skew;
    final points = [Offset(dx, 0), Offset(size.width, 0), Offset(size.width - dx, size.height), Offset(0, size.height)];
    final path = Path();
    for (var i = 0; i < points.length; i++) {
      final p = points[i];
      final prev = points[(i + points.length - 1) % points.length];
      final next = points[(i + 1) % points.length];
      final a = p + _toward(p, prev, radius);
      final b = p + _toward(p, next, radius);
      if (i == 0) {
        path.moveTo(a.dx, a.dy);
      } else {
        path.lineTo(a.dx, a.dy);
      }
      path.quadraticBezierTo(p.dx, p.dy, b.dx, b.dy);
    }
    return path..close();
  }

  static Offset _toward(Offset from, Offset to, double distance) {
    final d = to - from;
    final length = d.distance;
    if (length == 0) return Offset.zero;
    return d / length * math.min(distance, length / 2);
  }

  @override
  Path getClip(Size size) => pathFor(size, skew: skew, radius: radius);

  @override
  bool shouldReclip(covariant SkewClipper old) => old.skew != skew || old.radius != radius;
}

/// El filo luminoso de un [SkewClipper] (se pinta encima de lo recortado).
class SkewEdgePainter extends CustomPainter {
  const SkewEdgePainter({required this.color, this.skew = 0.12, this.radius = 10, this.active = false});

  final Color color;
  final double skew;
  final double radius;
  final bool active;

  @override
  void paint(Canvas canvas, Size size) {
    final path = SkewClipper.pathFor(size, skew: skew, radius: radius);
    if (active) {
      canvas.drawPath(path, Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 4
        ..color = color.withValues(alpha: 0.4)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 6));
    }
    canvas.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = active ? 1.4 : 1
      ..color = color.withValues(alpha: active ? 0.95 : 0.5));
  }

  @override
  bool shouldRepaint(covariant SkewEdgePainter old) => old.color != color || old.skew != skew || old.active != active || old.radius != radius;
}
