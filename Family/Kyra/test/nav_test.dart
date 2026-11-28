import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/gesture_settings.dart';
import 'package:kyora_chat/data/installed_apps.dart';
import 'package:kyora_chat/ui/nav/app_sphere.dart';
import 'package:kyora_chat/ui/nav/function_ring.dart';
import 'package:kyora_chat/ui/widgets/double_tap_listener.dart';

/// Un PNG de un punto, para los iconos.
final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

InstalledApp _app(String package, String label) => InstalledApp(package: package, label: label, icon: Uint8List.fromList(_png));

void main() {
  group('el anillo de funciones (geometría)', () {
    final ring = RingGeometry(count: 5, size: const Size(400, 800));

    test('con pocas funciones se repiten para llenar el anillo, y la lista no tiene fin (da la vuelta en los dos sentidos)', () {
      expect(ring.slots, RingGeometry.minSlots);
      expect([for (var n = -6; n <= 6; n++) ring.entryOf(n)], [4, 0, 1, 2, 3, 4, 0, 1, 2, 3, 4, 0, 1]);
      expect(ring.visible(0).length, ring.slots);
      expect(ring.visible(1000.4).length, ring.slots); // muy lejos también
      expect(ring.frontEntry(1000), 1000 % 5);
      expect(ring.frontEntry(-1), 4);
    });

    test('el frente es la parte de abajo: grande y nítido; detrás, pequeño y tenue', () {
      final front = ring.place(3, 3);
      final back = ring.place(3 + ring.slots ~/ 2, 3);
      expect(front.depth, closeTo(1, 1e-9));
      expect(front.position.dy, greaterThan(ring.center.dy));
      expect(back.depth, closeTo(0, 1e-9));
      expect(back.position.dy, lessThan(ring.center.dy));
      expect(front.scale, greaterThan(back.scale));
    });

    test('arrastrar a la derecha lleva las opciones del frente a la derecha', () {
      final before = ring.place(0, 0).position;
      final after = ring.place(0, ring.offsetForDrag(30)).position;
      expect(after.dx, greaterThan(before.dx));
    });

    test('se toca la opción bajo el dedo, y el centro es la del frente', () {
      final p = ring.place(2, 0.0);
      expect(ring.hit(p.position, 0), 2);
      expect(ring.inHub(ring.center), isTrue);
      expect(ring.contains(const Offset(5, 5)), isFalse);
    });
  });

  group('la esfera de apps', () {
    test('los grupos: primero ★ (las elegidas), después solo las letras con apps, y # al final', () {
      final all = [_app('a', 'Alfa'), _app('b', 'beta'), _app('n', '9gag'), _app('z', 'Zeta'), _app('e', 'Échale')];
      final groups = appGroups([all[3], null, all[0]], all);
      expect(groups.map((g) => g.letter), ['★', 'A', 'B', 'E', 'Z', '#']);
      expect(groups.first.apps.map((a) => a.package), ['z', 'a']);
      expect(appGroups(const [null, null], all).first.letter, 'A'); // sin elegidas, sin ★
    });

    test('los puntos de Fibonacci quedan sobre la esfera, repartidos por todo su alto', () {
      final points = SphereGeometry.fibonacci(50);
      for (final p in points) {
        expect(math.sqrt(p.x * p.x + p.y * p.y + p.z * p.z), closeTo(1, 1e-9));
      }
      expect(points.first.y, greaterThan(0.9));
      expect(points.last.y, lessThan(-0.9));
      expect(SphereGeometry.fibonacci(1).single.z, 1); // uno solo, delante
    });

    test('girar no cambia la distancia al centro; lo de delante se ve más grande', () {
      final g = SphereGeometry(const Size(400, 800));
      final p = SphereGeometry.rotate((x: 0.3, y: 0.4, z: math.sqrt(1 - 0.25)), 1.1, -0.4);
      expect(math.sqrt(p.x * p.x + p.y * p.y + p.z * p.z), closeTo(1, 1e-9));
      final front = g.project((x: 0, y: 0, z: 1));
      final back = g.project((x: 0, y: 0, z: -1));
      expect(front.scale, greaterThan(back.scale));
      expect(front.depth, 1);
      expect(back.depth, 0);
    });
  });

  group('el doble toque que solo escucha', () {
    Future<List<Offset>> show(WidgetTester tester, {required Widget child}) async {
      final seen = <Offset>[];
      await tester.pumpWidget(MaterialApp(home: DoubleTapListener(onDoubleTap: seen.add, child: child)));
      return seen;
    }

    testWidgets('dos toques seguidos en el mismo sitio avisan; uno solo, no; los toques de dentro no se retrasan', (tester) async {
      var taps = 0;
      final seen = await show(tester, child: Center(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: () => taps++, child: const SizedBox(width: 80, height: 80, key: Key('inner')))));
      await tester.tapAt(const Offset(30, 30));
      await tester.pump(const Duration(milliseconds: 500));
      expect(seen, isEmpty);
      await tester.tapAt(const Offset(30, 30));
      await tester.pump(const Duration(milliseconds: 80));
      await tester.tapAt(const Offset(32, 31));
      expect(seen, hasLength(1));
      // un toque sobre lo de dentro llega enseguida (no espera a descartar un doble toque)
      await tester.tap(find.byKey(const Key('inner')));
      await tester.pump();
      expect(taps, 1);
    });

    testWidgets('demasiado separados en el tiempo o en el sitio, o arrastrando, no cuentan', (tester) async {
      final seen = await show(tester, child: const SizedBox.expand());
      await tester.tapAt(const Offset(30, 30));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tapAt(const Offset(30, 30));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.tapAt(const Offset(200, 300));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.tapAt(const Offset(30, 30));
      await tester.pump(const Duration(milliseconds: 700));
      await tester.dragFrom(const Offset(100, 100), const Offset(0, 80));
      await tester.pump(const Duration(milliseconds: 50));
      await tester.dragFrom(const Offset(100, 100), const Offset(0, 80));
      expect(seen, isEmpty);
    });
  });

  test('el ajuste de tocar dos veces para apagar: apagado de serie y avisa al cambiar', () async {
    final settings = GestureSettings.memory();
    var calls = 0;
    settings.addListener(() => calls++);
    expect(settings.doubleTapOff, isFalse);
    await settings.setDoubleTapOff(true);
    await settings.setDoubleTapOff(true);
    expect(settings.doubleTapOff, isTrue);
    expect(calls, 1);
  });
}
