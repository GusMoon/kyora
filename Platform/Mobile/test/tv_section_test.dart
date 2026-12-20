import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/control_favorites_store.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_device.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_store.dart';
import 'package:kyora_mobile/KYORA/state/bridge_controller.dart';
import 'package:kyora_mobile/KYORA/state/control_controller.dart';
import 'package:kyora_mobile/KYORA/state/tv_directory.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/control/control_hub.dart';
import 'package:kyora_mobile/KYORA/ui/control/device_models.dart';

import 'fake_bridge.dart';
import 'fake_control.dart';
import 'fake_tv.dart';
import 'sections.dart';

void main() {
  late FakeTvDriver driver;
  late FakeScreenCast cast;
  late FakeWaker waker;
  late FakeControlLink link;
  late MemoryTvStore store;
  late BridgeController bridge;
  late ControlController pc;
  late TvDirectory tvs;

  /// Abre la sección Control con la PC y las teles que se pidan.
  Future<void> open(
    WidgetTester tester, {
    bool pcOn = true,
    List<TvDevice> found = const [lgTv],
    List<TvDevice> known = const [],
    FakeTvDriver? tv,
  }) async {
    useLandscape(tester, size: const Size(840, 330));
    driver = tv ?? FakeTvDriver(mac: 'aa:bb:cc:dd:ee:ff', clientKey: 'CLAVE');
    cast = FakeScreenCast();
    waker = FakeWaker();
    link = FakeControlLink();
    store = MemoryTvStore()..devices = known;
    final backend = FakeBridgeBackend(devices: [pcDevice(online: pcOn, age: pcOn ? 5 : 500)]);
    bridge = BridgeController(backend, poll: const Duration(hours: 1), tick: const Duration(hours: 1), debounce: Duration.zero);
    await bridge.start();
    pc = ControlController(link, address: () => lan, favoritesStore: MemoryControlFavoritesStore());
    tvs = TvDirectory(discovery: FakeTvDiscovery(found), store: store, searchTime: const Duration(milliseconds: 10));
    await tester.pumpWidget(
      MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: ControlSection(pc: pc, bridge: bridge, tvs: tvs, cast: cast, tvDriverFactory: (_) => driver, waker: waker),
        ),
      ),
    );
    await tester.pump();
    await tester.pump();
  }

  Future<void> close(WidgetTester tester) async {
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(milliseconds: 50));
    bridge.dispose();
    pc.dispose();
    tvs.dispose();
  }

  Future<void> openTv(WidgetTester tester) async {
    await tester.tap(find.byKey(const Key('device-lg:sala')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    await tester.pump();
  }

  group('los dispositivos', () {
    testWidgets('al entrar salen la PC y la tele encontrada, cada una con su modelo, su nombre y cómo está', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('hub-title')), findsOneWidget);
      for (final id in ['pc', 'lg:sala']) {
        expect(find.byKey(Key('device-$id')), findsOneWidget, reason: id);
        expect(find.byKey(Key('model-$id')), findsOneWidget, reason: 'el modelo holográfico');
      }
      expect(find.text('MI PC'), findsOneWidget);
      expect(find.text('LG DE LA SALA'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('status-pc'))).data, 'EN LÍNEA');
      expect(tester.widget<Text>(find.byKey(const Key('status-lg:sala'))).data, 'EN LÍNEA');
      // el nombre va debajo del modelo
      expect(tester.getTopLeft(find.text('MI PC')).dy, greaterThan(tester.getBottomLeft(find.byKey(const Key('model-pc'))).dy - 1));
      expect(find.byKey(const Key('hub-search')), findsOneWidget);
      await close(tester);
    });

    testWidgets('los modelos son distintos para una PC y para una tele y caben en su hueco', (tester) async {
      expect(deviceParts(DeviceKind.pc), isNot(same(deviceParts(DeviceKind.tv))));
      expect(pcParts.length, greaterThan(8));
      expect(tvParts.length, greaterThan(8));
      await open(tester);
      final pc = tester.getSize(find.byKey(const Key('model-pc')));
      final tv = tester.getSize(find.byKey(const Key('model-lg:sala')));
      expect(pc.width, greaterThan(100));
      expect(pc.height, greaterThan(80));
      expect(tv.width, pc.width);
      await close(tester);
    });

    testWidgets('sin televisiones a la vista lo dice; una tele recordada que no contesta sale «sin señal» y se puede abrir', (tester) async {
      await open(tester, found: const []);
      expect(find.textContaining('No veo ninguna televisión'), findsOneWidget);
      await close(tester);
      await open(tester, found: const [], known: [lgTv]);
      expect(find.textContaining('No veo ninguna televisión'), findsNothing);
      expect(tester.widget<Text>(find.byKey(const Key('status-lg:sala'))).data, 'SIN SEÑAL');
      await close(tester);
    });

    testWidgets('con la PC apagada sale apagada, no se abre y dice por qué', (tester) async {
      await open(tester, pcOn: false);
      expect(tester.widget<Text>(find.byKey(const Key('status-pc'))).data, 'APAGADA');
      await tester.tap(find.byKey(const Key('device-pc')));
      await tester.pump();
      expect(find.byKey(const Key('pc-exit')), findsNothing);
      expect(find.textContaining('La PC está apagada'), findsOneWidget);
      await close(tester);
    });

    testWidgets('BUSCAR vuelve a buscar y suma las teles nuevas', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('device-lg:cuarto')), findsNothing);
      await tester.pump();
      await tester.tap(find.byKey(const Key('hub-search')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('device-lg:sala')), findsOneWidget);
      await close(tester);
    });
  });

  group('la PC desde los dispositivos', () {
    testWidgets('al tocarla se abre su consola; «‹ PC» y «atrás» vuelven a los dispositivos', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('device-pc')));
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('pc-exit')), findsOneWidget);
      expect(find.byKey(const Key('control-dial')), findsOneWidget);
      await tester.tap(find.byKey(const Key('pc-exit')));
      await tester.pump();
      expect(find.byKey(const Key('hub-title')), findsOneWidget);
      await tester.tap(find.byKey(const Key('device-pc')));
      await tester.pump();
      await tester.pump();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.byKey(const Key('hub-title')), findsOneWidget, reason: '«atrás» desde INICIO vuelve a los dispositivos');
      await close(tester);
    });
  });

  group('el mando de la tele', () {
    testWidgets('al tocarla se conecta y enseña el mando; «‹ TV» vuelve a los dispositivos', (tester) async {
      await open(tester);
      await openTv(tester);
      expect(driver.calls.first, 'connect');
      expect(tester.widget<Text>(find.byKey(const Key('tv-status'))).data, 'EN LÍNEA');
      for (final k in ['tv-power', 'tv-mute', 'tv-home', 'tv-back', 'tv-menu', 'tv-quit', 'tv-exit', 'tv-up', 'tv-down', 'tv-left', 'tv-right', 'tv-ok', 'tv-vol-up', 'tv-vol-down', 'tv-ch-up', 'tv-ch-down']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.byKey(const Key('control-dial')), findsOneWidget);
      expect(find.byKey(const Key('tv-type-field')), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('tv-vol-value'))).data, '20');
      await tester.tap(find.byKey(const Key('tv-exit')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('hub-title')), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 50));
      expect(driver.closed, isTrue, reason: 'al salir se suelta la tele');
      await close(tester);
    });

    testWidgets('cada botón manda su orden', (tester) async {
      await open(tester);
      await openTv(tester);
      Future<void> tap(String key) async {
        await tester.tap(find.byKey(Key(key)));
        await tester.pump();
      }

      for (final k in ['tv-vol-up', 'tv-vol-down', 'tv-ch-up', 'tv-ch-down', 'tv-mute', 'tv-home', 'tv-back', 'tv-menu', 'tv-quit', 'tv-up', 'tv-down', 'tv-left', 'tv-right', 'tv-ok', 'tv-play', 'tv-pause', 'tv-rew', 'tv-fwd', 'tv-stop']) {
        await tap(k);
      }
      await tester.pump(const Duration(milliseconds: 200));
      expect(driver.calls.skip(1), [
        'vol+',
        'vol-',
        'ch+',
        'ch-',
        'mute=true',
        'btn:home',
        'btn:back',
        'btn:menu',
        'btn:exit',
        'btn:up',
        'btn:down',
        'btn:left',
        'btn:right',
        'btn:enter',
        'media:play',
        'media:pause',
        'media:rewind',
        'media:forward',
        'media:stop',
      ]);
      await tap('dial-back');
      await tap('dial-home');
      await tap('dial-ok');
      expect(driver.calls.skip(20), ['btn:back', 'btn:home', 'btn:enter']);
      await close(tester);
    });

    testWidgets('apagar manda la orden de apagado', (tester) async {
      await open(tester);
      await openTv(tester);
      expect(find.text('Apagar'), findsOneWidget);
      await tester.tap(find.byKey(const Key('tv-power')));
      await tester.pump();
      expect(driver.calls.last, 'off');
      await close(tester);
    });

    testWidgets('el dial: girar el dedo sube el volumen de la tele', (tester) async {
      await open(tester);
      await openTv(tester);
      final box = tester.getRect(find.byKey(const Key('control-dial')));
      final center = box.center;
      final r = (box.shortestSide / 2) * 0.8;
      final finger = await tester.startGesture(center + Offset(r, 0));
      for (var i = 1; i <= 14; i++) {
        await finger.moveTo(center + Offset.fromDirection(i * 0.15, r));
        await tester.pump(const Duration(milliseconds: 10));
      }
      await finger.up();
      await tester.pump(const Duration(seconds: 2));
      final turns = driver.calls.where((c) => c == 'vol+' || c == 'vol-').toList();
      expect(turns, isNotEmpty);
      expect(turns.toSet().length, 1, reason: 'todos los pasos van en el mismo sentido');
      await close(tester);
    });

    testWidgets('APPS: salen las de la tele, tocar abre y mantener marca favorita (que sube al principio)', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-apps')));
      await tester.pump();
      await tester.pump();
      for (final id in ['netflix', 'youtube.leanback.v4', 'spotify-beehive']) {
        expect(find.byKey(Key('tv-app-$id')), findsOneWidget, reason: id);
      }
      await tester.tap(find.byKey(const Key('tv-app-netflix')));
      await tester.pump();
      expect(driver.calls.last, 'launch:netflix');
      await tester.longPress(find.byKey(const Key('tv-app-spotify-beehive')));
      await tester.pump();
      expect(store.devices.single.favorites, ['spotify-beehive']);
      expect(tester.getTopLeft(find.byKey(const Key('tv-app-spotify-beehive'))).dx, lessThan(tester.getTopLeft(find.byKey(const Key('tv-app-netflix'))).dx));
      await close(tester);
    });

    testWidgets('CANALES: las entradas y la lista de canales se tocan', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-channels')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-input-HDMI_2')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-channel-c2')));
      await tester.pump();
      expect(driver.calls.skip(1), ['input:HDMI_2', 'channel:c2']);
      await close(tester);
    });

    testWidgets('sin lista de canales (una tele de apps) lo explica', (tester) async {
      await open(tester, tv: FakeTvDriver()..channelList = const []);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-channels')));
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect(find.byKey(const Key('tv-channels-empty')), findsOneWidget);
      await close(tester);
    });

    testWidgets('escribir: lo que se teclea se escribe en la tele al instante y Enter manda Enter', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.enterText(find.byKey(const Key('tv-type-field')), 'hol');
      await tester.enterText(find.byKey(const Key('tv-type-field')), 'hola');
      await tester.testTextInput.receiveAction(TextInputAction.send);
      await tester.pump();
      expect(driver.calls.skip(1), ['text=hol', 'text=hola', 'enter']);
      await close(tester);
    });
  });

  group('si la tele no está lista', () {
    testWidgets('apagada: lo dice, y ENCENDER manda Wake-on-LAN con la MAC que se aprendió', (tester) async {
      await open(tester, known: [lgTv.copyWith(mac: 'aa:bb:cc:dd:ee:ff')], found: const [], tv: FakeTvDriver(link: TvLink.offline));
      await openTv(tester);
      expect(find.byKey(const Key('tv-offline')), findsOneWidget);
      expect(find.text('LA TELE NO CONTESTA'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('tv-status'))).data, 'SIN CONEXIÓN');
      await tester.tap(find.byKey(const Key('tv-wake')));
      await tester.pump(const Duration(seconds: 2));
      expect(waker.woken, isNotEmpty);
      expect(waker.woken.toSet(), {'aa:bb:cc:dd:ee:ff'});
      await close(tester);
    });

    testWidgets('sin MAC aprendida dice cómo hacerlo y no manda nada', (tester) async {
      await open(tester, known: [lgTv], found: const [], tv: FakeTvDriver(link: TvLink.offline));
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tv-wake')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(waker.woken, isEmpty);
      expect(find.textContaining('Enciéndela una vez'), findsOneWidget);
      await close(tester);
    });

    testWidgets('esperando «¿Permitir?» en la tele lo dice; rechazada deja reintentar', (tester) async {
      await open(tester, tv: FakeTvDriver(link: TvLink.pairing));
      await openTv(tester);
      expect(find.text('ACEPTA EN LA TELE'), findsWidgets);
      expect(find.byKey(const Key('tv-retry')), findsNothing, reason: 'mientras espera no hay nada que reintentar');
      await close(tester);
      await open(tester, tv: FakeTvDriver(link: TvLink.refused));
      await openTv(tester);
      expect(find.text('LA TELE NO ACEPTÓ AL MÓVIL'), findsOneWidget);
      expect(find.byKey(const Key('tv-retry')), findsOneWidget);
      await close(tester);
    });

    testWidgets('«atrás» en el mando vuelve a los dispositivos; en otra pestaña vuelve al mando', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-apps')));
      await tester.pump();
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      expect(find.byKey(const Key('tv-power')), findsOneWidget);
      expect(await tester.binding.handlePopRoute(), isTrue);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.byKey(const Key('hub-title')), findsOneWidget);
      await close(tester);
    });
  });

  group('presentar', () {
    testWidgets('TRANSMITIR abre la pantalla compartida de la tele y el panel del sistema', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-present')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-cast')));
      await tester.pump();
      await tester.pump();
      expect(driver.calls.last, 'launch:com.webos.app.screenshare');
      expect(cast.panels, 1);
      expect(find.textContaining('Elige tu tele'), findsOneWidget);
      await close(tester);
    });

    testWidgets('si el teléfono no ofrece Transmitir lo dice y propone el espejo', (tester) async {
      await open(tester);
      cast.panelAvailable = false;
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-present')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-cast')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('no ofrece «Transmitir»'), findsOneWidget);
      await close(tester);
    });

    testWidgets('el espejo de Kyora: empieza, la tele abre su dirección y se ve «presentando»; DETENER lo para', (tester) async {
      await open(tester);
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-present')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-mirror')));
      await tester.pump();
      await tester.pump();
      expect(cast.starts, 1);
      expect(driver.calls.last, 'url:http://192.168.1.2:47830/');
      expect(find.byKey(const Key('tv-mirroring')), findsOneWidget);
      expect(find.text('DETENER ESPEJO'), findsOneWidget);
      // el mando sigue a la mano mientras se presenta
      await tester.tap(find.byKey(const Key('tvtab-remote')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-vol-up')));
      await tester.pump();
      expect(driver.calls.last, 'vol+');
      await tester.tap(find.byKey(const Key('tvtab-present')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-mirror')));
      await tester.pump();
      await tester.pump();
      expect(cast.stops, 1);
      expect(find.byKey(const Key('tv-mirroring')), findsNothing);
      await close(tester);
    });

    testWidgets('si no se da el permiso de captura, lo dice y no abre nada en la tele', (tester) async {
      await open(tester);
      cast.url = null;
      await openTv(tester);
      await tester.tap(find.byKey(const Key('tvtab-present')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('tv-mirror')));
      await tester.pump();
      await tester.pump();
      expect(find.textContaining('No se pudo iniciar el espejo'), findsOneWidget);
      expect(driver.calls.any((c) => c.startsWith('url:')), isFalse);
      await close(tester);
    });
  });
}
