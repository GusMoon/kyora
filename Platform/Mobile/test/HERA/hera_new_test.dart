/// Lo nuevo de HERA: deslizar entre secciones, el modo oscuro, los mensajes del teléfono, el clima, el nombre del administrador, la tarjeta
/// de canciones y los arreglos de la tele.
library;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/hera/state/heraState.dart';
import 'package:kyora_mobile/hera/theme/theme.dart';
import 'package:kyora_mobile/hera/theme/widgets.dart' show HeraRow;
import 'package:kyora_mobile/kyora/data/musicStore.dart';
import 'package:kyora_mobile/kyora/data/phoneNotifications.dart';
import 'package:kyora_mobile/kyora/models/track.dart';
import 'package:kyora_mobile/kyora/data/tv/tvDevice.dart';
import 'package:kyora_mobile/kyora/data/tv/tvStore.dart';
import 'package:kyora_mobile/kyora/data/weatherService.dart';
import 'package:kyora_mobile/kyora/state/tvDirectory.dart';

import '../fakeTv.dart';
import 'fakeHera.dart';
import 'hera_app_test.dart' show k, tap, turnWheel;

Future<void> swipe(WidgetTester tester, Finder on, double dx) async {
  await tester.fling(on, Offset(dx, 0), 1200);
  await settle(tester);
  await settle(tester);
}

final ownNote = PhoneNotification(key: 'h', package: 'com.kyora.hera', title: 'Recordatorio de HERA', time: DateTime(2026, 12, 20, 8), own: true);

PhoneNotification note(String key, {String title = 'Sofía', String text = '¿Me pasas la canción?', bool message = true}) =>
    PhoneNotification(key: key, package: 'com.whatsapp', app: 'WhatsApp', title: title, text: text, time: DateTime(2026, 12, 20, 9, 30), openable: true, message: message);

