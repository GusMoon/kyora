import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/models/profile.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/auth_gate.dart';
import 'package:kyora_chat/ui/passwords_page.dart';

import 'auth_gate_test.dart' show FakeAccount, MemoryRoleCache;
import 'fake_backend.dart';
import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'password_vault_test.dart' show FakePasswordBackend;
import 'sections.dart';

/// La sección «Contraseñas», dentro de Configuración.
void main() {
  Future<void> openApp(WidgetTester tester, {bool withPasswords = true, bool signedIn = true, FakeAccount? account}) async {
    tester.view.physicalSize = const Size(400, 850);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: AuthGate(
          account: account ?? FakeAccount(uid: signedIn ? 'u1' : null, profile: const Profile(id: 'u1', username: 'gustavo', role: Role.admin)),
          chat: FakeBackend(),
          music: FakeMusicBackend(),
          musicStore: MemoryMusicStore(since: DateTime.utc(2026, 10, 1)),
          saver: FakeSaver(),
          roleCache: MemoryRoleCache(),
          engine: FakeEngine.new,
          passwords: withPasswords ? FakePasswordBackend() : null,
          now: () => DateTime(2026, 11, 14, 12),
        ),
      ),
    );
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
  }

  testWidgets('con su backend, Configuración ofrece Contraseñas (no está en el menú)', (tester) async {
    await openApp(tester);
    expect(await menuOptions(tester), isNot(contains('passwords')));
    expect(await settingsTiles(tester), contains('passwords'));
  });

  testWidgets('sin él no hay sección de contraseñas', (tester) async {
    await openApp(tester, withPasswords: false);
    expect(await settingsTiles(tester), isNot(contains('passwords')));
  });

  testWidgets('se llega a Contraseñas desde Configuración: con sesión pide crear la bóveda', (tester) async {
    await openApp(tester);
    await openFromSettings(tester, 'passwords');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
    expect(find.byType(PasswordsPage), findsOneWidget);
    expect(find.byKey(const Key('pw-create')), findsOneWidget);
  });

  testWidgets('si la sesión caduca la bóveda no llama a Supabase: lo explica y deja reintentar', (tester) async {
    final account = FakeAccount(uid: 'u1', profile: const Profile(id: 'u1', username: 'gustavo', role: Role.admin));
    await openApp(tester, account: account);
    account.expire(); // el administrador sigue dentro (no cerró sesión), pero ya no hay sesión con el servidor
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pump();
    await openFromSettings(tester, 'passwords');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 60)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('pw-error')), findsOneWidget);
    expect(find.textContaining('Sin sesión'), findsOneWidget);
    expect(find.byKey(const Key('pw-retry')), findsOneWidget);
  });
}
