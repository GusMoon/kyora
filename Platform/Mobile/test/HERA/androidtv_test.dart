/// El controlador de Google TV (TCL) contra una tele falsa con TLS de verdad en esta máquina: emparejar con código, mandar teclas y
/// volver a entrar sin código.
library;

import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/tv/androidtv_driver.dart';
import 'package:kyora_mobile/KYORA/data/tv/androidtv_identity.dart';
import 'package:kyora_mobile/KYORA/data/tv/lg_webos_driver.dart' show TvException;
import 'package:kyora_mobile/KYORA/data/tv/protobuf.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_device.dart';
import 'package:kyora_mobile/KYORA/data/tv/tv_discovery.dart';

/// La tele: dos puertos TLS que contestan como una Google TV.
class FakeGoogleTv {
  FakeGoogleTv(this.identity, this.clientCert);

  final TvIdentity identity;

  /// El certificado del móvil (la tele real lo ve en la conexión; aquí se le dice).
  final Uint8List clientCert;

  late final SecureServerSocket pairing, remote;
  final keys = <int>[];
  final links = <String>[];
  final pongs = <int>[];
  int pairings = 0;
  SecureSocket? session;

  static const code4 = 'BEEF';

  /// El código que se ve en la pantalla: el principio del resultado y cuatro letras.
  late final String code = () {
    final server = derOfPem(identity.cert);
    for (var first = 0; first < 256; first++) {
      final candidate = '${first.toRadixString(16).padLeft(2, '0')}$code4'.toUpperCase();
      if (pairingSecret(code: candidate, clientCert: clientCert, serverCert: server) != null) return candidate;
    }
    throw StateError('sin código');
  }();

  Future<void> start() async {
    final context = SecurityContext()
      ..useCertificateChainBytes(utf8.encode(identity.cert))
      ..usePrivateKeyBytes(utf8.encode(identity.key));
    pairing = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context);
    remote = await SecureServerSocket.bind(InternetAddress.loopbackIPv4, 0, context);
    pairing.listen(_pair);
    remote.listen(_remote);
  }

  void _pair(SecureSocket socket) {
    final reader = FrameReader();
    socket.listen((data) {
      for (final raw in reader.add(data)) {
        final message = ProtoRead(raw);
        Proto reply(int field, [Proto? value]) => Proto()
          ..number(1, 2)
          ..number(2, 200)
          ..message(field, value ?? Proto());
        if (message.has(10)) socket.add(frame(reply(11)));
        if (message.has(20)) socket.add(frame(reply(20)));
        if (message.has(30)) socket.add(frame(reply(31)));
        if (message.has(40)) {
          final expected = pairingSecret(code: code, clientCert: clientCert, serverCert: derOfPem(identity.cert))!;
          if (base64.encode(message.message(40).bytes(1)) == base64.encode(expected)) {
            pairings++;
            socket.add(frame(reply(41, Proto()..bytes(1, expected))));
          }
        }
      }
    }, onError: (Object _) {});
  }

  void _remote(SecureSocket socket) {
    session = socket;
    final reader = FrameReader();
    socket.add(frame(Proto()..message(1, Proto()..number(1, 615))));
    socket.listen((data) {
      for (final raw in reader.add(data)) {
        final message = ProtoRead(raw);
        if (message.has(1)) socket.add(frame(Proto()..message(2, Proto())));
        if (message.has(2)) {
          socket.add(frame(Proto()..message(40, Proto()..number(1, 1))));
          socket.add(
            frame(
              Proto()..message(
                50,
                Proto()
                  ..number(6, 50)
                  ..number(7, 10),
              ),
            ),
          );
          socket.add(frame(Proto()..message(8, Proto()..number(1, 77))));
        }
        if (message.has(9)) pongs.add(message.message(9).number(1));
        if (message.has(10)) keys.add(message.message(10).number(1));
        if (message.has(90)) links.add(message.message(90).text(1));
      }
    }, onError: (Object _) {});
  }

  Future<void> stop() async {
    session?.destroy();
    await pairing.close();
    await remote.close();
  }
}

