import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/gesture_settings.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/config/gestures_panel.dart';
import 'package:kyora_mobile/KYORA/ui/widgets/two_finger_sweep.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  test('todos los gestos vienen encendidos y cada uno se apaga y se enciende solo', () async {
    final settings = GestureSettings.memory();
    expect(Gesture.values.every(settings.isOn), isTrue);
    expect(settings.onCount, Gesture.values.length);
    var calls = 0;
    settings.addListener(() => calls++);
    await settings.set(Gesture.calendarSwipe, false);
    await settings.set(Gesture.calendarSwipe, false); // no cambia: no avisa
    expect(settings.isOn(Gesture.calendarSwipe), isFalse);
    expect(settings.isOn(Gesture.ringSwipe), isTrue);
    expect(settings.onCount, Gesture.values.length - 1);
    expect(calls, 1);
  });

  test('el doble toque del inicio conserva su clave de antes y se guarda en el teléfono', () async {
    SharedPreferences.setMockInitialValues({'gesture.double_tap_off': false, 'gesture.ringSwipe': false});
    final loaded = await GestureSettings.open();
    expect(loaded.doubleTapOff, isFalse);
    expect(loaded.isOn(Gesture.ringSwipe), isFalse);
    await loaded.set(Gesture.homeSwipeUp, false);
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('gesture.homeSwipeUp'), isFalse);
    expect(Gesture.homeDoubleTapOff.key, 'gesture.double_tap_off');
  });

  testWidgets('Configuración › Gestos: un interruptor por gesto, agrupados, y cada uno cambia su ajuste', (tester) async {
    final settings = GestureSettings.memory();
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(body: SingleChildScrollView(child: GesturesPanel(gestures: settings))),
    ));
    await tester.pumpAndSettle();
    for (final g in Gesture.values) {
      expect(find.byKey(Key('gesture-switch-${g.name}')), findsOneWidget, reason: g.name);
    }
    expect(find.byKey(const Key('gesture-group-Music')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('gesture-switch-musicMultiSelect')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('gesture-switch-musicMultiSelect')));
    await tester.pumpAndSettle();
    expect(settings.isOn(Gesture.musicMultiSelect), isFalse);
  });

  testWidgets('dos dedos eligen las filas por las que pasan, una vez cada una', (tester) async {
    final seen = <int>[];
    var ended = 0;
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 300,
            height: 400,
            child: TwoFingerSweep(
              onSweep: seen.add,
              onEnd: () => ended++,
              child: ListView(
                children: [
                  for (var i = 0; i < 6; i++)
                    SweepRow(index: i, child: SizedBox(height: 60, child: Text('fila $i'))),
                ],
              ),
            ),
          ),
        ),
      ),
    ));
    await tester.pump();
    final top = tester.getTopLeft(find.text('fila 0')) + const Offset(10, 10);
    final a = await tester.startGesture(top, pointer: 1);
    final b = await tester.startGesture(top + const Offset(120, 0), pointer: 2);
    // los dedos bajan despacio, como un dedo de verdad (no saltan filas)
    for (var y = 10.0; y <= 250; y += 10) {
      await a.moveTo(Offset(top.dx, top.dy + y));
      await b.moveTo(Offset(top.dx + 120, top.dy + y));
    }
    await a.up();
    await b.up();
    await tester.pump();
    expect(seen, containsAllInOrder([0, 1, 2, 3, 4]));
    expect(seen.toSet().length, seen.length, reason: 'cada fila una vez por pasada');
    expect(ended, 1);
  });

  testWidgets('con un solo dedo no se elige nada', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TwoFingerSweep(
          onSweep: seen.add,
          child: ListView(children: [for (var i = 0; i < 3; i++) SweepRow(index: i, child: SizedBox(height: 60, child: Text('f$i')))]),
        ),
      ),
    ));
    await tester.pump();
    final g = await tester.startGesture(tester.getTopLeft(find.text('f0')) + const Offset(5, 5), pointer: 1);
    await g.moveTo(tester.getTopLeft(find.text('f2')) + const Offset(5, 5));
    await g.up();
    expect(seen, isEmpty);
  });

  testWidgets('apagado, dos dedos no eligen', (tester) async {
    final seen = <int>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: TwoFingerSweep(
          enabled: false,
          onSweep: seen.add,
          child: ListView(children: [for (var i = 0; i < 3; i++) SweepRow(index: i, child: SizedBox(height: 60, child: Text('f$i')))]),
        ),
      ),
    ));
    await tester.pump();
    final a = await tester.startGesture(tester.getTopLeft(find.text('f0')) + const Offset(5, 5), pointer: 1);
    final b = await tester.startGesture(tester.getTopLeft(find.text('f0')) + const Offset(50, 5), pointer: 2);
    await b.moveTo(tester.getTopLeft(find.text('f2')) + const Offset(50, 5));
    await a.up();
    await b.up();
    expect(seen, isEmpty);
  });
}
