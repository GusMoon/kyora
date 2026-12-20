/// El mando de una **Google TV / Android TV** (TCL, Sony, Philips…) con el protocolo «Android TV Remote v2», el mismo que usa la app
/// de Google TV. Son dos puertos cifrados:
///
/// - **6467, emparejar** (solo la primera vez): la tele enseña un código de 6 letras y números que se escribe en el móvil
///   ([TvDriver.submitCode]). Desde entonces reconoce el certificado del móvil.
/// - **6466, mandar**: teclas, texto, abrir apps. La tele pregunta cada pocos segundos si seguimos ahí.
///
/// El protocolo no está publicado por Google (se conoce por ingeniería inversa). No da la lista de apps, de canales ni de entradas.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'androidtv_identity.dart';
import 'lg_webos_driver.dart' show TvException;
import 'protobuf.dart';
import 'tv_device.dart';
import 'tv_driver.dart';

/// Los códigos de tecla de Android que se usan.
abstract final class AndroidKey {
  static const home = 3, back = 4, up = 19, down = 20, left = 21, right = 22, center = 23, volumeUp = 24, volumeDown = 25, power = 26;
  static const enter = 66, del = 67, menu = 82, playPause = 85, stop = 86, rewind = 89, forward = 90, play = 126, pause = 127;
  static const mute = 164, info = 165, channelUp = 166, channelDown = 167, tvInput = 178;
}

/// La tecla que escribe ese carácter (`null` si no hay una sola tecla para él).
int? keyOfChar(String char) {
  final c = char.toLowerCase().codeUnitAt(0);
  if (c >= 0x61 && c <= 0x7a) return 29 + c - 0x61;
  if (c >= 0x30 && c <= 0x39) return 7 + c - 0x30;
  return const {' ': 62, ',': 55, '.': 56, '-': 69, '/': 76, "'": 75, '@': 77, '=': 70, ';': 74}[char];
}

/// Lo que se le dice a la tele que sabemos hacer (teclas, texto, encendido, volumen, abrir apps).
const _features = 622;

/// El nombre con el que el móvil sale en la tele al emparejar.
const _clientName = 'Kyora';

enum _Open { ready, rejected, unreachable }

class AndroidTvDriver implements TvDriver {
  AndroidTvDriver(
    this.device, {
    Future<TvIdentity> Function()? newIdentity,
    this.remotePort = 6466,
    this.pairingPort = 6467,
    this.timeout = const Duration(seconds: 6),
    this.silence = const Duration(seconds: 17),
  }) : _newIdentity = newIdentity ?? TvIdentity.generate;

  final TvDevice device;
  final Future<TvIdentity> Function() _newIdentity;
  final int remotePort;
  final int pairingPort;
  final Duration timeout;

  /// Si la tele no dice nada en este rato, la conexión se da por muerta (ella pregunta cada 5 segundos).
  final Duration silence;

  final _controller = StreamController<TvSnapshot>.broadcast();
  TvSnapshot _snapshot = const TvSnapshot();

  SecureSocket? _remote;
  StreamSubscription<List<int>>? _remoteSub;
  Timer? _silenceTimer;

  SecureSocket? _pairingSocket;
  StreamIterator<List<int>>? _pairingFrames;
  TvIdentity? _identity;
  bool _closed = false;

  int _volumeMax = 0;
  int _imeCounter = 0;
  int _fieldCounter = 0;
  bool _imeActive = false;

  /// Lo que se ha escrito en la caja de texto de la tele (para poder cambiarlo o borrarlo).
  String _typed = '';

  @override
  Stream<TvSnapshot> get snapshots => _controller.stream;

  @override
  TvSnapshot get snapshot => _snapshot;

  @override
  String? get screenShareAppId => null;

  void _set(TvSnapshot next) {
    _snapshot = next;
    if (!_closed) _controller.add(next);
  }

  SecurityContext _context(TvIdentity identity) => SecurityContext()
    ..useCertificateChainBytes(utf8.encode(identity.cert))
    ..usePrivateKeyBytes(utf8.encode(identity.key));