Future<void> until(bool Function() done) async {
  for (var i = 0; i < 200 && !done(); i++) {
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
  expect(done(), isTrue);
}

void main() {
  late TvIdentity phone;
  late FakeGoogleTv tv;

  setUpAll(() async {
    phone = TvIdentity.create();
    tv = FakeGoogleTv(TvIdentity.create(), derOfPem(phone.cert));
    await tv.start();
  });
  tearDownAll(() => tv.stop());

  AndroidTvDriver driver({String? key}) => AndroidTvDriver(
    TvDevice(id: 'androidtv:tcl', name: 'TCL', host: '127.0.0.1', brand: 'androidtv', clientKey: key),
    newIdentity: () async => phone,
    remotePort: tv.remote.port,
    pairingPort: tv.pairing.port,
  );

  test('empareja con el código y después manda teclas, enlaces y contesta a la tele', () async {
    final control = driver();
    await control.connect();
    expect(control.snapshot.link, TvLink.code);

    await expectLater(control.submitCode('zz'), throwsA(isA<TvException>()));
    expect(control.snapshot.link, TvLink.code);

    await control.submitCode(tv.code.toLowerCase());
    expect(control.snapshot.link, TvLink.online);
    expect(tv.pairings, 1);
    expect(TvIdentity.decode(control.snapshot.clientKey)?.cert, phone.cert);
    await until(() => control.snapshot.volume == 20 && tv.pongs.contains(77));

    await control.button(TvButton.enter);
    await control.volumeUp();
    await control.launch('https://www.youtube.com');
    await until(() => tv.keys.length >= 2 && tv.links.isNotEmpty);
    expect(tv.keys, [AndroidKey.center, AndroidKey.volumeUp]);
    expect(tv.links, ['https://www.youtube.com']);

    tv.keys.clear();
    await control.text('hi', replace: true);
    await control.text('h', replace: true);
    await until(() => tv.keys.length == 3);
    expect(tv.keys, [keyOfChar('h'), keyOfChar('i'), AndroidKey.del]);
    await control.close();
  });

  test('ya emparejada entra sin código', () async {
    final control = driver(key: phone.encode());
    await control.connect();
    expect(control.snapshot.link, TvLink.online);
    expect(tv.pairings, 1);
    await control.close();
  });

  test('sin tele queda sin conexión', () async {
    final control = AndroidTvDriver(
      TvDevice(id: 'androidtv:x', name: 'TCL', host: '127.0.0.1', brand: 'androidtv', clientKey: phone.encode()),
      remotePort: 1,
      pairingPort: 1,
      timeout: const Duration(seconds: 2),
    );
    await control.connect();
    expect(control.snapshot.link, TvLink.offline);
    await control.close();
  });

  test('lee la respuesta mDNS de una Google TV', () {
    List<int> name(String value) => [
      for (final label in value.split('.')) ...[label.length, ...ascii.encode(label)],
      0,
    ];
    List<int> record(String owner, int type, List<int> data) => [...name(owner), 0, type, 0, 1, 0, 0, 0, 120, data.length >> 8, data.length & 0xff, ...data];
    const instance = 'SalaTCL._androidtvremote2._tcp.local';
    final packet = [
      0, 0, 0x84, 0, 0, 0, 0, 1, 0, 0, 0, 2,
      ...record(androidTvService, 12, name(instance)),
      ...record(instance, 33, [0, 0, 0, 0, 0x19, 0x42, ...name('tcl.local')]),
      ...record('tcl.local', 1, [192, 168, 1, 60]),
    ];
    final found = tvsFromMdns(packet, sender: '10.0.0.1').single;
    expect((found.name, found.host, found.brand), ('SalaTCL', '192.168.1.60', 'androidtv'));
    expect(tvsFromMdns(mdnsQuery(androidTvService), sender: '10.0.0.1'), isEmpty);
    expect(tvsFromMdns([1, 2, 3], sender: '10.0.0.1'), isEmpty);
  });
}
