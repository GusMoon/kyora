import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'tv_device.dart';

/// Dónde se recuerdan las televisiones ya conocidas (con su clave de emparejamiento, su MAC y sus apps favoritas).
abstract class TvStore {
  List<TvDevice> load();
  Future<void> save(List<TvDevice> devices);
}

class MemoryTvStore implements TvStore {
  List<TvDevice> devices = [];

  @override
  List<TvDevice> load() => List.of(devices);

  @override
  Future<void> save(List<TvDevice> value) async => devices = List.of(value);
}

class PrefsTvStore implements TvStore {
  PrefsTvStore._(this._prefs);

  static const _key = 'tv.devices';

  final SharedPreferences _prefs;

  static Future<PrefsTvStore> open() async => PrefsTvStore._(await SharedPreferences.getInstance());

  @override
  List<TvDevice> load() {
    final text = _prefs.getString(_key);
    if (text == null) return [];
    try {
      return [for (final j in jsonDecode(text) as List) ?TvDevice.fromJson(j)];
    } on Object {
      return [];
    }
  }

  @override
  Future<void> save(List<TvDevice> devices) => _prefs.setString(_key, jsonEncode([for (final d in devices) d.toJson()]));
}
