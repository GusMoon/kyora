import 'package:flutter/services.dart';

/// La configuración de la voz de KyraAdmin: si está encendida, de qué apps se leen las notificaciones (por su paquete; `kyra.chat` es el
/// chat de Kyra) y **cómo suena**: el motor de voz ([engine], `null` el del sistema), la voz ([voice], `null` la de por defecto en español),
/// la velocidad ([rate], 1 normal) y el tono ([pitch], 1 normal).
class VoiceConfig {
  const VoiceConfig({
    this.enabled = false,
    this.packages = const {},
    this.voice,
    this.engine,
    this.rate = defaultRate,
    this.pitch = defaultPitch,
  });

  final bool enabled;
  final Set<String> packages;
  final String? voice;
  final String? engine;
  final double rate;
  final double pitch;

  /// Un poco más despacio que lo normal: suena menos robótico (lo mismo que `KyraVoice.DEFAULT_RATE`).
  static const defaultRate = 0.95;
  static const defaultPitch = 1.0;

  /// Los límites de los deslizadores.
  static const minRate = 0.6, maxRate = 1.4;
  static const minPitch = 0.7, maxPitch = 1.3;

  VoiceConfig copyWith({bool? enabled, Set<String>? packages, String? Function()? voice, String? Function()? engine, double? rate, double? pitch}) =>
      VoiceConfig(
        enabled: enabled ?? this.enabled,
        packages: packages ?? this.packages,
        voice: voice == null ? this.voice : voice(),
        engine: engine == null ? this.engine : engine(),
        rate: rate ?? this.rate,
        pitch: pitch ?? this.pitch,
      );
}

/// Lo demás del asistente que vive en Android (ronda 18): si **lo que suena se pausa** mientras Kyra habla, cómo se leen los avisos (también
/// con la pantalla encendida, de todas las apps, y los recordatorios de Kyra), cómo escucha «Kyra» (lo exigente que es y el pitido) y los
/// **avisos de batería** (baja y máximo de carga, decirlos en voz y avisar al conectar el cargador). [level] y [charging] son lo que hay ahora.
class AssistConfig {
  const AssistConfig({
    this.masterOn = true,
    this.pauseAudio = true,
    this.readAlways = false,
    this.readAllApps = false,
    this.readReminders = false,
    this.wakeSensitivity = 1,
    this.wakeBeep = true,
    this.batteryLowOn = false,
    this.batteryLow = 20,
    this.batteryFullOn = false,
    this.batteryFull = 80,
    this.batterySpeak = true,
    this.batteryPlug = false,
    this.level = -1,
    this.charging = false,
  });

  /// El interruptor general de la voz de Kyra (ver `VoiceCommands.active`): Android lo mira para escuchar «Kyra», leer avisos y avisar de la
  /// batería.
  final bool masterOn;
  final bool pauseAudio;
  final bool readAlways;
  final bool readAllApps;
  final bool readReminders;

  /// 0 estricta, 1 normal, 2 sensible.
  final int wakeSensitivity;
  final bool wakeBeep;
  final bool batteryLowOn;
  final int batteryLow;
  final bool batteryFullOn;
  final int batteryFull;
  final bool batterySpeak;
  final bool batteryPlug;
  final int level;
  final bool charging;

  /// Los límites de los deslizadores de la batería.
  static const minLow = 5, maxLow = 50, minFull = 50, maxFull = 100;

  AssistConfig copyWith({
    bool? masterOn,
    bool? pauseAudio,
    bool? readAlways,
    bool? readAllApps,
    bool? readReminders,
    int? wakeSensitivity,
    bool? wakeBeep,
    bool? batteryLowOn,
    int? batteryLow,
    bool? batteryFullOn,
    int? batteryFull,
    bool? batterySpeak,
    bool? batteryPlug,
  }) => AssistConfig(
    masterOn: masterOn ?? this.masterOn,
    pauseAudio: pauseAudio ?? this.pauseAudio,
    readAlways: readAlways ?? this.readAlways,
    readAllApps: readAllApps ?? this.readAllApps,
    readReminders: readReminders ?? this.readReminders,
    wakeSensitivity: wakeSensitivity ?? this.wakeSensitivity,
    wakeBeep: wakeBeep ?? this.wakeBeep,
    batteryLowOn: batteryLowOn ?? this.batteryLowOn,
    batteryLow: batteryLow ?? this.batteryLow,
    batteryFullOn: batteryFullOn ?? this.batteryFullOn,
    batteryFull: batteryFull ?? this.batteryFull,
    batterySpeak: batterySpeak ?? this.batterySpeak,
    batteryPlug: batteryPlug ?? this.batteryPlug,
    level: level,
    charging: charging,
  );

