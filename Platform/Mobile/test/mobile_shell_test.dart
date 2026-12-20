import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/app_divisions_store.dart';
import 'package:kyora_mobile/KYORA/data/dock_store.dart';
import 'package:kyora_mobile/KYORA/data/gesture_settings.dart';
import 'package:kyora_mobile/KYORA/data/installed_apps.dart';
import 'package:kyora_mobile/KYORA/data/system_info.dart';
import 'package:kyora_mobile/KYORA/models/track.dart';
import 'package:kyora_mobile/KYORA/state/app_divisions_controller.dart';
import 'package:kyora_mobile/KYORA/state/dock_controller.dart';
import 'package:kyora_mobile/KYORA/state/player_controller.dart';
import 'package:kyora_mobile/KYORA/state/system_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo.dart';
import 'package:kyora_mobile/KYORA/ui/holo/app_icon_view.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_icons.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_panel.dart';
import 'package:kyora_mobile/KYORA/ui/mobile_shell.dart';

import 'fake_apps.dart';
import 'fake_engine.dart';
import 'music_test.dart' show FakeMusicBackend;
import 'sections.dart';

/// Una sección de prueba: su nombre y un botón que abre una página encima (dentro de la sección).
class _Page extends StatelessWidget {
  const _Page(this.id);

  final String id;

  @override
  Widget build(BuildContext context) => Center(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('Pantalla $id'),
        TextButton(
          key: Key('push-$id'),
          onPressed: () => unawaited(Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const Scaffold(body: Center(child: Text('Encima')))))),
          child: const Text('abrir'),
        ),
      ],
    ),
  );
}

