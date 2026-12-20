import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/models/presence.dart';
import 'package:kyora_mobile/KYORA/models/profile.dart';
import 'package:kyora_mobile/KYORA/state/users_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/users_panel.dart';

import 'fake_admin.dart';

/// Cuadros de mapa de mentira (un píxel): las pruebas no salen a internet.
class _NoTiles extends TileProvider {
  @override
  ImageProvider getImage(TileCoordinates coordinates, TileLayer options) =>
      MemoryImage(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));
}

final _now = DateTime.utc(2026, 12, 20, 12);

Finder k(String key) => find.byKey(Key(key));

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 150));
  }
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(k(key));
  await settle(tester);
  await tester.tap(k(key));
  await settle(tester);
}

String textOf(WidgetTester tester, String key) => tester.widget<Text>(k(key)).data!;

FakeAdminBackend _backend() => FakeAdminBackend([
      const PresenceEntry(id: 'me', username: 'gus', role: Role.admin, verified: true, online: true, me: true),
      const PresenceEntry(id: 'a', username: 'ana', role: Role.intern, verified: true, online: false),
      const PresenceEntry(id: 'b', username: 'beto', role: Role.intern, verified: true, online: false),
    ])
      ..credentials['me'] = const Credential(email: 'yo@correo.com')
      ..credentials['a'] = const Credential(email: 'ana@kyra.local', password: 'secreta1')
      ..credentials['b'] = const Credential(email: 'beto@correo.com');

Future<UsersController> _open(WidgetTester tester, FakeAdminBackend backend) async {
  tester.view.physicalSize = const Size(2700, 2400);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  final controller = UsersController(backend);
  addTearDown(controller.dispose);
  await tester.pumpWidget(MaterialApp(
    theme: buildAccentTheme(holoBlue),
    home: Scaffold(body: UsersPanel(controller: controller, mapTiles: _NoTiles(), now: () => _now)),
  ));
  await controller.refresh();
  await settle(tester);
  return controller;
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  testWidgets('cada cuenta enseña su correo y su contraseña, oculta hasta tocar el ojo', (tester) async {
    await _open(tester, _backend());
    await tester.ensureVisible(k('users-row-ana'));
    expect(textOf(tester, 'users-email-ana'), 'ana@kyra.local');
    expect(textOf(tester, 'users-password-ana'), '••••••••');
    await tap(tester, 'users-eye-ana');
    expect(textOf(tester, 'users-password-ana'), 'secreta1');
    await tester.ensureVisible(k('users-row-beto'));
    expect(textOf(tester, 'users-password-beto'), contains('no guardada'));
    expect(k('users-password-gus'), findsNothing);
    await _close(tester);
  });

  testWidgets('crear con un correo guarda la contraseña y la enseña con el código', (tester) async {
    final backend = _backend();
    await _open(tester, backend);
    await tap(tester, 'users-create');
    await tester.enterText(k('users-new-name'), 'Tia.Rosa@correo.com');
    await tester.enterText(k('users-new-password'), 'girasol22');
    await tap(tester, 'users-new-submit');

    expect(backend.calls, containsAllInOrder(['create:tia.rosa:intern', 'password:id-tia.rosa']));
    expect(tester.widget<SelectableText>(k('users-new-credentials')).data, 'Correo: tia.rosa@correo.com\nContraseña: girasol22');
    expect(k('users-code'), findsOneWidget);
    await tap(tester, 'users-code-done');
    await _close(tester);
  });

  testWidgets('se le puede cambiar la contraseña a una cuenta que ya existía', (tester) async {
    final backend = _backend();
    final controller = await _open(tester, backend);
    await tap(tester, 'users-row-beto');
    await tap(tester, 'users-act-password');
    await tester.enterText(k('users-password'), 'nueva-clave');
    await tap(tester, 'users-password-submit');
    expect(controller.credentials['b']!.password, 'nueva-clave');
    await _close(tester);
  });

  testWidgets('sin hera.sql se dice qué falta y la lista sigue', (tester) async {
    final backend = _backend()..passwordError = const ChatException('Falta ejecutar Server/supabase/hera.sql en Supabase.');
    await _open(tester, backend);
    expect(textOf(tester, 'users-credentials-error'), contains('hera.sql'));
    expect(k('users-row-ana'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('el mapa enseña a quien comparte y se actualiza al instante', (tester) async {
    final backend = _backend()
      ..locations.add(PersonLocation(userId: 'a', sharing: true, lat: 19.43, lng: -99.13, accuracy: 12, battery: 80, recordedAt: _now.subtract(const Duration(seconds: 20)), updatedAt: _now.subtract(const Duration(seconds: 20))));
    await _open(tester, backend);
    await tap(tester, 'users-locations');

    expect(find.text('hace 20 s · ±12 m · batería 80 %'), findsOneWidget);
    expect(find.text('no comparte su ubicación'), findsOneWidget);
    expect(k('location-pin-ana'), findsOneWidget);
    expect(k('location-pin-beto'), findsNothing);
    expect(k('location-row-gus'), findsNothing);

    backend.locations.add(PersonLocation(userId: 'b', sharing: true, lat: 19.44, lng: -99.14, updatedAt: _now.subtract(const Duration(minutes: 8))));
    backend.locationsChanged.add(null);
    await settle(tester);
    expect(find.textContaining('sin señal hace 8 min'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });
}
