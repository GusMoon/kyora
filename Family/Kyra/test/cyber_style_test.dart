import 'dart:ui' show PictureRecorder;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/clock_store.dart';
import 'package:kyora_chat/data/system_info.dart';
import 'package:kyora_chat/data/weather_store.dart';
import 'package:kyora_chat/data/wallpaper_store.dart';
import 'package:kyora_chat/state/clock_controller.dart';
import 'package:kyora_chat/state/player_controller.dart';
import 'package:kyora_chat/state/system_controller.dart';
import 'package:kyora_chat/state/wallpaper_controller.dart';
import 'package:kyora_chat/state/weather_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/cyber/cyber_backdrop.dart';
import 'package:kyora_chat/ui/cyber/cyber_cell.dart';
import 'package:kyora_chat/ui/cyber/cyber_flow.dart';
import 'package:kyora_chat/ui/cyber/cyber_gauge.dart';
import 'package:kyora_chat/ui/cyber/cyber_grid.dart';
import 'package:kyora_chat/ui/cyber/cyber_occupancy.dart';
import 'package:kyora_chat/ui/hud/hud_backdrop.dart';
import 'package:kyora_chat/ui/hud/hud_frame.dart';
import 'package:kyora_chat/ui/home_page.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/cyber_panel.dart';
import 'package:kyora_chat/ui/widgets/home_clock_panel.dart';
import 'package:kyora_chat/ui/widgets/home_player.dart';
import 'package:kyora_chat/ui/widgets/section_motion.dart';

import 'clock_test.dart' show FakeAlarmScheduler;
import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend;
import 'weather_test.dart' show FakeWeather;

