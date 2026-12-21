import 'package:shared_preferences/shared_preferences.dart';

/// Lo que de Mobile gasta internet y se puede dejar en pausa cuando el teléfono usa **datos móviles** (Config › Uso de datos).
enum DataUse {
  server('Servidor', 'Los archivos de la nube, lo que ocupa tu proyecto de Supabase y las subidas.', false),
  music('Música de la nube', 'La lista de canciones enviadas desde la PC y guardarlas en el teléfono.', false),
  claude('Claude y la PC', 'El puente con la PC: sesiones, permisos y avisos de Claude Code.', true),
  sync('Calendario y notas', 'Subir y bajar tus eventos y notas.', true),
  weather('Clima', 'El tiempo de tu ciudad.', true),
  presence('Usuarios en línea', 'El latido de presencia y quién está conectado.', false);

  const DataUse(this.label, this.hint, this.allowedByDefault);

  /// Cómo se llama en Config.
  final String label;

  /// Qué incluye.
  final String hint;

  /// ¿Sigue funcionando con datos móviles si no se toca nada? (lo pesado viene apagado).
  final bool allowedByDefault;

  String get key => 'data.use.$name';
}

/// Quien decide si una función puede usar internet ahora. Las funciones lo consultan **antes** de hablar con la red; con Wi-Fi siempre dice sí.
abstract interface class DataGate {
  /// ¿[use] puede usar internet ahora mismo?
  bool allows(DataUse use);

  /// Lo que se le dice a la persona cuando algo se queda en pausa.
  static const pausedText = 'Datos móviles: en pausa para ahorrar. Se cambia en Config › Uso de datos.';

  /// Sin límites (las pruebas y lo que no tiene ajustes).
  static const DataGate open = _OpenGate();
}

class _OpenGate implements DataGate {
  const _OpenGate();

  @override
  bool allows(DataUse use) => true;
}

/// Dónde se guardan los ajustes de Uso de datos.
abstract class DataUsageStore {
  /// ¿Está encendido el ahorro? (de serie, sí).
  bool get saver;

  /// ¿Esta función sigue con datos móviles?
  bool allowed(DataUse use);

  Future<void> setSaver(bool value);
  Future<void> setAllowed(DataUse use, bool value);
}

/// En el teléfono (preferencias).
class PrefsDataUsageStore implements DataUsageStore {
  PrefsDataUsageStore._(this._prefs);

  static Future<PrefsDataUsageStore> open() async => PrefsDataUsageStore._(await SharedPreferences.getInstance());

  static const saverKey = 'data.saver';

  final SharedPreferences _prefs;

  @override
  bool get saver => _prefs.getBool(saverKey) ?? true;

  @override
  bool allowed(DataUse use) => _prefs.getBool(use.key) ?? use.allowedByDefault;

  @override
  Future<void> setSaver(bool value) => _prefs.setBool(saverKey, value);

  @override
  Future<void> setAllowed(DataUse use, bool value) => _prefs.setBool(use.key, value);
}

/// En memoria (las pruebas).
class MemoryDataUsageStore implements DataUsageStore {
  MemoryDataUsageStore({this.saver = true});

  @override
  bool saver;

  final Map<DataUse, bool> _allowed = {};

  @override
  bool allowed(DataUse use) => _allowed[use] ?? use.allowedByDefault;

  @override
  Future<void> setSaver(bool value) async => saver = value;

  @override
  Future<void> setAllowed(DataUse use, bool value) async => _allowed[use] = value;
}
