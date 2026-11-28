import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Lo que Kyra puede hacer por voz (Configuración → Voz → Comandos). Cada capacidad se enciende o apaga.
enum VoiceSkill {
  apps('Abrir apps', ['«Abre WhatsApp»', '«Busca la app de mapas»']),
  web('Abrir páginas web', ['«Abre youtube punto com»', '«Abre la página de Amazon»']),
  search('Buscar en internet', ['«Busca recetas de pozole»', '«Busca en YouTube música para estudiar»']),
  sections('Abrir funciones de Kyra', ['«Abre Finanzas»', '«Abre la configuración de voz»']),
  agenda('Crear y editar en el calendario', ['«Recuérdame mañana a las 9 pagar la luz»', '«Agenda el viernes a las 5 dentista»', '«Mueve dentista al lunes»']),
  music('Música', ['«Pon música»', '«Reproduce Soda Stereo»', '«Pausa» · «Siguiente»']),
  system('El teléfono', ['«¿Cuánta batería tengo?»', '«Abre el wifi»', '«Apaga la pantalla»']),
  info('Hora y agenda', ['«¿Qué hora es?»', '«¿Qué tengo mañana?»']);

  const VoiceSkill(this.label, this.examples);

  final String label;
  final List<String> examples;
}

/// El buscador para «busca …».
enum SearchEngine {
  google('Google', 'https://www.google.com/search?q='),
  duckduckgo('DuckDuckGo', 'https://duckduckgo.com/?q='),
  bing('Bing', 'https://www.bing.com/search?q=');

  const SearchEngine(this.label, this.prefix);

  final String label;
  final String prefix;

  Uri query(String q) => Uri.parse('$prefix${Uri.encodeQueryComponent(q)}');
}

/// La configuración de los **comandos de voz** (ronda 18): qué capacidades están encendidas, el buscador, si Kyra **confirma** antes de crear,
/// cambiar o borrar algo (con un «sí» hablado, sin ventanas) y si **contesta en voz alta**. Se guarda en el teléfono.
class VoiceCommands extends ChangeNotifier {
  VoiceCommands._(this._prefs, {Set<VoiceSkill>? enabled, SearchEngine engine = SearchEngine.google, bool confirm = false, bool spoken = true, bool active = true})
    : _enabled = enabled ?? _loadSkills(_prefs),
      _active = _prefs?.getBool(_activeKey) ?? active,
      _engine = _loadEngine(_prefs) ?? engine,
      _confirm = _prefs?.getBool(_confirmKey) ?? confirm,
      _spoken = _prefs?.getBool(_spokenKey) ?? spoken;

  /// Los guardados en el teléfono.
  static Future<VoiceCommands> open() async => VoiceCommands._(await SharedPreferences.getInstance());

  /// En memoria (las pruebas).
  factory VoiceCommands.memory({Set<VoiceSkill>? enabled, SearchEngine engine = SearchEngine.google, bool confirm = false, bool spoken = true, bool active = true}) =>
      VoiceCommands._(null, enabled: enabled ?? VoiceSkill.values.toSet(), engine: engine, confirm: confirm, spoken: spoken, active: active);

  static const _activeKey = 'voice.cmd.active';
  static const _skillsKey = 'voice.cmd.off';
  static const _engineKey = 'voice.cmd.engine';
  static const _confirmKey = 'voice.cmd.confirm';
  static const _spokenKey = 'voice.cmd.spoken';

  final SharedPreferences? _prefs;
  bool _active;
  Set<VoiceSkill> _enabled;
  SearchEngine _engine;
  bool _confirm;
  bool _spoken;

  static Set<VoiceSkill> _loadSkills(SharedPreferences? prefs) {
    final off = prefs?.getStringList(_skillsKey) ?? const [];
    return {for (final s in VoiceSkill.values) if (!off.contains(s.name)) s};
  }

  static SearchEngine? _loadEngine(SharedPreferences? prefs) {
    final name = prefs?.getString(_engineKey);
    return SearchEngine.values.where((e) => e.name == name).firstOrNull;
  }

  /// **El interruptor general de la voz de Kyra** (Configuración → Voz, arriba): apagado, no hace nada de voz (ni escucha «Kyra», ni comandos,
  /// ni lee avisos, ni avisa de la batería); lo que cada cosa tenga elegido se conserva para cuando se vuelva a encender.
  bool get active => _active;

  Future<void> setActive(bool value) async {
    if (value == _active) return;
    _active = value;
    notifyListeners();
    await _prefs?.setBool(_activeKey, value);
  }

  /// ¿Se puede hacer [skill]? Con la voz apagada, nada.
  bool allows(VoiceSkill skill) => _active && _enabled.contains(skill);
  SearchEngine get engine => _engine;

  /// Confirmar en voz alta antes de crear, cambiar o borrar.
  bool get confirm => _confirm;

  /// Contestar en voz alta (si no, solo se ve).
  bool get spoken => _spoken;

  Future<void> setSkill(VoiceSkill skill, bool on) async {
    if (on == allows(skill)) return;
    _enabled = on ? {..._enabled, skill} : ({..._enabled}..remove(skill));
    notifyListeners();
    await _prefs?.setStringList(_skillsKey, [for (final s in VoiceSkill.values) if (!_enabled.contains(s)) s.name]);
  }

  Future<void> setEngine(SearchEngine value) async {
    if (value == _engine) return;
    _engine = value;
    notifyListeners();
    await _prefs?.setString(_engineKey, value.name);
  }

  Future<void> setConfirm(bool value) async {
    if (value == _confirm) return;
    _confirm = value;
    notifyListeners();
    await _prefs?.setBool(_confirmKey, value);
  }

  Future<void> setSpoken(bool value) async {
    if (value == _spoken) return;
    _spoken = value;
    notifyListeners();
    await _prefs?.setBool(_spokenKey, value);
  }
}
