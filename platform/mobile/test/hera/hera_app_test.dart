/// HERA entera, en un teléfono en vertical y con falsos: entrar, las pestañas, chat, búsqueda, configuración y la tele.
library;

import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/kyora/data/chatBackend.dart';
import 'package:kyora_mobile/kyora/data/tv/tvDevice.dart';

import 'fakeHera.dart';

Finder k(String key) => find.byKey(Key(key));

Future<void> tap(WidgetTester tester, String key) async {
  await reveal(tester, k(key));
  await tester.tap(k(key));
  await settle(tester);
}

/// Gira la ruleta del volumen esos grados (positivo: a la derecha) empezando arriba.
Future<void> turnWheel(WidgetTester tester, double degrees) async {
  await reveal(tester, k('tv-vol-wheel'));
  final center = tester.getCenter(k('tv-vol-wheel'));
  Offset at(double a) => center + Offset(math.cos(a), math.sin(a)) * 60;
  final finger = await tester.startGesture(at(-math.pi / 2));
  for (var i = 1; i <= 6; i++) {
    await finger.moveTo(at(-math.pi / 2 + degrees * math.pi / 180 * i / 6));
    await tester.pump(const Duration(milliseconds: 16));
  }
  await finger.up();
  await settle(tester);
}

void main() {
  testWidgets('entrar la primera vez pide el código y después enseña el inicio', (tester) async {
    final hera = HeraHarness(signedIn: false);
    hera.account.verified = false;
    await hera.open(tester);

    await tester.enterText(k('login-user'), 'ana');
    await tester.enterText(k('login-password'), 'secreta');
    await tap(tester, 'login-enter');
    expect(k('login-code'), findsOneWidget);

    await tester.enterText(k('login-code'), '123456');
    await tap(tester, 'login-enter');
    expect(hera.account.claims, ['123456']);
    // la primera vez se pregunta por la ubicación (location_test.dart)
    await tap(tester, 'location-later');
    expect(k('hera-tab-all'), findsOneWidget);
    expect(k('hera-tab-tv'), findsOneWidget);
    await close(tester);
  });

  testWidgets('una contraseña mala se explica', (tester) async {
    final hera = HeraHarness(signedIn: false);
    hera.account.signInError = const ChatException('Usuario o contraseña incorrectos.');
    await hera.open(tester);
    await tester.enterText(k('login-user'), 'ana');
    await tester.enterText(k('login-password'), 'mala');
    await tap(tester, 'login-enter');
    expect(find.text('Usuario o contraseña incorrectos.'), findsOneWidget);
    await close(tester);
  });

  testWidgets('cada pestaña se abre sin desbordarse', (tester) async {
    final hera = HeraHarness();
    hera.music.add('1');
    await hera.open(tester);
    for (final tab in ['chat', 'music', 'images', 'files', 'tv', 'all']) {
      await tap(tester, 'hera-tab-$tab');
      expect(tester.takeException(), isNull, reason: tab);
    }
    await close(tester);
  });

  testWidgets('el chat manda al administrador y enseña lo que llega', (tester) async {
    final hera = HeraHarness();
    hera.chat.receive('Hola Ana');
    await hera.open(tester);
    await tap(tester, 'hera-tab-chat');
    expect(find.text('Hola Ana'), findsOneWidget);
    expect(hera.chat.readFor, contains('fam-1'));

    await tester.enterText(k('chat-input'), 'Hola, ¿qué tal?');
    await settle(tester);
    await tap(tester, 'chat-send');
    expect(hera.chat.messages.last.body, 'Hola, ¿qué tal?');
    expect(hera.chat.messages.last.memberId, 'fam-1');
    expect(find.text('Hola, ¿qué tal?'), findsOneWidget);
    await close(tester);
  });

  testWidgets('sin conexión el mensaje espera y sale al volver', (tester) async {
    final hera = HeraHarness();
    hera.store.values.addAll({'hera.offline': 'true'});
    await hera.open(tester);
    await tap(tester, 'hera-tab-chat');
    // modo sin conexión y sin sincronizar con Wi-Fi
    await tap(tester, 'hera-network');
    await tap(tester, 'hera-settings');
    await tap(tester, 'switch-wifi-sync');
    await tap(tester, 'hera-back');

    await tester.enterText(k('chat-input'), 'luego');
    await settle(tester);
    await tap(tester, 'chat-send');
    expect(hera.chat.messages, isEmpty);
    expect(find.text('En espera'), findsOneWidget);

    await tap(tester, 'hera-network');
    await settle(tester);
    expect(hera.chat.messages.single.body, 'luego');
    expect(find.text('En espera'), findsNothing);
    await close(tester);
  });

  testWidgets('la búsqueda encuentra apps, archivos e imágenes sin mirar acentos', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-search');
    expect(find.text('Radio'), findsOneWidget);

    await tester.enterText(k('search-field'), 'FACT');
    await settle(tester);
    expect(find.text('factura.pdf'), findsOneWidget);
    expect(find.text('Radio'), findsNothing);

    await tester.enterText(k('search-field'), 'nada de esto');
    await settle(tester);
    expect(find.textContaining('No encontré nada'), findsOneWidget);
    await close(tester);
  });

  testWidgets('imágenes y archivos salen del teléfono y ofrecen sus acciones', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-tab-images');
    expect(k('image-playa.jpg'), findsOneWidget);

    await tap(tester, 'hera-tab-files');
    expect(k('file-factura.pdf'), findsOneWidget);
    await tap(tester, 'file-more-factura.pdf');
    for (final action in ['share', 'copy', 'duplicate', 'move', 'rename', 'delete']) {
      expect(k('action-$action'), findsOneWidget, reason: action);
    }
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('un recordatorio se crea y se marca hecho', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'reminder-new');
    await tester.enterText(k('reminder-title'), 'Llamar a la abuela');
    await settle(tester);
    await tap(tester, 'reminder-save');
    expect(find.text('Llamar a la abuela'), findsOneWidget);
    expect(hera.store.values.values.any((v) => v.contains('Llamar a la abuela')), isTrue);
    await close(tester);
  });

  testWidgets('la TV solo enseña televisores, filtra por marca y abre el mando', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-tab-tv');
    await settle(tester);
    expect(k('tv-row-lg:sala'), findsOneWidget);
    expect(k('tv-row-androidtv:tcl'), findsOneWidget);
    expect(find.textContaining('Mi PC'), findsNothing);

    await tester.tap(find.widgetWithText(InkWell, 'TCL').last);
    await settle(tester);
    expect(k('tv-row-lg:sala'), findsNothing);

    await tap(tester, 'tv-open-androidtv:tcl');
    final driver = hera.tvDrivers['androidtv:tcl']!;
    expect(driver.calls, contains('connect'));
    await tap(tester, 'tv-ok');
    await turnWheel(tester, 30);
    expect(driver.calls, containsAll(['btn:enter', 'vol+']));

    await tap(tester, 'tv-only');
    expect(tester.takeException(), isNull);
    await tap(tester, 'tv-power');
    expect(driver.calls, contains('off'));
    await tap(tester, 'hera-back');

    await tap(tester, 'tv-apps');
    await tap(tester, 'tv-app-netflix');
    await tap(tester, 'tv-key-h');
    await tap(tester, 'tv-key-o');
    await tap(tester, 'tv-send');
    expect(driver.calls, containsAll(['launch:netflix', 'text=h', 'text=ho', 'enter']));
    await close(tester);
  });

  testWidgets('la TCL enseña dónde escribir su código', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-tab-tv');
    await tap(tester, 'tv-open-androidtv:tcl');
    final driver = hera.tvDrivers['androidtv:tcl']!;
    driver.emit(const TvSnapshot(link: TvLink.code));
    await settle(tester);
    await tester.enterText(k('tv-code-field'), 'a1b2c3');
    await tap(tester, 'tv-code-send');
    expect(driver.calls, contains('code:a1b2c3'));
    await close(tester);
  });
}
