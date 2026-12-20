import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/tv/lg_pairing.dart';
import 'package:kyora_mobile/KYORA/data/tv/lg_webos_driver.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_device.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_discovery.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_store.dart';
import 'package:kyora_mobile/KYORA/data/tv/wake_on_lan.dart';
import 'package:kyora_mobile/KYORA/state/tv_controller.dart';
import 'package:kyora_mobile/KYORA/state/tv_directory.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'fake_tv.dart';

/// Una LG webOS de mentira: un servidor WebSocket que contesta como ella (registro, peticiones, suscripciones y el socket de puntero).
class FakeWebOs {
  FakeWebOs._(this.server);

  final HttpServer server;
  final received = <Map<String, Object?>>[];
  final pointer = <String>[];
  final connections = <WebSocket>[];

  /// Lo que contesta a cada `ssap://…` (además de `returnValue: true`).
  final replies = <String, Map<String, Object?>>{};

  /// Las uris que responde con un error.
  final errors = <String, String>{};

  /// Los errores con que contesta a los primeros registros (después acepta).
  final registerErrors = <String>[];

  String key = 'KEY-1';

  /// ¿Pregunta «¿Permitir?» antes de aceptar?
  bool prompt = true;

  static Future<FakeWebOs> start() async {
    final tv = FakeWebOs._(await HttpServer.bind(InternetAddress.loopbackIPv4, 0));
    tv.server.listen(tv._handle);
    return tv;
  }

  int get port => server.port;

  Future<void> _handle(HttpRequest request) async {
    final socket = await WebSocketTransformer.upgrade(request);
    if (request.uri.path == '/pointer') {
      socket.listen((m) => pointer.add('$m'));
      return;
    }
    connections.add(socket);
    void send(Object message) {
      try {
        if (socket.readyState == WebSocket.open) socket.add(jsonEncode(message));
      } on StateError {
        // la tele ya cerró este socket
      }
    }

    socket.listen((raw) {
      final m = jsonDecode(raw as String) as Map<String, Object?>;
      received.add(m);
      final id = m['id'];
      switch (m['type']) {
        case 'register':
          if (registerErrors.isNotEmpty) {
            send({'type': 'error', 'id': id, 'error': registerErrors.removeAt(0), 'payload': <String, Object?>{}});
            return;
          }
          if (prompt) {
            send({
              'type': 'response',
              'id': id,
              'payload': {'pairingType': 'PROMPT', 'returnValue': true},
            });
          }
          Timer(const Duration(milliseconds: 30), () {
            send({
              'type': 'registered',
              'id': id,
              'payload': {'client-key': key},
            });
          });
        case 'request':
          final uri = '${m['uri']}';
          if (errors.containsKey(uri)) {
            send({'type': 'error', 'id': id, 'error': errors[uri], 'payload': <String, Object?>{}});
          } else {
            send({
              'type': 'response',
              'id': id,
              'payload': {'returnValue': true, ...?replies[uri]},
            });
          }
        case 'subscribe':
          send({
            'type': 'response',
            'id': id,
            'payload': {'returnValue': true, ...?replies['${m['uri']}']},
          });
      }
    });
  }

  List<Map<String, Object?>> requests(String uri) => [
    for (final m in received)
      if (m['type'] == 'request' && m['uri'] == uri) m,
  ];

  Future<void> stop() async {
    await server.close(force: true);
    for (final c in connections) {
      unawaited(c.close());
    }
  }
}

Future<int> closedPort() async {
  final s = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
  final port = s.port;
  await s.close();
  return port;
}

