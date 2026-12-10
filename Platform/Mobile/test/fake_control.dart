import 'dart:async';

import 'package:kyora_mobile/data/control_link.dart';
import 'package:kyora_mobile/models/bridge.dart';

/// Una PC falsa para el Control: guarda lo que manda el móvil y deja contestar como la PC.
class FakeControlLink implements ControlLink {
  /// Lo que pasa al conectar: null = entra; si no, falla así.
  ControlFailure? failure;
  final List<LanAddress> attempts = [];
  FakeControlChannel? channel;

  @override
  Future<ControlChannel> connect(LanAddress address) async {
    attempts.add(address);
    if (failure != null) throw ControlException(failure!);
    return channel = FakeControlChannel();
  }

  /// Lo que el móvil mandó por el último canal.
  List<Map<String, Object?>> get sent => channel?.sent ?? const [];
}

class FakeControlChannel implements ControlChannel {
  final _incoming = StreamController<Map<String, Object?>>();
  final List<Map<String, Object?>> sent = [];
  bool closed = false;

  @override
  Stream<Map<String, Object?>> get messages => _incoming.stream;

  @override
  void send(Map<String, Object?> message) => sent.add(message);

  /// La PC manda algo.
  void receive(Map<String, Object?> message) => _incoming.add(message);

  /// Se corta la conexión desde la PC.
  Future<void> drop() => _incoming.close();

  @override
  Future<void> close() async {
    closed = true;
    if (!_incoming.isClosed) await _incoming.close();
  }
}

const lan = LanAddress(host: '192.168.1.5', port: 47821, key: '0123456789abcdef0123456789abcdef');

/// Dos escritorios: en el 1 un Bloc de notas al frente y un Explorador minimizado; en el 2 un navegador.
Map<String, Object?> windowsMessage({bool focused = true}) => {
  't': 'windows',
  'desktops': [
    {
      'index': 0,
      'name': '1',
      'active': true,
      'windows': [
        {'hwnd': 11, 'app': 'Bloc de notas', 'title': 'notas.txt - Bloc de notas', 'minimized': false, 'focused': focused},
        {'hwnd': 12, 'app': 'Explorador', 'title': 'Descargas', 'minimized': true, 'focused': false},
      ],
    },
    {
      'index': 1,
      'name': '2',
      'active': false,
      'windows': [
        {'hwnd': 21, 'app': 'Chrome', 'title': 'Kyora - Google Chrome', 'minimized': false, 'focused': false},
      ],
    },
  ],
};
