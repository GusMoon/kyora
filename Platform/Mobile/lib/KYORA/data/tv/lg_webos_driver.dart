/// El controlador de las LG con webOS: habla SSAP, el protocolo de «segunda pantalla» de la tele, por un WebSocket (`wss://IP:3001` en las
/// teles nuevas, `ws://IP:3000` en las viejas).
///
/// - La primera vez la tele pregunta «¿Permitir?» en su pantalla y devuelve una **clave** que se guarda: después conecta sin preguntar.
/// - Las órdenes son `request {uri: ssap://…}`; el volumen y la app de delante son suscripciones (la tele avisa cuando cambian).
/// - Las flechas, OK, Atrás e Inicio van por un segundo WebSocket, el «socket de puntero», con mensajes `type:button\nname:UP\n\n`.
/// - Aprende la MAC (`connectionmanager/getinfo`) para poder encenderla después con Wake-on-LAN.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'lg_pairing.dart';
import 'tv_device.dart';
import 'tv_driver.dart';

/// Algo que la tele respondió mal o no respondió.
class TvException implements Exception {
  const TvException(this.message, {this.denied = false});

  final String message;

  /// La tele dijo «401 insufficient permissions»: el móvil se emparejó con menos permisos de los que hacen falta.
  final bool denied;

  @override
  String toString() => 'TvException($message)';
}

class LgWebosDriver implements TvDriver {
  LgWebosDriver(
    this.device, {
    this.securePort = 3001,
    this.plainPort = 3000,
    this.timeout = const Duration(seconds: 4),
    this.requestTimeout = const Duration(seconds: 8),
    this.pairingTimeout = const Duration(seconds: 60),
  });

  final TvDevice device;
  final int securePort, plainPort;

  /// Lo que se espera para abrir el socket.
  final Duration timeout;

  /// Lo que se espera la respuesta a una orden.
  final Duration requestTimeout;

  /// Lo que se espera a que alguien pulse «Permitir» en la tele.
  final Duration pairingTimeout;

  final _snapshots = StreamController<TvSnapshot>.broadcast();
  TvSnapshot _snapshot = const TvSnapshot();
  WebSocket? _socket;
  HttpClient? _client;
  bool _secure = false;
  WebSocket? _pointer;
  Future<WebSocket?>? _pointerOpening;
  int _next = 0;
  bool _closed = false;
  bool _unsigned = false;
  Completer<String>? _registered;
  final _pending = <String, Completer<Map<String, Object?>>>{};
  final _subscriptions = <String, void Function(Map<String, Object?>)>{};

  @override
  Stream<TvSnapshot> get snapshots => _snapshots.stream;

  @override
  TvSnapshot get snapshot => _snapshot;

  @override
  String? get screenShareAppId => 'com.webos.app.screenshare';

  void _set(TvSnapshot next) {
    _snapshot = next;
    if (!_snapshots.isClosed) _snapshots.add(next);
  }

  @override
  Future<void> connect() async {
    if (_closed) return;
    _set(_snapshot.copyWith(link: TvLink.connecting, detail: ''));
    final opened = await _open();
    if (!opened) {
      _set(_snapshot.copyWith(link: TvLink.offline, detail: 'La tele no contesta: ¿está encendida y en la misma Wi-Fi?'));
      return;
    }
    try {
      final key = await _register();
      _set(_snapshot.copyWith(link: TvLink.online, clientKey: key, detail: ''));
      unawaited(_learn());
    } on TvException catch (e) {
      await _dropSocket();
      _set(_snapshot.copyWith(link: TvLink.refused, detail: e.message));
    }
  }

  /// Abre el socket: primero el seguro (webOS nuevo) y, si no, el normal.
  Future<bool> _open() async {
    for (final secure in const [true, false]) {
      final url = '${secure ? 'wss' : 'ws'}://${device.host}:${secure ? securePort : plainPort}';
      HttpClient? client;
      try {
        if (secure) {
          client = HttpClient()
            ..connectionTimeout = timeout
            // la tele usa un certificado propio: se acepta solo el de esta tele
            ..badCertificateCallback = (_, host, _) => host == device.host;
        }
        final socket = await WebSocket.connect(url, customClient: client).timeout(timeout);
        socket.pingInterval = const Duration(seconds: 10);
        _socket = socket;
        _client = client;
        _secure = secure;
        socket.listen(_onMessage, onDone: _onDone, onError: (Object _) {}, cancelOnError: false);
        return true;
      } on Object {
        client?.close(force: true);
      }
    }
    return false;
  }

  Future<String> _register() {
    final done = _registered = Completer<String>();
    _sendRegister();
    return done.future.timeout(pairingTimeout, onTimeout: () => throw const TvException('Nadie aceptó el emparejamiento en la tele.'));
  }

  void _sendRegister() {
    final payload = _unsigned ? lgPairingUnsigned(clientKey: device.clientKey) : lgPairing(clientKey: device.clientKey);
    _socket?.add(jsonEncode({'type': 'register', 'id': 'register_0', 'payload': payload}));
  }

