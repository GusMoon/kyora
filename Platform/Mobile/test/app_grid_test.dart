import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/app_divisions_store.dart';
import 'package:kyora_mobile/KYORA/data/dock_store.dart';
import 'package:kyora_mobile/KYORA/data/installed_apps.dart';
import 'package:kyora_mobile/KYORA/state/app_divisions_controller.dart';
import 'package:kyora_mobile/KYORA/state/dock_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/apps/app_grid.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_apps.dart';
import 'sections.dart';

void main() {
  group('las divisiones (controlador y almacén)', () {
    test('se crean con nombre, se les meten apps, se renombran y se borran; una app está en una sola', () async {
      var n = 0;
      final store = MemoryAppDivisionsStore();
      final c = AppDivisionsController(store, newId: () => 'd${++n}');
      expect(await c.create('   '), isNull);
      final work = (await c.create(' Trabajo '))!;
      final games = (await c.create('Juegos'))!;
      expect(c.divisions.map((d) => d.name), ['Trabajo', 'Juegos']);
      await c.move('com.a', work.id);
      await c.move('com.b', work.id);
      expect(c.divisionOf('com.a')!.name, 'Trabajo');
      await c.move('com.a', games.id); // se mueve: sale de la otra
      expect(c.divisions.first.packages, ['com.b']);
      expect(c.divisions.last.packages, ['com.a']);
      await c.move('com.a', null);
      expect(c.divisionOf('com.a'), isNull);
      await c.rename(work.id, 'Oficina');
      expect(c.divisions.first.name, 'Oficina');
      await c.remove(work.id);
      expect(c.divisions.map((d) => d.name), ['Juegos']);
      expect(store.divisions.map((d) => d.name), ['Juegos']); // se guardó
    });

    test('en el teléfono se recuerdan entre aperturas; un texto roto no rompe nada', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await PrefsAppDivisionsStore.open();
      await store.save([const AppDivision(id: 'x', name: 'Viajes', packages: ['com.maps'])]);
      final again = await PrefsAppDivisionsStore.open();
      expect(again.load().single.packages, ['com.maps']);
      SharedPreferences.setMockInitialValues({PrefsAppDivisionsStore.key: '{roto'});
      expect((await PrefsAppDivisionsStore.open()).load(), isEmpty);
    });
  });

  group('la cuadrícula de apps', () {
    late FakeInstalledApps apps;
    late DockController dock;
    late AppDivisionsController divisions;
    var closed = 0;

    setUp(() {
      closed = 0;
      apps = FakeInstalledApps([app('com.alfa', 'Alfa'), app('com.banco', 'Banco'), app('com.beta', 'Beta'), app('com.zeta', 'Zeta'), app('com.7', '7 Minutos')]);
      dock = DockController(MemoryDockStore(), apps);
      divisions = AppDivisionsController(MemoryAppDivisionsStore());
    });

    tearDown(() {
      dock.dispose();
      divisions.dispose();
    });

    Future<void> open(WidgetTester tester) async {
      useLandscape(tester);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: AppGrid(dock: dock, divisions: divisions, onClose: () => closed++)),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('salen todas en «Todas», con las líneas de la cuadrícula y las letras de las columnas', (tester) async {
      await open(tester);
      for (final p in ['com.alfa', 'com.banco', 'com.beta', 'com.zeta', 'com.7']) {
        expect(find.byKey(Key('app-$p')), findsOneWidget, reason: p);
      }
      expect(find.text('TODAS'), findsOneWidget);
      expect(find.byKey(const Key('app-grid-free')), findsOneWidget);
    });

    testWidgets('una letra del riel deja solo las apps que empiezan por ella; tocarla otra vez quita el filtro', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('rail-B')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-com.banco')), findsOneWidget);
      expect(find.byKey(const Key('app-com.beta')), findsOneWidget);
      expect(find.byKey(const Key('app-com.alfa')), findsNothing);
      expect(find.byKey(const Key('app-com.zeta')), findsNothing);
      await tester.tap(find.byKey(const Key('rail-#')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-com.7')), findsOneWidget);
      expect(find.byKey(const Key('app-com.banco')), findsNothing);
      await tester.tap(find.byKey(const Key('rail-#')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-com.alfa')), findsOneWidget);
    });

    testWidgets('tocar una app la abre y cierra la cuadrícula', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('app-com.zeta')));
      await tester.pumpAndSettle();
      expect(apps.launched, ['com.zeta']);
      expect(closed, 1);
    });

    testWidgets('dos toques en una zona vacía piden un nombre y crean una división', (tester) async {
      await open(tester);
      final free = find.byKey(const Key('app-grid-free'));
      await tester.ensureVisible(free);
      await tester.pumpAndSettle();
      await tester.tap(free);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tap(free);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('holo-prompt')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('holo-prompt-field')), 'Trabajo');
      await tester.tap(find.byKey(const Key('holo-prompt-ok')));
      await tester.pumpAndSettle();
      expect(divisions.divisions.single.name, 'Trabajo');
      expect(find.text('TRABAJO'), findsOneWidget);
    });

    testWidgets('mantener una app sin moverla abre su menú: moverla a una división y ponerla en la barra', (tester) async {
      await divisions.create('Bancos');
      await open(tester);
      await tester.longPress(find.byKey(const Key('app-com.banco')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('holo-menu')), findsOneWidget);
      await tester.tap(find.text('Mover a Bancos'));
      await tester.pumpAndSettle();
      expect(divisions.divisionOf('com.banco')!.name, 'Bancos');
      expect(find.text('BANCOS'), findsOneWidget);
      await tester.longPress(find.byKey(const Key('app-com.banco')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Poner en la barra…'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('3 · '));
      await tester.pumpAndSettle();
      expect(dock.slots[2]!.package, 'com.banco');
    });

    testWidgets('arrastrar una app sobre otra división la mete en ella', (tester) async {
      final d = (await divisions.create('Favoritas'))!;
      await divisions.move('com.alfa', d.id);
      await open(tester);
      final gesture = await tester.startGesture(tester.getCenter(find.byKey(const Key('app-com.zeta'))));
      await tester.pump(const Duration(milliseconds: 700)); // mantener
      await gesture.moveTo(tester.getCenter(find.byKey(Key('division-${d.id}'))));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(divisions.divisionOf('com.zeta')?.id, d.id);
    });
  });
}