  factory AssistConfig.fromMap(Map<Object?, Object?> raw) => AssistConfig(
    masterOn: raw['masterOn'] as bool? ?? true,
    pauseAudio: raw['pauseAudio'] as bool? ?? true,
    readAlways: raw['readAlways'] as bool? ?? false,
    readAllApps: raw['readAllApps'] as bool? ?? false,
    readReminders: raw['readReminders'] as bool? ?? false,
    wakeSensitivity: (raw['wakeSensitivity'] as num?)?.toInt() ?? 1,
    wakeBeep: raw['wakeBeep'] as bool? ?? true,
    batteryLowOn: raw['batteryLowOn'] as bool? ?? false,
    batteryLow: (raw['batteryLow'] as num?)?.toInt() ?? 20,
    batteryFullOn: raw['batteryFullOn'] as bool? ?? false,
    batteryFull: (raw['batteryFull'] as num?)?.toInt() ?? 80,
    batterySpeak: raw['batterySpeak'] as bool? ?? true,
    batteryPlug: raw['batteryPlug'] as bool? ?? false,
    level: (raw['level'] as num?)?.toInt() ?? -1,
    charging: raw['charging'] as bool? ?? false,
  );

  Map<String, Object> toMap() => {
    'masterOn': masterOn,
    'pauseAudio': pauseAudio,
    'readAlways': readAlways,
    'readAllApps': readAllApps,
    'readReminders': readReminders,
    'wakeSensitivity': wakeSensitivity,
    'wakeBeep': wakeBeep,
    'batteryLowOn': batteryLowOn,
    'batteryLow': batteryLow,
    'batteryFullOn': batteryFullOn,
    'batteryFull': batteryFull,
    'batterySpeak': batterySpeak,
    'batteryPlug': batteryPlug,
  };
}

/// Una voz del motor (Android no dice si es de mujer o de hombre: se distinguen por su número, su país y su calidad, y se escuchan).
class VoiceOption {
  const VoiceOption({required this.name, required this.locale, this.quality = 300, this.network = false, this.installed = true});

  /// Su nombre en el motor (p. ej. `es-us-x-esd-network`).
  final String name;

  /// Su idioma y país (`es-MX`, `es-US`, `es-ES`…).
  final String locale;

  /// La calidad que declara el motor (100 muy baja … 500 muy alta).
  final int quality;

  /// Necesita conexión (las de la red de Google suenan más humanas, pero sin internet se usa otra).
  final bool network;

  /// Ya está descargada.
  final bool installed;

  /// ¿Es de las que suenan más naturales?
  bool get natural => quality >= 400;

  /// El país, legible.
  String get country {
    final region = locale.split(RegExp('[-_]')).skip(1).firstOrNull?.toUpperCase();
    return switch (region) {
      'MX' => 'México',
      'US' => 'Estados Unidos',
      'ES' => 'España',
      'AR' => 'Argentina',
      'CO' => 'Colombia',
      'CL' => 'Chile',
      'PE' => 'Perú',
      null => 'Español',
      _ => region,
    };
  }

  factory VoiceOption.fromMap(Map<Object?, Object?> raw) => VoiceOption(
    name: raw['name'] as String? ?? '',
    locale: raw['locale'] as String? ?? 'es',
    quality: (raw['quality'] as num?)?.toInt() ?? 300,
    network: raw['network'] as bool? ?? false,
    installed: raw['installed'] as bool? ?? true,
  );
}

/// Un motor de voz instalado (Google, Samsung…): su paquete y su nombre.
class VoiceEngine {
  const VoiceEngine({required this.name, required this.label});

  final String name;
  final String label;
}

/// La voz que lee las notificaciones con la pantalla apagada (la parte de Android está en `KyraNotificationListener.kt`, `KyraVoice.kt` y el
/// canal `kyora/voice` de `MainActivity.kt`). Los tests usan una falsa.
abstract class VoiceReader {
  /// ¿La persona ya le dio a Kyra el «acceso a notificaciones» en los ajustes de Android?
  Future<bool> isAccessGranted();

  /// Abre esos ajustes de Android.
  Future<void> openAccessSettings();

  Future<VoiceConfig> load();
  Future<void> save(VoiceConfig config);

  /// Dice una frase de ejemplo ya mismo: con lo guardado o, si se pasa [config], con su motor, voz, velocidad y tono.
  Future<void> test(String phrase, {VoiceConfig? config});

