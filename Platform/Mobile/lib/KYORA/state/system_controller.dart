import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/system_info.dart';

/// El estado del teléfono que enseña Inicio (batería, memoria, almacenamiento, Wi-Fi y Bluetooth). Se vuelve a leer cada [every] mientras
/// alguien lo mira (`watch`) y al volver a la app.
class SystemController extends ChangeNotifier {
  SystemController(this._info, {this.every = const Duration(seconds: 15)});

  final SystemInfo _info;

  /// Cada cuánto se vuelve a leer mientras se mira.
  final Duration every;

  SystemStats? _stats;
  Timer? _timer;
  int _watchers = 0;
  bool _disposed = false;

  /// Lo último que se leyó (`null` hasta la primera lectura o si no se pudo).
  SystemStats? get stats => _stats;

  DeviceControls? _controls;

  /// El volumen y el brillo (se leen con [refreshControls]; el reactor los pide al abrirse).
  DeviceControls? get controls => _controls;

  /// Lee el volumen y el brillo ahora.
  Future<void> refreshControls() async {
    final next = await _info.controls();
    if (_disposed) return;
    _controls = next;
    notifyListeners();
  }

  /// Pone el volumen (de 0 a 1). Se ve al instante; Android lo redondea a sus pasos.
  Future<void> setVolume(double value) async {
    final c = _controls;
    if (c != null && c.volumeMax != null) {
      _controls = c.copyWith(volume: (value * c.volumeMax!).round());
      notifyListeners();
    }
    await _info.setVolume(value);
  }

  /// Pone el brillo (de 0 a 1). `false` si solo cambió el de Mobile (falta el permiso de ajustes del sistema).
  Future<bool> setBrightness(double value) async {
    final c = _controls;
    if (c != null) {
      _controls = c.copyWith(brightness: value, autoBrightness: c.canWriteSettings ? false : c.autoBrightness);
      notifyListeners();
    }
    return _info.setBrightness(value);
  }

  /// Enciende o apaga el brillo automático.
  Future<bool> setAutoBrightness(bool on) async {
    final ok = await _info.setAutoBrightness(on);
    if (ok && !_disposed) await refreshControls();
    return ok;
  }

  /// El ajuste de Android para dejar a Mobile cambiar el brillo del teléfono.
  Future<bool> openWriteSettings() => _info.openWriteSettings();

  /// Lee el estado ahora.
  Future<void> refresh() async {
    final next = await _info.stats();
    if (_disposed) return;
    _stats = next;
    notifyListeners();
  }

  /// Empieza a mirar: lee ahora y cada [every]. Cada `watch` lleva su `unwatch`.
  void watch() {
    _watchers++;
    if (_watchers == 1) {
      unawaited(refresh());
      _timer = Timer.periodic(every, (_) => unawaited(refresh()));
    }
  }

  void unwatch() {
    if (_watchers == 0) return;
    _watchers--;
    if (_watchers == 0) {
      _timer?.cancel();
      _timer = null;
    }
  }

  /// Abre el panel de conexión, los ajustes de red o de datos, o el Bluetooth; al volver se lee otra vez.
  Future<bool> openWifi() => _info.openWifi();
  Future<bool> openInternetPanel() => _info.openInternetPanel();
  Future<bool> openNetworkSettings() => _info.openNetworkSettings();
  Future<bool> openMobileData() => _info.openMobileData();
  Future<bool> openBluetooth() => _info.openBluetooth();

  /// Apagar la pantalla y el menú de apagado (con el servicio de accesibilidad), y abrir sus ajustes.
  Future<bool> lockScreen() => _info.lockScreen();
  Future<bool> canLockScreen() => _info.canLockScreen();
  Future<bool> powerDialog() => _info.powerDialog();
  Future<bool> setTorch(bool on) => _info.setTorch(on);
  Future<bool> openLockSettings() => _info.openLockSettings();

  /// Los ajustes de Mobile en el teléfono.
  Future<bool> openAppDetails() => _info.openAppDetails();

  /// El permiso de ubicación (para el nombre del Wi-Fi). Al pedirlo, cuando vuelva se lee otra vez.
  Future<bool> hasLocation() => _info.hasLocation();
  Future<bool> askLocation() => _info.askLocation();

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
