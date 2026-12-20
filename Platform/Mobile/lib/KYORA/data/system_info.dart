import 'package:flutter/services.dart';

/// El estado del teléfono para Inicio: batería, memoria, almacenamiento, Wi-Fi, datos móviles y Bluetooth. Lo que no se pudo leer va en `null`.
class SystemStats {
  const SystemStats({
    this.battery,
    this.charging = false,
    this.ramTotal,
    this.ramFree,
    this.storageTotal,
    this.storageFree,
    this.wifi,
    this.bluetooth,
    this.mobileData,
    this.ssid,
    this.wifiRssi,
    this.wifiLevel,
    this.wifiMbps,
    this.wifiFreq,
    this.ip,
    this.carrier,
    this.cellLevel,
    this.batteryTemp,
    this.transport,
    this.metered,
    this.wifiLinked,
    this.wifiOnline,
  });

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

  /// El Wi-Fi al que está conectado: su nombre (solo con permiso de ubicación), la señal en dBm y de 0 a 4, la velocidad del enlace en Mbps,
  /// la frecuencia en MHz y la IP del teléfono. `null` sin Wi-Fi conectado (o si no se pudo leer).
  final String? ssid;
  final int? wifiRssi;
  final int? wifiLevel;
  final int? wifiMbps;
  final int? wifiFreq;
  final String? ip;

  /// La compañía de los datos móviles y su señal, de 0 a 4.
  final String? carrier;
  final int? cellLevel;

  /// La temperatura de la batería, en grados.
  final double? batteryTemp;

  /// Por dónde sale ahora a internet: `wifi`, `cellular`, `ethernet`, `bluetooth` u `other` (`null` si no hay red o no se pudo leer).
  final String? transport;

  /// ¿La red de ahora es de pago por uso? (datos móviles, o un Wi-Fi que Android marca así).
  final bool? metered;

  /// ¿Hay un Wi-Fi conectado? Lo dice el sistema de redes (`ConnectivityManager`), que no depende de ningún permiso.
  final bool? wifiLinked;

  /// ¿Ese Wi-Fi tiene salida a internet?
  final bool? wifiOnline;

  /// ¿Está conectado a un Wi-Fi? (encendido no basta).
  bool get wifiConnected => wifiLinked ?? (wifiRssi != null || ip != null);

  /// ¿Sale a internet por datos móviles (y no por Wi-Fi)? Es lo que activa el ahorro de datos.
  bool get onMobileData => transport == 'cellular';

  /// La memoria en uso, de 0 a 1.
  double? get ramUsed => ramTotal == null || ramFree == null || ramTotal! <= 0 ? null : ((ramTotal! - ramFree!) / ramTotal!).clamp(0.0, 1.0);

  /// El almacenamiento ocupado, de 0 a 1.
  double? get storageUsed =>
      storageTotal == null || storageFree == null || storageTotal! <= 0 ? null : ((storageTotal! - storageFree!) / storageTotal!).clamp(0.0, 1.0);

  static int? _int(Object? v) => v is num ? v.toInt() : null;
  static String? _text(Object? v) => v is String && v.trim().isNotEmpty ? v.trim() : null;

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
    ssid: _text(map['ssid']),
    wifiRssi: _int(map['wifiRssi']),
    wifiLevel: _int(map['wifiLevel']),
    wifiMbps: _int(map['wifiMbps']),
    wifiFreq: _int(map['wifiFreq']),
    ip: _text(map['ip']),
    carrier: _text(map['carrier']),
    cellLevel: _int(map['cellLevel']),
    batteryTemp: map['batteryTemp'] is num ? (map['batteryTemp']! as num).toDouble() : null,
    transport: _text(map['transport']),
    metered: map['metered'] as bool?,
    wifiLinked: map['wifiLinked'] as bool?,
    wifiOnline: map['wifiOnline'] as bool?,
  );
}

/// El volumen de la música y el brillo de la pantalla (el reactor del borde derecho). Lo que no se pudo leer va en `null`.
class DeviceControls {
  const DeviceControls({this.volume, this.volumeMax, this.brightness, this.autoBrightness, this.canWriteSettings = false});

  /// El volumen de la música, en pasos de Android (de 0 a [volumeMax]).
  final int? volume;
  final int? volumeMax;

  /// El brillo de 0 a 1 y si va en automático.
  final double? brightness;
  final bool? autoBrightness;

  /// ¿Hay permiso para cambiar el brillo de todo el teléfono? (sin él, solo el de Mobile).
  final bool canWriteSettings;

  /// El volumen de 0 a 1.
  double? get volumeLevel => volume == null || volumeMax == null || volumeMax! <= 0 ? null : (volume! / volumeMax!).clamp(0.0, 1.0);

  DeviceControls copyWith({int? volume, double? brightness, bool? autoBrightness}) => DeviceControls(
    volume: volume ?? this.volume,
    volumeMax: volumeMax,
    brightness: brightness ?? this.brightness,
    autoBrightness: autoBrightness ?? this.autoBrightness,
    canWriteSettings: canWriteSettings,
  );