  Future<SecureSocket> _socket(int port, TvIdentity identity) =>
      SecureSocket.connect(device.host, port, context: _context(identity), onBadCertificate: (_) => true, timeout: timeout);

  // ── conectar ────────────────────────────────────────────────────────────────

  @override
  Future<void> connect() async {
    _set(const TvSnapshot(link: TvLink.connecting));
    final stored = TvIdentity.decode(device.clientKey);
    if (stored != null) {
      final result = await _openRemote(stored);
      if (result == _Open.ready || _closed) return;
      if (result == _Open.unreachable) return _offline();
      // la tele ya no reconoce este móvil: se empareja otra vez
    }
    await _startPairing(stored);
  }

  void _offline() => _set(const TvSnapshot(link: TvLink.offline, detail: 'La tele no contesta. ¿Está encendida y en la misma Wi-Fi?'));

  Future<_Open> _openRemote(TvIdentity identity) async {
    final SecureSocket socket;
    try {
      socket = await _socket(remotePort, identity);
    } on TlsException {
      return _Open.rejected;
    } on Object {
      return _Open.unreachable;
    }
    if (_closed) {
      socket.destroy();
      return _Open.unreachable;
    }
    _remote = socket;
    _identity = identity;
    final ready = Completer<_Open>();
    final reader = FrameReader();
    void gone() {
      _silenceTimer?.cancel();
      if (!ready.isCompleted) {
        ready.complete(_Open.rejected);
      } else if (_remote == socket) {
        _offline();
      }
      socket.destroy();
    }

    _remoteSub = socket.listen(
      (data) {
        for (final message in reader.add(data)) {
          _heard(socket);
          _onRemote(ProtoRead(message), ready);
        }
      },
      onError: (Object _) => gone(),
      onDone: gone,
    );
    // lo que se escribe en un socket que se está cerrando no debe tumbar la app
    unawaited(socket.done.then((_) {}, onError: (Object _) {}));
    final result = await ready.future.timeout(timeout, onTimeout: () => _Open.unreachable);
    if (result != _Open.ready) {
      _remote = null;
      socket.destroy();
    }
    return result;
  }

  void _heard(SecureSocket socket) {
    _silenceTimer?.cancel();
    _silenceTimer = Timer(silence, () {
      if (_remote != socket) return;
      socket.destroy();
      _remote = null;
      _offline();
    });
  }

  void _onRemote(ProtoRead message, Completer<_Open> ready) {
    if (message.has(1)) {
      // la tele se presenta: se contesta qué sabemos hacer y quiénes somos
      _send(
        Proto()..message(
          1,
          Proto()
            ..number(1, _features)
            ..message(
              2,
              Proto()
                ..number(3, 1)
                ..text(4, '1')
                ..text(5, 'atvremote')
                ..text(6, '1.0.0'),
            ),
        ),
      );
    }
    if (message.has(2)) _send(Proto()..message(2, Proto()..number(1, _features)));
    if (message.has(8)) _send(Proto()..message(9, Proto()..number(1, message.message(8).number(1))));
    if (message.has(40)) {
      if (!ready.isCompleted) ready.complete(_Open.ready);
      _set(_snapshot.copyWith(link: TvLink.online, clientKey: _identity?.encode(), detail: ''));
    }
    if (message.has(50)) {
      final volume = message.message(50);
      _volumeMax = volume.number(6);
      final level = volume.number(7);
      _set(_snapshot.copyWith(volume: _volumeMax > 0 ? (level * 100 / _volumeMax).round() : level, muted: volume.number(8) == 1));
    }
    if (message.has(20)) {
      final app = message.message(20).message(1).text(12);
      if (app.isNotEmpty) _set(_snapshot.copyWith(appId: app));
    }
    if (message.has(21)) {
      final edit = message.message(21);
      _imeCounter = edit.number(1);
      _fieldCounter = edit.number(2);
      _imeActive = true;
    }
  }

  void _send(Proto message) {
    final socket = _remote;
    if (socket == null) throw const TvException('Se perdió la conexión con la tele.');
    socket.add(frame(message));
  }

