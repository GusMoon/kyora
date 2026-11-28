import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/clock_store.dart';
import 'package:kyora_chat/models/profile.dart';
import 'package:kyora_chat/state/clock_controller.dart';
import 'package:kyora_chat/state/music_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/cyber/cyber_cell.dart';
import 'package:kyora_chat/ui/cyber/cyber_grid.dart';
import 'package:kyora_chat/ui/home_page.dart';
import 'package:kyora_chat/ui/section_host.dart';
import 'package:kyora_chat/ui/settings_page.dart';
import 'package:kyora_chat/ui/widgets/app_backdrop.dart';
import 'package:kyora_chat/ui/widgets/app_section.dart';
import 'package:kyora_chat/ui/widgets/cyber_panel.dart';
import 'package:kyora_chat/ui/widgets/flat_form.dart';
import 'package:kyora_chat/ui/widgets/section_motion.dart';

import 'clock_test.dart' show FakeAlarmScheduler;
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;

/// **CyberKyora** (ronda 2): la transición única de Merida en subsecciones y pestañas, Configuración en la retícula, mismo tono en todas
/// las pantallas y los contenedores nuevos. Con el interruptor encendido.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  /// Lo visible que está algo: el producto de todas las opacidades por encima.
  double visible(WidgetTester tester, Finder finder) {
    var v = 1.0;
    for (final o in tester.widgetList<Opacity>(find.ancestor(of: finder, matching: find.byType(Opacity)))) {
      v *= o.opacity;
    }
    // ronda 19: el cristal (`GlassReveal`) proyecta lo de dentro según su avance
    for (final g in tester.widgetList<GlassReveal>(find.ancestor(of: finder, matching: find.byType(GlassReveal)))) {
      v *= SectionMotion.glitchOpacity(g.shown, 0);
    }
    return v;
  }

  void screen(WidgetTester tester, [Size size = const Size(400, 800)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('subsecciones: la que llega se materializa y la de debajo se rompe (y al volver, al revés), con el holograma de Merida', () {
    const below = Key('below');
    const above = Key('above');

    Future<void> open(WidgetTester tester) async {
      screen(tester);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Column(
              children: [
                FlyIn(edge: MotionEdge.left, child: const SizedBox(key: below, width: 100, height: 100)),
                TextButton(
                  key: const Key('push'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => Scaffold(body: Center(child: FlyIn(edge: MotionEdge.right, order: 1, child: const SizedBox(key: above, width: 100, height: 100)))),
                  )),
                  child: const Text('abrir'),
                ),
              ],
            ),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    testWidgets('al abrir: la nueva no está entera a mitad y la de debajo tampoco; al cerrar, al revés; al final todo entero y en su sitio', (tester) async {
      await open(tester);
      final rest = tester.getRect(find.byKey(below));
      await tester.tap(find.byKey(const Key('push')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      // a los 60 ms la de debajo ya se está apagando (sale en 110 ms) y la nueva todavía espera sus 50 ms + escalonado
      expect(visible(tester, find.byKey(below)), lessThan(1));
      await tester.pumpAndSettle();
      expect(visible(tester, find.byKey(above)), 1);
      expect(tester.getCenter(find.byKey(above)), const Offset(200, 400));

      await tester.binding.handlePopRoute();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(visible(tester, find.byKey(above)), lessThan(1));
      await tester.pumpAndSettle();
      expect(find.byKey(above), findsNothing);
      expect(visible(tester, find.byKey(below)), 1);
      expect(tester.getRect(find.byKey(below)), rest);
    });
  });

  group('las pestañas (CyberSwitch)', () {
    testWidgets('al cambiar, la que se ve se va y después llega la nueva; al final, la nueva entera', (tester) async {
      screen(tester);
      var index = 0;
      late StateSetter set;
      await tester.pumpWidget(MaterialApp(
        home: StatefulBuilder(
          builder: (context, setState) {
            set = setState;
            return CyberSwitch(
              index: index,
              builder: (context, shown) => Center(child: FlyIn(edge: MotionEdge.bottom, child: SizedBox(key: Key('tab-$shown'), width: 80, height: 80))),
            );
          },
        ),
      ));
      expect(find.byKey(const Key('tab-0')), findsOneWidget);
      set(() => index = 1);
      var sawNew = false;
      for (var ms = 0; ms <= SectionMotion.exitTime.inMilliseconds + SectionMotion.total.inMilliseconds + 60; ms += 15) {
        await tester.pump(const Duration(milliseconds: 15));
        if (find.byKey(const Key('tab-1')).evaluate().isNotEmpty) sawNew = true;
        // nunca las dos a la vez: primero se va la de antes y después llega la nueva
        expect(find.byKey(const Key('tab-0')).evaluate().isNotEmpty && sawNew, isFalse);
      }
      expect(sawNew, isTrue);
      expect(find.byKey(const Key('tab-0')), findsNothing);
      expect(visible(tester, find.byKey(const Key('tab-1'))), 1);
    });
  });

  group('Configuración en la retícula', () {
    late MusicController music;
    tearDown(() => music.dispose());

    Future<void> open(WidgetTester tester) async {
      screen(tester);
      music = MusicController(FakeMusicBackend(), MemoryMusicStore(since: DateTime.utc(2026, 10, 1)), FakeSaver());
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open'),
                onPressed: () => showSettings(
                  context,
                  SettingsPage(
                    music: music,
                    role: Role.admin,
                    onSignOut: () async {},
                    links: [SettingsLink(id: 'passwords', title: 'Contraseñas', icon: Icons.lock_outline_rounded, builder: (_) => const Scaffold(body: Text('BÓVEDA', key: Key('pw-page'))))],
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
    }

    testWidgets('los ajustes son un mosaico como el de funciones: cuadros grandes que llenan la pantalla, sobre la retícula y sin caja propia', (tester) async {
      await open(tester);
      const grid = CyberGrid(width: 400, top: CyberGrid.boardTop);
      final tiles = [for (final id in const ['music', 'passwords', 'account']) tester.getRect(find.byKey(Key('cyber-cfg-$id')))];
      // cada cuadro empieza y acaba en líneas de la retícula (la cabecera ocupa la primera fila) y no es un cuadrito de 1 × 1
      for (final r in tiles) {
        expect((r.left - 16) / grid.cell, closeTo(((r.left - 16) / grid.cell).roundToDouble(), 0.001));
        expect((r.top - grid.y(1)) / grid.cell, closeTo(((r.top - grid.y(1)) / grid.cell).roundToDouble(), 0.001));
        expect(r.width / grid.cell, closeTo((r.width / grid.cell).roundToDouble(), 0.001));
        expect(r.height / grid.cell, closeTo((r.height / grid.cell).roundToDouble(), 0.001));
        expect(r.width * r.height, greaterThan(grid.cell * grid.cell * 1.5));
      }
      // entre todos llenan las cuatro columnas y todas las filas que caben, sin huecos ni solapes
      final area = tiles.fold<double>(0, (sum, r) => sum + r.width * r.height);
      final rows = ((800 - grid.y(1)) / grid.cell).floor();
      expect(area, closeTo(4 * rows * grid.cell * grid.cell, 0.5));
      expect(tiles.map((r) => r.right).reduce((a, b) => a > b ? a : b), closeTo(16 + 4 * grid.cell, 0.01));
      // el mismo cuadro que Funciones (`MosaicTile`): sin velo ni borde propios (los pinta el fondo), sin paneles y con su nombre
      expect(find.byKey(const Key('mosaic-tile-music')), findsOneWidget);
      expect(find.byType(CyberPanel), findsNothing);
      expect(find.byWidgetPredicate((w) => w is CustomPaint && w.painter is CyberCellPainter), findsNothing);
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color.a > 0.3 && w.color.r < 0.1 && w.key == null && w.child == null), findsNothing);
      expect(find.text('MÚSICA'), findsOneWidget);
      expect(find.text('CONTRASEÑAS'), findsOneWidget);
    });

    testWidgets('al tocar uno el ajuste ocupa la pantalla en lugar del mosaico, del alto de su contenido; «atrás» lo cierra antes que la página', (tester) async {
      await open(tester);
      const grid = CyberGrid(width: 400, top: CyberGrid.boardTop);
      await tester.tap(find.byKey(const Key('cyber-cfg-account')));
      await tester.pumpAndSettle();
      final detail = find.byKey(const Key('mosaic-detail-account'));
      expect(detail, findsOneWidget);
      expect(find.byKey(const Key('cyber-settings')), findsNothing); // el mosaico se fue
      expect(find.byKey(const Key('cyber-cfg-music')), findsNothing);
      final rect = tester.getRect(detail);
      expect(rect.top, closeTo(grid.y(1), 0.01)); // justo bajo la cabecera
      expect(rect.width, closeTo(400 - 32, 0.01));
      // del alto de su contenido, redondeado a cuadros enteros
      expect(rect.height / grid.cell, closeTo((rect.height / grid.cell).roundToDouble(), 0.001));
      expect(find.byKey(const Key('mosaic-close')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(detail, findsNothing);
      expect(find.byKey(const Key('cyber-cfg-music')), findsOneWidget); // vuelve el mosaico
      expect(find.byKey(const Key('settings-page')), findsOneWidget);
      // la X también lo cierra
      await tester.tap(find.byKey(const Key('cyber-cfg-account')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('mosaic-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('mosaic-detail-account')), findsNothing);
      expect(find.byKey(const Key('cyber-cfg-music')), findsOneWidget);
    });

    testWidgets('los que son una pantalla entera la abren encima, y «atrás» vuelve a Configuración', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('cyber-cfg-passwords')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pw-page')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pw-page')), findsNothing);
      expect(find.byKey(const Key('settings-page')), findsOneWidget);
    });
  });

  group('mantener pulsada la hora abre el reloj', () {
    testWidgets('basta un instante (≈120 ms); un toque no lo abre', (tester) async {
      screen(tester, const Size(400, 850));
      final store = MemoryClockStore();
      final alarms = AlarmController(store, FakeAlarmScheduler());
      final sw = StopwatchController(store);
      addTearDown(alarms.dispose);
      addTearDown(sw.dispose);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        builder: (context, child) => AppBackdrop(child: child!),
        home: SectionHost(
          sections: [
            AppSection(id: 'home', icon: Icons.home_outlined, label: 'Inicio', builder: (_) => HomePage(alarms: alarms, stopwatch: sw, now: () => DateTime(2026, 11, 9, 9, 30))),
            // el Reloj no está en el menú de funciones: solo se llega a él con la hora
            AppSection(id: 'clock', icon: Icons.alarm_outlined, label: 'Reloj', inMenu: false, builder: (_) => const Center(child: Text('RELOJ', key: Key('clock-section')))),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      final tile = find.byKey(const Key('home-time-tile'));
      await tester.tap(tile);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clock-section')), findsNothing);
      final gesture = await tester.startGesture(tester.getCenter(tile));
      await tester.pump(const Duration(milliseconds: 130));
      await gesture.up();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('clock-section')), findsOneWidget);
    });
  });

  group('el mismo tono y los contenedores nuevos', () {
    testWidgets('las pantallas planas ya no se oscurecen', (tester) async {
      await tester.pumpWidget(const MaterialApp(home: FlatBackdrop(child: SizedBox())));
      expect(tester.widget<ColoredBox>(find.byKey(const Key('flat-backdrop'))).color.a, 0);
    });

    testWidgets('los paneles de siempre se dibujan como el contenedor nuevo (sin marcas en «L»)', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Center(child: CyberPanel(active: 1, child: SizedBox(width: 120, height: 80)))));
      expect(find.descendant(of: find.byType(CyberPanel), matching: find.byType(CyberCell)), findsOneWidget);
    });

    testWidgets('las cabeceras llevan solo el título, sin número de sección', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: FlatHeader(title: 'FINANZAS'))));
      expect(find.text('FINANZAS'), findsOneWidget);
      expect(find.text('03'), findsNothing);
      expect(find.text('-'), findsNothing);
    });
  });
}
