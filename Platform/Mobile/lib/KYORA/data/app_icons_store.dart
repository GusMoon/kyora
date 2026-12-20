import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Lo que se recuerda de los iconos de las apps: cuál del paquete se le puso a cada una (paquete de Android → nombre del icono) y si se
/// usa el icono sugerido en las que no tienen uno elegido.
class AppIconsData {
  const AppIconsData({this.chosen = const {}, this.suggestAll = false});

  final Map<String, String> chosen;
  final bool suggestAll;
}

abstract class AppIconsStore {
  AppIconsData load();
  Future<void> save(AppIconsData data);
}

class MemoryAppIconsStore implements AppIconsStore {
  MemoryAppIconsStore([this.data = const AppIconsData()]);

  AppIconsData data;

  @override
  AppIconsData load() => data;

  @override
  Future<void> save(AppIconsData value) async => data = value;
}

class PrefsAppIconsStore implements AppIconsStore {
  PrefsAppIconsStore._(this._prefs);

  static const key = 'apps.icons';
  static const suggestKey = 'apps.icons.suggest';

  final SharedPreferences _prefs;

  static Future<PrefsAppIconsStore> open() async => PrefsAppIconsStore._(await SharedPreferences.getInstance());

  @override
  AppIconsData load() {
    final suggest = _prefs.getBool(suggestKey) ?? false;
    final text = _prefs.getString(key);
    if (text == null) return AppIconsData(suggestAll: suggest);
    try {
      final map = jsonDecode(text);
      if (map is! Map) return AppIconsData(suggestAll: suggest);
      return AppIconsData(chosen: {for (final e in map.entries) if (e.key is String && e.value is String) e.key as String: e.value as String}, suggestAll: suggest);
    } on FormatException {
      return AppIconsData(suggestAll: suggest);
    }
  }

  @override
  Future<void> save(AppIconsData data) async {
    await _prefs.setString(key, jsonEncode(data.chosen));
    await _prefs.setBool(suggestKey, data.suggestAll);
  }
}