  // ── emparejar ───────────────────────────────────────────────────────────────

  Proto _pairingMessage(int field, Proto value) => Proto()
    ..number(1, 2)
    ..number(2, 200)
    ..message(field, value);

  Proto _encoding() => Proto()
    ..number(1, 3) // hexadecimal
    ..number(2, 6);

  Future<ProtoRead> _expect(int field) async {
    final frames = _pairingFrames!;
    if (!await frames.moveNext().timeout(timeout)) throw const TvException('La tele cerró el emparejamiento.');
    final message = ProtoRead(frames.current as dynamic);
    if (message.number(2) != 200 || !message.has(field)) throw const TvException('La tele no aceptó el emparejamiento.');
    return message;
  }

  Future<void> _startPairing(TvIdentity? stored) async {
    try {
      final identity = stored ?? await _newIdentity();
      if (_closed) return;
      final socket = await _socket(pairingPort, identity);
      if (_closed) {
        socket.destroy();
        return;
      }
      _identity = identity;
      _pairingSocket = socket;
      unawaited(socket.done.then((_) {}, onError: (Object _) {}));
      final reader = FrameReader();
      _pairingFrames = StreamIterator(socket.expand(reader.add));
      socket.add(
        frame(
          _pairingMessage(
            10,
            Proto()
              ..text(1, 'atvremote')
              ..text(2, _clientName),
          ),
        ),
      );
      await _expect(11);
      socket.add(
        frame(
          _pairingMessage(
            20,
            Proto()
              ..message(1, _encoding())
              ..number(3, 1),
          ),
        ),
      );
      await _expect(20);
      socket.add(
        frame(
          _pairingMessage(
            30,
            Proto()
              ..message(1, _encoding())
              ..number(2, 1),
          ),
        ),
      );
      await _expect(31);
      _set(const TvSnapshot(link: TvLink.code));
    } on TvException catch (e) {
      _endPairing();
      _set(TvSnapshot(link: TvLink.refused, detail: e.message));
    } on Object {
      _endPairing();
      _offline();
    }
  }

  @override
  Future<void> submitCode(String code) async {
    final socket = _pairingSocket, identity = _identity;
    if (socket == null || identity == null) throw const TvException('No hay ningún código pendiente. Vuelve a conectar.');
    final secret = pairingSecret(code: code, clientCert: derOfPem(identity.cert), serverCert: socket.peerCertificate!.der);
    // mal escrito: la tele sigue enseñando el mismo código, se puede volver a intentar
    if (secret == null) throw const TvException('Ese código no coincide con el de la tele.');
    try {
      socket.add(frame(_pairingMessage(40, Proto()..bytes(1, secret))));
      await _expect(41);
    } on Object {
      _endPairing();
      _set(const TvSnapshot(link: TvLink.refused, detail: 'El código caducó o la tele no lo aceptó. Vuelve a intentarlo.'));
      return;
    }
    _endPairing();
    _set(const TvSnapshot(link: TvLink.connecting));
    var result = await _openRemote(identity);
    if (result != _Open.ready && !_closed) {
      // a veces la tele tarda un momento en dar por bueno el certificado
      await Future<void>.delayed(const Duration(seconds: 1));
      result = await _openRemote(identity);
    }
    if (result != _Open.ready && !_closed) _set(const TvSnapshot(link: TvLink.offline, detail: 'Emparejada, pero no contesta. Pulsa Reintentar.'));
  }

  void _endPairing() {
    final frames = _pairingFrames;
    _pairingFrames = null;
    if (frames != null) unawaited(Future<void>.value(frames.cancel()));
    _pairingSocket?.destroy();
    _pairingSocket = null;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _silenceTimer?.cancel();
    _endPairing();
    unawaited(_remoteSub?.cancel());
    _remote?.destroy();
    _remote = null;
    await _controller.close();
  }

  // ── mandar ──────────────────────────────────────────────────────────────────