  /// Las voces en español del motor [engine] (`null` el del sistema).
  Future<List<VoiceOption>> voices({String? engine});

  /// Los motores de voz instalados y el del sistema.
  Future<({List<VoiceEngine> engines, String? system})> engines();

  /// Abre la descarga de voces del motor.
  Future<void> installVoices();

  /// Cómo está la escucha de «Kyra».
  Future<WakeStatus> wakeStatus();

  /// Activa o no la escucha de «Kyra» y si solo escucha con la pantalla encendida.
  Future<void> setWake({required bool enabled, required bool screenOnly});

  /// Descarga el modelo de la escucha de «Kyra» (una vez, ~40 MB). `true` si quedó listo.
  Future<bool> downloadWakeModel();

  /// Abre el permiso de «mostrar sobre otras apps» (para que Kyra se abra sola al oír su nombre).
  Future<void> openOverlaySettings();

  /// Lo demás del asistente (ver [AssistConfig]).
  Future<AssistConfig> loadAssist();
  Future<void> saveAssist(AssistConfig config);

  /// Dice ya el nivel de la batería (para probar el aviso).
  Future<void> testBattery();
}

/// Cómo está la **escucha de «Kyra»** (solo KyraAdmin): si se puede, si está activada, si solo con la pantalla encendida, si el modelo ya está
/// descargado, si tiene el permiso de abrirse sola y el del micrófono, y si está escuchando ahora.
class WakeStatus {
  const WakeStatus({
    this.available = false,
    this.enabled = false,
    this.screenOnly = true,
    this.modelReady = false,
    this.overlay = false,
    this.microphone = false,
    this.running = false,
  });

  final bool available;
  final bool enabled;
  final bool screenOnly;
  final bool modelReady;
  final bool overlay;
  final bool microphone;
  final bool running;

  factory WakeStatus.fromMap(Map<Object?, Object?> raw) => WakeStatus(
    available: raw['available'] as bool? ?? false,
    enabled: raw['enabled'] as bool? ?? false,
    screenOnly: raw['screenOnly'] as bool? ?? true,
    modelReady: raw['modelReady'] as bool? ?? false,
    overlay: raw['overlay'] as bool? ?? false,
    microphone: raw['microphone'] as bool? ?? false,
    running: raw['running'] as bool? ?? false,
  );
}

/// El paquete fijo del chat de Kyra en la lista de apps de la voz.
const kyraChatPackage = 'kyra.chat';

/// El motor de la voz propia de Kyra (el modelo entrenado con la voz grabada, sin internet; `KyraNeuralVoice.kt`). Solo sale en la lista de
/// motores si el modelo viene en la app. Tiene una sola voz y no cambia de tono.
const kyraVoiceEngine = 'kyra.neural';

class AndroidVoiceReader implements VoiceReader {
  static const _channel = MethodChannel('kyora/voice');

