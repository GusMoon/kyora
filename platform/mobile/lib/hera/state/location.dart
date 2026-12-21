/// Compartir la ubicación: solo con el sí de la persona, y se puede quitar cuando quiera.
library;

import 'package:flutter/foundation.dart';

import '../../kyora/data/chatBackend.dart';
import '../../kyora/data/locationSharing.dart';
import '../data/location.dart';
import 'settings.dart';

class HeraLocation extends ChangeNotifier {
  HeraLocation({required this.settings, this.device, this.backend});

  final HeraSettings settings;
  final LocationDevice? device;
  final LocationSharingBackend? backend;

  bool busy = false;

  /// «Permitir todo el tiempo» (hasta saberlo, se supone que sí).
  bool background = true;

  /// Lo que falla, ya en español.
  String? problem;

  bool _disposed = false;

  bool get available => device != null && backend != null;
  bool get sharing => settings.shareLocation;

  /// ¿Toca preguntar? Una vez por cuenta, al entrar por primera vez.
  bool get needsAsking => available && settings.userId != null && !settings.locationAsked;

  /// «Ahora no».
  Future<void> decline() => settings.setLocationAsked();

  /// La persona aceptó: pide el permiso de Android y empieza a compartir. `false` si Android no dio el permiso.
  Future<bool> enable() async {
    final device = this.device;
    if (device == null || busy) return false;
    _busy(true);
    try {
      await settings.setLocationAsked();
      if (!await device.askPermission()) {
        problem = 'Android no dio el permiso de ubicación. Puedes darlo en los ajustes del teléfono.';
        return false;
      }
      problem = null;
      await settings.setLocationStopPending(false);
      await settings.setShareLocation(true);
      await _send();
      background = (await device.status()).background;
      return true;
    } finally {
      _busy(false);
    }
  }

  Future<void> askBackground() async {
    final device = this.device;
    if (device == null) return;
    background = await device.askBackground();
    _changed();
  }

  Future<void> openSettings() async => device?.openSettings();

  /// Deja de compartir. Sin conexión, el aviso al servidor queda pendiente.
  Future<void> disable() async {
    final device = this.device;
    if (device == null) return;
    await device.stop();
    await settings.setShareLocation(false);
    problem = null;
    try {
      await backend!.stopSharing();
      await settings.setLocationStopPending(false);
    } on ChatException {
      await settings.setLocationStopPending(true);
    }
    _changed();
  }

  /// Al abrir HERA o volver a ella: que siga mandando (o que el servidor se entere de que ya no).
  Future<void> resume() async {
    final device = this.device;
    if (device == null || busy) return;
    if (!sharing) {
      if (settings.locationStopPending) await disable();
      return;
    }
    final status = await device.status();
    background = status.background;
    if (!status.granted) {
      await disable();
      problem = 'Se dejó de compartir porque se quitó el permiso de ubicación.';
    } else if (status.configured) {
      await device.resume();
      problem = null;
    } else {
      await _send();
    }
    _changed();
  }

  /// Pide la clave y arranca el envío.
  Future<void> _send() async {
    try {
      final token = await backend!.startSharing();
      await device!.start(token);
      problem = null;
    } on ChatException catch (e) {
      problem = e.retryable ? 'Se empezará a compartir cuando haya conexión.' : e.message;
    }
    _changed();
  }

  void _busy(bool value) {
    busy = value;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