void main() {
  group('Wake-on-LAN', () {
    test('lee la MAC con : o -', () {
      expect(parseMac('AA:bb:0c:1D:2e:3f'), [0xAA, 0xBB, 0x0C, 0x1D, 0x2E, 0x3F]);
      expect(parseMac('aa-bb-cc-dd-ee-ff'), [0xAA, 0xBB, 0xCC, 0xDD, 0xEE, 0xFF]);
      expect(parseMac('aa:bb:cc'), isNull);
      expect(parseMac('zz:bb:cc:dd:ee:ff'), isNull);
      expect(parseMac(''), isNull);
    });

    test('el paquete mágico son 6×FF y la MAC 16 veces', () {
      final p = magicPacket('01:02:03:04:05:06')!;
      expect(p.length, 102);
      expect(p.take(6), everyElement(0xFF));
      for (var i = 0; i < 16; i++) {
        expect(p.sublist(6 + i * 6, 12 + i * 6), [1, 2, 3, 4, 5, 6]);
      }
      expect(magicPacket('mal'), isNull);
    });

    test('con una MAC que no lo es, no manda nada', () async {
      expect(await const UdpWaker().wake('no es mac'), isFalse);
    });
  });

  group('encontrar teles (SSDP)', () {
    const reply =
        'HTTP/1.1 200 OK\r\nCACHE-CONTROL: max-age=1800\r\nLOCATION: http://192.168.1.50:1234/description.xml\r\n'
        'SERVER: Linux/4.4 UPnP/1.0 webOS/6.0\r\nST: urn:lge-com:service:webos-second-screen:1\r\nUSN: uuid:a1b2-c3d4::urn:lge-com:service:webos-second-screen:1\r\n\r\n';

    test('lee las cabeceras y reconoce una LG', () {
      final h = parseSsdp(reply);
      expect(h['st'], 'urn:lge-com:service:webos-second-screen:1');
      expect(ssdpBrand(h), 'lg');
      final tv = tvFromSsdp(h, sender: '9.9.9.9')!;
      expect(tv.host, '192.168.1.50', reason: 'manda la dirección de LOCATION');
      expect(tv.id, 'lg:a1b2-c3d4');
      expect(tv.name, 'LG webOS TV');
      expect(tvFromSsdp(h, friendlyName: ' Sala ')!.name, 'Sala');
    });

    test('no confunde otros aparatos con una tele', () {
      final printer = parseSsdp('HTTP/1.1 200 OK\r\nST: upnp:rootdevice\r\nSERVER: Printer/1.0\r\nUSN: uuid:xyz\r\n\r\n');
      expect(ssdpBrand(printer), isNull);
      expect(tvFromSsdp(printer, sender: '1.2.3.4'), isNull);
    });

    test('el nombre sale de la descripción', () {
      expect(friendlyNameOf('<root><device><friendlyName>[LG] webOS TV OLED</friendlyName></device></root>'), '[LG] webOS TV OLED');
      expect(friendlyNameOf('<root/>'), isNull);
    });

    test('pregunta por UDP, oye la respuesta y suelta la tele una sola vez, con su nombre', () async {
      final responder = await RawDatagramSocket.bind(InternetAddress.loopbackIPv4, 0);
      var asked = 0;
      responder.listen((e) {
        if (e != RawSocketEvent.read) return;
        final d = responder.receive();
        if (d == null) return;
        asked++;
        // contesta dos veces cada pregunta: la tele no debe salir repetida
        responder.send(utf8.encode(reply), d.address, d.port);
        responder.send(utf8.encode(reply), d.address, d.port);
      });
      final discovery = SsdpTvDiscovery(group: InternetAddress.loopbackIPv4, port: responder.port, describe: (_) async => '<friendlyName>LG de la sala</friendlyName>');
      final found = await discovery.search(timeout: const Duration(seconds: 2)).toList();
      responder.close();
      expect(asked, greaterThanOrEqualTo(3));
      expect(found.length, 1);
      expect(found.single.name, 'LG de la sala');
      expect(found.single.host, '192.168.1.50');
    });
  });

  group('la tienda de teles', () {
    test('guarda y recupera, y descarta lo que no sirve', () async {
      SharedPreferences.setMockInitialValues({});
      final store = await PrefsTvStore.open();
      expect(store.load(), isEmpty);
      await store.save(const [TvDevice(id: 'lg:1', name: 'Sala', host: '1.2.3.4', mac: 'aa:bb:cc:dd:ee:ff', clientKey: 'K', favorites: ['netflix'])]);
      final back = (await PrefsTvStore.open()).load().single;
      expect((back.id, back.name, back.host, back.mac, back.clientKey), ('lg:1', 'Sala', '1.2.3.4', 'aa:bb:cc:dd:ee:ff', 'K'));
      expect(back.favorites, ['netflix']);
      SharedPreferences.setMockInitialValues({'tv.devices': '[{"id":"","host":"x"},{"id":"a","host":"1.1.1.1"},5]'});
      final tolerant = (await PrefsTvStore.open()).load();
      expect(tolerant.map((d) => d.id), ['a']);
      expect(tolerant.single.name, 'Televisión');
    });
  });

  group('la LG por WebSocket (contra una tele falsa)', () {
    late FakeWebOs tv;
    late int dead;
    setUp(() async {
      tv = await FakeWebOs.start();
      dead = await closedPort();
    });
    tearDown(() => tv.stop());

    LgWebosDriver driver({String? key}) => LgWebosDriver(
      TvDevice(id: 'lg:t', name: 'T', host: '127.0.0.1', clientKey: key),
      securePort: dead,
      plainPort: tv.port,
      timeout: const Duration(seconds: 2),
      pairingTimeout: const Duration(seconds: 3),
    );

    test('la plantilla de emparejamiento pide lo que hace falta y lleva la clave si ya hay', () {
      final p = lgPairing(clientKey: 'ABC');
      expect(p['client-key'], 'ABC');
      expect(p['pairingType'], 'PROMPT');
      final perms = (p['manifest']! as Map)['permissions'] as List;
      expect(perms, containsAll(['LAUNCH', 'CONTROL_AUDIO', 'CONTROL_POWER', 'READ_TV_CHANNEL_LIST', 'CONTROL_INPUT_TV']));
      final unsigned = lgPairingUnsigned()['manifest']! as Map;
      expect(unsigned.containsKey('signed'), isFalse);
      expect(unsigned['permissions'], contains('CONTROL_INPUT_TEXT'));
      expect(unsigned['permissions'], containsAll(['READ_INSTALLED_APPS', 'LAUNCH', 'CONTROL_POWER']), reason: 'sin firma se piden también los permisos de la parte firmada');
    });

    test('primero «¿Permitir?» y luego en línea, con la clave nueva, la MAC, el volumen y la app de delante', () async {
      tv.replies['ssap://com.webos.service.connectionmanager/getinfo'] = {
        'wifiInfo': {'macAddress': 'AA:BB:CC:DD:EE:FF'},
      };
      tv.replies['ssap://audio/getVolume'] = {
        'volumeStatus': {'volume': 17, 'muteStatus': true},
      };
      tv.replies['ssap://com.webos.applicationManager/getForegroundAppInfo'] = {'appId': 'netflix'};
      final d = driver();
      final links = <TvLink>[];
      d.snapshots.listen((s) => links.add(s.link));
      await d.connect();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(links, containsAllInOrder([TvLink.connecting, TvLink.pairing, TvLink.online]));
      final s = d.snapshot;
      expect((s.link, s.clientKey, s.mac, s.volume, s.muted, s.appId), (TvLink.online, 'KEY-1', 'aa:bb:cc:dd:ee:ff', 17, true, 'netflix'));
      final register = tv.received.firstWhere((m) => m['type'] == 'register');
      expect(register['id'], 'register_0');
      await d.close();
    });

    test('con clave guardada la manda al registrarse', () async {
      tv.prompt = false;
      final d = driver(key: 'VIEJA');
      await d.connect();
      final register = tv.received.firstWhere((m) => m['type'] == 'register');
      expect((register['payload']! as Map)['client-key'], 'VIEJA');
      expect(d.snapshot.link, TvLink.online);
      await d.close();
    });

    test('si la tele rechaza la firma de pruebas, vuelve a probar sin ella', () async {
      tv.registerErrors.add('403 blacklisted certificate detected');
      final d = driver();
      await d.connect();
      expect(d.snapshot.link, TvLink.online);
      final registers = [
        for (final m in tv.received)
          if (m['type'] == 'register') m,
      ];
      expect(registers.length, 2);
      expect(((registers.first['payload']! as Map)['manifest']! as Map).containsKey('signed'), isTrue);
      expect(((registers.last['payload']! as Map)['manifest']! as Map).containsKey('signed'), isFalse);
      await d.close();
    });

    test('si en la tele se pulsa «Rechazar», queda rechazado y lo dice', () async {
      tv.registerErrors.add('403 User denied access (cancel)');
      final d = driver();
      await d.connect();
      expect(d.snapshot.link, TvLink.refused);
      expect(d.snapshot.detail, contains('Rechazaste'));
      await d.close();
    });

    test('sin tele que conteste queda «sin conexión», sin colgarse', () async {
      final d = LgWebosDriver(const TvDevice(id: 'x', name: 'x', host: '127.0.0.1'), securePort: dead, plainPort: dead, timeout: const Duration(seconds: 1));
      await d.connect();
      expect(d.snapshot.link, TvLink.offline);
      expect(d.snapshot.detail, isNotEmpty);
      await d.close();
    });

    test('si la tele se apaga, pasa a «sin conexión»', () async {
      tv.prompt = false;
      final d = driver();
      await d.connect();
      await tv.connections.single.close();
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(d.snapshot.link, TvLink.offline);
      await d.close();
    });

    test('las órdenes del mando salen con su uri y su carga', () async {
      tv.prompt = false;
      final d = driver();
      await d.connect();
      await d.volumeUp();
      await d.volumeDown();
      await d.setVolume(250);
      await d.mute(true);
      await d.channelUp();
      await d.channelDown();
      await d.launch('netflix');
      await d.openChannel('c9');
      await d.switchInput('HDMI_2');
      await d.media(TvMedia.pause);
      await d.media(TvMedia.forward);
      await d.text('hola');
      await d.enter();
      await d.openUrl('http://192.168.1.2:47830/');
      await d.turnOff();
      List<Object?> sent(String uri) => [for (final m in tv.requests(uri)) m['payload']];
      expect(tv.requests('ssap://audio/volumeUp').length, 1);
      expect(tv.requests('ssap://audio/volumeDown').length, 1);
      expect(sent('ssap://audio/setVolume'), [
        {'volume': 100},
      ], reason: 'el volumen se recorta a 100');
      expect(sent('ssap://audio/setMute'), [
        {'mute': true},
      ]);
      expect(tv.requests('ssap://tv/channelUp').length, 1);
      expect(tv.requests('ssap://tv/channelDown').length, 1);
      expect(sent('ssap://system.launcher/launch'), [
        {'id': 'netflix'},
      ]);
      expect(sent('ssap://tv/openChannel'), [
        {'channelId': 'c9'},
      ]);
      expect(sent('ssap://tv/switchInput'), [
        {'inputId': 'HDMI_2'},
      ]);
      expect(tv.requests('ssap://media.controls/pause').length, 1);
      expect(tv.requests('ssap://media.controls/fastForward').length, 1);
      expect(sent('ssap://com.webos.service.ime/insertText'), [
        {'text': 'hola', 'replace': 0},
      ]);
      expect(tv.requests('ssap://com.webos.service.ime/sendEnterKey').length, 1);
      expect(sent('ssap://system.launcher/open'), [
        {'target': 'http://192.168.1.2:47830/'},
      ]);
      expect(tv.requests('ssap://system/turnOff').length, 1);
      await d.close();
    });

    test('las listas de apps, canales y entradas se leen de lo que la tele contesta', () async {
      tv.prompt = false;
      tv.replies['ssap://com.webos.applicationManager/listLaunchPoints'] = {
        'launchPoints': [
          {'id': 'netflix', 'title': 'Netflix'},
          {'id': 'youtube.leanback.v4', 'title': 'YouTube'},
          {'id': 'sin-titulo', 'title': ''},
          {'title': 'sin id'},
        ],
      };
      tv.replies['ssap://tv/getChannelList'] = {
        'channelList': [
          {'channelId': 'c1', 'channelNumber': '7', 'channelName': 'Siete'},
        ],
      };
      tv.replies['ssap://tv/getExternalInputList'] = {
        'devices': [
          {'id': 'HDMI_1', 'label': 'HDMI 1'},
        ],
      };
      final d = driver();
      await d.connect();
      expect((await d.apps()).map((a) => (a.id, a.name)), [('netflix', 'Netflix'), ('youtube.leanback.v4', 'YouTube')]);
      final ch = (await d.channels()).single;
      expect((ch.id, ch.number, ch.name), ('c1', '7', 'Siete'));
      expect((await d.inputs()).single.label, 'HDMI 1');
      await d.close();
    });

    test('si la tele niega listLaunchPoints (401) prueba listApps; si niega las dos, el fallo dice «denied»', () async {
      tv.prompt = false;
      tv.errors['ssap://com.webos.applicationManager/listLaunchPoints'] = '401 insufficient permissions';
      tv.replies['ssap://com.webos.applicationManager/listApps'] = {
        'apps': [
          {'id': 'netflix', 'title': 'Netflix', 'visible': true},
          {'id': 'oculta', 'title': 'Oculta', 'visible': false},
        ],
      };
      final d = driver();
      await d.connect();
      expect((await d.apps()).map((a) => a.id), ['netflix']);
      tv.errors['ssap://com.webos.applicationManager/listApps'] = '401 insufficient permissions';
      await expectLater(d.apps(), throwsA(isA<TvException>().having((e) => e.denied, 'denied', isTrue)));
      await d.close();
    });

    test('un error de la tele llega como TvException, no como cuelgue', () async {
      tv.prompt = false;
      tv.errors['ssap://tv/channelUp'] = '404 no such service';
      tv.replies['ssap://audio/volumeUp'] = {'returnValue': false, 'errorText': 'sin permiso'};
      final d = driver();
      await d.connect();
      await expectLater(d.channelUp(), throwsA(isA<TvException>()));
      await expectLater(d.volumeUp(), throwsA(isA<TvException>().having((e) => e.message, 'message', 'sin permiso')));
      await d.close();
    });

    test('las flechas, OK, Atrás e Inicio van por el socket de puntero', () async {
      tv.prompt = false;
      tv.replies['ssap://com.webos.service.networkinput/getPointerInputSocket'] = {'socketPath': 'ws://127.0.0.1:${tv.port}/pointer'};
      final d = driver();
      await d.connect();
      await d.button(TvButton.up);
      await d.button(TvButton.enter);
      await d.button(TvButton.home);
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(tv.pointer, ['type:button\nname:UP\n\n', 'type:button\nname:ENTER\n\n', 'type:button\nname:HOME\n\n']);
      expect(tv.requests('ssap://com.webos.service.networkinput/getPointerInputSocket').length, 1, reason: 'abre el socket una sola vez');
      await d.close();
    });
  });

  group('el mando (TvController)', () {
    Future<void> tick() => Future<void>.delayed(const Duration(milliseconds: 20));

    test('al abrir conecta, aprende la clave y la MAC y las guarda; carga las apps', () async {
      final driver = FakeTvDriver(mac: 'aa:bb:cc:dd:ee:ff', clientKey: 'CLAVE');
      final saved = <TvDevice>[];
      final c = TvController(lgTv, driverFactory: (_) => driver, onDevice: saved.add);
      c.attach();
      await tick();
      expect(c.online, isTrue);
      expect((saved.single.clientKey, saved.single.mac), ('CLAVE', 'aa:bb:cc:dd:ee:ff'));
      expect(c.apps.map((a) => a.name), ['Netflix', 'YouTube', 'Spotify']);
      c.dispose();
    });

    test('si la tele niega las apps (401), se olvida la clave y se empareja otra vez, con las apps de siempre mientras tanto', () async {
      final first = FakeTvDriver(clientKey: 'POCOS-PERMISOS')..appsError = const TvException('La tele no dio permiso (401 insufficient permissions)', denied: true);
      final second = FakeTvDriver(clientKey: 'CLAVE-NUEVA');
      final seen = <String?>[];
      final saved = <TvDevice>[];
      final c = TvController(
        const TvDevice(id: 'lg:sala', name: 'LG', host: '192.168.1.50', clientKey: 'POCOS-PERMISOS'),
        driverFactory: (d) {
          seen.add(d.clientKey);
          return seen.length == 1 ? first : second;
        },
        onDevice: saved.add,
      );
      c.attach();
      await Future<void>.delayed(const Duration(milliseconds: 100));
      expect(seen, ['POCOS-PERMISOS', null], reason: 'la segunda vez se conecta sin clave, para que la tele pregunte otra vez');
      expect(first.closed, isTrue);
      expect(saved.last.clientKey, 'CLAVE-NUEVA');
      expect(c.apps.map((a) => a.name), ['Netflix', 'YouTube', 'Spotify']);
      expect(second.appsAsked, greaterThan(0));
      c.dispose();
    });

    test('si aun así no deja leer las apps, salen las de siempre y no se repite el emparejamiento', () async {
      var made = 0;
      final c = TvController(
        lgTv,
        driverFactory: (_) {
          made++;
          return FakeTvDriver()..appsError = const TvException('401 insufficient permissions', denied: true);
        },
      );
      c.attach();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(made, 2, reason: 'un solo reemparejamiento');
      expect(c.apps.map((a) => a.name), containsAll(['Netflix', 'YouTube', 'Spotify']));
      c.dispose();
    });

    test('las órdenes llegan a la tele; con la tele sin conexión no se manda nada', () async {
      final driver = FakeTvDriver();
      final c = TvController(lgTv, driverFactory: (_) => driver);
      c.attach();
      await tick();
      await c.volumeUp();
      await c.toggleMute();
      await c.button(TvButton.left);
      await c.launch('netflix');
      await c.media(TvMedia.pause);
      expect(driver.calls, ['connect', 'vol+', 'mute=true', 'btn:left', 'launch:netflix', 'media:pause']);
      driver.emit(const TvSnapshot(link: TvLink.offline));
      await tick();
      await c.volumeDown();
      expect(driver.calls.contains('vol-'), isFalse);
      c.dispose();
    });

    test('el dial: sube o baja el volumen y, tocado el centro, los canales', () async {
      final driver = FakeTvDriver();
      final c = TvController(lgTv, driverFactory: (_) => driver);
      c.attach();
      await tick();
      c.turnDial(2);
      c.turnDial(-1);
      c.cycleDial();
      c.turnDial(1);
      c.turnDial(-2);
      await tick();
      expect(driver.calls.skip(1), ['vol+', 'vol+', 'vol-', 'ch+', 'ch-', 'ch-']);
      c.dispose();
    });

    test('encender: manda Wake-on-LAN a la MAC y sigue probando a conectar', () async {
      final waker = FakeWaker();
      var made = 0;
      final c = TvController(
        lgTv.copyWith(mac: 'aa:bb:cc:dd:ee:ff'),
        driverFactory: (_) {
          made++;
          return FakeTvDriver(link: made < 2 ? TvLink.offline : TvLink.online);
        },
        waker: waker,
        retryDelays: const [Duration(milliseconds: 30)],
      );
      c.attach();
      await tick();
      expect(c.online, isFalse);
      await c.togglePower();
      expect(waker.woken, ['aa:bb:cc:dd:ee:ff', 'aa:bb:cc:dd:ee:ff', 'aa:bb:cc:dd:ee:ff']);
      await Future<void>.delayed(const Duration(milliseconds: 200));
      expect(c.online, isTrue, reason: 'al reintentar, la tele ya contesta');
      expect(c.waking, isFalse);
      c.dispose();
    });

    test('sin MAC dice cómo aprenderla y no manda nada', () async {
      final waker = FakeWaker();
      final c = TvController(lgTv, driverFactory: (_) => FakeTvDriver(link: TvLink.offline), waker: waker);
      c.attach();
      await tick();
      await c.powerOn();
      expect(waker.woken, isEmpty);
      expect(c.note, contains('Enciéndela'));
      c.dispose();
    });

    test('apagar la manda a la tele; el interruptor apaga si está en línea', () async {
      final driver = FakeTvDriver();
      final c = TvController(lgTv, driverFactory: (_) => driver);
      c.attach();
      await tick();
      await c.togglePower();
      expect(driver.calls.last, 'off');
      c.dispose();
    });

    test('las favoritas salen primero y se recuerdan', () async {
      final saved = <TvDevice>[];
      final c = TvController(lgTv, driverFactory: (_) => FakeTvDriver(), onDevice: saved.add);
      c.attach();
      await tick();
      c.toggleFavorite('spotify-beehive');
      expect(c.orderedApps.map((a) => a.id).first, 'spotify-beehive');
      expect(saved.last.favorites, ['spotify-beehive']);
      c.toggleFavorite('spotify-beehive');
      expect(c.orderedApps.first.id, 'netflix');
      c.dispose();
    });

    test('si no conecta, reintenta con esperas; al soltar queda en reposo', () async {
      var made = 0;
      final c = TvController(
        lgTv,
        driverFactory: (_) {
          made++;
          return FakeTvDriver(link: made == 1 ? TvLink.offline : TvLink.online);
        },
        retryDelays: const [Duration(milliseconds: 20)],
      );
      c.attach();
      await Future<void>.delayed(const Duration(milliseconds: 150));
      expect(made, greaterThanOrEqualTo(2));
      expect(c.online, isTrue);
      c.detach();
      await tick();
      expect(c.snapshot.link, TvLink.idle);
      c.dispose();
    });
  });

  group('las teles de la casa (TvDirectory)', () {
    test('busca, suma las que aparecen y recuerda en la tienda; las conocidas quedan aunque no contesten', () async {
      final store = MemoryTvStore()..devices = [lgTv.copyWith(clientKey: 'K', mac: 'aa:bb:cc:dd:ee:ff')];
      final discovery = FakeTvDiscovery([const TvDevice(id: 'lg:cuarto', name: 'LG del cuarto', host: '192.168.1.60')]);
      final dir = TvDirectory(discovery: discovery, store: store);
      expect(dir.devices.map((d) => d.id), ['lg:sala']);
      await dir.search();
      expect(dir.devices.map((d) => d.id), ['lg:sala', 'lg:cuarto']);
      expect(dir.isFound('lg:cuarto'), isTrue);
      expect(dir.isFound('lg:sala'), isFalse, reason: 'recordada pero no contestó: apagada o en otra red');
      expect(store.devices.length, 2);
      expect(dir.searching, isFalse);
      dir.dispose();
    });

    test('si una conocida cambia de dirección, se actualiza sin perder su clave', () async {
      final store = MemoryTvStore()..devices = [lgTv.copyWith(clientKey: 'K', favorites: ['netflix'])];
      final dir = TvDirectory(discovery: FakeTvDiscovery([const TvDevice(id: 'lg:sala', name: 'LG webOS TV', host: '192.168.1.77')]), store: store);
      await dir.search();
      final tv = dir.byId('lg:sala')!;
      expect((tv.host, tv.clientKey, tv.name), ('192.168.1.77', 'K', 'LG de la sala'));
      expect(tv.favorites, ['netflix']);
      expect(dir.isFound('lg:sala'), isTrue);
      dir.dispose();
    });

    test('olvidar una tele la quita de la tienda', () async {
      final store = MemoryTvStore()..devices = [lgTv];
      final dir = TvDirectory(discovery: FakeTvDiscovery(), store: store);
      dir.forget('lg:sala');
      expect(dir.devices, isEmpty);
      expect(store.devices, isEmpty);
      dir.dispose();
    });
  });
}