  Future<T?> _call<T>(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<T>(method, args);
    } on PlatformException {
      return null;
    } on MissingPluginException {
      return null;
    }
  }

  @override
  Future<bool> isAccessGranted() async => (await _call<bool>('isAccessGranted')) ?? false;

  @override
  Future<void> openAccessSettings() => _call<bool>('openAccessSettings');

  @override
  Future<VoiceConfig> load() async {
    final raw = await _call<Map<Object?, Object?>>('getConfig');
    if (raw == null) return const VoiceConfig();
    return VoiceConfig(
      enabled: (raw['enabled'] as bool?) ?? false,
      packages: {for (final p in (raw['packages'] as List<Object?>? ?? const [])) ?p as String?},
      voice: raw['voice'] as String?,
      engine: raw['engine'] as String?,
      rate: (raw['rate'] as num?)?.toDouble() ?? VoiceConfig.defaultRate,
      pitch: (raw['pitch'] as num?)?.toDouble() ?? VoiceConfig.defaultPitch,
    );
  }

  @override
  Future<void> save(VoiceConfig config) => _call<bool>('setConfig', {
    'enabled': config.enabled,
    'packages': config.packages.toList(),
    'voice': config.voice,
    'engine': config.engine,
    'rate': config.rate,
    'pitch': config.pitch,
  });

  @override
  Future<void> test(String phrase, {VoiceConfig? config}) => _call<bool>('testSpeak', {
    'text': phrase,
    if (config != null) ...{'voice': config.voice, 'engine': config.engine, 'rate': config.rate, 'pitch': config.pitch},
  });

  @override
  Future<List<VoiceOption>> voices({String? engine}) async {
    final raw = await _call<List<Object?>>('listVoices', {'engine': engine});
    return [for (final v in raw ?? const []) if (v is Map<Object?, Object?>) VoiceOption.fromMap(v)];
  }

  @override
  Future<({List<VoiceEngine> engines, String? system})> engines() async {
    final raw = await _call<Map<Object?, Object?>>('listEngines');
    final list = raw?['engines'] as List<Object?>? ?? const [];
    return (
      engines: [
        for (final e in list)
          if (e is Map<Object?, Object?>) VoiceEngine(name: e['name'] as String? ?? '', label: e['label'] as String? ?? ''),
      ],
      system: raw?['default'] as String?,
    );
  }

  @override
  Future<void> installVoices() => _call<bool>('installVoices');

  @override
  Future<WakeStatus> wakeStatus() async {
    final raw = await _call<Map<Object?, Object?>>('wakeStatus');
    return raw == null ? const WakeStatus() : WakeStatus.fromMap(raw);
  }

  @override
  Future<void> setWake({required bool enabled, required bool screenOnly}) => _call<bool>('setWake', {'enabled': enabled, 'screenOnly': screenOnly});

  @override
  Future<bool> downloadWakeModel() async => (await _call<bool>('downloadWakeModel')) ?? false;

  @override
  Future<void> openOverlaySettings() => _call<bool>('openOverlaySettings');

  @override
  Future<AssistConfig> loadAssist() async {
    final raw = await _call<Map<Object?, Object?>>('getAssist');
    return raw == null ? const AssistConfig() : AssistConfig.fromMap(raw);
  }

  @override
  Future<void> saveAssist(AssistConfig config) => _call<bool>('setAssist', config.toMap());

  @override
  Future<void> testBattery() => _call<bool>('testBattery');
}

class FakeVoiceReader implements VoiceReader {
  FakeVoiceReader({
    this.granted = false,
    this.config = const VoiceConfig(),
    this.available = const [],
    this.installed = const [],
    this.system,
  });

  bool granted;
  VoiceConfig config;

  /// Las voces que hay (las mismas para cualquier motor) y los motores.
  List<VoiceOption> available;
  List<VoiceEngine> installed;
  String? system;

  int openedSettings = 0;
  int openedInstall = 0;
  final List<String> spoken = [];

  /// Con qué se dijo cada frase de [spoken] (`null`: con lo guardado).
  final List<VoiceConfig?> spokenWith = [];

  @override
  Future<bool> isAccessGranted() async => granted;

  @override
  Future<void> openAccessSettings() async => openedSettings++;

  @override
  Future<VoiceConfig> load() async => config;

  @override
  Future<void> save(VoiceConfig next) async => config = next;

  @override
  Future<void> test(String phrase, {VoiceConfig? config}) async {
    spoken.add(phrase);
    spokenWith.add(config);
  }

  @override
  Future<List<VoiceOption>> voices({String? engine}) async => available;

  @override
  Future<({List<VoiceEngine> engines, String? system})> engines() async => (engines: installed, system: system);

  @override
  Future<void> installVoices() async => openedInstall++;

  /// La escucha de «Kyra» falsa: lo que hay, si la descarga del modelo sale bien y las veces que se abrió el permiso.
  WakeStatus wake = const WakeStatus(available: true, microphone: true);
  bool downloadWorks = true;
  int openedOverlay = 0;

  @override
  Future<WakeStatus> wakeStatus() async => wake;

  @override
  Future<void> setWake({required bool enabled, required bool screenOnly}) async => wake = WakeStatus(
    available: wake.available,
    enabled: enabled,
    screenOnly: screenOnly,
    modelReady: wake.modelReady,
    overlay: wake.overlay,
    microphone: wake.microphone,
    running: enabled && wake.modelReady,
  );

  @override
  Future<bool> downloadWakeModel() async {
    if (!downloadWorks) return false;
    wake = WakeStatus(available: wake.available, enabled: wake.enabled, screenOnly: wake.screenOnly, modelReady: true, overlay: wake.overlay, microphone: wake.microphone);
    return true;
  }

  @override
  Future<void> openOverlaySettings() async => openedOverlay++;

  /// Lo demás del asistente (falso) y las veces que se probó la batería.
  AssistConfig assist = const AssistConfig();
  int batteryTests = 0;

  @override
  Future<AssistConfig> loadAssist() async => assist;

  @override
  Future<void> saveAssist(AssistConfig config) async => assist = config;

  @override
  Future<void> testBattery() async => batteryTests++;
}
