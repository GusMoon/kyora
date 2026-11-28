import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/cyber/cyber_backdrop.dart';
import 'package:kyora_chat/ui/cyber/cyber_cell.dart';
import 'package:kyora_chat/ui/cyber/cyber_flow.dart';
import 'package:kyora_chat/ui/cyber/cyber_occupancy.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';

/// Los bloques sobre los cuadros del fondo: cada uno toma los cuadros que su contenido necesita, se acomodan solos en las cuatro columnas y el
/// fondo sabe cuáles están ocupados.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  // 400 px de pantalla, márgenes de 16: cuadros de 92 px
  const cell = 92.0;

  Widget box(String _, double height) => SizedBox(height: height);

  Future<void> show(WidgetTester tester, List<GridBlock> blocks, {CellOccupancy? occupancy}) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    Widget body = Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SingleChildScrollView(child: GridFlow(key: const Key('flow'), children: blocks)));
    if (occupancy != null) body = CellOccupancyScope(occupancy: occupancy, child: body);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: body)));
    await tester.pump();
  }

  Rect rectOf(WidgetTester tester, String key) => tester.getRect(find.byKey(Key(key)));

  group('GridFlow', () {
    testWidgets('cada bloque mide cuadros enteros: el alto de su contenido, redondeado hacia arriba', (tester) async {
      await show(tester, [
        GridBlock(key: const Key('a'), minCols: 2, maxCols: 2, child: box('a', 50)), // < 1 cuadro → 1
        GridBlock(key: const Key('b'), minCols: 2, maxCols: 2, child: box('b', 100)), // 1,09 cuadros → 2
        GridBlock(key: const Key('c'), minCols: 4, maxCols: 4, child: box('c', 3 * cell)), // justo 3
      ]);
      expect(rectOf(tester, 'a').size, const Size(2 * cell, cell));
      expect(rectOf(tester, 'b').size, const Size(2 * cell, 2 * cell));
      expect(rectOf(tester, 'c').size, const Size(4 * cell, 3 * cell));
      expect(tester.getSize(find.byKey(const Key('flow'))).height, 5 * cell); // a y b lado a lado (2 filas) + c (3 filas)
    });

    testWidgets('se colocan por filas en el primer hueco libre, pegados y sin pisarse', (tester) async {
      await show(tester, [
        GridBlock(key: const Key('a'), minCols: 2, maxCols: 2, child: box('a', 2 * cell)), // 2 × 2 arriba a la izquierda
        GridBlock(key: const Key('b'), minCols: 2, maxCols: 2, child: box('b', cell)), // 2 × 1 arriba a la derecha
        GridBlock(key: const Key('c'), minCols: 2, maxCols: 2, child: box('c', cell)), // 2 × 1: cabe debajo de b (el hueco libre)
        GridBlock(key: const Key('d'), minCols: 4, maxCols: 4, child: box('d', cell)), // 4 × 1: no cabe a la derecha, va debajo de todo
      ]);
      expect(rectOf(tester, 'a').topLeft, Offset.zero + const Offset(16, 0));
      expect(rectOf(tester, 'b').topLeft, const Offset(16 + 2 * cell, 0));
      expect(rectOf(tester, 'c').topLeft, const Offset(16 + 2 * cell, cell));
      expect(rectOf(tester, 'd').topLeft, const Offset(16, 2 * cell));
      expect(tester.getSize(find.byKey(const Key('flow'))).height, 3 * cell);
    });

    testWidgets('un bloque vacío no ocupa ningún cuadro', (tester) async {
      await show(tester, [
        GridBlock(key: const Key('a'), minCols: 2, maxCols: 2, child: box('a', cell)),
        const GridBlock(minCols: 4, child: SizedBox.shrink()),
        GridBlock(key: const Key('b'), minCols: 2, maxCols: 2, child: box('b', cell)),
      ]);
      expect(rectOf(tester, 'b').topLeft, const Offset(16 + 2 * cell, 0)); // al lado de a, como si el vacío no estuviera
      expect(tester.getSize(find.byKey(const Key('flow'))).height, cell);
    });

    testWidgets('con varios anchos posibles toma el que ocupa menos cuadros', (tester) async {
      // con el texto ancho en una línea cabe en 3 columnas (1 fila); en 2 no cabe en una y hacen falta 2 filas: 3 × 1 (3 cuadros) < 2 × 2 (4)
      Widget text(String key) => Text('x' * 14, key: Key(key), maxLines: 8, style: const TextStyle(fontSize: 15, height: 1.0));
      await show(tester, [GridBlock(key: const Key('t'), minCols: 2, maxCols: 4, child: Padding(padding: const EdgeInsets.all(40), child: text('tx')))]);
      final size = tester.getSize(find.byKey(const Key('t')));
      expect(size.height % cell, 0);
      expect(size.width % cell, 0);
      expect(size.width * size.height, lessThanOrEqualTo(4 * cell * cell));
    });

    testWidgets('cambia de cuadros cuando cambia su contenido', (tester) async {
      var height = cell;
      late StateSetter set;
      await show(tester, [
        GridBlock(key: const Key('x'), minCols: 4, child: StatefulBuilder(builder: (context, setState) {
          set = setState;
          return SizedBox(height: height);
        })),
      ]);
      expect(rectOf(tester, 'x').height, cell);
      set(() => height = 2.5 * cell);
      await tester.pump();
      expect(rectOf(tester, 'x').height, 3 * cell);
    });
  });

  group('lo que ocupa, apuntado para el fondo', () {
    testWidgets('los rectángulos de los bloques llegan al fondo y se borran al irse', (tester) async {
      final occupancy = CellOccupancy();
      addTearDown(occupancy.dispose);
      await show(tester, [
        GridBlock(key: const Key('a'), minCols: 2, maxCols: 2, child: box('a', cell)),
        GridBlock(key: const Key('b'), minCols: 2, maxCols: 2, order: 1, child: box('b', 2 * cell)),
      ], occupancy: occupancy);
      await tester.pump(); // el aviso va después del cuadro
      expect(occupancy.entries.map((e) => e.rect).toSet(), {rectOf(tester, 'a'), rectOf(tester, 'b')});
      expect(occupancy.amountAt(rectOf(tester, 'a').center), 1);
      expect(occupancy.amountAt(const Offset(5, 5)), 0); // el margen no está ocupado
      await tester.pumpWidget(const SizedBox());
      expect(occupancy.isEmpty, isTrue);
    });

    test('CellOccupancy: solo avisa si algo cambió y da lo más visible de lo que cubre un punto', () {
      final o = CellOccupancy();
      var calls = 0;
      o.addListener(() => calls++);
      o.set('a', const Rect.fromLTWH(0, 0, 100, 100), 0.4);
      o.set('a', const Rect.fromLTWH(0, 0, 100, 100), 0.4);
      expect(calls, 1);
      o.set('b', const Rect.fromLTWH(50, 0, 100, 100), 0.9);
      expect(o.amountAt(const Offset(60, 10)), 0.9);
      expect(o.amountAt(const Offset(10, 10)), 0.4);
      o.clear('a');
      o.clear('a');
      expect(calls, 3);
      o.dispose();
    });

    testWidgets('el fondo de cuadros se repinta con lo ocupado sin romperse, con y sin imagen', (tester) async {
      final occupancy = CellOccupancy();
      addTearDown(occupancy.dispose);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CellOccupancyScope(occupancy: occupancy, child: const Stack(fit: StackFit.expand, children: [CyberTiles(seed: 7)])),
      ));
      occupancy.set('a', const Rect.fromLTWH(16, 14, 2 * cell, 2 * cell), 1);
      await tester.pump();
      occupancy.set('a', const Rect.fromLTWH(16, 14, 2 * cell, 2 * cell), 0.5);
      await tester.pump();
      occupancy.clear('a');
      await tester.pump();
      expect(tester.takeException(), isNull);
    });

    testWidgets('CyberCell(inGrid) no pinta caja: apunta su rectángulo para el fondo y lo borra al irse', (tester) async {
      final occupancy = CellOccupancy();
      addTearDown(occupancy.dispose);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CellOccupancyScope(
          occupancy: occupancy,
          child: const Align(
            alignment: Alignment.topLeft,
            child: Padding(padding: EdgeInsets.fromLTRB(16, 14, 0, 0), child: CyberCell(inGrid: true, child: SizedBox(key: Key('in'), width: 2 * cell, height: cell))),
          ),
        ),
      ));
      await tester.pump();
      expect(occupancy.entries.map((e) => e.rect).toList(), [rectOf(tester, 'in')]);
      expect(find.descendant(of: find.byType(CyberCell), matching: find.byType(CustomPaint)), findsNothing);
      await tester.pumpWidget(const SizedBox());
      expect(occupancy.isEmpty, isTrue);
    });

    testWidgets('CyberCell(inGrid) sin CellOccupancyScope se pinta como siempre', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const CyberCell(inGrid: true, child: SizedBox(width: 50, height: 50))));
      expect(find.descendant(of: find.byType(CyberCell), matching: find.byType(CustomPaint)), findsOneWidget);
    });

    testWidgets('en una lista, lo ocupado sigue al desplazar y se recorta a lo que se ve de la lista', (tester) async {
      final occupancy = CellOccupancy();
      addTearDown(occupancy.dispose);
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: CellOccupancyScope(
          occupancy: occupancy,
          child: Column(
            children: [
              const SizedBox(height: 100), // una cabecera fuera de la lista
              Expanded(
                child: ListView(
                  key: const Key('list'),
                  children: [for (var i = 0; i < 12; i++) CellOccupant(child: SizedBox(key: Key('c$i'), height: cell))],
                ),
              ),
            ],
          ),
        ),
      ));
      await tester.pump();
      expect(occupancy.entries.map((e) => e.rect), contains(rectOf(tester, 'c0')));
      await tester.drag(find.byKey(const Key('list')), const Offset(0, -46));
      await tester.pump();
      await tester.pump();
      // c0 ha subido medio cuadro: solo cuenta lo que se ve bajo la cabecera
      final c0 = rectOf(tester, 'c0');
      expect(c0.top, lessThan(100));
      expect(occupancy.entries.map((e) => e.rect), contains(Rect.fromLTRB(c0.left, 100, c0.right, c0.bottom)));
      expect(occupancy.entries.every((e) => e.rect.top >= 100 && e.rect.bottom <= 800), isTrue);
    });

    testWidgets('AppBackdrop reparte su CellOccupancy a lo de dentro', (tester) async {
      CellOccupancy? seen;
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: AppBackdrop(child: Builder(builder: (context) {
        seen = CellOccupancyScope.maybeOf(context);
        return const SizedBox();
      }))));
      expect(seen, isNotNull);
    });
  });
}
