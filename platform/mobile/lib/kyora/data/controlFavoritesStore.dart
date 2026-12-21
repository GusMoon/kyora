import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Dónde se recuerdan las apps favoritas del Control (el id de cada una, en el orden en que se marcaron). Las favoritas salen primero.
abstract class ControlFavoritesStore {
  List<String> load();
  Future<void> save(List<String> ids);
}

class MemoryControlFavoritesStore implements ControlFavoritesStore {
  List<String> ids = [];

  @override
  List<String> load() => List.of(ids);

  @override
  Future<void> save(List<String> value) async => ids = List.of(value);
}

class PrefsControlFavoritesStore implements ControlFavoritesStore {
  PrefsControlFavoritesStore._(this._prefs);

  static const _key = 'control.favorites';

  final SharedPreferences _prefs;

  static Future<PrefsControlFavoritesStore> open() async => PrefsControlFavoritesStore._(await SharedPreferences.getInstance());

  @override
  List<String> load() {
    final text = _prefs.getString(_key);
    if (text == null) return [];
    try {
      return [for (final id in jsonDecode(text) as List) if (id is String) id];
    } on Object {
      return [];
    }
  }

  @override
  Future<void> save(List<String> ids) => _prefs.setString(_key, jsonEncode(ids));
}