  factory DeviceControls.fromMap(Map<Object?, Object?> map) => DeviceControls(
    volume: (map['volume'] as num?)?.toInt(),
    volumeMax: (map['volumeMax'] as num?)?.toInt(),
    brightness: (map['brightness'] as num?)?.toDouble(),
    autoBrightness: map['autoBrightness'] as bool?,
    canWriteSettings: map['canWriteSettings'] == true,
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

  /// Apaga (bloquea) la pantalla, con el servicio de accesibilidad de Kyora. `false` si el servicio no está activo.
  Future<bool> lockScreen();

  /// ¿Está activo el servicio que apaga la pantalla?
  Future<bool> canLockScreen();

  /// Abre el menú de apagado del teléfono (una app no puede apagarlo). `false` sin el servicio de accesibilidad.
  Future<bool> powerDialog();

  /// Enciende o apaga la linterna. `false` si el teléfono no tiene o no se pudo.
  Future<bool> setTorch(bool on);

  /// Abre Ajustes > Accesibilidad, para activar el servicio.
  Future<bool> openLockSettings();

  /// Abre los ajustes de Mobile en el teléfono (desde ahí se borran sus datos o se desinstala).
  Future<bool> openAppDetails();

  /// ¿Hay permiso de ubicación? (solo para leer el nombre del Wi-Fi).
  Future<bool> hasLocation();

  /// Pide el permiso de ubicación.
  Future<bool> askLocation();

  /// El volumen y el brillo ahora, o `null` si no se pudieron leer.
  Future<DeviceControls?> controls();

  /// Pone el volumen de la música (de 0 a 1).
  Future<bool> setVolume(double value);

  /// Pone el brillo (de 0 a 1). `true` si cambió el de todo el teléfono; `false` si solo el de Mobile (falta el permiso).
  Future<bool> setBrightness(double value);

  /// Enciende o apaga el brillo automático (necesita el permiso de ajustes del sistema).
  Future<bool> setAutoBrightness(bool on);

  /// Abre el ajuste de Android que da permiso para cambiar el brillo del teléfono.
  Future<bool> openWriteSettings();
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
  Future<bool> powerDialog() => _open('powerDialog');

  @override
  Future<bool> setTorch(bool on) async {
    try {
      return (await _channel.invokeMethod<bool>('setTorch', {'on': on})) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> openLockSettings() => _open('openLockSettings');

  @override
  Future<bool> openAppDetails() => _open('openAppDetails');

  @override
  Future<bool> hasLocation() => _open('hasLocation');

  @override
  Future<bool> askLocation() => _open('askLocation');

  @override
  Future<DeviceControls?> controls() async {
    try {
      final raw = await _channel.invokeMapMethod<Object?, Object?>('controls');
      return raw == null ? null : DeviceControls.fromMap(raw);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  Future<bool> _call(String method, Map<String, Object?> args) async {
    try {
      return (await _channel.invokeMethod<bool>(method, args)) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  @override
  Future<bool> setVolume(double value) => _call('setVolume', {'value': value});

  @override
  Future<bool> setBrightness(double value) => _call('setBrightness', {'value': value});

  @override
  Future<bool> setAutoBrightness(bool on) => _call('setAutoBrightness', {'on': on});

  @override
  Future<bool> openWriteSettings() => _open('openWriteSettings');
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

  /// Si el servicio de accesibilidad está activo (en las pruebas).
  bool lockService = true;

  /// Si hay permiso de ubicación (en las pruebas).
  bool location = false;

  @override
  Future<bool> lockScreen() async {
    opened.add('lock');
    return lockService;
  }

  @override
  Future<bool> canLockScreen() async => lockService;

  @override
  Future<bool> powerDialog() async {
    opened.add('power');
    return lockService;
  }

  /// La linterna (en las pruebas) y si el teléfono tiene.
  bool torch = false;
  bool hasTorch = true;

  @override
  Future<bool> setTorch(bool on) async {
    if (!hasTorch) return false;
    torch = on;
    opened.add(on ? 'torch-on' : 'torch-off');
    return true;
  }

  @override
  Future<bool> openLockSettings() async {
    opened.add('lock-settings');
    return true;
  }

  @override
  Future<bool> openAppDetails() async {
    opened.add('app-details');
    return true;
  }

  @override
  Future<bool> hasLocation() async => location;

  @override
  Future<bool> askLocation() async {
    opened.add('location');
    return true;
  }

  /// El volumen y el brillo (en las pruebas).
  DeviceControls? knobs = const DeviceControls(volume: 5, volumeMax: 15, brightness: 0.5, autoBrightness: false, canWriteSettings: true);

  @override
  Future<DeviceControls?> controls() async => knobs;

  @override
  Future<bool> setVolume(double value) async {
    final k = knobs;
    if (k == null) return false;
    knobs = k.copyWith(volume: (value * (k.volumeMax ?? 15)).round());
    opened.add('volume');
    return true;
  }

  @override
  Future<bool> setBrightness(double value) async {
    final k = knobs;
    if (k == null) return false;
    knobs = k.copyWith(brightness: value, autoBrightness: false);
    opened.add('brightness');
    return k.canWriteSettings;
  }

  @override
  Future<bool> setAutoBrightness(bool on) async {
    final k = knobs;
    if (k == null || !k.canWriteSettings) return false;
    knobs = k.copyWith(autoBrightness: on);
    opened.add(on ? 'auto-on' : 'auto-off');
    return true;
  }

  @override
  Future<bool> openWriteSettings() async {
    opened.add('write-settings');
    return true;
  }
}
