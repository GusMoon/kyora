import 'package:flutter/foundation.dart';

import '../data/voice_reader.dart';
import '../voice/voice_commands.dart';

/// La voz de KyraAdmin en Configuración → Voz: encenderla, dar el acceso a notificaciones, elegir de qué apps se leen, **cómo suena** (el
/// motor, la voz, la velocidad y el tono) y probarla. Con la pantalla apagada, Android (el servicio `KyraNotificationListener`) lee en voz
/// alta lo que llegue de esas apps con esa voz.
class VoiceController extends ChangeNotifier {
  VoiceController(this._reader, {VoiceCommands? commands}) : commands = commands ?? VoiceCommands.memory();

  final VoiceReader _reader;

  /// Lo que se puede pedir por voz (Configuración → Voz → Comandos).
  final VoiceCommands commands;

  /// La frase de ejemplo de «Probar voz».
  static const sample = 'Mensaje de WhatsApp. Ana dice: ya llegué, te espero abajo.';

  VoiceConfig _config = const VoiceConfig();

  bool get enabled => _config.enabled;
  Set<String> get packages => _config.packages;

  /// La voz elegida (`null`: la de por defecto en español), el motor (`null`: el del sistema), la velocidad y el tono.
  String? get voice => _config.voice;
  String? get engine => _config.engine;
  double get rate => _config.rate;
  double get pitch => _config.pitch;

  /// Las voces en español del motor elegido: primero las que suenan más naturales (las ordena Android por calidad).
  List<VoiceOption> voices = const [];

  /// Los motores instalados y el del sistema.
  List<VoiceEngine> engines = const [];
  String? systemEngine;

  /// ¿Ya tiene el acceso a notificaciones? (`null` hasta que se pregunta)
  bool? granted;
  bool _loaded = false;

  bool get loaded => _loaded;

  /// Lee la configuración, el permiso, los motores y las voces (al abrir la ficha y al volver de los ajustes de Android).
  Future<void> refresh() async {
    _config = await _reader.load();
    granted = await _reader.isAccessGranted();
    final found = await _reader.engines();
    engines = found.engines;
    systemEngine = found.system;
    voices = _sorted(await _reader.voices(engine: _config.engine));
    wake = await _reader.wakeStatus();
    assist = await _reader.loadAssist();
    // el interruptor general es de la app (lo que se eligió en Configuración): Android lo copia
    if (assist.masterOn != commands.active) {
      assist = assist.copyWith(masterOn: commands.active);
      await _reader.saveAssist(assist);
    }
    _loaded = true;
    notifyListeners();
  }

  /// **El interruptor general de la voz de Kyra**: encendido, funciona todo lo que esté elegido; apagado, nada de voz (se deja de escuchar
  /// «Kyra», los comandos no hacen nada, no se leen avisos ni se avisa de la batería), y lo elegido se conserva.
  bool get active => commands.active;

  Future<void> setActive(bool value) async {
    await commands.setActive(value);
    assist = assist.copyWith(masterOn: value);
    notifyListeners();
    await _reader.saveAssist(assist);
    await _refreshWake();
  }

  /// Le dice a Android cómo está el interruptor general (al arrancar la app: así vale desde el primer momento, sin abrir Configuración).
  Future<void> syncMaster() async {
    final current = await _reader.loadAssist();
    if (current.masterOn != commands.active) await _reader.saveAssist(current.copyWith(masterOn: commands.active));
  }

  // ---- lo demás del asistente (ronda 18) ----

  /// Pausar lo que suena, cómo se leen los avisos, la escucha de «Kyra» y la batería.
  AssistConfig assist = const AssistConfig();

  /// Cambia algo de [assist] (sin guardar si [save] es `false`: mientras se arrastra un deslizador).
  Future<void> setAssist(AssistConfig next, {bool save = true}) async {
    assist = next;
    notifyListeners();
    if (save) await _reader.saveAssist(next);
  }

  /// Dice ya el nivel de la batería.
  Future<void> testBattery() => _reader.testBattery();

  /// Las que suenan más humanas primero (más calidad, descargadas, de México), y después por nombre.
  static List<VoiceOption> _sorted(List<VoiceOption> all) {
    int country(VoiceOption v) => v.locale.toUpperCase().endsWith('MX') ? 0 : (v.locale.toUpperCase().endsWith('US') ? 1 : 2);
    return [...all]..sort((a, b) {
        final byQuality = b.quality.compareTo(a.quality);
        if (byQuality != 0) return byQuality;
        if (a.installed != b.installed) return a.installed ? -1 : 1;
        final byCountry = country(a).compareTo(country(b));
        return byCountry != 0 ? byCountry : a.name.compareTo(b.name);
      });
  }