  Future<void> _key(int code) async => _send(
    Proto()..message(
      10,
      Proto()
        ..number(1, code)
        ..number(2, 3), // pulsación corta
    ),
  );

  @override
  Future<void> turnOff() => _key(AndroidKey.power);
  @override
  Future<void> volumeUp() => _key(AndroidKey.volumeUp);
  @override
  Future<void> volumeDown() => _key(AndroidKey.volumeDown);

  @override
  Future<void> setVolume(int value) async {
    final current = _snapshot.volume;
    if (current == null || _volumeMax <= 0) return;
    final steps = ((value - current) * _volumeMax / 100).round();
    for (var i = 0; i < steps.abs(); i++) {
      await _key(steps > 0 ? AndroidKey.volumeUp : AndroidKey.volumeDown);
    }
  }

  @override
  Future<void> mute(bool on) async {
    if (on != _snapshot.muted) await _key(AndroidKey.mute);
  }

  @override
  Future<void> channelUp() => _key(AndroidKey.channelUp);
  @override
  Future<void> channelDown() => _key(AndroidKey.channelDown);

  @override
  Future<List<TvApp>> apps() async => commonTvApps('androidtv');

  @override
  Future<void> launch(String appId) async => _send(Proto()..message(90, Proto()..text(1, appId)));

  @override
  Future<List<TvChannel>> channels() async => throw const TvException('Esta tele no dice qué canales tiene.');

  @override
  Future<void> openChannel(String channelId) async => throw const TvException('Esta tele no permite saltar a un canal desde el móvil.');

  @override
  Future<List<TvInput>> inputs() async => const [TvInput(id: 'tv-input', label: 'Elegir entrada en la tele')];

  @override
  Future<void> switchInput(String inputId) => _key(AndroidKey.tvInput);

  @override
  Future<void> button(TvButton button) => _key(switch (button) {
    TvButton.up => AndroidKey.up,
    TvButton.down => AndroidKey.down,
    TvButton.left => AndroidKey.left,
    TvButton.right => AndroidKey.right,
    TvButton.enter => AndroidKey.center,
    TvButton.back => AndroidKey.back,
    TvButton.home => AndroidKey.home,
    TvButton.menu => AndroidKey.menu,
    TvButton.exit => AndroidKey.back,
    TvButton.info => AndroidKey.info,
  });

  @override
  Future<void> media(TvMedia action) => _key(switch (action) {
    TvMedia.play => AndroidKey.play,
    TvMedia.pause => AndroidKey.pause,
    TvMedia.stop => AndroidKey.stop,
    TvMedia.rewind => AndroidKey.rewind,
    TvMedia.forward => AndroidKey.forward,
  });

  @override
  Future<void> text(String text, {bool replace = false}) async {
    var common = 0;
    if (replace) {
      while (common < _typed.length && common < text.length && _typed[common] == text[common]) {
        common++;
      }
      for (var i = common; i < _typed.length; i++) {
        await _key(AndroidKey.del);
      }
      _typed = text;
      await _type(text.substring(common));
    } else {
      _typed += text;
      await _type(text);
    }
  }

  Future<void> _type(String text) async {
    if (text.isEmpty) return;
    // con una caja de texto de Android abierta se manda el texto entero (acentos, eñes); si no, tecla a tecla
    if (_imeActive) {
      _send(
        Proto()..message(
          21,
          Proto()
            ..number(1, _imeCounter)
            ..number(2, _fieldCounter)
            ..message(
              3,
              Proto()
                ..number(1, 1)
                ..message(
                  2,
                  Proto()
                    ..number(1, text.length - 1)
                    ..number(2, text.length - 1)
                    ..text(3, text),
                ),
            ),
        ),
      );
      return;
    }
    const plain = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n'};
    for (final char in text.split('')) {
      final code = keyOfChar(plain[char.toLowerCase()] ?? char);
      if (code != null) await _key(code);
    }
  }

  @override
  Future<void> enter() async {
    _typed = '';
    await _key(AndroidKey.enter);
  }

  @override
  Future<void> openUrl(String url) => launch(url);
}
