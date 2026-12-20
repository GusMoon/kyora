/// Wake-on-LAN: el paquete mágico que enciende una tele apagada (ya no tiene conexión, pero su tarjeta de red sigue escuchando).
library;

import 'dart:async';
import 'dart:io';

/// Quién manda el paquete (en las pruebas, uno falso).
abstract class TvWaker {
  /// Manda el paquete mágico a esa MAC. `false` si la MAC no es válida o no se pudo mandar.
  Future<bool> wake(String mac);
}

/// Los 6 bytes de la MAC (aa:bb:cc:dd:ee:ff, con `:` o `-`), o `null` si no es una MAC.
List<int>? parseMac(String mac) {
  final parts = mac.trim().split(RegExp('[:-]'));
  if (parts.length != 6) return null;
  final bytes = <int>[];
  for (final p in parts) {
    final value = int.tryParse(p, radix: 16);
    if (p.length != 2 || value == null) return null;
    bytes.add(value);
  }
  return bytes;
}

/// El paquete mágico: 6 bytes 0xFF y la MAC repetida 16 veces.
List<int>? magicPacket(String mac) {
  final bytes = parseMac(mac);
  if (bytes == null) return null;
  return [for (var i = 0; i < 6; i++) 0xFF, for (var i = 0; i < 16; i++) ...bytes];
}

class UdpWaker implements TvWaker {
  const UdpWaker({this.broadcast});

  /// La dirección de difusión de la Wi-Fi (la dice el sistema); sin ella solo la general.
  final Future<String?> Function()? broadcast;

  @override
  Future<bool> wake(String mac) async {
    final packet = magicPacket(mac);
    if (packet == null) return false;
    final targets = <String>{'255.255.255.255'};
    try {
      final own = await broadcast?.call();
      if (own != null && own.isNotEmpty) targets.add(own);
    } on Object {
      // sigue con la general
    }
    RawDatagramSocket? socket;
    try {
      socket = await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      socket.broadcastEnabled = true;
      var sent = false;
      for (final target in targets) {
        for (final port in const [9, 7]) {
          try {
            if (socket.send(packet, InternetAddress(target), port) > 0) sent = true;
          } on Object {
            // otro destino
          }
        }
      }
      return sent;
    } on Object {
      return false;
    } finally {
      socket?.close();
    }
  }
}