  Future<void> setEnabled(bool value) => _update(_config.copyWith(enabled: value));

  bool reads(String package) => packages.contains(package);

  /// Pone o quita una app de la lista que se lee.
  Future<void> toggle(String package) {
    final next = {...packages};
    if (!next.remove(package)) next.add(package);
    return _update(_config.copyWith(packages: next));
  }

  /// Elige la voz [name] (`null`: la de por defecto) y la dice para escucharla.
  Future<void> selectVoice(String? name) async {
    await _update(_config.copyWith(voice: () => name));
    await test();
  }

  /// Escucha la voz [name] con la velocidad y el tono de ahora, sin elegirla.
  Future<void> preview(String name) => _reader.test(sample, config: _config.copyWith(voice: () => name));

  /// Elige el motor [name] (`null`: el del sistema): cambia la lista de voces y la voz vuelve a la de por defecto.
  Future<void> selectEngine(String? name) async {
    if (name == _config.engine) return;
    await _update(_config.copyWith(engine: () => name, voice: () => null));
    voices = _sorted(await _reader.voices(engine: name));
    notifyListeners();
  }

  /// Cambia la velocidad (sin guardar todavía: mientras se arrastra el deslizador). Se guarda con [commit].
  void setRate(double value) {
    _config = _config.copyWith(rate: value.clamp(VoiceConfig.minRate, VoiceConfig.maxRate).toDouble());
    notifyListeners();
  }

  /// Cambia el tono (sin guardar todavía). Se guarda con [commit].
  void setPitch(double value) {
    _config = _config.copyWith(pitch: value.clamp(VoiceConfig.minPitch, VoiceConfig.maxPitch).toDouble());
    notifyListeners();
  }

  /// Guarda la velocidad y el tono y los hace escuchar.
  Future<void> commit() async {
    await _reader.save(_config);
    await test();
  }

  /// Vuelve a la velocidad y el tono de siempre.
  Future<void> resetTone() => _update(_config.copyWith(rate: VoiceConfig.defaultRate, pitch: VoiceConfig.defaultPitch));

  // ---- la escucha de «Kyra» ----

  /// Cómo está la escucha de «Kyra» (se vuelve a mirar en [refresh] y al cambiarla).
  WakeStatus wake = const WakeStatus();

  /// Se está descargando el modelo, y si la última descarga falló.
  bool downloading = false;
  bool downloadFailed = false;

  Future<void> _refreshWake() async {
    wake = await _reader.wakeStatus();
    notifyListeners();
  }

  /// Activa o quita la escucha de «Kyra». La primera vez descarga el modelo (si falla, no se activa).
  Future<void> setWake(bool enabled) async {
    if (enabled && !wake.modelReady) {
      downloading = true;
      downloadFailed = false;
      notifyListeners();
      final ok = await _reader.downloadWakeModel();
      downloading = false;
      downloadFailed = !ok;
      if (!ok) {
        notifyListeners();
        return;
      }
    }
    await _reader.setWake(enabled: enabled, screenOnly: wake.screenOnly);
    await _refreshWake();
  }

  /// Escuchar solo con la pantalla encendida (gasta menos batería) o siempre.
  Future<void> setWakeScreenOnly(bool value) async {
    await _reader.setWake(enabled: wake.enabled, screenOnly: value);
    await _refreshWake();
  }

  Future<void> openOverlaySettings() => _reader.openOverlaySettings();

  Future<void> openAccessSettings() => _reader.openAccessSettings();

  Future<void> installVoices() => _reader.installVoices();

  Future<void> test() => _reader.test(sample, config: _config);

  /// Una descripción corta de la voz [v] para la lista: «Voz 3 · México · natural · red».
  static String describe(VoiceOption v, int index) => [
    'Voz ${index + 1}',
    v.country,
    if (v.natural) 'natural',
    if (v.network) 'con internet',
    if (!v.installed) 'sin descargar',
  ].join(' · ');

  Future<void> _update(VoiceConfig next) async {
    _config = next;
    notifyListeners();
    await _reader.save(_config);
  }
}
