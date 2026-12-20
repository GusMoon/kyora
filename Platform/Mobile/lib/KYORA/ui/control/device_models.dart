import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../holo/holo3d.dart';
import '../holo/model_parts.dart';

/// Los modelos del holograma de los dispositivos del Control: la **PC** (un monitor sobre su peana y su torre) y la **televisión** (un panel
/// plano con sus patas y las ondas de la Wi-Fi). Se hacen con las mismas piezas que el teléfono y el servidor (`model_parts.dart`):
/// x a la derecha, y arriba, z hacia ti. Se pintan girando despacio sobre su base.
enum DeviceKind { pc, tv }

/// Desde dónde se miran (grados).
const deviceYaw = -26.0, devicePitch = 16.0;

/// La **PC**: el monitor con su ventana encendida y su torre al lado, sobre la mesa.
final List<ModelPart> pcParts = () {
  const f = 0.09; // la cara del monitor
  return <ModelPart>[
    const Box(-1.95, -0.12, -0.95, 4.4, 0.12, 1.9, fill: 14), // la mesa
    const Box(-0.75, 0.0, -0.5, 1.5, 0.08, 1.0, fill: 20), // el pie del monitor
    const Box(-0.18, 0.08, -0.15, 0.36, 0.62, 0.3, fill: 22), // el cuello
    const Box(-1.5, 0.7, -0.09, 3.0, 1.75, 0.18, fill: 26), // el monitor
    const Line([(-1.36, 0.84, f), (1.36, 0.84, f), (1.36, 2.31, f), (-1.36, 2.31, f)], closed: true, alpha: 210, glow: true),
    // la ventana abierta y sus líneas
    const Line([(-1.12, 2.05, f), (0.2, 2.05, f), (0.2, 1.2, f), (-1.12, 1.2, f)], closed: true, alpha: 150),
    const Line([(-1.12, 1.88, f), (0.2, 1.88, f)], alpha: 130),
    const Line([(-0.98, 1.66, f), (0.0, 1.66, f)], alpha: 110),
    const Line([(-0.98, 1.5, f), (-0.2, 1.5, f)], alpha: 110),
    const Line([(0.45, 2.05, f), (1.15, 2.05, f), (1.15, 1.5, f), (0.45, 1.5, f)], closed: true, alpha: 120),
    const Dots([(0.0, 0.76, f)], radius: 1.6),
    // la torre
    const Box(1.62, 0.0, -0.5, 0.7, 1.95, 1.0, fill: 24),
    const Line([(1.7, 1.7, 0.5), (2.24, 1.7, 0.5)], alpha: 150),
    const Line([(1.7, 1.5, 0.5), (2.24, 1.5, 0.5)], alpha: 150),
    const Line([(1.7, 0.45, 0.5), (2.24, 0.45, 0.5), (2.24, 0.3, 0.5), (1.7, 0.3, 0.5)], closed: true, alpha: 110),
    const Dots([(1.97, 1.05, 0.5)], radius: 2.0),
  ];
}();

/// La **televisión**: el panel plano con la pantalla encendida, sus dos patas y tres ondas de Wi-Fi arriba.
final List<ModelPart> tvParts = () {
  const f = 0.09;
  List<P3> wave(double r) => [
    for (var i = 0; i <= 10; i++)
      (1.9 + r * math.cos(math.pi * (0.2 + 0.6 * i / 10)), 3.2 + r * math.sin(math.pi * (0.2 + 0.6 * i / 10)) - r * 0.35, 0.0),
  ];
  return <ModelPart>[
    const Box(-1.95, -0.1, -0.45, 0.14, 0.68, 0.7, fill: 18), // la pata izquierda
    const Box(1.81, -0.1, -0.45, 0.14, 0.68, 0.7, fill: 18), // la pata derecha
    const Box(-2.25, 0.55, -0.09, 4.5, 2.5, 0.18, fill: 24), // el panel
    const Line([(-2.1, 0.7, f), (2.1, 0.7, f), (2.1, 2.9, f), (-2.1, 2.9, f)], closed: true, alpha: 210, glow: true),
    // el reflejo y el «play» de la pantalla
    const Line([(-1.7, 2.7, f), (-0.9, 2.7, f), (-1.7, 1.9, f)], closed: true, alpha: 90),
    const Line([(-0.3, 1.2, f), (-0.3, 2.3, f), (0.7, 1.75, f)], closed: true, alpha: 190, glow: true),
    const Line([(-1.8, 0.95, f), (1.8, 0.95, f)], alpha: 90),
    const Line([(-1.8, 0.95, f), (-0.4, 0.95, f)], alpha: 200),
    const Dots([(0.0, 0.63, f)], radius: 1.6),
    // las ondas
    const Dots([(1.9, 2.95, 0.0)], radius: 1.8),
    Line(wave(0.45), alpha: 190),
    Line(wave(0.8), alpha: 150),
    Line(wave(1.15), alpha: 110),
  ];
}();

List<ModelPart> deviceParts(DeviceKind kind) => switch (kind) {
  DeviceKind.pc => pcParts,
  DeviceKind.tv => tvParts,
};

final _points = {for (final k in DeviceKind.values) k: partPoints(deviceParts(k))};

/// Pinta el dispositivo girando (`spin` de 0 a 1 es una vuelta) o quieto si no hay `spin`. Más fuerte si está `active`; apagado (`dim`) si
/// no está disponible.
class DeviceModelPainter extends CustomPainter {
  DeviceModelPainter({required this.kind, required this.color, this.active = false, this.dim = false, this.spin, this.phase = 0}) : super(repaint: spin);

  final DeviceKind kind;
  final Color color;
  final bool active;
  final bool dim;
  final Animation<double>? spin;

  /// Para que cada modelo gire en un momento distinto (de 0 a 1).
  final double phase;

  @override
  void paint(Canvas canvas, Size size) {
    if (size.isEmpty) return;
    final parts = deviceParts(kind);
    final turning = spin;
    final yaw = turning == null ? deviceYaw : deviceYaw + 360 * ((turning.value + phase) % 1.0);
    final (:scale, :origin) = turning == null ? fitParts(parts, size, deviceYaw, devicePitch, pad: 8) : fitSpin3(_points[kind]!, size, devicePitch, pad: 8);
    paintParts(canvas, parts, (p) => project3(p, scale, origin, yaw, devicePitch), color, yaw, devicePitch, strength: dim ? 0.32 : (active ? 1.2 : 0.85));
  }

  @override
  bool shouldRepaint(covariant DeviceModelPainter old) => old.kind != kind || old.color != color || old.active != active || old.dim != dim || old.spin != spin || old.phase != phase;
}
