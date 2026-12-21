/// La ubicación compartida de HERA: se pregunta diciendo para qué es, solo se comparte con un sí y se puede quitar.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/kyora/data/chatBackend.dart';

import 'fakeHera.dart';

Finder k(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  // en Configuración lo de abajo no está hecho hasta que se llega
  if (k(key).evaluate().isEmpty) await tester.scrollUntilVisible(k(key), 200, scrollable: find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).last);
  await reveal(tester, k(key));
  await tester.tap(k(key));
  await settle(tester);
}

void main() {
  testWidgets('la primera vez avisa de que es para rastreo y, al aceptar, empieza a compartir', (tester) async {
    final hera = HeraHarness(signedIn: false);
    await hera.open(tester);
    await tester.enterText(k('login-user'), 'ana@correo.com');
    await tester.enterText(k('login-password'), 'secreta');
    await tap(tester, 'login-enter');

    expect(tester.widget<Text>(k('location-notice')).data, contains('para rastreo'));
    expect(hera.locationDevice.calls, isEmpty, reason: 'no se pide nada antes de que acepte');
    expect(k('hera-tab-all'), findsNothing);

    await tap(tester, 'location-accept');
    expect(hera.locationDevice.token, 'clave-1');
    // falta «todo el tiempo»
    await tap(tester, 'location-accept');
    expect(hera.locationDevice.calls, containsAllInOrder(['ask', 'start', 'background']));
    expect(k('hera-tab-all'), findsOneWidget);
    expect(hera.store.values['shareLocation'], 'true');
    await close(tester);
  });

  testWidgets('«Ahora no» deja entrar sin compartir nada y no vuelve a preguntar', (tester) async {
    final hera = HeraHarness(locationAsked: false);
    await hera.open(tester);
    await tap(tester, 'location-later');
    expect(k('hera-tab-all'), findsOneWidget);
    expect(hera.locationDevice.calls, isEmpty);
    expect(hera.locationBackend.starts, 0);
    await close(tester);

    await hera.open(tester);
    expect(k('location-notice'), findsNothing);
    expect(k('hera-tab-all'), findsOneWidget);
    await close(tester);
  });

  testWidgets('si Android niega el permiso se explica y no se comparte', (tester) async {
    final hera = HeraHarness(locationAsked: false);
    hera.locationDevice.willGrant = false;
    await hera.open(tester);
    await tap(tester, 'location-accept');
    expect(k('location-denied'), findsOneWidget);
    expect(hera.locationBackend.starts, 0);
    await tap(tester, 'location-later');
    expect(k('hera-tab-all'), findsOneWidget);
    await close(tester);
  });

  testWidgets('se enciende y se apaga en Configuración', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-settings');

    await tap(tester, 'switch-location');
    expect(find.textContaining('para rastreo'), findsOneWidget);
    await tester.tap(find.text('Aceptar y compartir'));
    await settle(tester);
    expect(hera.locationDevice.token, isNotNull);

    await tap(tester, 'switch-location');
    expect(hera.locationDevice.token, isNull);
    expect(hera.locationBackend.stops, 1);
    expect(hera.store.values['shareLocation'], 'false');
    await close(tester);
  });

  testWidgets('quitar el permiso en Android deja de compartir; sin red, el aviso queda pendiente', (tester) async {
    final hera = HeraHarness();
    hera.store.values['shareLocation'] = 'true';
    hera.locationBackend.error = const ChatException('Sin conexión', retryable: true);
    await hera.open(tester);
    expect(hera.store.values['shareLocation'], 'false');
    expect(hera.store.values['locationStop'], 'true');
    await close(tester);

    hera.locationBackend.error = null;
    await hera.open(tester);
    expect(hera.locationBackend.stops, 1);
    expect(hera.store.values['locationStop'], isNull);
    await close(tester);
  });
}
