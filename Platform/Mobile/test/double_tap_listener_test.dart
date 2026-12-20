import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/gesture_settings.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/double_tap_listener.dart';

void main() {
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

  test('el ajuste de tocar dos veces para apagar: encendido de serie y avisa al cambiar', () async {
    final settings = GestureSettings.memory();
    var calls = 0;
    settings.addListener(() => calls++);
    expect(settings.doubleTapOff, isTrue);
    await settings.setDoubleTapOff(false);
    await settings.setDoubleTapOff(false);
    expect(settings.doubleTapOff, isFalse);
    expect(calls, 1);
  });
}