/// El **estilo Cyber** de KyraAdmin (fondo de cuadros, Inicio sobre la retícula, Bebas Neue + IBM Plex Mono, la transición única de Merida). Solo existe con `useCyberStyle(true)` (lo enciende `main()` en KyraAdmin); apagado —KyraFamily y el resto de las pruebas— todo
/// sigue como antes.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  group('la letra', () {
    test('ronda 18 (HUD): títulos y cifras en la grotesca delgada con números del mismo ancho; etiquetas y texto en la monoespaciada', () {
      expect(display().fontFamily, appFont);
      expect(display().fontWeight, FontWeight.w300);
      expect(display().fontFeatures, contains(const FontFeature.tabularFigures()));
      expect(display(size: 40).fontSize, closeTo(40 * cyberDisplayScale, 0.001));
      expect(lcdLabel().fontFamily, monoFont);
      expect(lcdStatus().fontFamily, monoFont);
      final theme = buildTheme();
      expect(theme.textTheme.bodyMedium!.fontFamily, monoFont);
      expect(theme.textTheme.titleMedium!.fontFamily, appFont);
      expect(theme.textTheme.bodyMedium!.fontSize, greaterThanOrEqualTo(15));
    });

    test('apagado (KyraFamily), la de siempre', () {
      useCyberStyle(false);
      expect(display().fontFamily, appFont);
      expect(lcdLabel().fontFamily, appFont);
      expect(buildTheme().textTheme.bodyMedium!.fontFamily, appFont);
    });
  });

  group('la retícula', () {
    test('cuatro columnas entre los márgenes, cuadros iguales y alturas redondeadas a cuadros', () {
      const grid = CyberGrid(width: 400, top: 14);
      expect(grid.cell, 92);
      expect(grid.rect(0, 0, cols: 2, rows: 2), const Rect.fromLTWH(16, 14, 184, 184));
      expect(grid.snap(10), 92);
      expect(grid.snap(92), 92);
      expect(grid.snap(93), 184);
      // ronda 19: solo cuadros ENTEROS (ninguno recortado por el borde de la pantalla ni por un margen): 4 columnas × 8 filas
      final cells = grid.cells(800).toList();
      expect(cells, hasLength(4 * 8));
      for (final c in cells) {
        expect(c.rect.width, grid.cell);
        expect(c.rect.height, grid.cell);
        expect(c.rect.left, greaterThanOrEqualTo(grid.margin));
        expect(c.rect.right, lessThanOrEqualTo(400 - grid.margin));
        expect(c.rect.top, greaterThanOrEqualTo(grid.top));
        expect(c.rect.bottom, lessThanOrEqualTo(800));
      }
      expect(grid.area(800), const Rect.fromLTWH(16, 14, 368, 736));
    });

    test('cada cuadro tiene su exposición, siempre la misma para el mismo fondo y otra para otro fondo', () {
      final a = [for (var i = 0; i < 40; i++) CyberTiles.dimOf(7, i % 4, i ~/ 4)];
      final again = [for (var i = 0; i < 40; i++) CyberTiles.dimOf(7, i % 4, i ~/ 4)];
      final other = [for (var i = 0; i < 40; i++) CyberTiles.dimOf(8, i % 4, i ~/ 4)];
      expect(a, again);
      expect(a, isNot(other));
      for (final d in a) {
        expect(d, inInclusiveRange(CyberTiles.minDim, CyberTiles.maxDim));
      }
      expect(a.toSet().length, greaterThan(20)); // varían de verdad
      // más oscuro que el oscurecido de siempre: lo de encima se lee
      expect(a.reduce((x, y) => x + y) / a.length, greaterThan(kBackdropDim));
    });
  });

  group('el fondo de puntos (ronda 19)', () {
    test('la trama cubre toda la pantalla y los puntos mayores caen justo en las intersecciones de la retícula', () {
      const grid = CyberGrid(width: 400, top: 14);
      const size = Size(400, 800);
      final dots = HudAmbientPainter.lattice(size, grid.cell / 4, Offset(grid.margin, grid.top), 4);
      final all = [...dots.minor, ...dots.major];
      expect(all.length, greaterThan(500));
      for (final p in all) {
        expect(p.dx, inInclusiveRange(0, size.width));
        expect(p.dy, inInclusiveRange(0, size.height));
      }
      // también bajo la última fila entera (la franja que sobra): puntos en toda la pantalla
      expect(all.any((p) => p.dy > grid.area(800).bottom), isTrue);
      expect(dots.major, isNotEmpty);
      for (final p in dots.major) {
        final cx = (p.dx - grid.margin) / grid.cell, cy = (p.dy - grid.top) / grid.cell;
        expect(cx, closeTo(cx.roundToDouble(), 1e-6));
        expect(cy, closeTo(cy.roundToDouble(), 1e-6));
      }
    });

    test('cada cuadro con su tono: ~20 % lleva textura (las cinco clases), siempre la misma, y nunca los de blanco y negro', () {
      final kinds = <int, int>{};
      var textured = 0;
      const total = 4 * 100;
      for (var row = 0; row < 100; row++) {
        for (var col = 0; col < 4; col++) {
          final k = CyberTiles.textureOf(7, col, row, 4);
          expect(k, CyberTiles.textureOf(7, col, row, 4));
          if (CyberTiles.featured(7, col, row, 4)) expect(k, isNull);
          if (k != null) {
            textured++;
            kinds[k] = (kinds[k] ?? 0) + 1;
          }
        }
      }
      expect(textured / total, inInclusiveRange(0.12, 0.28));
      expect(kinds.keys.toSet(), {0, 1, 2, 3, 4});
      expect(CyberTiles.textureAlpha, lessThanOrEqualTo(0.06)); // muy tenue
    });

    test('el fondo es más oscuro que antes pero se ve: el base está entre 0,6 y 0,75', () {
      expect(kCyberDim, inInclusiveRange(0.6, 0.75));
      expect(CyberTiles.minDim, lessThan(kCyberDim));
      expect(CyberTiles.maxDim, greaterThan(kCyberDim));
    });

    test('los componentes se funden con el fondo: sin velo y su contorno son cuatro puntitos', () {
      expect(CyberCell.defaultVeil, 0);
      expect(cyberBarDecoration(), const BoxDecoration());
      final recorder = PictureRecorder();
      paintCornerDots(Canvas(recorder), const Rect.fromLTWH(0, 0, 100, 100), color: Colors.white);
      expect(recorder.endRecording(), isNotNull);
    });
  });

  group('el fondo', () {
    late WallpaperController wallpaper;
    setUp(() => wallpaper = WallpaperController(MemoryWallpaperStore(), lookup: (_) async => null));
    tearDown(() => wallpaper.dispose());

    Future<void> show(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), builder: (context, child) => AppBackdrop(wallpaper: wallpaper, child: child!), home: const Scaffold()));
      await tester.pumpAndSettle();
    }

    testWidgets('con fondo de pantalla: los cuadros (y algunos en blanco y negro) en lugar de las líneas de barrido', (tester) async {
      await tester.runAsync(() => wallpaper.set('C:/fondo.jpg'));
      await show(tester);
      expect(find.byKey(const Key('cyber-tiles')), findsOneWidget);
      expect(find.byKey(const Key('backdrop-lines')), findsNothing);
      expect(find.byKey(const Key('backdrop-dim')), findsNothing);
      expect(tester.getRect(find.byKey(const Key('cyber-tiles'))), const Rect.fromLTWH(0, 0, 400, 800));
      // ronda 19: sin líneas (ni retícula ni curvas): los puntos de toda la pantalla y las texturas
      expect(find.byKey(const Key('cyber-grid')), findsNothing);
      expect(find.byKey(const Key('hud-ambient')), findsOneWidget);
      expect(find.byKey(const Key('cyber-textures')), findsOneWidget);
    });

    testWidgets('sin fondo de pantalla: los cuadros sobre el gris oscuro', (tester) async {
      await show(tester);
      expect(find.byKey(const Key('cyber-tiles')), findsOneWidget);
      expect(find.byKey(const Key('cyber-featured')), findsNothing);
    });

    testWidgets('apagado (KyraFamily): las líneas de siempre, sin cuadros', (tester) async {
      useCyberStyle(false);
      await show(tester);
      expect(find.byKey(const Key('cyber-tiles')), findsNothing);
      expect(find.byKey(const Key('backdrop-lines')), findsOneWidget);
    });
  });

  group('Inicio sobre la retícula', () {
    late SystemController system;
    late WeatherController weather;
    setUp(() {
      weather = WeatherController(FakeWeather(), MemoryWeatherStore());
      system = SystemController(
        FakeSystemInfo(const SystemStats(battery: 82, charging: true, ramTotal: 8000, ramFree: 2000, storageTotal: 128 * 1024 * 1024 * 1024, storageFree: 40 * 1024 * 1024 * 1024, wifi: true, bluetooth: false, mobileData: true)),
        every: const Duration(hours: 1),
      );
    });
    tearDown(() {
      system.dispose();
      weather.dispose();
    });

    for (final size in const [Size(360, 740), Size(400, 850), Size(412, 915)]) {
      testWidgets('a ${size.width.toInt()} px: la hora y el clima (2 × 2) y los medidores y accesos (cada uno en su cuadrito, en dos columnas junto a la hora) ocupan cuadros enteros de la retícula y el fondo los marca como ocupados', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => AppBackdrop(child: child!),
          home: HomePage(system: system, weather: weather, now: () => DateTime(2026, 11, 9, 9, 30)),
        ));
        await tester.runAsync(pumpEventQueue);
        await tester.pumpAndSettle();
        final grid = CyberGrid(width: size.width, top: CyberGrid.boardTop); // en la prueba no hay barra de estado
        final board = find.byKey(const Key('home-grid'));
        // sin caja propia: ni el panel de siempre ni el cuadro Cyber; el contenedor son los cuadros del fondo
        expect(find.descendant(of: board, matching: find.byType(CyberCell)), findsNothing);
        expect(find.descendant(of: board, matching: find.byType(CyberPanel)), findsNothing);
        final blocks = find.descendant(of: board, matching: find.byType(FlyIn));
        expect(blocks, findsNWidgets(8));
        final rects = [for (var i = 0; i < 8; i++) tester.getRect(blocks.at(i))];
        // [ HORA  ][BAT][WIFI]
        // [ HORA  ][RAM][DAT ]
        // [ CLIMA ][ALM]
        // [ CLIMA ][ BT ]
        Rect at(int col, int row, [int size = 1]) => grid.rect(col, row, cols: size, rows: size);
        final expected = [at(0, 0, 2), at(2, 0), at(3, 0), at(2, 1), at(3, 1), at(0, 2, 2), at(2, 2), at(3, 2)];
        for (var i = 0; i < 8; i++) {
          expect(rects[i].topLeft.dx, closeTo(expected[i].left, 0.01), reason: 'bloque $i');
          expect(rects[i].topLeft.dy, closeTo(expected[i].top, 0.01), reason: 'bloque $i');
          expect(rects[i].size.width, closeTo(expected[i].width, 0.01), reason: 'bloque $i');
          expect(rects[i].size.height, closeTo(expected[i].height, 0.01), reason: 'bloque $i');
        }
        // los medidores: un círculo con su valor; los accesos: el cuadro entero es el botón
        expect(find.byType(CyberGauge), findsNWidgets(3));
        expect(find.byKey(const Key('quick-bluetooth')), findsOneWidget);
        expect(tester.getRect(find.byKey(const Key('quick-bluetooth'))), rects[7]);
        expect(tester.widget<Text>(find.byKey(const Key('BT-state'))).data, 'OFF');
        // el clima es un bloque más de 2 × 2, debajo de la hora (sin ciudad pide elegirla)
        expect(find.byKey(const Key('home-weather')), findsOneWidget);
        expect(tester.getRect(find.byKey(const Key('home-weather'))), rects[5]);
        expect(tester.widget<Text>(find.byKey(const Key('BAT-value'))).data, '82+');
        expect(tester.widget<Text>(find.byKey(const Key('RAM-value'))).data, '75');
        expect(tester.widget<Text>(find.byKey(const Key('ALM-value'))).data, '40');
        expect(tester.widget<Text>(find.byKey(const Key('WI-FI-state'))).data, 'ON');
        expect(tester.getRect(find.byKey(const Key('quick-wifi'))), rects[2]);
        // el fondo los tiene apuntados como ocupados
        final occupancy = CellOccupancyScope.maybeOf(tester.element(board))!;
        expect(occupancy.entries.map((e) => e.rect).toSet(), rects.toSet());
        expect(occupancy.entries.every((e) => e.amount == 1), isTrue);
        // sin cabecera: solo el contenido (ni el número ni el código técnico)
        expect(find.descendant(of: board, matching: find.byType(CyberHeader)), findsNothing);
        expect(find.text('01'), findsNothing);
        expect(find.text('04'), findsNothing);
        expect(find.byKey(const Key('home-time')), findsOneWidget);
      });
    }
  });

  group('lo que va debajo del tablero', () {
    testWidgets('el reloj ocupa una fila de cuadros, con alarma y cronómetro a la vez, sin desbordarse en una pantalla estrecha', (tester) async {
      final store = MemoryClockStore();
      final now = DateTime(2026, 11, 5, 10, 30);
      final alarms = AlarmController(store, FakeAlarmScheduler(), now: () => now);
      final sw = StopwatchController(store, now: () => now);
      addTearDown(alarms.dispose);
      addTearDown(sw.dispose);
      await tester.runAsync(() async {
        await alarms.start();
        await sw.start();
        await alarms.add(hour: 12, minute: 15, label: 'Comer con la familia', days: 127);
        await sw.toggle();
      });
      tester.view.physicalSize = const Size(360, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Padding(padding: const EdgeInsets.all(16), child: Column(children: [HomeClockPanel(alarms: alarms, stopwatch: sw, now: () => now)]))),
      ));
      await tester.pump();
      const cell = (360 - 32) / 4;
      expect(tester.getSize(find.byKey(const Key('home-clock'))).height, closeTo(cell, 0.01));
      expect(tester.widget<Text>(find.byKey(const Key('home-clock-alarm-time'))).data, '12:15');
      await tester.pumpWidget(const SizedBox()); // para el temporizador del cronómetro
    });

    testWidgets('Inicio entero: el tablero y el reproductor se acomodan solos en los cuadros del fondo, uno tras otro', (tester) async {
      final now = DateTime(2026, 11, 5, 10, 30);
      final backend = FakeMusicBackend()..add('a', title: 'Queen - Bohemian Rhapsody');
      final player = PlayerController(backend, FakeEngine(), noteAfter: Duration.zero);
      addTearDown(player.dispose);
      await tester.runAsync(() => player.play(backend.tracks.first, backend.tracks));
      tester.view.physicalSize = const Size(400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: HomePage(system: null, player: player, now: () => now),
      ));
      await tester.runAsync(pumpEventQueue);
      await tester.pumpAndSettle();
      const cell = (400 - 32) / 4;
      final board = find.byKey(const Key('home-grid'));
      final music = tester.getRect(find.byKey(const Key('home-player')));
      final tiles = find.descendant(of: board, matching: find.byType(FlyIn));
      expect(tiles, findsNWidgets(9)); // los ocho bloques del tablero y el reproductor
      // el tablero ocupa 4 filas (la hora, de 2 × 2, y debajo el clima, de 2 × 2, junto al almacenamiento y al Bluetooth): el reproductor va pegado debajo, sin hueco
      expect(music.top, closeTo(CyberGrid.boardTop + 4 * cell, 0.01));
      expect(music.width, closeTo(4 * cell, 0.01));
      expect(music.height / cell, closeTo((music.height / cell).roundToDouble(), 0.001));
      expect(find.descendant(of: board, matching: find.byType(CyberCell)), findsNothing);
      // el fondo los tiene todos apuntados
      expect(CellOccupancyScope.maybeOf(tester.element(board))!.entries.length, 9);
      await tester.pumpWidget(const SizedBox()); // para los temporizadores
    });

    testWidgets('el reproductor mide un número entero de cuadros de alto, sin caja propia', (tester) async {
      final backend = FakeMusicBackend()..add('a', title: 'Queen - Bohemian Rhapsody');
      final player = PlayerController(backend, FakeEngine(), noteAfter: Duration.zero);
      addTearDown(player.dispose);
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SingleChildScrollView(child: GridFlow(children: [GridBlock(minCols: 4, child: HomePlayer(player: player))])))),
      ));
      await tester.runAsync(() => player.play(backend.tracks.first, backend.tracks));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      const cell = (400 - 32) / 4;
      final h = tester.getSize(find.byKey(const Key('home-player'))).height;
      expect(h / cell, closeTo((h / cell).roundToDouble(), 0.001));
      expect(find.byType(CyberCell), findsNothing); // sin caja propia
    });
  });

  group('la transición única (cristal + holograma): los bloques se apagan y se proyectan escalonados', () {
    const block = Key('block');
    const rest = Rect.fromLTWH(150, 350, 100, 100);

    Future<(Rect, double)> place(WidgetTester tester, {required double t, required bool leaving, MotionEdge edge = MotionEdge.left, int order = 0}) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: SectionMotion(
          animation: AlwaysStoppedAnimation(t),
          leaving: leaving,
          moving: true,
          child: Center(child: FlyIn(edge: edge, order: order, child: const SizedBox(key: block, width: 100, height: 100))),
        ),
      ));
      final glass = tester.widget<GlassReveal>(find.ancestor(of: find.byKey(block), matching: find.byType(GlassReveal)).first);
      return (tester.getRect(find.byKey(block)), SectionMotion.glitchOpacity(glass.shown, 0));
    }

    testWidgets('no hay desenfoque ni otro efecto: el mismo FlyIn de Merida con o sin estilo Cyber', (tester) async {
      await place(tester, t: 0.3, leaving: false);
      expect(find.ancestor(of: find.byKey(block), matching: find.byType(ImageFiltered)), findsNothing);
      expect(find.ancestor(of: find.byKey(block), matching: find.byType(GlassReveal)), findsOneWidget); // el cristal: línea y destello, sin franjas
    });

    testWidgets('a mitad de la llegada va a medias (con su glitch); al final, en su sitio y entero', (tester) async {
      final mid = SectionMotion.enterDelay.inMilliseconds + SectionMotion.enterTime.inMilliseconds ~/ 3;
      final (rect, opacity) = await place(tester, t: mid / SectionMotion.total.inMilliseconds, leaving: false, edge: MotionEdge.right);
      expect(opacity, lessThan(1));
      expect(rect, isNot(rest));
      final (end, shown) = await place(tester, t: 1, leaving: false, edge: MotionEdge.right);
      expect(end, rest);
      expect(shown, 1);
    });

    testWidgets('al irse, los bloques salen todos a la vez y se han ido al acabar la salida', (tester) async {
      final t = 40 / SectionMotion.total.inMilliseconds;
      expect(SectionMotion.exitProgress(t, 0), SectionMotion.exitProgress(t, 3));
      final end = SectionMotion.exitTime.inMilliseconds / SectionMotion.total.inMilliseconds;
      for (var order = 0; order <= SectionMotion.maxOrder; order++) {
        expect(SectionMotion.exitProgress(end, order), 1);
      }
      final (_, opacity) = await place(tester, t: end, leaving: true, order: SectionMotion.maxOrder);
      expect(opacity, 0);
    });

    test('el cristal sube sin parpadear (también con el estilo Cyber), y acaba nítido', () {
      var last = 0.0;
      for (var i = 1; i < 20; i++) {
        final o = SectionMotion.glitchOpacity(i / 20, 3);
        expect(o, greaterThanOrEqualTo(last));
        last = o;
      }
      expect(SectionMotion.glitchOpacity(1, 3), 1);
      expect(SectionMotion.glitchShift(1, 3, MotionEdge.bottom), Offset.zero);
    });
  });
}