void main() {
  testWidgets('deslizar cambia de sección y el panel de abajo lo sigue', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await swipe(tester, k('hera-pages'), -300);
    expect(k('chat-input'), findsOneWidget);
    expect(find.descendant(of: k('hera-tab-chat'), matching: find.text('Chats')), findsOneWidget);
    await swipe(tester, k('hera-pages'), 300);
    expect(k('home-space'), findsOneWidget);
    await close(tester);
  });

  testWidgets('el modo oscuro sigue al teléfono y se puede fijar sin salir de la pantalla', (tester) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final hera = HeraHarness();
    await hera.open(tester);
    expect(Hc.isDark, isTrue);

    await tap(tester, 'hera-settings');
    await tester.tap(find.text('Claro'));
    await settle(tester);
    expect(Hc.isDark, isFalse);
    expect(find.text('Apariencia'), findsOneWidget);
    expect(tester.widget<Text>(find.text('Apariencia')).style!.color, HeraPalette.light.ink);

    await tester.tap(find.text('Oscuro'));
    await settle(tester);
    expect(tester.widget<Text>(find.text('Apariencia')).style!.color, HeraPalette.night.ink);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('el panel junta mensajes y notificaciones, y su pantalla los separa', (tester) async {
    final hera = HeraHarness();
    hera.phoneNotes.current.addAll([
      note('a'),
      note('b', title: 'Descarga completa', message: false),
      ownNote,
    ]);
    await hera.open(tester);
    expect(find.text('Sofía'), findsOneWidget);
    expect(find.text('Descarga completa'), findsOneWidget);
    // las de HERA no salen
    expect(find.text('Recordatorio de HERA'), findsNothing);

    await tap(tester, 'home-messages');
    expect(find.text('Notificaciones'), findsOneWidget);
    await tap(tester, 'message-a');
    await tap(tester, 'message-b');
    expect(hera.phoneNotes.calls, containsAll(['open:a', 'open:b']));

    hera.phoneNotes.post(note('c', title: 'Mateo'));
    await settle(tester);
    expect(find.text('Mateo'), findsOneWidget);
    hera.phoneNotes.remove('a');
    await settle(tester);
    expect(find.text('Sofía'), findsNothing);
    // nada de esto se guarda en el teléfono
    expect(hera.store.values.values.any((v) => v.contains('Mateo')), isFalse);
    await close(tester);
  });

  testWidgets('sin acceso a notificaciones se explica cómo darlo', (tester) async {
    final hera = HeraHarness();
    hera.phoneNotes.access = false;
    await hera.open(tester);
    await tap(tester, 'home-messages');
    await tap(tester, 'messages-allow');
    await tap(tester, 'messages-app-info');
    expect(hera.phoneNotes.calls, ['settings', 'appInfo']);
    await close(tester);
  });

  testWidgets('el inicio ya no tiene accesos rápidos ni recientes, y sin recordatorios invita a agregar', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    expect(find.text('Accesos rápidos'), findsNothing);
    expect(find.text('Recientes'), findsNothing);
    expect(find.text('Toca para agregar un recordatorio'), findsOneWidget);
    await tap(tester, 'home-reminders');
    expect(k('reminder-title'), findsOneWidget);
    await close(tester);
  });

  testWidgets('la tele preferida dice si está conectada y conserva su nombre original', (tester) async {
    final hera = HeraHarness();
    hera.reachableTvs['192.168.1.50'] = lgTv;
    await hera.open(tester);
    await tap(tester, 'hera-tab-tv');
    await tap(tester, 'tv-star-lg:sala');
    expect(find.descendant(of: k('tv-favorite'), matching: find.text('Conectada')), findsOneWidget);

    await tap(tester, 'tv-edit-lg:sala');
    await tap(tester, 'action-tv-rename');
    await tester.enterText(find.byType(TextField).last, 'Cuarto de papás');
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(find.descendant(of: k('tv-row-lg:sala'), matching: find.text('Cuarto de papás')), findsOneWidget);
    expect(find.descendant(of: k('tv-row-lg:sala'), matching: find.text('LG de la sala')), findsOneWidget);

    await tap(tester, 'hera-tab-all');
    expect(find.descendant(of: k('home-tv'), matching: find.text('Cuarto de papás')), findsOneWidget);
    expect(find.descendant(of: k('home-tv'), matching: find.text('LG de la sala')), findsOneWidget);
    expect(find.descendant(of: k('home-tv'), matching: find.text('Conectada')), findsOneWidget);

    // se apaga: se nota solo, sin tocar nada
    hera.reachableTvs.clear();
    await tester.pump(const Duration(seconds: 16));
    await settle(tester);
    expect(find.descendant(of: k('home-tv'), matching: find.text('No conectada')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('«Sonando ahora» y los paneles se ponen al día sin salir del inicio', (tester) async {
    final hera = HeraHarness();
    hera.music.add('1');
    await hera.open(tester);
    expect(find.text('Nada sonando'), findsOneWidget);
    final state = HeraScope.of(tester.element(k('home-space')));
    await state.player.playShuffled(state.music.tracks);
    await settle(tester);
    expect(find.text('Nada sonando'), findsNothing);
    await close(tester);
  });

  testWidgets('el clima pide la ciudad y enseña su pantalla', (tester) async {
    final hera = HeraHarness();
    hera.weather.result = Weather(
      city: 'Puebla',
      temperature: 22,
      code: 2,
      high: 25,
      low: 13,
      feelsLike: 21,
      uv: 6,
      humidity: 48,
      wind: 14,
      daily: [DailyForecast(date: DateTime(2026, 12, 20), code: 2, high: 25, low: 13, rainChance: 10), DailyForecast(date: DateTime(2026, 12, 21), code: 61, high: 22, low: 11, rainChance: 70)],
    );
    await hera.open(tester);
    await tap(tester, 'home-weather');
    await tester.enterText(find.byType(TextField).last, 'Puebla');
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(hera.weather.asked, ['Puebla']);
    expect(find.text('Clima · Puebla'), findsOneWidget);

    await tap(tester, 'home-weather');
    expect(k('weather-temperature'), findsOneWidget);
    expect(find.text('Índice UV'), findsOneWidget);
    expect(find.text('Próximos días'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('el administrador se puede llamar como se quiera', (tester) async {
    final hera = HeraHarness();
    hera.chat.receive('Hola Ana');
    await hera.open(tester);
    await tap(tester, 'hera-tab-chat');
    await tap(tester, 'chat-rename');
    await tester.enterText(find.byType(TextField).last, 'Gus');
    await tester.tap(find.text('Guardar'));
    await settle(tester);
    expect(find.text('Gus'), findsOneWidget);
    await tap(tester, 'hera-tab-all');
    expect(find.descendant(of: k('home-chat'), matching: find.text('Gus')), findsOneWidget);
    await close(tester);
  });

  testWidgets('el editor de recordatorios no queda bajo la barra de navegación del teléfono', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    // la barra de 3 botones: unos 48 dp de alto
    tester.view.padding = const FakeViewPadding(bottom: 144);
    tester.view.viewPadding = const FakeViewPadding(bottom: 144);
    addTearDown(tester.view.resetPadding);
    addTearDown(tester.view.resetViewPadding);
    await tap(tester, 'reminder-new');
    final screen = tester.view.physicalSize.height / tester.view.devicePixelRatio;
    final bottom = tester.getBottomLeft(k('reminder-save')).dy;
    expect(bottom, lessThanOrEqualTo(screen - 48));
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('con 900 canciones solo se pintan las que se ven y se llega hasta la última', (tester) async {
    final hera = HeraHarness();
    hera.musicStore.settings = const MusicSettings(treeUri: 'content://tree/musica/document', treeName: 'Música');
    hera.saver.files = [for (var i = 1; i <= 900; i++) LocalSong(uri: 'content://tree/musica/document/c$i', name: 'Canción ${i.toString().padLeft(3, '0')}.mp3', sizeBytes: 3 * 1024 * 1024, modified: DateTime.utc(2026))];
    await hera.open(tester);
    await tap(tester, 'hera-tab-music');
    expect(find.text('Tus canciones (900)'), findsOneWidget);
    // no se construyen las 900 filas
    expect(find.byType(HeraRow).evaluate().length, lessThan(40));
    expect(tester.takeException(), isNull);

    await tester.dragUntilVisible(find.text('Canción 900'), find.byType(CustomScrollView).last, const Offset(0, -800), maxIteration: 400);
    expect(find.text('Canción 900'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  testWidgets('«Recién descargadas» solo sale si hay canciones por mover', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-tab-music');
    expect(k('music-downloads'), findsNothing);
    await close(tester);

    final other = HeraHarness();
    other.music.add('1');
    await other.open(tester);
    await tap(tester, 'hera-tab-music');
    expect(k('music-downloads'), findsOneWidget);
    await close(tester);
  });

  testWidgets('en el mando, ni la cruceta ni la ruleta cambian de sección', (tester) async {
    final hera = HeraHarness();
    await hera.open(tester);
    await tap(tester, 'hera-tab-tv');
    // el modelo no sale por ningún lado
    expect(find.text('LG de la sala'), findsNothing);
    expect(find.text('Tele LG'), findsOneWidget);
    await tap(tester, 'tv-open-lg:sala');
    final driver = hera.tvDrivers['lg:sala']!;

    await reveal(tester, k('tv-left'));
    await swipe(tester, k('tv-left'), 300);
    expect(k('tv-ok'), findsOneWidget);
    await tap(tester, 'tv-left');
    await tap(tester, 'tv-down');
    expect(driver.calls, containsAll(['btn:left', 'btn:down']));

    await turnWheel(tester, 90);
    final ups = driver.calls.where((c) => c == 'vol+').length;
    expect(ups, greaterThanOrEqualTo(3));
    await turnWheel(tester, -60);
    expect(driver.calls.where((c) => c == 'vol-').length, greaterThanOrEqualTo(2));
    expect(k('tv-vol-wheel'), findsOneWidget);
    await tap(tester, 'tv-ch-up');
    expect(driver.calls, contains('ch+'));

    // «Solo control» también cabe
    await tap(tester, 'tv-only');
    expect(tester.takeException(), isNull);
    await close(tester);
  });

  group('sin cuenta', () {
    testWidgets('se entra sin correo, lo local funciona y lo del servidor espera', (tester) async {
      final hera = HeraHarness(signedIn: false);
      hera.chat.userId = null;
      await hera.open(tester);
      await tap(tester, 'login-guest');

      // sin la pregunta de la ubicación (es de las cuentas) y con el aviso de que falta entrar
      expect(k('hera-tab-all'), findsOneWidget);
      expect(k('location-later'), findsNothing);
      expect(k('home-guest'), findsOneWidget);
      expect(find.text('Hola, Invitado'), findsOneWidget);

      // recordatorios, música, archivos y TV se abren
      await tap(tester, 'reminder-new');
      await tester.enterText(k('reminder-title'), 'Comprar pan');
      await settle(tester);
      await tap(tester, 'reminder-save');
      expect(find.text('Comprar pan'), findsOneWidget);
      for (final tab in ['music', 'images', 'files', 'tv']) {
        await tap(tester, 'hera-tab-$tab');
        expect(tester.takeException(), isNull, reason: tab);
      }
      await tap(tester, 'tv-open-lg:sala');
      expect(k('tv-ok'), findsOneWidget);
      await tap(tester, 'tv-list');

      // el chat está bloqueado y no habló con el servidor
      await tap(tester, 'hera-tab-chat');
      expect(k('chat-locked'), findsOneWidget);
      expect(k('chat-input'), findsNothing);
      expect(hera.chat.readFor, isEmpty);
      // y las canciones del servidor, también
      await tap(tester, 'hera-tab-music');
      expect(k('music-locked'), findsOneWidget);

      await tap(tester, 'hera-settings');
      await tester.scrollUntilVisible(k('config-sign-in'), 300, scrollable: find.descendant(of: find.byType(ListView).last, matching: find.byType(Scrollable)).first);
      expect(k('config-sign-in'), findsOneWidget);
      expect(k('config-sign-out'), findsNothing);
      expect(k('switch-location'), findsNothing);
      await close(tester);
    });

    testWidgets('queda recordado y, al entrar con el correo, se activa el chat', (tester) async {
      final hera = HeraHarness(signedIn: false);
      hera.store.values['guest'] = 'true';
      hera.chat.userId = null;
      hera.chat.receive('Hola Ana');
      await hera.open(tester);
      // abre directo, sin pedir nada
      expect(k('home-guest'), findsOneWidget);

      await tap(tester, 'home-guest');
      expect(k('login-user'), findsOneWidget);
      await tester.enterText(k('login-user'), 'ana');
      await tester.enterText(k('login-password'), 'secreta');
      hera.chat.userId = 'fam-1';
      await tap(tester, 'login-enter');
      // ahora sí es una cuenta: se pregunta por la ubicación una vez
      await tap(tester, 'location-later');
      expect(k('home-guest'), findsNothing);

      await tap(tester, 'hera-tab-chat');
      expect(k('chat-locked'), findsNothing);
      expect(find.text('Hola Ana'), findsOneWidget);
      expect(hera.store.values['guest'], isNull);
      await close(tester);
    });
  });

  group('la misma tele no sale dos veces', () {
    const first = TvDevice(id: 'lg:aaa', name: 'LG webOS TV', host: '192.168.1.50');
    const second = TvDevice(id: 'lg:bbb', name: '[LG] OLED55C1', host: '192.168.1.50', clientKey: 'clave');

    test('las ya guardadas se unen y manda la emparejada', () {
      final store = MemoryTvStore()..devices = [first, second];
      final directory = TvDirectory(discovery: FakeTvDiscovery(), store: store);
      expect(directory.devices.single.id, 'lg:bbb');
      expect(directory.devices.single.clientKey, 'clave');
      expect(store.devices, hasLength(1));
    });

    test('el nombre original sobrevive a renombrar y a otra búsqueda', () async {
      final store = MemoryTvStore();
      final directory = TvDirectory(discovery: FakeTvDiscovery([second]), store: store, searchTime: Duration.zero);
      await directory.search();
      final before = directory.devices.single;
      directory.update(before.renamedTo('Cuarto de papás'));
      // una copia de antes (la del mando abierto) no borra lo que se sabía
      directory.update(const TvDevice(id: 'lg:bbb', name: 'Cuarto de papás', host: '192.168.1.50', renamed: true));
      await directory.search();
      final after = TvDevice.fromJson(store.devices.single.toJson())!;
      expect(after.name, 'Cuarto de papás');
      expect(after.original, '[LG] OLED55C1');
    });

    test('lo que contesta otra vez no se añade ni pisa el nombre puesto por la persona', () async {
      final store = MemoryTvStore()..devices = [second.copyWith(name: 'La del cuarto', renamed: true)];
      final directory = TvDirectory(discovery: FakeTvDiscovery([first, second]), store: store, searchTime: Duration.zero);
      await directory.search();
      expect(directory.devices.single.name, 'La del cuarto');
      expect(directory.isFound('lg:bbb'), isTrue);
      expect(directory.add(const TvDevice(id: 'lg:192.168.1.50', name: 'LG webOS TV', host: '192.168.1.50')).id, 'lg:bbb');
      expect(directory.devices, hasLength(1));
      expect(TvDevice.fromJson(directory.devices.single.toJson())!.renamed, isTrue);
    });
  });
}
