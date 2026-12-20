import 'dart:ui';

import 'package:flutter/animation.dart' show AnimationController;
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/cloud_files.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo3d.dart';
import 'package:kyora_mobile/KYORA/ui/holo/model_parts.dart';
import 'package:kyora_mobile/KYORA/ui/server/server_model.dart';
import 'package:kyora_mobile/KYORA/ui/server/server_section.dart';

void main() {
  for (final (size, labels) in const [(Size(520, 260), true), (Size(190, 150), false)]) {
    test('el servidor cabe en $size (rótulos: $labels) y cada módulo cae dentro', () {
      final plan = serverPlan(size, labels: labels);
      for (final m in ServerModule.values) {
        for (final p in plan.shapes[m]!) {
          expect(p.dx, inInclusiveRange(-1, size.width + 1));
          expect(p.dy, inInclusiveRange(-1, size.height + 1));
        }
        if (labels) expect(plan.labels[m]!.bottom, lessThanOrEqualTo(size.height + 0.01));
      }
    });
  }

  test('Imágenes arriba y Documentos abajo; los rótulos alternan de lado', () {
    final plan = serverPlan(const Size(520, 260));
    double top(ServerModule m) => plan.shapes[m]!.map((o) => o.dy).reduce((a, b) => a < b ? a : b);
    expect(top(ServerModule.images), lessThan(top(ServerModule.docs)));
    expect(plan.right[ServerModule.images], isNot(plan.right[ServerModule.audio]));
  });

  test('tocar un módulo o su rótulo lo elige; fuera, ninguno', () {
    final plan = serverPlan(const Size(520, 260));
    for (final m in ServerModule.values) {
      final shape = plan.shapes[m]!;
      final center = shape.reduce((a, b) => a + b) / shape.length.toDouble();
      expect(pickModule(plan, center), m);
      expect(pickModule(plan, plan.labels[m]!.center), m);
    }
    expect(pickModule(plan, const Offset(260, 2)), isNull);
  });

  test('al desplegarse los módulos bajan juntos y, desplegados, están en su sitio', () {
    final plan = serverPlan(const Size(520, 260));
    expect(gatherOffset(plan, ServerModule.docs, 0), closeTo(0, 1e-9), reason: 'el de abajo no se mueve');
    expect(gatherOffset(plan, ServerModule.images, 0), greaterThan(0));
    expect(gatherOffset(plan, ServerModule.images, 1), 0);
  });

  test('lo que guarda cada módulo: «otros» va con Documentos', () {
    CloudFile f(String name, String mime, int size) => CloudFile(id: name, source: CloudSource.chat, path: name, name: name, mime: mime, size: size, at: DateTime.utc(2026), from: 'PC', kind: kindOf(mime, name));
    final stats = moduleStats([f('a.jpg', 'image/jpeg', 30), f('b.bin', 'application/octet-stream', 50), f('c.pdf', 'application/pdf', 20)]);
    expect(stats[ServerModule.images]!.count, 1);
    expect(stats[ServerModule.docs]!.count, 2);
    expect(stats[ServerModule.docs]!.share, closeTo(0.7, 1e-9));
    expect(litSegments(0, 10), 0);
    expect(litSegments(0.01, 10), 1);
  });

  test('el teléfono cabe en su hueco', () {
    const size = Size(180, 120);
    final (:scale, :origin) = fitParts(phoneParts, size, phoneYaw, phonePitch, pad: 10);
    for (final p in partPoints(phoneParts)) {
      final o = project3(p, scale, origin, phoneYaw, phonePitch);
      expect(o.dx, inInclusiveRange(9, 171));
      expect(o.dy, inInclusiveRange(9, 111));
    }
  });

  test('girando, el servidor no cambia de tamaño ni de sitio y enseña otras caras', () {
    const size = Size(400, 260);
    final a = serverPlan(size, labels: false, yaw: serverYaw, spin: true);
    final b = serverPlan(size, labels: false, yaw: serverYaw + 135, spin: true);
    expect(a.scale, b.scale);
    expect(a.origin, b.origin);
    expect(visibleFaces(serverYaw, serverPitch), containsAll(['front', 'right', 'top']));
    expect(visibleFaces(serverYaw + 180, serverPitch), containsAll(['back', 'left', 'top']));
  });

  test('los modelos se pintan girando a cualquier ángulo sin errores', () {
    final spin = AnimationController(vsync: const TestVSync(), duration: const Duration(seconds: 1));
    addTearDown(spin.dispose);
    for (final t in const [0.0, 0.25, 0.5, 0.75]) {
      spin.value = t;
      final recorder = PictureRecorder();
      final canvas = Canvas(recorder);
      ServerModelPainter(color: const Color(0xFF35D4FF), text: const Color(0xFFFFFFFF), labels: false, spin: spin).paint(canvas, const Size(400, 260));
      PhoneModelPainter(color: const Color(0xFF35D4FF), spin: spin).paint(canvas, const Size(200, 260));
      recorder.endRecording().dispose();
    }
  });
}
