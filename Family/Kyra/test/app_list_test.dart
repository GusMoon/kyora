import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/dock_store.dart';
import 'package:kyora_chat/data/installed_apps.dart';
import 'package:kyora_chat/state/dock_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/nav/app_list.dart';
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/app_section.dart';
import 'package:kyora_chat/ui/widgets/form_page.dart';

import 'home_page_test.dart' show app;
import 'sections.dart' show zoomOut;

/// Ronda 18: **todas las apps al estilo Niagara** (lista con riel A–Z), las **8 apps rápidas** del botón invisible y los **formularios a
/// pantalla completa**.
void main() {
  final apps = [
    app('com.whatsapp', 'WhatsApp'),
    app('com.spotify.music', 'Spotify'),
    app('com.google.android.apps.maps', 'Google Maps'),
    app('com.android.camera', 'Cámara'),
    app('com.instagram.android', 'Instagram'),
    app('com.amazon', 'Amazon'),
    app('com.zoom', 'Zoom'),
  ]..sort((a, b) => a.label.compareTo(b.label));

  group('el riel del abecedario', () {
    test('la letra bajo el dedo y la más cercana con apps', () {
      expect(AppLetters.letterAt(0, 270, 27), 0);
      expect(AppLetters.letterAt(269, 270, 27), 26);
      expect(AppLetters.nearest(1, {'A', 'G'}), 'A'); // B no tiene: la más cercana
      expect(AppLetters.nearest(25, {'A', 'G'}), 'G');
      expect(AppLetters.nearest(3, const {}), isNull);
    });

    test('la ola: crece bajo el dedo y se apaga lejos', () {
      expect(AppLetters.bulge(0), 1);
      expect(AppLetters.bulge(2), lessThan(0.6));
      expect(AppLetters.bulge(8), lessThan(0.001));
    });

    test('el buscador ordena por parecido', () {
      expect(AppList.search(apps, 'insta').first.label, 'Instagram');
      expect(AppList.search(apps, 'maps').first.label, 'Google Maps');
      expect(AppList.search(apps, ''), apps);
      expect(AppList.search(apps, 'qqqq'), isEmpty);
    });
  });

  group('en la app', () {
    late FakeInstalledApps installed;
    late DockController dock;

    Future<void> open(WidgetTester tester) async {
      useCyberStyle(true);
      addTearDown(() => useCyberStyle(false));
      installed = FakeInstalledApps(apps);
      dock = DockController(MemoryDockStore(), installed);
      addTearDown(dock.dispose);
      await tester.runAsync(dock.refresh);
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: SectionHost(
          dock: dock,
          sections: [
            AppSection(
              id: 'home',
              icon: Icons.home_outlined,
              label: 'Inicio',
              builder: (context) => Center(
                child: TextButton(
                  key: const Key('open-form'),
                  onPressed: () => showFormPage<void>(
                    context,
                    title: 'Nueva tarea',
                    builder: (_) => const SingleChildScrollView(child: Column(children: [TextField(key: Key('form-field')), SizedBox(height: 12), Text('GUARDAR', key: Key('form-save'))])),
                  ),
                  child: const Text('Pantalla Inicio'),
                ),
              ),
            ),
          ],
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('separar dos dedos abre la lista (sin rueda): letras, buscador y tocar abre la app', (tester) async {
      await open(tester);
      await zoomOut(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-list')), findsOneWidget);
      expect(find.byKey(const Key('app-list-letter-A')), findsOneWidget);
      expect(find.byKey(const Key('app-list-rail')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('app-list-search')), 'spot');
      await tester.pump();
      expect(find.byKey(const Key('app-list-rail')), findsNothing); // buscando no hay letras
      await tester.tap(find.byKey(const Key('app-list-com.spotify.music')));
      await tester.pumpAndSettle();
      expect(installed.launched, ['com.spotify.music']);
      expect(find.byKey(const Key('app-list')), findsNothing);
    });

    testWidgets('el riel salta a la letra', (tester) async {
      await open(tester);
      await zoomOut(tester);
      await tester.pumpAndSettle();
      final rail = tester.getRect(find.byKey(const Key('app-list-rail')));
      // la Z, abajo del todo
      final gesture = await tester.startGesture(Offset(rail.center.dx, rail.top + rail.height * 25.5 / 27));
      await gesture.moveBy(const Offset(0, 2));
      await tester.pump();
      expect(find.byKey(const Key('app-list-com.zoom')), findsOneWidget);
      await gesture.up();
      await tester.pumpAndSettle();
    });

    testWidgets('el botón invisible de la esquina abre las 8 apps rápidas', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('quick-apps-corner')), findsOneWidget);
      await tester.tapAt(const Offset(390, 840));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('quick-apps')), findsOneWidget);
      for (var i = 0; i < dockSlots; i++) {
        expect(find.byKey(Key('quick-app-$i')), findsOneWidget);
      }
      // se rellenan solas: la primera, una de las preferidas que hay (WhatsApp)
      await tester.tap(find.byKey(const Key('quick-app-0')));
      await tester.pumpAndSettle();
      expect(installed.launched, ['com.whatsapp']);
      expect(find.byKey(const Key('quick-apps')), findsNothing);
    });

    testWidgets('un formulario ocupa la pantalla: lo de atrás no se ve y nada queda bajo el teclado', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('open-form')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('form-page')), findsOneWidget);
      expect(find.text('NUEVA TAREA'), findsOneWidget);
      // la sección de atrás ya no se pinta (ruta opaca)
      expect(find.text('Pantalla Inicio'), findsNothing);
      // con el teclado del teléfono abierto, el campo y el botón siguen a la vista
      tester.view.viewInsets = const FakeViewPadding(bottom: 320);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      final save = tester.getRect(find.byKey(const Key('form-save')));
      expect(save.bottom, lessThanOrEqualTo(850 - 320));
      await tester.tap(find.byKey(const Key('form-page-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('form-page')), findsNothing);
      expect(find.text('Pantalla Inicio'), findsOneWidget);
    });
  });
}
