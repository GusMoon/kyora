import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/cyber/cyber_grid.dart';
import 'package:kyora_chat/ui/nav/function_mosaic.dart';
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/app_section.dart';

import 'sections.dart';

/// El **mosaico de funciones** de CyberKyora: toda la pantalla de cuadros de distintos tamaños, uno por función.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  /// Cada cuadro de las 4 columnas × [rows] filas, cubierto exactamente una vez.
  void expectFilled(List<MosaicPlace> places, int rows, int count) {
    final seen = <(int, int)>{};
    for (final p in places) {
      for (var c = p.col; c < p.col + p.cols; c++) {
        for (var r = p.row; r < p.row + p.rows; r++) {
          expect(seen.add((c, r)), isTrue, reason: 'solapado en ($c, $r)');
          expect(c, inInclusiveRange(0, 3));
        }
      }
    }
    final height = places.fold<int>(0, (h, p) => h > p.row + p.rows ? h : p.row + p.rows);
    expect(seen, hasLength(4 * height), reason: 'sin huecos');
    expect(height, greaterThanOrEqualTo(rows));
    expect(places.map((p) => p.entry).toSet(), {for (var i = 0; i < count; i++) i});
  }

  group('cómo se arma', () {
    // 6 secciones (anchas) + Configuración + 7 atajos pequeños
    final typical = [false, false, false, false, false, false, false, false, true, true, true, true, true, true, true];

    for (final rows in [7, 9, 11, 14]) {
      test('$rows filas: llena toda la pantalla, sin huecos ni solapes', () {
        final places = MosaicLayout.place(typical, rows: rows, featured: 2);
        expectFilled(places, rows, typical.length);
        final height = places.fold<int>(0, (h, p) => h > p.row + p.rows ? h : p.row + p.rows);
        expect(height, rows); // caben: exactamente la pantalla
      });
    }

    test('cuadros de distintos tamaños; la destacada (la sección actual) es de las más grandes', () {
      final places = MosaicLayout.place(typical, rows: 10, featured: 2);
      final sizes = {for (final p in places) (p.cols, p.rows)};
      expect(sizes.length, greaterThanOrEqualTo(3));
      final featured = places.firstWhere((p) => p.entry == 2);
      final biggest = places.map((p) => p.cols * p.rows).reduce((a, b) => a > b ? a : b);
      expect(featured.cols * featured.rows, biggest);
      expect(featured.cols, 2);
    });

    test('con pocas opciones también llena; si no caben, crece hacia abajo (se desplaza)', () {
      expectFilled(MosaicLayout.place([false, true, true], rows: 8, featured: 0), 8, 3);
      expectFilled(MosaicLayout.place([false], rows: 8, featured: 0), 8, 1);
      final crowded = List<bool>.filled(30, false);
      final places = MosaicLayout.place(crowded, rows: 6, featured: 0);
      expectFilled(places, 6, 30);
      expect(places.fold<int>(0, (h, p) => h > p.row + p.rows ? h : p.row + p.rows), greaterThan(6));
    });

    test('nada que enseñar, nada que colocar', () {
      expect(MosaicLayout.place(const [], rows: 8), isEmpty);
    });
  });

  group('en la app', () {
    final went = <String>[];
    final sections = [
      for (final (id, label) in [('home', 'Inicio'), ('chat', 'Chat'), ('music', 'Música'), ('tasks', 'Tareas')])
        AppSection(id: id, icon: Icons.circle_outlined, label: label, builder: (_) => Center(child: Text('Pantalla $label'))),
    ];

    Future<void> open(WidgetTester tester) async {
      went.clear();
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: SectionHost(
          sections: sections,
          actions: [
            NavAction(id: 'settings', icon: Icons.settings_outlined, label: 'Configuración', run: (_) => went.add('settings')),
            NavAction(id: 'quick-wifi', icon: Icons.wifi_rounded, label: 'Wi-Fi', small: true, shortcut: true, run: (_) => went.add('wifi')),
            NavAction(id: 'cfg-account', icon: Icons.person_outline_rounded, label: 'Cuenta', small: true, shortcut: true, run: (_) => went.add('cuenta')),
          ],
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('el pellizco abre el mosaico: todas las funciones y atajos, toda la pantalla, sobre la retícula', (tester) async {
      await open(tester);
      await pinch(tester);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('function-ring')), findsNothing);
      expect(find.byKey(const Key('function-mosaic')), findsOneWidget);
      expect(find.text('Pantalla Inicio'), findsNothing);
      final grid = CyberGrid.of(tester.element(find.byKey(const Key('function-mosaic'))));
      final rows = grid.rowsIn(850);
      var area = 0.0;
      for (final id in ['home', 'chat', 'music', 'tasks', 'settings', 'quick-wifi', 'cfg-account']) {
        final r = tester.getRect(find.byKey(Key('mosaic-$id')));
        expect(((r.left - grid.margin) / grid.cell) % 1, closeTo(0, 1e-6), reason: id);
        expect(((r.top - grid.top) / grid.cell) % 1, closeTo(0, 1e-6), reason: id);
        area += r.width * r.height;
      }
      expect(area, closeTo(4 * rows * grid.cell * grid.cell, 1)); // toda la pantalla
      // la sección actual, en grande
      expect(tester.getSize(find.byKey(const Key('mosaic-home'))).width, closeTo(2 * grid.cell, 0.01));
    });

    testWidgets('tocar una sección va a ella; un atajo hace lo suyo; «atrás» cierra', (tester) async {
      await open(tester);
      await goToSection(tester, 'music');
      expect(find.text('Pantalla Música'), findsOneWidget);
      await pinch(tester);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mosaic-quick-wifi')));
      await tester.pumpAndSettle();
      expect(went, ['wifi']);
      expect(find.byKey(const Key('function-mosaic')), findsNothing);
      await pinch(tester);
      await tester.pumpAndSettle();
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('function-mosaic')), findsNothing);
      expect(find.text('Pantalla Música'), findsOneWidget);
    });

    testWidgets('sin CyberKyora: el anillo de siempre, sin los atajos', (tester) async {
      useCyberStyle(false);
      await open(tester);
      final ids = await menuOptions(tester);
      expect(ids, {'home', 'chat', 'music', 'tasks', 'settings'});
    });
  });
}
