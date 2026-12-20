/// El canal del Control con Kyora de escritorio: un WebSocket directo por la Wi-Fi (`ws://IP:47821`), sin pasar por Supabase.
///
/// La PC dice dónde está y qué clave usar en su latido de Supabase (`device_presence.info.lan`, ver [LanAddress]). Al conectar, la PC
/// manda un reto (`hello {nonce}`) y el móvil contesta `auth {mac}` con HMAC-SHA256(clave, reto): la clave nunca viaja por la red.
/// Después todo son mensajes JSON con un campo `t` (ver `Platform/Desktop/kyora/control/protocol.py`).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cryptography/cryptography.dart';

import '../models/bridge.dart';

/// Por qué no se pudo abrir el canal.
enum ControlFailure {
  /// La PC no contesta en esa dirección (otra red, firewall, Kyora cerrado).
  unreachable,

  /// La PC contestó pero no aceptó la clave.
  refused,
}

class ControlException implements Exception {
  const ControlException(this.failure, [this.detail = '']);

  final ControlFailure failure;
  final String detail;

  @override
  String toString() => 'ControlException($failure, $detail)';
}

/// Un canal abierto y autenticado.
abstract class ControlChannel {
  /// Lo que manda la PC (`state`, `windows`, `apps`, `error`, `pong`…). Se cierra cuando se corta la conexión.
  Stream<Map<String, Object?>> get messages;

  void send(Map<String, Object?> message);

  Future<void> close();
}

/// Abre canales con la PC; en las pruebas se cambia por uno falso.
abstract class ControlLink {
  Future<ControlChannel> connect(LanAddress address);
}

/// HMAC-SHA256(clave, reto) en hexadecimal, igual que `signature` en `kyora/control/server.py`.
Future<String> controlSignature(String key, String nonce) async {
  final mac = await Hmac.sha256().calculateMac(utf8.encode(nonce), secretKey: SecretKey(utf8.encode(key)));
  return [for (final b in mac.bytes) b.toRadixString(16).padLeft(2, '0')].join();
}

class SocketControlLink implements ControlLink {
  const SocketControlLink({this.timeout = const Duration(seconds: 4)});

  final Duration timeout;

  @override
  Future<ControlChannel> connect(LanAddress address) async {
    final WebSocket socket;
    try {
      socket = await WebSocket.connect('ws://${address.host}:${address.port}').timeout(timeout);
    } on Object catch (e) {
      throw ControlException(ControlFailure.unreachable, '$e');
    }
    socket.pingInterval = const Duration(seconds: 10);
    final messages = StreamController<Map<String, Object?>>();
    final ready = Completer<void>();
    socket.listen(
      (raw) async {
        final message = _decode(raw);
        if (message == null) return;
        if (ready.isCompleted) {
          messages.add(message);
        } else if (message['t'] == 'hello') {
          final mac = await controlSignature(address.key, '${message['nonce']}');
          socket.add(jsonEncode({'t': 'auth', 'mac': mac}));
        } else if (message['t'] == 'ready') {
          ready.complete();
        }
      },
      onDone: () {
        if (!ready.isCompleted) {
          final refused = (socket.closeCode ?? 0) >= 4000;
          ready.completeError(ControlException(refused ? ControlFailure.refused : ControlFailure.unreachable, socket.closeReason ?? ''));
        }
        unawaited(messages.close());
      },
      onError: (Object e) {
        if (!ready.isCompleted) ready.completeError(ControlException(ControlFailure.unreachable, '$e'));
      },
      cancelOnError: false,
    );
    try {
      await ready.future.timeout(timeout);
    } on Object catch (e) {
      unawaited(socket.close());
      if (e is ControlException) rethrow;
      throw ControlException(ControlFailure.unreachable, '$e');
    }
    return _SocketChannel(socket, messages.stream);
  }

  static Map<String, Object?>? _decode(Object? raw) {
    if (raw is! String) return null;
    try {
      final value = jsonDecode(raw);
      return value is Map<String, Object?> ? value : null;
    } on FormatException {
      return null;
    }
  }
}

class _SocketChannel implements ControlChannel {
  _SocketChannel(this._socket, this.messages);

  final WebSocket _socket;

  @override
  final Stream<Map<String, Object?>> messages;

  @override
  void send(Map<String, Object?> message) {
    if (_socket.readyState == WebSocket.open) _socket.add(jsonEncode(message));
  }

  @override
  Future<void> close() => _socket.close();
}
