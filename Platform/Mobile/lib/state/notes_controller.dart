import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/note_store.dart';
import '../models/note.dart';

/// Sube un archivo al servidor. Devuelve el texto del error, o `null` si salió bien (es `CloudController.upload`).
typedef NoteUploader = Future<String?> Function({required String name, required String mime, required Uint8List bytes});

/// Las notas del teléfono: se guardan al instante en el teléfono y, si quieres, cada una se sube al servidor como un archivo `.md`.
class NotesController extends ChangeNotifier {
  NotesController(this._store, {this.uploader, DateTime Function()? now, String Function()? newId})
    : _now = now ?? (() => DateTime.now().toUtc()),
      _newId = newId ?? (() => const Uuid().v4());

  final NoteStore _store;

  /// Con qué se sube al servidor; sin esto (sin Supabase) la opción no sale.
  final NoteUploader? uploader;
  final DateTime Function() _now;
  final String Function() _newId;

  List<Note> _notes = const [];
  bool loaded = false;
  bool _disposed = false;

  /// Las notas, la que se tocó más tarde primero.
  List<Note> get items => [..._notes]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  bool get canUpload => uploader != null;

  Note? byId(String id) => _notes.where((n) => n.id == id).firstOrNull;

  Future<void> start() async {
    _notes = await _store.load();
    loaded = true;
    _tell();
  }

  /// Una nota nueva (vacía: no se guarda hasta que se escriba algo, ver [save]).
  Note blank() => Note(id: _newId(), title: '', body: '', createdAt: _now(), updatedAt: _now());

  /// Guarda lo escrito (crea la nota si es nueva). Una nota sin título ni texto no se guarda (y si ya existía, se borra).
  Future<Note?> save(Note note, {required String title, required String body}) async {
    final empty = title.trim().isEmpty && body.trim().isEmpty;
    final current = byId(note.id);
    if (empty) {
      if (current != null) await delete(current);
      return null;
    }
    if (current != null && current.title == title && current.body == body) return current;
    var at = _now();
    if (current != null && !at.isAfter(current.updatedAt)) at = current.updatedAt.add(const Duration(milliseconds: 1));
    final next = (current ?? note).copyWith(title: title, body: body, updatedAt: at);
    _notes = [for (final n in _notes) if (n.id != next.id) n, next];
    await _store.save(_notes);
    _tell();
    return next;
  }

  Future<void> delete(Note note) async {
    _notes = [for (final n in _notes) if (n.id != note.id) n];
    await _store.save(_notes);
    _tell();
  }

  /// Sube una copia de la nota al servidor. Devuelve el texto del error, o `null` si salió bien.
  Future<String?> upload(Note note) async {
    final send = uploader;
    if (send == null) return 'Para subir notas hace falta tener sesión y conexión.';
    final current = byId(note.id) ?? note;
    final error = await send(name: current.fileName, mime: 'text/markdown', bytes: Uint8List.fromList(utf8.encode(current.fileText)));
    if (error != null) return error;
    final stored = byId(current.id);
    if (stored != null) {
      _notes = [for (final n in _notes) n.id == stored.id ? stored.copyWith(uploadedAt: _now()) : n];
      await _store.save(_notes);
      _tell();
    }
    return null;
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
