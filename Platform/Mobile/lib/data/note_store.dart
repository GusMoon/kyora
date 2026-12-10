import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/note.dart';

/// Dónde se guardan las notas en el teléfono (no salen de aquí salvo que subas una al servidor).
abstract class NoteStore {
  Future<List<Note>> load();
  Future<void> save(List<Note> notes);
}

class MemoryNoteStore implements NoteStore {
  List<Note> notes = [];

  @override
  Future<List<Note>> load() async => List.of(notes);

  @override
  Future<void> save(List<Note> value) async => notes = List.of(value);
}

/// Una lista en JSON dentro de las preferencias, una por cuenta. Lo dañado se ignora antes que fallar al abrir.
class PrefsNoteStore implements NoteStore {
  PrefsNoteStore._(this._prefs, this._key);

  final SharedPreferences _prefs;
  final String _key;

  static Future<PrefsNoteStore> open(String userId) async => PrefsNoteStore._(await SharedPreferences.getInstance(), 'notes.$userId');

  @override
  Future<List<Note>> load() async {
    final raw = _prefs.getString(_key);
    if (raw == null) return [];
    try {
      return [for (final item in jsonDecode(raw) as List<dynamic>) Note.fromJson(Map<String, Object?>.from(item as Map))];
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<Note> notes) => _prefs.setString(_key, jsonEncode([for (final n in notes) n.toJson()]));
}