void main() {
  late FakeInstalledApps apps;
  late DockController dock;
  late AppDivisionsController divisions;
  late FakeSystemInfo info;
  late SystemController system;

  setUp(() {
    apps = FakeInstalledApps([for (var i = 1; i <= 9; i++) app('com.app$i', 'App $i'), app('com.zeta', 'Zeta')]);
    dock = DockController(MemoryDockStore(), apps);
    divisions = AppDivisionsController(MemoryAppDivisionsStore());
    info = FakeSystemInfo(const SystemStats(battery: 64, charging: true, wifi: true, bluetooth: false, mobileData: true, ramTotal: 8000, ramFree: 2000));
    system = SystemController(info, every: const Duration(hours: 1));
  });

  tearDown(() {
    dock.dispose();
    divisions.dispose();
    system.dispose();
  });

  const ids = ['calendar', 'music', 'server', 'chat', 'config'];

  Future<void> open(WidgetTester tester, {PlayerController? player, Stream<String>? requests, bool Function()? canExit, GestureSettings? gestures, String? immersive}) async {
    useLandscape(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: GestureScope(
        settings: gestures ?? GestureSettings.memory(),
        child: MobileShell(
          dock: dock,
          divisions: divisions,
          system: system,
          gestures: gestures,
          player: player,
          requests: requests,
          canExit: canExit,
          now: () => DateTime(2026, 12, 4, 9, 41),
          sections: [for (final id in ids) ShellSection(id: id, label: id, glyph: HoloGlyph.apps, builder: (_) => _Page(id), immersive: id == immersive)],
        ),
      ),
    ));
    await tester.pumpAndSettle();
  }

  group('el inicio', () {
    testWidgets('«KYORA ECOSYSTEM» arriba a la izquierda, la hora, y las cinco fichas', (tester) async {
      await open(tester);
      expect(find.text('KYORA ECOSYSTEM'), findsOneWidget);
      expect(tester.getTopLeft(find.byKey(const Key('brand'))).dx, lessThan(60));
      expect(tester.getTopLeft(find.byKey(const Key('brand'))).dy, lessThan(30));
      expect(find.text('09:41'), findsOneWidget);
      expect(homeCards(tester), ids.toSet());
    });

    testWidgets('tocar una ficha abre su sección; tocar la marca vuelve al inicio', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('card-music')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla music'), findsOneWidget);
      expect(find.byKey(const Key('top-section')), findsOneWidget);
      expect(homeCards(tester), isEmpty);
      await tester.tap(find.byKey(const Key('brand')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
    });
  });

  group('una sección inmersiva', () {
    testWidgets('esconde la barra de arriba mientras está abierta, deja la de abajo y la barra vuelve al salir', (tester) async {
      await open(tester, immersive: 'chat');
      await tester.tap(find.byKey(const Key('card-music')));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(find.byKey(const Key('brand'))).dy, greaterThanOrEqualTo(0));
      await tester.tap(find.byKey(const Key('brand')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('card-chat')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla chat'), findsOneWidget);
      expect(tester.getBottomLeft(find.byKey(const Key('brand'))).dy, lessThanOrEqualTo(0), reason: 'la barra de arriba salió de la pantalla');
      expect(find.byKey(const Key('corner-back')), findsOneWidget, reason: 'la barra de abajo se queda');
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      expect(tester.getTopLeft(find.byKey(const Key('brand'))).dy, greaterThanOrEqualTo(0));
    });
  });

  group('la barra de las 6 apps', () {
    testWidgets('está centrada abajo, con 6 lugares, en el inicio, en cada sección y con lo de encima abierto', (tester) async {
      await open(tester);
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      void expectDock() {
        expect(find.byKey(const Key('app-dock')), findsOneWidget);
        final rect = tester.getRect(find.byKey(const Key('app-dock')));
        expect(rect.center.dx, moreOrLessEquals(screen.center.dx, epsilon: 1));
        expect(rect.bottom, moreOrLessEquals(screen.bottom, epsilon: 1));
        for (var i = 0; i < dockSlots; i++) {
          expect(find.byKey(Key('dock-$i')), findsOneWidget);
        }
        expect(find.byKey(const Key('dock-6')), findsNothing);
      }

      expectDock();
      for (final id in ids) {
        await goToSection(tester, id);
        expectDock();
      }
      await swipeUp(tester);
      expect(find.byKey(const Key('app-grid')), findsOneWidget);
      expectDock();
    });

    testWidgets('cada app lleva un icono del paquete, de pie sobre la base y con su reflejo', (tester) async {
      await open(tester);
      final filled = dock.slots.whereType<Object>().length;
      expect(filled, greaterThan(0));
      // el icono y, debajo, su reflejo: dos dibujos por app
      expect(find.descendant(of: find.byKey(const Key('app-dock')), matching: find.byType(PackTile)), findsNWidgets(filled * 2));
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      final icon = tester.getRect(find.descendant(of: find.byKey(const Key('dock-0')), matching: find.byType(PackTile)).first);
      expect(icon.bottom, greaterThan(screen.bottom - AppDock.below - 8), reason: 'pegado al borde de abajo');
    });

    testWidgets('tocar una app la abre', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('dock-0')));
      await tester.pumpAndSettle();
      expect(apps.launched, [dock.slots[0]!.package]);
    });
  });

  group('los gestos', () {
    testWidgets('deslizar hacia arriba abre la cuadrícula de apps, en el inicio y dentro de una sección; deslizar hacia abajo la cierra', (tester) async {
      await open(tester);
      await swipeUp(tester);
      expect(find.byKey(const Key('app-grid')), findsOneWidget);
      expect(find.byKey(const Key('app-com.zeta')), findsOneWidget);
      await tester.dragFrom(tester.getCenter(find.descendant(of: find.byKey(const Key('app-grid')), matching: find.text('APPS'))), const Offset(0, 260));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-grid')), findsNothing);
      await goToSection(tester, 'server');
      await swipeUp(tester, from: tester.getCenter(find.text('Pantalla server')) + const Offset(0, 120));
      expect(find.byKey(const Key('app-grid')), findsOneWidget);
    });

    testWidgets('deslizar hacia arriba sobre la barra de abajo abre las apps desde cualquier sección; hacia abajo las cierra', (tester) async {
      await open(tester);
      await goToSection(tester, 'server');
      final dockCenter = tester.getCenter(find.byKey(const Key('app-dock')));
      await tester.dragFrom(dockCenter, const Offset(0, -70));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-grid')), findsOneWidget);
      // la barra de arriba lo dice y la sección de debajo ya no se ve: la lista es una pantalla propia
      expect(tester.widget<Text>(find.byKey(const Key('top-section'))).data, 'APPS');
      await tester.dragFrom(dockCenter, const Offset(0, 70));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-grid')), findsNothing);
    });

    testWidgets('con el gesto apagado, deslizar sobre la barra de abajo no abre nada', (tester) async {
      await open(tester, gestures: GestureSettings.memory()..set(Gesture.dockSwipeUp, false));
      await tester.dragFrom(tester.getCenter(find.byKey(const Key('app-dock'))), const Offset(0, -90));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-grid')), findsNothing);
    });

    testWidgets('deslizar a la izquierda ya no abre nada (el panel de estado se quitó)', (tester) async {
      await open(tester);
      await swipeLeft(tester);
      expect(find.byKey(const Key('status-panel')), findsNothing);
      expect(homeCards(tester), ids.toSet());
    });

    testWidgets('un deslizamiento corto no abre nada', (tester) async {
      await open(tester);
      await tester.dragFrom(tester.getCenter(find.byKey(const Key('app-dock'))), const Offset(0, -30));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('app-grid')), findsNothing);
    });
  });

  group('«atrás»', () {
    testWidgets('cierra lo de encima, luego lo abierto en la sección, luego vuelve al inicio', (tester) async {
      await open(tester, canExit: () => false);
      await goToSection(tester, 'chat');
      await tester.tap(find.byKey(const Key('push-chat')));
      await tester.pumpAndSettle();
      expect(find.text('Encima'), findsOneWidget);
      await tester.tap(find.byKey(const Key('notice-bell')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notice-panel')), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('notice-panel')), findsNothing);
      expect(find.text('Encima'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Encima'), findsNothing);
      expect(find.text('Pantalla chat'), findsOneWidget);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      await tester.binding.handlePopRoute(); // en el inicio y siendo launcher: no se cierra
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
    });
  });

  group('los botones invisibles de las esquinas', () {
    testWidgets('el de la izquierda retrocede (lo de dentro de la sección y luego al inicio); el de la derecha regresa a la sección', (tester) async {
      await open(tester, canExit: () => true);
      await goToSection(tester, 'chat');
      await tester.tap(find.byKey(const Key('push-chat')));
      await tester.pumpAndSettle();
      expect(find.text('Encima'), findsOneWidget);
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      expect(find.text('Encima'), findsNothing);
      expect(find.text('Pantalla chat'), findsOneWidget);
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      await tester.tap(find.byKey(const Key('corner-forward')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla chat'), findsOneWidget);
    });

    testWidgets('en el inicio, retroceder no cierra la app y regresar sin nada a lo que volver no hace nada', (tester) async {
      await open(tester, canExit: () => true);
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      await tester.tap(find.byKey(const Key('corner-forward')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
    });

    testWidgets('abrir otra sección por tu cuenta olvida a dónde regresar', (tester) async {
      await open(tester);
      await goToSection(tester, 'music');
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      await goToSection(tester, 'server');
      await tester.tap(find.byKey(const Key('corner-back')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      await tester.tap(find.byKey(const Key('corner-forward')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla server'), findsOneWidget); // lo último de lo que se retrocedió
      await tester.tap(find.byKey(const Key('corner-forward')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla server'), findsOneWidget); // no queda nada más: se queda donde está
    });

    testWidgets('están abajo en cada esquina y no se ven', (tester) async {
      await open(tester);
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      final back = tester.getRect(find.byKey(const Key('corner-back')));
      final forward = tester.getRect(find.byKey(const Key('corner-forward')));
      expect(back.left, screen.left);
      expect(back.bottom, screen.bottom);
      expect(forward.right, screen.right);
      expect(forward.bottom, screen.bottom);
      expect(find.byKey(const Key('corner-back')), findsOneWidget);
    });

    testWidgets('cada esquina es amplia: tocar lejos del borde y bien arriba también cuenta', (tester) async {
      await open(tester, canExit: () => true);
      await goToSection(tester, 'chat');
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      await tester.tapAt(Offset(screen.left + 80, screen.bottom - 80));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      await tester.tapAt(Offset(screen.right - 80, screen.bottom - 80));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla chat'), findsOneWidget);
    });
  });

  testWidgets('una petición de fuera (tocar una notificación) abre su sección', (tester) async {
    final requests = StreamController<String>();
    addTearDown(requests.close);
    await open(tester, requests: requests.stream);
    requests.add('chat');
    await tester.pumpAndSettle();
    expect(find.text('Pantalla chat'), findsOneWidget);
  });

  group('lo que suena, en la barra de arriba', () {
    testWidgets('sale junto a los iconos si hay una canción; en Music no; tocar el título abre Music, el botón pausa y detener la quita', (tester) async {
      final engine = FakeEngine();
      final player = PlayerController(FakeMusicBackend(), engine, noteAfter: Duration.zero);
      addTearDown(player.dispose);
      await open(tester, player: player);
      expect(find.byKey(const Key('top-player')), findsNothing);
      final track = Track(id: 'local:1', title: 'Artista - Canción', fileName: 'a.mp3', storagePath: '', sizeBytes: 1, createdAt: DateTime.utc(2026), localUri: 'content://a');
      await tester.runAsync(() => player.play(track, [track]));
      await tester.pumpAndSettle();
      final bar = find.byKey(const Key('top-player'));
      expect(bar, findsOneWidget);
      expect(tester.getRect(bar).bottom, lessThanOrEqualTo(Holo.topBarHeight));
      expect(find.text('Canción'), findsOneWidget);
      expect(player.playing, isTrue);
      await tester.tap(find.byKey(const Key('top-player-toggle')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(player.playing, isFalse);
      expect(bar, findsOneWidget, reason: 'en pausa sigue a mano');
      await tester.tap(find.byKey(const Key('top-player-open')));
      await tester.pumpAndSettle();
      expect(find.text('Pantalla music'), findsOneWidget);
      expect(find.byKey(const Key('top-player')), findsNothing);
      await goToSection(tester, 'calendar');
      expect(find.byKey(const Key('top-player')), findsOneWidget);
      await tester.tap(find.byKey(const Key('top-player-stop')));
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
      await tester.pumpAndSettle();
      expect(player.current, isNull);
      expect(find.byKey(const Key('top-player')), findsNothing, reason: 'detener quita la ficha');
    });
  });

  group('el inicio nuevo', () {
    /// Un punto del fondo del inicio, fuera de las fichas (a la izquierda de la primera).
    Offset background(WidgetTester tester) {
      final card = tester.getRect(find.byKey(const Key('card-calendar')));
      return Offset(card.left / 2, card.center.dy);
    }

    testWidgets('solo las fichas: todas del mismo tamaño, centradas y sin salirse; sin el árbol ni el estado del teléfono', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('home-tree')), findsNothing);
      expect(find.byKey(const Key('home-status')), findsNothing);
      expect(find.byKey(const Key('status-battery')), findsNothing);
      final rects = [for (final id in ids) tester.getRect(find.byKey(Key('card-$id')))];
      for (final r in rects) {
        expect(r.width, moreOrLessEquals(rects.first.width));
        expect(r.height, moreOrLessEquals(rects.first.height));
      }
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      final left = rects.map((r) => r.left).reduce((a, b) => a < b ? a : b);
      final right = rects.map((r) => r.right).reduce((a, b) => a > b ? a : b);
      expect((left + right) / 2, moreOrLessEquals(screen.center.dx, epsilon: 2));
      expect(rects.map((r) => r.bottom).reduce((a, b) => a > b ? a : b), lessThan(screen.bottom - Holo.dockHeight));
      expect(tester.takeException(), isNull);
    });

    testWidgets('una ficha: el icono, una raya y el nombre, todo dentro del mismo recuadro', (tester) async {
      await open(tester);
      final card = tester.getRect(find.byKey(const Key('card-music')));
      final icon = tester.getRect(find.descendant(of: find.byKey(const Key('card-music')), matching: find.byType(HoloIcon)));
      final label = tester.getRect(find.descendant(of: find.byKey(const Key('card-music')), matching: find.text('MUSIC')));
      expect(card.contains(icon.center) && card.contains(label.center), isTrue);
      expect(icon.bottom, lessThan(label.top));
    });

    testWidgets('al abrir una sección las fichas se van hacia su borde y, al volver, vuelven desde él', (tester) async {
      await open(tester);
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      // lo de dentro de la ficha (la ficha se queda en su sitio y mueve lo de dentro)
      final body = find.descendant(of: find.byKey(const Key('card-calendar')), matching: find.byType(HoloTap));
      final start = tester.getRect(body); // la primera: a la izquierda
      expect(start.center.dx, lessThan(screen.center.dx));
      await tester.tap(find.byKey(const Key('card-music')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      expect(tester.getRect(body).left, lessThan(start.left - 20), reason: 'se va por la izquierda');
      await tester.pumpAndSettle();
      expect(homeCards(tester), isEmpty);
      expect(find.text('Pantalla music'), findsOneWidget);
      await tester.tap(find.byKey(const Key('brand')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 250));
      expect(tester.getRect(body).left, lessThan(start.left), reason: 'aún llegando desde la izquierda');
      await tester.pumpAndSettle();
      expect(tester.getRect(body), start);
    });

    testWidgets('el inicio no se destruye: al volver de una sección sigue el mismo, y la última sección se guarda viva', (tester) async {
      await open(tester);
      final tap = find.descendant(of: find.byKey(const Key('card-calendar')), matching: find.byType(HoloTap));
      final home = tester.state(tap);
      await goToSection(tester, 'chat');
      await tester.tap(find.byKey(const Key('push-chat')));
      await tester.pumpAndSettle();
      expect(find.text('Encima'), findsOneWidget);
      await tester.tap(find.byKey(const Key('brand')));
      await tester.pumpAndSettle();
      expect(tester.state(tap), same(home));
      await goToSection(tester, 'chat');
      expect(find.text('Encima'), findsOneWidget, reason: 'la sección guardada sigue donde estaba');
    });

    testWidgets('una ficha que depende de algo (Control) sale y se va sola; sin pantalla, tocarla no abre nada', (tester) async {
      final pc = ValueNotifier(false);
      addTearDown(pc.dispose);
      useLandscape(tester);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: MobileShell(
          dock: dock,
          sections: [
            for (final id in ids) ShellSection(id: id, label: id, glyph: HoloGlyph.apps, builder: (_) => _Page(id)),
            ShellSection(id: 'control', label: 'Control', glyph: HoloGlyph.control, shown: () => pc.value, watch: pc),
          ],
        ),
      ));
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
      pc.value = true;
      await tester.pumpAndSettle();
      expect(homeCards(tester), {...ids, 'control'});
      await tester.tap(find.byKey(const Key('card-control')));
      await tester.pumpAndSettle();
      expect(homeCards(tester), {...ids, 'control'}, reason: 'sigue en el inicio');
      expect(find.byKey(const Key('top-section')), findsNothing);
      pc.value = false;
      await tester.pumpAndSettle();
      expect(homeCards(tester), ids.toSet());
    });

    testWidgets('tocar dos veces el fondo apaga la pantalla; entre las fichas, no', (tester) async {
      await open(tester);
      Future<void> twice(Offset at) async {
        await tester.tapAt(at);
        await tester.pump(const Duration(milliseconds: 60));
        await tester.tapAt(at);
        await tester.pumpAndSettle();
      }

      final a = tester.getRect(find.byKey(const Key('card-calendar')));
      final b = tester.getRect(find.byKey(const Key('card-music')));
      await twice(Offset((a.right + b.left) / 2, a.center.dy));
      expect(info.opened, isNot(contains('lock')));
      await twice(background(tester));
      expect(info.opened, contains('lock'));
    });

    testWidgets('sin el servicio de accesibilidad lo avisa con un botón para activarlo', (tester) async {
      info.lockService = false;
      await open(tester);
      final spot = background(tester);
      await tester.tapAt(spot);
      await tester.pump(const Duration(milliseconds: 60));
      await tester.tapAt(spot);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.textContaining('Accesibilidad'), findsOneWidget);
      await tester.tap(find.text('Abrir'));
      await tester.pump();
      expect(info.opened, contains('lock-settings'));
    });
  });

  group('las barras de Android y el teclado', () {
    final calls = <String>[];

    setUp(() {
      calls.clear();
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'SystemChrome.setEnabledSystemUIMode') calls.add('${call.arguments}');
        return null;
      });
      addTearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));
    });

    testWidgets('al volver a la app se esconden otra vez (Android las suelta al volver de otra app)', (tester) async {
      await open(tester);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      expect(calls, isEmpty);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.hidden);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      expect(calls.where((c) => c.contains('immersiveSticky')), isNotEmpty);
    });

    testWidgets('al cerrarse el teclado se esconden otra vez', (tester) async {
      await open(tester);
      tester.view.viewInsets = const FakeViewPadding(bottom: 160);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(calls.where((c) => c.contains('immersiveSticky')), isNotEmpty);
    });

    testWidgets('con el teclado abierto salen las barras de la app y la sección llega hasta el teclado; al cerrarlo todo vuelve', (tester) async {
      await open(tester);
      await goToSection(tester, 'chat');
      final screen = tester.getRect(find.byKey(MobileShell.screenKey));
      final dockBefore = tester.getRect(find.byKey(const Key('app-dock')));
      expect(dockBefore.bottom, lessThanOrEqualTo(screen.bottom + 0.5));
      tester.view.viewInsets = const FakeViewPadding(bottom: 160);
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const Key('app-dock'))).top, greaterThanOrEqualTo(screen.bottom)); // fuera de la pantalla
      expect(tester.getRect(find.byKey(const Key('brand'))).bottom, lessThanOrEqualTo(0));
      expect(tester.getRect(find.text('Pantalla chat')).bottom, lessThanOrEqualTo(screen.bottom - 160 + 0.5));
      tester.view.viewInsets = FakeViewPadding.zero;
      await tester.pumpAndSettle();
      expect(tester.getRect(find.byKey(const Key('app-dock'))).bottom, lessThanOrEqualTo(screen.bottom + 0.5));
      expect(tester.getRect(find.byKey(const Key('app-dock'))).top, lessThan(screen.bottom));
    });
  });
}
