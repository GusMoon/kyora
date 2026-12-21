import 'package:shared_preferences/shared_preferences.dart';

/// Dónde se recuerda el modelo elegido para Claude Code en la sección CLAUDE (vacío: el que Claude Code use por defecto).
abstract class ClaudeModelStore {
  Future<String> load();
  Future<void> save(String model);
}

class MemoryClaudeModelStore implements ClaudeModelStore {
  MemoryClaudeModelStore([this.model = '']);

  String model;

  @override
  Future<String> load() async => model;

  @override
  Future<void> save(String value) async => model = value;
}

class PrefsClaudeModelStore implements ClaudeModelStore {
  static const _key = 'claude.model';

  @override
  Future<String> load() async {
    try {
      return (await SharedPreferences.getInstance()).getString(_key) ?? '';
    } on Object {
      return ''; // sin preferencias (o en pruebas): el de siempre
    }
  }

  @override
  Future<void> save(String model) async {
    try {
      await (await SharedPreferences.getInstance()).setString(_key, model);
    } on Object {
      // no se recuerda: no pasa nada
    }
  }
}
