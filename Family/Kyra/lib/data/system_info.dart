import 'package:flutter/services.dart';

/// El estado del teléfono para Inicio: batería, memoria, almacenamiento, Wi-Fi, datos móviles y Bluetooth. Lo que no se pudo leer va en `null`.
class SystemStats {
  const SystemStats({this.battery, this.charging = false, this.ramTotal, this.ramFree, this.storageTotal, this.storageFree, this.wifi, this.bluetooth, this.mobileData});

  /// La batería, de 0 a 100.
  final int? battery;
  final bool charging;

  /// La memoria y el almacenamiento, en bytes.
  final int? ramTotal;
  final int? ramFree;
  final int? storageTotal;
  final int? storageFree;

  /// Encendidos o no (`null` si no se sabe).
  final bool? wifi;
  final bool? bluetooth;

  /// Hay una red de datos móviles con salida a internet («en uso»; Android no deja a una app leer el interruptor).
  final bool? mobileData;

  /// La memoria en uso, de 0 a 1.
  double? get ramUsed => ramTotal == null || ramFree == null || ramTotal! <= 0 ? null : ((ramTotal! - ramFree!) / ramTotal!).clamp(0.0, 1.0);

  /// El almacenamiento ocupado, de 0 a 1.
  double? get storageUsed =>
      storageTotal == null || storageFree == null || storageTotal! <= 0 ? null : ((storageTotal! - storageFree!) / storageTotal!).clamp(0.0, 1.0);

  static int? _int(Object? v) => v is num ? v.toInt() : null;

  factory SystemStats.fromMap(Map<Object?, Object?> map) => SystemStats(
    battery: _int(map['battery']),
    charging: map['charging'] == true,
    ramTotal: _int(map['ramTotal']),
    ramFree: _int(map['ramFree']),
    storageTotal: _int(map['storageTotal']),
    storageFree: _int(map['storageFree']),
    wifi: map['wifi'] as bool?,
    bluetooth: map['bluetooth'] as bool?,
    mobileData: map['mobileData'] as bool?,
  );
}

/// De dónde sale el estado del teléfono y cómo se abren los paneles de conexión del sistema (una app no puede encender el Wi-Fi ni los
/// datos por su cuenta: desde Android 10 solo se abre el panel o los ajustes).
abstract class SystemInfo {
  /// El estado ahora, o `null` si no se pudo leer.
  Future<SystemStats?> stats();

  /// Abre el panel de conexión del sistema (Wi-Fi y datos). `false` si no se pudo.
  Future<bool> openWifi();

  /// Igual que [openWifi]: el panel flotante con los interruptores del Wi-Fi y de los datos móviles.
  Future<bool> openInternetPanel();

  /// Abre los ajustes de red y conexiones completos.
  Future<bool> openNetworkSettings();

  /// Abre los ajustes de datos móviles.
  Future<bool> openMobileData();

  /// Abre los ajustes del Bluetooth. `false` si no se pudo.
  Future<bool> openBluetooth();

  /// Apaga (bloquea) la pantalla. Hace falta el servicio de accesibilidad de Kyra activado ([canLockScreen]); `false` si no se pudo.
  Future<bool> lockScreen();

  /// ¿Está activado el permiso para apagar la pantalla (el servicio de accesibilidad de Kyra)?
  Future<bool> canLockScreen();

  /// Abre los ajustes de accesibilidad del teléfono, para activar el permiso de apagar la pantalla.
  Future<bool> openLockSettings();
}

/// El real: la parte de Android está en `MainActivity.kt` (canal `kyora/system`).
class AndroidSystemInfo implements SystemInfo {
  static const _channel = MethodChannel('kyora/system');

  @override
  Future<SystemStats?> stats() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('stats');
      return raw == null ? null : SystemStats.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> _open(String method) async {
    try {
      return (await _channel.invokeMethod<bool>(method)) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openWifi() => _open('openWifi');

  @override
  Future<bool> openInternetPanel() => _open('openInternetPanel');

  @override
  Future<bool> openNetworkSettings() => _open('openNetworkSettings');

  @override
  Future<bool> openMobileData() => _open('openMobileData');

  @override
  Future<bool> openBluetooth() => _open('openBluetooth');

  @override
  Future<bool> lockScreen() => _open('lockScreen');

  @override
  Future<bool> canLockScreen() => _open('canLockScreen');

  @override
  Future<bool> openLockSettings() => _open('openLockSettings');
}

/// Un teléfono de mentira, para las pruebas.
class FakeSystemInfo implements SystemInfo {
  FakeSystemInfo([this.current]);

  SystemStats? current;
  final List<String> opened = [];
  int reads = 0;

  @override
  Future<SystemStats?> stats() async {
    reads++;
    return current;
  }

  @override
  Future<bool> openWifi() async {
    opened.add('wifi');
    return true;
  }

  @override
  Future<bool> openInternetPanel() async {
    opened.add('internet');
    return true;
  }

  @override
  Future<bool> openNetworkSettings() async {
    opened.add('network');
    return true;
  }

  @override
  Future<bool> openMobileData() async {
    opened.add('data');
    return true;
  }

  @override
  Future<bool> openBluetooth() async {
    opened.add('bluetooth');
    return true;
  }

  /// Si el permiso de apagar la pantalla está activado, y cuántas veces se apagó.
  bool canLock = false;
  int locks = 0;

  @override
  Future<bool> lockScreen() async {
    if (!canLock) return false;
    locks++;
    return true;
  }

  @override
  Future<bool> canLockScreen() async => canLock;

  @override
  Future<bool> openLockSettings() async {
    opened.add('lock-settings');
    return true;
  }
}
