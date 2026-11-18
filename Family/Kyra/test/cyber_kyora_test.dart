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

/// **CyberKyora** (ronda 2): transiciones en secciones y subsecciones (entradas y salidas, sin parpadeo), Configuración en la retícula,
/// mismo tono en todas las pantallas, mantener la hora para abrir el reloj y los contenedores nuevos. Con el interruptor encendido.
void main() {
  setUp(() => useCyberStyle(true));
  tearDown(() => useCyberStyle(false));

  /// Lo visible que está algo: el producto de todas las opacidades por encima.
  double visible(WidgetTester tester, Finder finder) {
    var v = 1.0;
    for (final o in tester.widgetList<Opacity>(find.ancestor(of: finder, matching: find.byType(Opacity)))) {
      v *= o.opacity;
    }
    return v;
  }

  void screen(WidgetTester tester, [Size size = const Size(400, 800)]) {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  group('subsecciones: la que llega entra y la de debajo se va (y al volver, al revés), siempre en un solo sentido', () {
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

    /// Recorre el cambio cuadro a cuadro y comprueba que cada uno solo sube (o solo baja).
    Future<void> follow(WidgetTester tester, {required bool aboveUp, required bool belowUp}) async {
      var lastAbove = aboveUp ? 0.0 : 1.0;
      var lastBelow = belowUp ? 0.0 : 1.0;
      for (var ms = 0; ms <= SectionMotion.total.inMilliseconds + 40; ms += 15) {
        await tester.pump(const Duration(milliseconds: 15));
        // solo lo que está en pantalla (el primer cuadro de una pantalla nueva se construye fuera de ella, para medir)
        final a = find.byKey(above);
        final b = find.byKey(below);
        if (a.evaluate().isNotEmpty) {
          final v = visible(tester, a);
          aboveUp ? expect(v, greaterThanOrEqualTo(lastAbove - 1e-9), reason: 'arriba, $ms ms') : expect(v, lessThanOrEqualTo(lastAbove + 1e-9), reason: 'arriba, $ms ms');
          lastAbove = v;
        }
        if (b.evaluate().isNotEmpty) {
          final v = visible(tester, b);
          belowUp ? expect(v, greaterThanOrEqualTo(lastBelow - 1e-9), reason: 'debajo, $ms ms') : expect(v, lessThanOrEqualTo(lastBelow + 1e-9), reason: 'debajo, $ms ms');
          lastBelow = v;
        }
      }
    }

    testWidgets('al abrir: la nueva aparece y la de debajo desaparece; al cerrar, al revés; al final todo entero y en su sitio', (tester) async {
      await open(tester);
      final rest = tester.getRect(find.byKey(below));
      await tester.tap(find.byKey(const Key('push')));
      await follow(tester, aboveUp: true, belowUp: false);
      await tester.pumpAndSettle();
      expect(visible(tester, find.byKey(above)), 1);
      expect(tester.getCenter(find.byKey(above)), const Offset(200, 400));

      await tester.binding.handlePopRoute();
      await follow(tester, aboveUp: false, belowUp: true);
      await tester.pumpAndSettle();
      expect(find.byKey(above), findsNothing);
      expect(visible(tester, find.byKey(below)), 1);
      expect(tester.getRect(find.byKey(below)), rest);
    });
  });

  group('las pestañas (CyberSwitch)', () {
    testWidgets('al cambiar, la que se ve se va y después llega la nueva, sin parpadeo; al final, la nueva entera', (tester) async {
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
      var last = 1.0;
      var sawNew = false;
      for (var ms = 0; ms <= SectionMotion.exitTime.inMilliseconds + SectionMotion.total.inMilliseconds + 60; ms += 15) {
        await tester.pump(const Duration(milliseconds: 15));
        if (find.byKey(const Key('tab-1')).evaluate().isNotEmpty) {
          final v = visible(tester, find.byKey(const Key('tab-1')));
          if (!sawNew) last = v;
          sawNew = true;
          expect(v, greaterThanOrEqualTo(last - 1e-9));
          last = v;
        } else {
          final v = visible(tester, find.byKey(const Key('tab-0')));
          expect(v, lessThanOrEqualTo(last + 1e-9));
          last = v;
        }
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
                    links: [SettingsLink(id: 'passwords', title: 'Contraseñas', code: 'CFG·PASS', icon: Icons.lock_outline_rounded, builder: (_) => const Scaffold(body: Text('BÓVEDA', key: Key('pw-page'))))],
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

    testWidgets('cada ajuste es un cuadro de la retícula con su icono, sin el velo oscuro', (tester) async {
      await open(tester);
      const grid = CyberGrid(width: 400, top: CyberGrid.boardTop);
      // la cabecera ocupa la primera fila; los ajustes empiezan en la segunda
      expect(tester.getRect(find.byKey(const Key('cyber-cfg-music'))), grid.rect(0, 1));
      expect(tester.getRect(find.byKey(const Key('cyber-cfg-passwords'))), grid.rect(1, 1));
      expect(tester.getRect(find.byKey(const Key('cyber-cfg-account'))), grid.rect(2, 1));
      expect(find.byType(CyberPanel), findsNothing);
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color.a > 0.3 && w.color.r < 0.1 && w.key == null && w.child == null), findsNothing);
    });

    testWidgets('al tocar uno se abre debajo de su fila, del alto justo de su contenido; «atrás» lo cierra antes que la página', (tester) async {
      await open(tester);
      const grid = CyberGrid(width: 400, top: CyberGrid.boardTop);
      await tester.tap(find.byKey(const Key('cyber-cfg-account')));
      await tester.pumpAndSettle();
      final detail = find.byKey(const Key('mosaic-detail-account'));
      expect(detail, findsOneWidget);
      final rect = tester.getRect(detail);
      expect(rect.top, closeTo(grid.y(2), 0.01)); // justo bajo la fila del icono
      expect(rect.width, closeTo(400 - 32, 0.01));
      // el contenedor mide lo que su contenido (nada de alto mínimo ni relleno hasta abajo)
      final column = find.descendant(of: detail, matching: find.byType(Column)).first;
      expect(rect.height, closeTo(tester.getSize(column).height, 0.01));
      expect(rect.height, lessThan(800 - grid.y(2)));
      expect(tester.getSize(find.byKey(const Key('cyber-cfg-slot-0'))).height, closeTo(rect.height, 0.01));
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(detail, findsNothing);
      expect(find.byKey(const Key('settings-page')), findsOneWidget);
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
            AppSection(id: 'home', icon: Icons.home_outlined, label: 'Inicio', builder: (_) => HomePage(onOpenSettings: () {}, alarms: alarms, stopwatch: sw, now: () => DateTime(2026, 11, 9, 9, 30))),
            AppSection(id: 'clock', icon: Icons.alarm_outlined, label: 'Reloj', builder: (_) => const Center(child: Text('RELOJ', key: Key('clock-section')))),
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

    testWidgets('las cabeceras llevan el número de su sección', (tester) async {
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: SectionIndex(number: 3, child: FlatHeader(title: 'FINANZAS')))));
      expect(find.text('/03'), findsOneWidget);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: const Scaffold(body: FlatHeader(title: 'FICHA'))));
      expect(find.text('//'), findsOneWidget);
    });
  });
}
