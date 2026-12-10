import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/agenda.dart';

/// Dónde se guarda la agenda en el teléfono (tareas, recordatorios y hábitos). No sale del teléfono.
abstract class AgendaStore {
  Future<AgendaData> load();
  Future<void> save(AgendaData data);
}

/// Un almacén que se abre la primera vez que se usa (el de `SharedPreferences` se abre con `await`).
class LazyAgendaStore implements AgendaStore {
  LazyAgendaStore(this._open);

  final Future<AgendaStore> Function() _open;
  late final Future<AgendaStore> _store = _open();

  @override
  Future<AgendaData> load() async => (await _store).load();

  @override
  Future<void> save(AgendaData data) async => (await _store).save(data);
}

/// En memoria (para las pruebas).
class MemoryAgendaStore implements AgendaStore {
  MemoryAgendaStore([this.data = const AgendaData()]);

  AgendaData data;
  int saves = 0;

  @override
  Future<AgendaData> load() async => data;

  @override
  Future<void> save(AgendaData data) async {
    this.data = data;
    saves++;
  }
}

class PrefsAgendaStore implements AgendaStore {
  PrefsAgendaStore(this._prefs);

  final SharedPreferences _prefs;

  static Future<PrefsAgendaStore> open() async => PrefsAgendaStore(await SharedPreferences.getInstance());

  static const _tasks = 'agenda.tasks', _reminders = 'agenda.reminders', _habits = 'agenda.habits';

  List<T> _read<T>(String key, T Function(Map<String, Object?>) parse) {
    final raw = _prefs.getString(key);
    if (raw == null || raw.isEmpty) return [];
    try {
      final list = jsonDecode(raw) as List;
      final out = <T>[];
      for (final row in list) {
        try {
          out.add(parse((row as Map).cast<String, Object?>()));
        } catch (_) {
          // una fila que no se entiende no tumba las demás
        }
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<AgendaData> load() async => AgendaData(
    tasks: _read(_tasks, Task.fromJson),
    reminders: _read(_reminders, Reminder.fromJson),
    habits: _read(_habits, Habit.fromJson),
  );

  @override
  Future<void> save(AgendaData data) async {
    await _prefs.setString(_tasks, jsonEncode([for (final t in data.tasks) t.toJson()]));
    await _prefs.setString(_reminders, jsonEncode([for (final r in data.reminders) r.toJson()]));
    await _prefs.setString(_habits, jsonEncode([for (final h in data.habits) h.toJson()]));
  }
}
