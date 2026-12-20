/// Lo que la red de Android pide para hablar con las teles (el multicast y la dirección de difusión), por el canal `kyora/tv`.
library;

import 'package:flutter/services.dart';

abstract class TvNetwork {
  /// Android filtra los paquetes multicast para ahorrar batería: para oír a las teles hay que pedir el «MulticastLock» mientras se busca.
  Future<void> multicast(bool on);

  /// La dirección de difusión de la Wi-Fi (p. ej. 192.168.1.255), o `null` si no se sabe.
  Future<String?> broadcast();
}

/// Sin canal nativo (pruebas, otras plataformas): no pide nada.
class NoTvNetwork implements TvNetwork {
  const NoTvNetwork();

  @override
  Future<void> multicast(bool on) async {}

  @override
  Future<String?> broadcast() async => null;
}

class ChannelTvNetwork implements TvNetwork {
  const ChannelTvNetwork();

  static const channel = MethodChannel('kyora/tv');

  @override
  Future<void> multicast(bool on) async {
    try {
      await channel.invokeMethod<void>('multicast', {'on': on});
    } on Object {
      // sin el bloqueo puede que no se oiga a ninguna tele, pero no se cae
    }
  }

  @override
  Future<String?> broadcast() async {
    try {
      return await channel.invokeMethod<String>('broadcastAddress');
    } on Object {
      return null;
    }
  }
}
