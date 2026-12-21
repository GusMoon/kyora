/// El teléfono para la ubicación compartida: permisos y el servicio de Android que la manda (locationService.kt).
library;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class LocationStatus {
  const LocationStatus({this.granted = false, this.background = false, this.configured = false});

  /// Hay permiso de ubicación.
  final bool granted;

  /// «Permitir todo el tiempo»: sigue tras reiniciar el teléfono.
  final bool background;

  /// El teléfono tiene su clave y está compartiendo.
  final bool configured;
}

abstract class LocationDevice {
  Future<LocationStatus> status();
  Future<bool> askPermission();
  Future<bool> askBackground();
  Future<void> openSettings();

  /// Empieza a mandar la posición con esa clave.
  Future<void> start(String token);

  /// Vuelve a arrancar el envío si Android lo cerró.
  Future<void> resume();
  Future<void> stop();
}

class AndroidLocationDevice implements LocationDevice {
  const AndroidLocationDevice({required this.url, required this.apiKey});

  /// El proyecto de Supabase (lo usa el servicio, que funciona sin la app).
  final String url;
  final String apiKey;

  static const _channel = MethodChannel('kyora/location');

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException catch (e) {
      debugPrint('Ubicación ($method): ${e.message}');
    } on MissingPluginException {
      // fuera de Android
    }
    return null;
  }

  @override
  Future<LocationStatus> status() async {
    final raw = await _call<Map<Object?, Object?>>('status');
    return LocationStatus(granted: raw?['granted'] == true, background: raw?['background'] == true, configured: raw?['configured'] == true);
  }

  @override
  Future<bool> askPermission() async => await _call<bool>('askPermission') ?? false;

  @override
  Future<bool> askBackground() async => await _call<bool>('askBackground') ?? false;

  @override
  Future<void> openSettings() => _call<void>('openSettings');

  @override
  Future<void> start(String token) => _call<void>('start', {'url': url, 'key': apiKey, 'token': token});

  @override
  Future<void> resume() => _call<void>('resume');

  @override
  Future<void> stop() => _call<void>('stop');
}