  void _onMessage(Object? raw) {
    if (raw is! String) return;
    final Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      return;
    }
    if (decoded is! Map) return;
    final type = decoded['type'];
    final id = '${decoded['id'] ?? ''}';
    final payload = decoded['payload'] is Map ? Map<String, Object?>.from(decoded['payload'] as Map) : <String, Object?>{};

    if (id == 'register_0') {
      final done = _registered;
      if (type == 'registered') {
        final key = payload['client-key'];
        if (done != null && !done.isCompleted) done.complete(key is String && key.isNotEmpty ? key : (device.clientKey ?? ''));
      } else if (type == 'error') {
        final text = '${decoded['error'] ?? ''}';
        if (!_unsigned && RegExp('blacklisted', caseSensitive: false).hasMatch(text)) {
          _unsigned = true;
          _sendRegister();
        } else if (done != null && !done.isCompleted) {
          done.completeError(TvException(text.contains('cancel') ? 'Rechazaste el emparejamiento en la tele.' : 'La tele no aceptó al móvil ($text).'));
        }
      } else if (payload['pairingType'] == 'PROMPT') {
        _set(_snapshot.copyWith(link: TvLink.pairing, detail: 'Acepta «Permitir» en la pantalla de la tele.'));
      }
      return;
    }

    final subscription = _subscriptions[id];
    if (subscription != null) {
      if (type != 'error' && payload['returnValue'] != false) subscription(payload);
      return;
    }
    final waiting = _pending.remove(id);
    if (waiting == null) return;
    if (type == 'error') {
      final text = '${decoded['error'] ?? 'error'}';
      final denied = RegExp(r'401|insufficient', caseSensitive: false).hasMatch(text);
      waiting.completeError(TvException(denied ? 'La tele no dio permiso para esto ($text).' : text, denied: denied));
    } else if (payload['returnValue'] == false) {
      waiting.completeError(TvException('${payload['errorText'] ?? payload['errorCode'] ?? 'La tele no pudo hacerlo.'}'));
    } else {
      waiting.complete(payload);
    }
  }

  void _onDone() {
    _socket = null;
    _failPending('Se cortó la conexión con la tele.');
    final done = _registered;
    if (done != null && !done.isCompleted) done.completeError(const TvException('Se cortó la conexión con la tele.'));
    unawaited(_closePointer());
    if (!_closed && _snapshot.link != TvLink.refused && _snapshot.link != TvLink.idle) {
      _set(_snapshot.copyWith(link: TvLink.offline, detail: 'La tele se desconectó (¿la apagaste?).'));
    }
  }

  void _failPending(String why) {
    for (final waiting in _pending.values) {
      if (!waiting.isCompleted) waiting.completeError(TvException(why));
    }
    _pending.clear();
    _subscriptions.clear();
  }

  /// Manda una orden `ssap://…` y espera lo que la tele contesta.
  Future<Map<String, Object?>> request(String uri, [Map<String, Object?> payload = const {}]) {
    final socket = _socket;
    if (socket == null) return Future.error(const TvException('No hay conexión con la tele.'));
    final id = 'req_${_next++}';
    final waiting = _pending[id] = Completer<Map<String, Object?>>();
    socket.add(jsonEncode({'type': 'request', 'id': id, 'uri': uri, 'payload': payload}));
    return waiting.future.timeout(
      requestTimeout,
      onTimeout: () {
        _pending.remove(id);
        throw const TvException('La tele no contestó.');
      },
    );
  }

  void _subscribe(String uri, void Function(Map<String, Object?>) onPayload) {
    final socket = _socket;
    if (socket == null) return;
    final id = 'sub_${_next++}';
    _subscriptions[id] = onPayload;
    socket.add(jsonEncode({'type': 'subscribe', 'id': id, 'uri': uri, 'payload': <String, Object?>{}}));
  }

  Future<void> _learn() async {
    _subscribe('ssap://audio/getVolume', (p) {
      final status = p['volumeStatus'];
      final volume = p['volume'] ?? (status is Map ? status['volume'] : null);
      final muted = p['muted'] ?? (status is Map ? status['muteStatus'] : null);
      _set(_snapshot.copyWith(volume: volume is num ? volume.toInt() : null, muted: muted is bool ? muted : null));
    });
    _subscribe('ssap://com.webos.applicationManager/getForegroundAppInfo', (p) {
      final app = p['appId'];
      if (app is String) _set(_snapshot.copyWith(appId: app));
    });
    try {
      final info = await request('ssap://com.webos.service.connectionmanager/getinfo');
      String? mac;
      for (final key in const ['wiredInfo', 'wifiInfo']) {
        final part = info[key];
        final value = part is Map ? part['macAddress'] : null;
        if (mac == null && value is String && value.isNotEmpty) mac = value.toLowerCase();
      }
      if (mac != null) _set(_snapshot.copyWith(mac: mac));
    } on Object {
      // sin MAC no se puede encender, pero todo lo demás sigue
    }
  }

  @override
  Future<void> turnOff() async {
    try {
      await request('ssap://system/turnOff');
    } on TvException {
      // la tele cierra el socket al apagarse: no es un fallo
    }
  }

  @override
  Future<void> volumeUp() => request('ssap://audio/volumeUp');

  @override
  Future<void> volumeDown() => request('ssap://audio/volumeDown');

  @override
  Future<void> setVolume(int value) => request('ssap://audio/setVolume', {'volume': value.clamp(0, 100)});

  @override
  Future<void> mute(bool on) => request('ssap://audio/setMute', {'mute': on});

  @override
  Future<void> channelUp() => request('ssap://tv/channelUp');

  @override
  Future<void> channelDown() => request('ssap://tv/channelDown');

  @override
  Future<List<TvApp>> apps() async {
    Map<String, Object?> res;
    try {
      res = await request('ssap://com.webos.applicationManager/listLaunchPoints');
    } on TvException catch (first) {
      // webOS viejos (o con permisos justos) solo contestan a `listApps`
      try {
        res = await request('ssap://com.webos.applicationManager/listApps');
      } on TvException {
        throw first;
      }
    }
    final points = res['launchPoints'] ?? res['apps'];
    final seen = <String>{};
    return [
      if (points is List)
        for (final p in points)
          if (p is Map && p['id'] is String && p['visible'] != false && '${p['title'] ?? ''}'.isNotEmpty && seen.add(p['id']! as String))
            TvApp(id: p['id']! as String, name: '${p['title']}'),
    ];
  }

  @override
  Future<void> launch(String appId) => request('ssap://system.launcher/launch', {'id': appId});

  @override
  Future<List<TvChannel>> channels() async {
    final res = await request('ssap://tv/getChannelList');
    final list = res['channelList'];
    return [
      if (list is List)
        for (final c in list)
          if (c is Map && c['channelId'] is String)
            TvChannel(id: c['channelId']! as String, number: '${c['channelNumber'] ?? ''}', name: '${c['channelName'] ?? ''}'),
    ];
  }

  @override
  Future<void> openChannel(String channelId) => request('ssap://tv/openChannel', {'channelId': channelId});

  @override
  Future<List<TvInput>> inputs() async {
    final res = await request('ssap://tv/getExternalInputList');
    final list = res['devices'];
    return [
      if (list is List)
        for (final d in list)
          if (d is Map && d['id'] is String) TvInput(id: d['id']! as String, label: '${d['label'] ?? d['id']}'),
    ];
  }

  @override
  Future<void> switchInput(String inputId) => request('ssap://tv/switchInput', {'inputId': inputId});

  @override
  Future<void> media(TvMedia action) => request(switch (action) {
    TvMedia.play => 'ssap://media.controls/play',
    TvMedia.pause => 'ssap://media.controls/pause',
    TvMedia.stop => 'ssap://media.controls/stop',
    TvMedia.rewind => 'ssap://media.controls/rewind',
    TvMedia.forward => 'ssap://media.controls/fastForward',
  });

  @override
  Future<void> text(String text, {bool replace = false}) => request('ssap://com.webos.service.ime/insertText', {'text': text, 'replace': replace ? 1 : 0});

  @override
  Future<void> enter() => request('ssap://com.webos.service.ime/sendEnterKey');

  // una LG pide permiso en su pantalla: no usa código
  @override
  Future<void> submitCode(String code) async {}

  @override
  Future<void> openUrl(String url) => request('ssap://system.launcher/open', {'target': url});

  @override
  Future<void> button(TvButton button) async {
    final pointer = await _pointerSocket();
    if (pointer == null) throw const TvException('No se pudo abrir el mando de la tele.');
    pointer.add('type:button\nname:${button.lgName}\n\n');
  }

  Future<WebSocket?> _pointerSocket() {
    final open = _pointer;
    if (open != null && open.readyState == WebSocket.open) return Future.value(open);
    return _pointerOpening ??= _openPointer().whenComplete(() => _pointerOpening = null);
  }

  Future<WebSocket?> _openPointer() async {
    try {
      final res = await request('ssap://com.webos.service.networkinput/getPointerInputSocket');
      final path = res['socketPath'];
      if (path is! String || path.isEmpty) return null;
      final socket = await WebSocket.connect(path, customClient: _secure ? _client : null).timeout(timeout);
      socket.listen((_) {}, onDone: () => _pointer = null, onError: (Object _) {}, cancelOnError: false);
      return _pointer = socket;
    } on Object {
      return null;
    }
  }

  Future<void> _closePointer() async {
    final pointer = _pointer;
    _pointer = null;
    if (pointer != null) {
      try {
        await pointer.close();
      } on Object {
        // ya estaba cerrado
      }
    }
  }

  Future<void> _dropSocket() async {
    final socket = _socket;
    _socket = null;
    await _closePointer();
    if (socket != null) {
      try {
        await socket.close();
      } on Object {
        // ya estaba cerrado
      }
    }
    _client?.close(force: true);
    _client = null;
  }

  @override
  Future<void> close() async {
    _closed = true;
    _set(_snapshot.copyWith(link: TvLink.idle));
    _failPending('Conexión cerrada.');
    await _dropSocket();
    await _snapshots.close();
  }
}
