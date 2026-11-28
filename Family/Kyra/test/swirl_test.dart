import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/ui/widgets/swirl_detector.dart';

import 'sections.dart' show pinch;

/// Los gestos de navegación de dos dedos: juntarlos (funciones), separarlos (apps) y dejarlos quietos un momento (comandos de voz).
void main() {
  group('reconocer un pellizco', () {
    test('dos dedos que se juntan bastante avisan una vez, con el punto medio', () {
      final p = PinchTracker();
      Offset? at;
      for (var d = 120.0; d >= 30; d -= 10) {
        final hit = p.add(Offset(200 - d, 400), Offset(200 + d, 400));
        if (hit != null) {
          expect(at, isNull, reason: 'una sola vez');
          at = hit;
        }
      }
      expect(at, const Offset(200, 400));
    });

    test('separar los dedos o juntarlos poco no es un pellizco', () {
      final spread = PinchTracker();
      for (var d = 60.0; d <= 200; d += 10) {
        expect(spread.add(Offset(200 - d, 400), Offset(200 + d, 400)), isNull);
      }
      final little = PinchTracker();
      for (var d = 120.0; d >= 90; d -= 5) {
        expect(little.add(Offset(200 - d, 400), Offset(200 + d, 400)), isNull);
      }
    });

    test('dos dedos casi juntos desde el principio no cuentan', () {
      final p = PinchTracker();
      for (var d = 30.0; d >= 5; d -= 5) {
        expect(p.add(Offset(200 - d, 400), Offset(200 + d, 400)), isNull);
      }
    });
  });

  group('reconocer un zoom', () {
    test('dos dedos que se separan bastante avisan una vez, con el punto medio', () {
      final z = ZoomTracker();
      final hits = <Offset>[];
      for (var d = 40.0; d <= 160; d += 10) {
        final hit = z.add(Offset(200 - d, 400), Offset(200 + d, 400));
        if (hit != null) hits.add(hit);
      }
      expect(hits, [const Offset(200, 400)]);
    });

    test('juntarlos o separarlos poco no es un zoom', () {
      final pinching = ZoomTracker();
      for (var d = 160.0; d >= 30; d -= 10) {
        expect(pinching.add(Offset(200 - d, 400), Offset(200 + d, 400)), isNull);
      }
      final little = ZoomTracker();
      for (var d = 100.0; d <= 130; d += 5) {
        expect(little.add(Offset(200 - d, 400), Offset(200 + d, 400)), isNull);
      }
    });
  });

  group('el detector sobre la pantalla', () {
    late List<String> seen;

    Future<void> show(WidgetTester tester, {bool enabled = true}) async {
      seen = [];
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: NavGestureDetector(
          enabled: enabled,
          onPinch: (_) => seen.add('pinch'),
          onZoom: (_) => seen.add('zoom'),
          onHold: (_) => seen.add('hold'),
          child: const SizedBox.expand(),
        ),
      ));
    }

    Future<void> spread(WidgetTester tester) async {
      const c = Offset(200, 400);
      final a = await tester.startGesture(c - const Offset(40, 0));
      final b = await tester.startGesture(c + const Offset(40, 0));
      for (var i = 1; i <= 12; i++) {
        await a.moveTo(c - Offset(40.0 + 10 * i, 0));
        await b.moveTo(c + Offset(40.0 + 10 * i, 0));
        await tester.pump(const Duration(milliseconds: 8));
      }
      await a.up();
      await b.up();
    }

    /// Dos dedos puestos a la vez y quietos durante [wait].
    Future<void> hold(WidgetTester tester, {Duration wait = const Duration(milliseconds: 600), double drift = 0}) async {
      const c = Offset(200, 400);
      final a = await tester.startGesture(c - const Offset(40, 0));
      final b = await tester.startGesture(c + const Offset(40, 0));
      if (drift > 0) await a.moveTo(c - Offset(40 + drift, 0));
      await tester.pump(wait);
      await a.up();
      await b.up();
    }

    testWidgets('mantener dos dedos quietos avisa una vez, con el punto medio', (tester) async {
      Offset? at;
      seen = [];
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(home: NavGestureDetector(onHold: (p) { seen.add('hold'); at = p; }, child: const SizedBox.expand())));
      await hold(tester);
      expect(seen, ['hold']);
      expect(at, const Offset(200, 400));
    });

    testWidgets('si los dedos se mueven o se sueltan antes de tiempo, no es mantener', (tester) async {
      await show(tester);
      await hold(tester, wait: const Duration(milliseconds: 200)); // suelta antes de los 450 ms
      await hold(tester, drift: 30); // se mueve más de lo que vale como «quieto»
      expect(seen, isNot(contains('hold')));
    });

    testWidgets('tras pellizcar solo avisa el pellizco (no el mantener)', (tester) async {
      await show(tester);
      await pinch(tester, center: const Offset(200, 400));
      expect(seen, ['pinch']);
    });

    testWidgets('juntar es pellizco, separar es zoom: cada uno una vez y sin confundirse', (tester) async {
      await show(tester);
      await pinch(tester, center: const Offset(200, 400));
      await spread(tester);
      expect(seen, ['pinch', 'zoom']);
    });

    testWidgets('un solo dedo no hace nada', (tester) async {
      await show(tester);
      final g = await tester.startGesture(const Offset(200, 400));
      await tester.pump(const Duration(milliseconds: 600));
      await g.moveTo(const Offset(260, 500));
      await g.up();
      expect(seen, isEmpty);
    });

    testWidgets('desactivado no hace nada', (tester) async {
      await show(tester, enabled: false);
      await pinch(tester, center: const Offset(200, 400));
      await spread(tester);
      await hold(tester);
      expect(seen, isEmpty);
    });
  });
}
