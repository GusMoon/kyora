import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/app_lock_store.dart';
import 'package:kyora_mobile/KYORA/state/app_lock_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/lock/app_lock_settings.dart';
import 'package:kyora_mobile/KYORA/ui/lock/lock_screen.dart';

import 'sections.dart';

void main() {
  var clock = DateTime(2026, 12, 7, 10);
  AppLockController make(AppLockStore store) => AppLockController(store, now: () => clock, rounds: 1000);

  setUp(() => clock = DateTime(2026, 12, 7, 10));

  group('el controlador', () {
    test('sin PIN nunca se bloquea', () async {
      final c = make(MemoryAppLockStore());
      addTearDown(c.dispose);
      await c.start();
      expect(c.ready, isTrue);
      expect(c.enabled, isFalse);
      expect(c.locked, isFalse);
      c.wentAway();
      clock = clock.add(const Duration(hours: 1));
      c.cameBack();
      expect(c.locked, isFalse);
    });

    test('con PIN se bloquea al empezar; el bueno abre y el PIN no se guarda en claro', () async {
      final store = MemoryAppLockStore();
      final setup = make(store);
      expect(await setup.setPin('12'), isFalse);
      expect(await setup.setPin('2468'), isTrue);
      expect(store.record!.toJson().toString(), isNot(contains('2468')));
      setup.dispose();

      final c = make(store);
      addTearDown(c.dispose);
      await c.start();
      expect(c.locked, isTrue);
      expect(c.pinLength, 4);
      expect(await c.unlock('1111'), UnlockResult.wrong);
      expect(c.locked, isTrue);
      expect(await c.unlock('2468'), UnlockResult.ok);
      expect(c.locked, isFalse);
    });

    test('5 fallos hacen esperar 30 s (aunque se cierre la app)', () async {
      final store = MemoryAppLockStore();
      final c = make(store);
      addTearDown(c.dispose);
      await c.setPin('2468');
      c.lockNow();
      for (var i = 0; i < 5; i++) {
        expect(await c.unlock('0000'), UnlockResult.wrong);
      }
      expect(c.waitLeft, isNotNull);
      expect(await c.unlock('2468'), UnlockResult.waiting);

      final again = make(store);
      addTearDown(again.dispose);
      await again.start();
      expect(again.waitLeft, isNotNull);

      clock = clock.add(const Duration(seconds: 31));
      expect(again.waitLeft, isNull);
      expect(await again.unlock('2468'), UnlockResult.ok);
      expect(store.record!.failures, 0);
    });

    test('4 minutos fuera no bloquea; 5 sí', () async {
      final c = make(MemoryAppLockStore());
      addTearDown(c.dispose);
      await c.setPin('2468');
      c.wentAway();
      clock = clock.add(const Duration(minutes: 4));
      c.cameBack();
      expect(c.locked, isFalse);
      c.wentAway();
      clock = clock.add(const Duration(minutes: 5));
      c.cameBack();
      expect(c.locked, isTrue);
    });

    test('si no se puede leer el PIN, no se bloquea', () async {
      final c = make(MemoryAppLockStore()..failing = true);
      addTearDown(c.dispose);
      await c.start();
      expect(c.ready, isTrue);
      expect(c.locked, isFalse);
    });

    test('quitar el PIN abre y ya no vuelve a pedirlo', () async {
      final store = MemoryAppLockStore();
      final c = make(store);
      addTearDown(c.dispose);
      await c.setPin('2468');
      c.lockNow();
      await c.removePin();
      expect(c.locked, isFalse);
      expect(store.record, isNull);
    });
  });

  group('la pantalla', () {
    late MemoryAppLockStore store;
    late AppLockController c;
    late List<String> opened;
    var passwordOk = true;

    Future<void> open(WidgetTester tester, {bool withPin = true}) async {
      useLandscape(tester);
      reduceMotion(tester);
      store = MemoryAppLockStore();
      opened = [];
      if (withPin) {
        final setup = make(store);
        await tester.runAsync(() => setup.setPin('2468'));
        setup.dispose();
      }
      c = make(store);
      addTearDown(c.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppLockGate(
          controller: c,
          escapes: LockEscapes(
            openAppDetails: () async {
              opened.add('details');
              return true;
            },
            chooseLauncher: () async {
              opened.add('launcher');
              return true;
            },
            checkPassword: (user, password) async => passwordOk && password == 'secreta',
          ),
          child: child!,
        ),
        home: const Scaffold(body: Center(child: Text('LA APP', key: Key('the-app')))),
      ));
      await tester.runAsync(c.start);
      await tester.pumpAndSettle();
    }

    Future<void> type(WidgetTester tester, String pin) async {
      for (final d in pin.split('')) {
        await tester.tap(find.byKey(Key('lock-key-$d')));
        await tester.pump();
      }
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
      await tester.pumpAndSettle();
    }

    testWidgets('sin PIN se ve la app directamente', (tester) async {
      await open(tester, withPin: false);
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.byKey(const Key('the-app')), findsOneWidget);
    });

    testWidgets('con PIN tapa la app; uno equivocado lo dice y el bueno abre', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      expect(find.byKey(const Key('lock-keypad')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await type(tester, '1111');
      expect(find.textContaining('PIN incorrecto'), findsOneWidget);
      expect(find.byKey(const Key('lock-screen')), findsOneWidget);
      await type(tester, '2468');
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(find.byKey(const Key('the-app')), findsOneWidget);
    });

    testWidgets('«Configuración» da las salidas: ajustes de la app y otra pantalla de inicio', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('lock-settings')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('lock-app-details')));
      await tester.tap(find.byKey(const Key('lock-launcher')));
      await tester.pumpAndSettle();
      expect(opened, ['details', 'launcher']);
    });

    testWidgets('¿Olvidaste el PIN? con la contraseña de la cuenta quita el PIN', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('lock-forgot')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('lock-forgot-user')), 'gus');
      await tester.enterText(find.byKey(const Key('lock-forgot-password')), 'otra');
      await tester.tap(find.byKey(const Key('lock-forgot-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.textContaining('No es la cuenta'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('lock-forgot-password')), 'secreta');
      await tester.tap(find.byKey(const Key('lock-forgot-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('lock-screen')), findsNothing);
      expect(store.record, isNull);
    });
  });

  testWidgets('Config → Bloqueo: poner el PIN pide repetirlo', (tester) async {
    final store = MemoryAppLockStore();
    final c = make(store);
    addTearDown(c.dispose);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: AppLockPanel(controller: c))));
    await tester.tap(find.byKey(const Key('applock-set')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin-field')), '1357');
    await tester.tap(find.byKey(const Key('pin-ok')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('pin-field')), '1357');
    await tester.tap(find.byKey(const Key('pin-ok')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(c.enabled, isTrue);
    expect(find.byKey(const Key('applock-remove')), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
  });
}
