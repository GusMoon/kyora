import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/clock_store.dart';
import 'package:kyora_chat/data/system_info.dart';
import 'package:kyora_chat/data/wallpaper_store.dart';
import 'package:kyora_chat/data/weather_store.dart';
import 'package:kyora_chat/state/clock_controller.dart';
import 'package:kyora_chat/state/player_controller.dart';
import 'package:kyora_chat/state/system_controller.dart';
import 'package:kyora_chat/state/wallpaper_controller.dart';
import 'package:kyora_chat/state/weather_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/cyber/cyber_backdrop.dart';
import 'package:kyora_chat/ui/cyber/cyber_cell.dart';
import 'package:kyora_chat/ui/cyber/cyber_grid.dart';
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

/// El **estilo Cyber** de KyraAdmin (fondo de cuadros, Inicio sobre la retícula, Bebas Neue + IBM Plex Mono, transiciones que corren sin
/// parpadeo). Solo existe con `useCyberStyle(true)` (lo enciende `main()` en KyraAdmin); apagado —KyraFamily y el resto de las pruebas— todo
/// sigue como antes.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  group('la letra', () {
    test('títulos y cifras en la condensada de KyraFamily; etiquetas y texto en la monoespaciada', () {
      expect(display().fontFamily, displayFont);
      expect(display(size: 40).fontSize, closeTo(40 * cyberDisplayScale, 0.001));
      expect(lcdLabel().fontFamily, monoFont);
      expect(lcdStatus().fontFamily, monoFont);
      final theme = buildTheme();
      expect(theme.textTheme.bodyMedium!.fontFamily, monoFont);
      expect(theme.textTheme.titleMedium!.fontFamily, displayFont);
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
      // los cuadros cubren toda la pantalla, también los márgenes y lo de arriba del origen
      final cells = grid.cells(800).toList();
      final area = cells.fold<double>(0, (sum, c) => sum + c.rect.width * c.rect.height);
      expect(area, closeTo(400 * 800, 1));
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
      system = SystemController(
        FakeSystemInfo(const SystemStats(battery: 82, charging: true, ramTotal: 8000, ramFree: 2000, storageTotal: 128 * 1024 * 1024 * 1024, storageFree: 40 * 1024 * 1024 * 1024, wifi: true, bluetooth: false, mobileData: true)),
        every: const Duration(hours: 1),
      );
      weather = WeatherController(FakeWeather(), MemoryWeatherStore());
    });
    tearDown(() {
      system.dispose();
      weather.dispose();
    });

    for (final size in const [Size(360, 740), Size(400, 850), Size(412, 915)]) {
      testWidgets('a ${size.width.toInt()} px: los cuatro paneles son 2 × 2 cuadros de la retícula del fondo, sin marcas en «L»', (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(MaterialApp(
          theme: buildTheme(),
          builder: (context, child) => AppBackdrop(child: child!),
          home: HomePage(onOpenSettings: () {}, weather: weather, system: system, now: () => DateTime(2026, 11, 9, 9, 30)),
        ));
        await tester.runAsync(pumpEventQueue);
        await tester.pumpAndSettle();
        final grid = CyberGrid(width: size.width, top: CyberGrid.boardTop); // en la prueba no hay barra de estado
        final cells = find.descendant(of: find.byKey(const Key('home-grid')), matching: find.byType(CyberCell));
        expect(cells, findsNWidgets(4));
        expect(find.byType(CyberPanel), findsNothing);
        final rects = [for (var i = 0; i < 4; i++) tester.getRect(cells.at(i))];
        expect(rects, [
          grid.rect(0, 0, cols: 2, rows: 2),
          grid.rect(2, 0, cols: 2, rows: 2),
          grid.rect(0, 2, cols: 2, rows: 2),
          grid.rect(2, 2, cols: 2, rows: 2),
        ]);
        // la cabecera numerada
        expect(find.text('/01'), findsOneWidget);
        expect(find.text('/04'), findsOneWidget);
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
      expect(find.byType(CyberCell), findsNWidgets(2));
      expect(tester.widget<Text>(find.byKey(const Key('home-clock-alarm-time'))).data, '12:15');
      await tester.pumpWidget(const SizedBox()); // para el temporizador del cronómetro
    });

    testWidgets('el reproductor mide un número entero de cuadros de alto', (tester) async {
      final backend = FakeMusicBackend()..add('a', title: 'Queen - Bohemian Rhapsody');
      final player = PlayerController(backend, FakeEngine(), noteAfter: Duration.zero);
      addTearDown(player.dispose);
      tester.view.physicalSize = const Size(400, 850);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(body: Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: SingleChildScrollView(child: HomePlayer(player: player)))),
      ));
      await tester.runAsync(() => player.play(backend.tracks.first, backend.tracks));
      await tester.runAsync(pumpEventQueue);
      await tester.pump();
      const cell = (400 - 32) / 4;
      final h = tester.getSize(find.byKey(const Key('home-player'))).height;
      expect(h / cell, closeTo((h / cell).roundToDouble(), 0.001));
      expect(find.byType(CyberCell), findsOneWidget);
    });
  });

  group('las transiciones: corren y se desenfocan, con un holograma sutil, sin parpadeo', () {
    const block = Key('block');
    const rest = Rect.fromLTWH(150, 350, 100, 100);

    Future<(Rect, double, bool)> place(WidgetTester tester, {required double t, required bool leaving, MotionEdge edge = MotionEdge.left, int order = 0}) async {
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
      final opacity = tester.widget<Opacity>(find.ancestor(of: find.byKey(block), matching: find.byType(Opacity)).first).opacity;
      final blurred = tester.widget<ImageFiltered>(find.ancestor(of: find.byKey(block), matching: find.byType(ImageFiltered)).first).enabled;
      return (tester.getRect(find.byKey(block)), opacity, blurred);
    }

    for (final leaving in [false, true]) {
      testWidgets('${leaving ? 'al irse' : 'al llegar'} la opacidad cambia siempre en el mismo sentido (nunca parpadea)', (tester) async {
        var last = leaving ? 1.0 : 0.0;
        for (var i = 0; i <= 40; i++) {
          final (_, opacity, _) = await place(tester, t: i / 40, leaving: leaving, order: 2);
          if (leaving) {
            expect(opacity, lessThanOrEqualTo(last + 1e-9), reason: 't=${i / 40}');
          } else {
            expect(opacity, greaterThanOrEqualTo(last - 1e-9), reason: 't=${i / 40}');
          }
          last = opacity;
        }
      });
    }

    testWidgets('a mitad de la llegada corre desde su borde y va borroso; al final, en su sitio, entero y nítido', (tester) async {
      final mid = SectionMotion.enterDelay.inMilliseconds + SectionMotion.enterTime.inMilliseconds ~/ 3;
      final (rect, opacity, blurred) = await place(tester, t: mid / SectionMotion.total.inMilliseconds, leaving: false, edge: MotionEdge.right);
      expect(rect.left, greaterThan(rest.left)); // viene de la derecha
      expect(opacity, inExclusiveRange(0, 1));
      expect(blurred, isTrue);
      final (end, shown, sharp) = await place(tester, t: 1, leaving: false, edge: MotionEdge.right);
      expect(end, rest);
      expect(shown, 1);
      expect(sharp, isFalse);
    });

    testWidgets('al irse, los bloques salen uno por uno y todos se han ido al acabar la salida', (tester) async {
      final t = 40 / SectionMotion.total.inMilliseconds;
      expect(SectionMotion.cyberExitProgress(t, 0), greaterThan(SectionMotion.cyberExitProgress(t, 3)));
      final end = SectionMotion.exitTime.inMilliseconds / SectionMotion.total.inMilliseconds;
      for (var order = 0; order <= SectionMotion.maxOrder; order++) {
        expect(SectionMotion.cyberExitProgress(end, order), 1);
      }
      final (_, opacity, _) = await place(tester, t: end, leaving: true, order: SectionMotion.maxOrder);
      expect(opacity, 0);
    });

    test('el holograma de las demás piezas (teclado, opciones, vistas) tampoco parpadea ni salta', () {
      for (var i = 1; i < 20; i++) {
        final shown = i / 20;
        expect(SectionMotion.glitchOpacity(shown, 3), shown);
        expect(SectionMotion.glitchShift(shown, 3, MotionEdge.bottom), FlyIn.driftFor(MotionEdge.bottom) * (1 - shown));
      }
    });
  });
}
