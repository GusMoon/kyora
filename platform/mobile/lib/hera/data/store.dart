/// Lo que HERA recuerda en el teléfono (ajustes, recordatorios, mensajes guardados): pares de texto.
library;

import 'package:shared_preferences/shared_preferences.dart';

abstract class HeraStore {
  String? get(String key);

  /// Con `null` se borra.
  Future<void> set(String key, String? value);
}

class MemoryHeraStore implements HeraStore {
  MemoryHeraStore([Map<String, String>? values]) : values = values ?? {};

  final Map<String, String> values;

  @override
  String? get(String key) => values[key];

  @override
  Future<void> set(String key, String? value) async => value == null ? values.remove(key) : values[key] = value;
}

class PrefsHeraStore implements HeraStore {
  PrefsHeraStore._(this._prefs);

  static Future<PrefsHeraStore> open() async => PrefsHeraStore._(await SharedPreferences.getInstance());

  final SharedPreferences _prefs;

  @override
  String? get(String key) => _prefs.getString('hera.$key');

  @override
  Future<void> set(String key, String? value) async {
    if (value == null) {
      await _prefs.remove('hera.$key');
    } else {
      await _prefs.setString('hera.$key', value);
    }
  }
}
