import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

/// Una división de la cuadrícula de apps: un nombre que pone la persona y las apps (paquetes) que metió en ella, en orden.
class AppDivision {
  const AppDivision({required this.id, required this.name, this.packages = const []});

  final String id;
  final String name;
  final List<String> packages;

  AppDivision copyWith({String? name, List<String>? packages}) => AppDivision(id: id, name: name ?? this.name, packages: packages ?? this.packages);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'packages': packages};

  static AppDivision? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], name = json['name'], packages = json['packages'];
    if (id is! String || name is! String) return null;
    return AppDivision(id: id, name: name, packages: packages is List ? [for (final p in packages) if (p is String) p] : const []);
  }
}

/// Dónde se recuerdan las divisiones (en el teléfono).
abstract class AppDivisionsStore {
  List<AppDivision> load();
  Future<void> save(List<AppDivision> divisions);
}

class MemoryAppDivisionsStore implements AppDivisionsStore {
  MemoryAppDivisionsStore([List<AppDivision>? initial]) : divisions = [...?initial];

  List<AppDivision> divisions;

  @override
  List<AppDivision> load() => [...divisions];

  @override
  Future<void> save(List<AppDivision> value) async => divisions = [...value];
}

class PrefsAppDivisionsStore implements AppDivisionsStore {
  PrefsAppDivisionsStore._(this._prefs);

  static const key = 'apps.divisions';

  final SharedPreferences _prefs;

  static Future<PrefsAppDivisionsStore> open() async => PrefsAppDivisionsStore._(await SharedPreferences.getInstance());

  @override
  List<AppDivision> load() {
    final text = _prefs.getString(key);
    if (text == null) return [];
    try {
      final list = jsonDecode(text);
      if (list is! List) return [];
      return [for (final item in list) ?AppDivision.fromJson(item)];
    } on FormatException {
      return [];
    }
  }

  @override
  Future<void> save(List<AppDivision> divisions) => _prefs.setString(key, jsonEncode([for (final d in divisions) d.toJson()]));
}
