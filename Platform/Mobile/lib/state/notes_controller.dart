import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/note_store.dart';
import '../models/note.dart';
import 'cloud_controller.dart';

/// Lo que Notes necesita del servidor: subir un `.md`, borrarlo y saber qué archivos siguen allí. Avisa (es un [Listenable]) cuando cambia
/// la lista del servidor.
abstract class NoteServer implements Listenable {
  /// Sube el archivo. Devuelve el error, o el id del archivo en el servidor.
  Future<({String? error, String? id})> upload({required String name, required String mime, required Uint8List bytes});

  /// Borra ese archivo del servidor. Devuelve el texto del error, o `null` si salió bien (o si ya no estaba).
  Future<String?> remove(String id);

  /// Los ids de lo que hay ahora en el servidor, o `null` si todavía no se ha leído.
  Set<String>? get ids;

  /// Vuelve a leer el servidor.
  Future<void> refresh();
}

/// El servidor de las notas es la Nube de la app ([CloudController]).
class CloudNoteServer implements NoteServer {
  CloudNoteServer(this.cloud);

  final CloudController cloud;

  @override
  Future<({String? error, String? id})> upload({required String name, required String mime, required Uint8List bytes}) =>
      cloud.uploadFile(name: name, mime: mime, bytes: bytes);

  @override
  Future<String?> remove(String id) => cloud.deleteById(id);

  @override
  Set<String>? get ids => cloud.loaded ? {for (final f in cloud.files) f.id} : null;

  @override
  Future<void> refresh() => cloud.load();

  @override
  void addListener(VoidCallback listener) => cloud.addListener(listener);

  @override
  void removeListener(VoidCallback listener) => cloud.removeListener(listener);
}

/// Las notas del teléfono, agrupadas en **cápsulas** («General» siempre está). Se guardan al instante en el teléfono; cada una se puede
/// **subir** al servidor como un `.md`, **actualizar** allí (se sube la nueva y se borra la anterior) o **quitar** de allí. Cada Subir o
/// Actualizar deja una **versión** en su historial, y se puede volver a cualquiera.
class NotesController extends ChangeNotifier {
  NotesController(this._store, {this.server, DateTime Function()? now, String Function()? newId})
    : _now = now ?? (() => DateTime.now().toUtc()),
      _newId = newId ?? (() => const Uuid().v4()) {
    server?.addListener(_serverChanged);
  }

  /// La cápsula de las notas sin cápsula.
  static const general = 'general';

  final NoteStore _store;

  /// El servidor; sin esto (sin Supabase) no se puede subir.
  final NoteServer? server;
  final DateTime Function() _now;
  final String Function() _newId;

  List<Note> _notes = const [];
  List<Capsule> _capsules = const [];
  bool loaded = false;
  bool _disposed = false;

  /// La nota abierta (la misma en horizontal y en vertical).
  String? openId;

  /// La cápsula que se está mirando en la lista (`null` = la lista de cápsulas).
  String? browsing;

  /// Las notas, la que se tocó más tarde primero.
  List<Note> get items => [..._notes]..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));

  /// Las cápsulas que creaste (sin «General»), por nombre.
  List<Capsule> get capsules => [..._capsules]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  bool get canUpload => server != null;

  Note? byId(String id) => _notes.where((n) => n.id == id).firstOrNull;

  Capsule? capsuleById(String? id) => id == null ? null : _capsules.where((c) => c.id == id).firstOrNull;

  /// La cápsula de una nota ([general] si no tiene o si la suya ya no existe).
  String capsuleOf(Note note) => capsuleById(note.capsuleId)?.id ?? general;

  String capsuleName(String key) => key == general ? 'General' : (capsuleById(key)?.name ?? 'General');

  /// Las notas de una cápsula, la tocada más tarde primero.
  List<Note> notesIn(String key) => [
    for (final n in items)
      if (capsuleOf(n) == key) n,
  ];

  Future<void> start() async {
    _notes = await _store.load();
    _capsules = await _store.loadCapsules();
    loaded = true;
    _tell();
    _serverChanged();
  }

  /// Una nota nueva (vacía: no se guarda hasta que se escriba algo, ver [save]), con una página.
  Note blank({String? capsule}) => Note(
    id: _newId(),
    title: '',
    pages: [NotePage(id: _newId())],
    createdAt: _now(),
    updatedAt: _now(),
    capsuleId: capsule == general ? null : capsule,
  );

  /// Una página nueva, vacía.
  NotePage newPage() => NotePage(id: _newId());

  /// Guarda lo escrito (crea la nota si es nueva): el título y las [pages] o, sin ellas, el [body] en su única página. Una nota sin nada
  /// escrito no se guarda (y si ya existía, se borra).
  Future<Note?> save(Note note, {required String title, String? body, List<NotePage>? pages}) async {
    final current = byId(note.id);
    final base = current ?? note;
    final nextPages =
        pages ??
        [
          (base.pages.isEmpty ? NotePage(id: _newId()) : base.pages.first).copyWith(body: body ?? ''),
          if (base.pages.length > 1) ...base.pages.skip(1),
        ];
    final empty = title.trim().isEmpty && nextPages.every((p) => p.isEmpty);
    if (empty) {
      if (current != null) await delete(current);
      return null;
    }
    if (current != null && current.title == title && listEquals(current.pages, nextPages)) return current;
    final next = base.copyWith(title: title, pages: List.unmodifiable(nextPages), updatedAt: _after(current));
    await _put(next);
    return next;
  }

  Future<void> delete(Note note) async {
    _notes = [for (final n in _notes) if (n.id != note.id) n];
    if (openId == note.id) openId = null;
    await _store.save(_notes);
    _tell();
  }

  // ---------- el servidor ----------

  /// Sube la nota al servidor (la primera vez): queda apuntado su archivo y una versión «subida» en el historial. Devuelve el texto del
  /// error, o `null` si salió bien.
  Future<String?> upload(Note note) async {
    final current = byId(note.id) ?? note;
    final sent = await _send(current);
    if (sent.error != null) return sent.error;
    final stored = byId(current.id);
    if (stored != null) await _put(_withVersion(stored, uploaded: true).copyWith(uploadedAt: _now(), serverFileId: sent.id));
    return null;
  }

  /// **Actualizar**: si la nota está en el servidor, sube la nueva y borra la anterior; si no está, solo guarda una versión en el historial.
  /// Si la subida falla, lo que hay en el servidor no se toca. Devuelve el texto del error, o `null` si salió bien.
  Future<String?> update(Note note) async {
    final current = byId(note.id);
    if (current == null) return 'Escribe algo antes de actualizarla.';
    if (!current.onServer) {
      await _put(_withVersion(current, uploaded: false));
      return null;
    }
    final old = current.serverFileId!;
    final sent = await _send(current);
    if (sent.error != null) return sent.error;
    final stored = byId(current.id) ?? current;
    await _put(_withVersion(stored, uploaded: true).copyWith(uploadedAt: _now(), serverFileId: sent.id));
    if (old != sent.id) {
      final error = await server!.remove(old);
      if (error != null) return 'La nueva se subió, pero la anterior no se pudo borrar: $error';
    }
    return null;
  }

  /// **Quitar del servidor**: borra allí su archivo; la nota sigue en el teléfono. Devuelve el texto del error, o `null` si salió bien.
  Future<String?> unpublish(Note note) async {
    final current = byId(note.id);
    final id = current?.serverFileId;
    if (current == null || id == null) return null;
    final send = server;
    if (send == null) return 'Para quitarla del servidor hace falta tener sesión y conexión.';
    final error = await send.remove(id);
    if (error != null) return error;
    final stored = byId(current.id);
    if (stored != null) await _put(stored.copyWith(serverFileId: null));
    return null;
  }

  Future<({String? error, String? id})> _send(Note note) async {
    final send = server;
    if (send == null) return (error: 'Para subir notas hace falta tener sesión y conexión.', id: null);
    final result = await send.upload(name: note.fileName, mime: 'text/markdown', bytes: Uint8List.fromList(utf8.encode(note.fileText)));
    if (result.error == null && result.id == null) return (error: 'El servidor no dijo dónde quedó la nota.', id: null);
    return result;
  }

  /// La lista del servidor cambió: la nota cuyo archivo ya no está deja de estar «en el servidor».
  void _serverChanged() {
    final ids = server?.ids;
    if (ids == null || !loaded || _disposed) return;
    var changed = false;
    _notes = [
      for (final n in _notes)
        if (n.serverFileId != null && !ids.contains(n.serverFileId))
          (() {
            changed = true;
            return n.copyWith(serverFileId: null);
          })()
        else
          n,
    ];
    if (!changed) return;
    _store.save(_notes).ignore();
    _tell();
  }

  // ---------- el historial ----------

  /// Vuelve a una versión: antes guarda la actual en el historial (si no es igual a la última guardada) para no perderla.
  Future<Note?> restore(Note note, NoteVersion version) async {
    final current = byId(note.id);
    if (current == null) return null;
    final last = current.versions.lastOrNull;
    var next = current;
    if (!version.sameContent(current.title, current.pages) && (last == null || !last.sameContent(current.title, current.pages))) {
      next = _withVersion(current, uploaded: false);
    }
    next = next.copyWith(title: version.title, pages: List.unmodifiable(version.pages), updatedAt: _after(current));
    await _put(next);
    return next;
  }

  /// Borra una versión del historial ([index] en [Note.versions], de la más antigua a la más nueva). La nota no cambia.
  Future<void> deleteVersion(Note note, int index) async {
    final current = byId(note.id);
    if (current == null || index < 0 || index >= current.versions.length) return;
    await _put(current.copyWith(versions: List.unmodifiable([for (final (i, v) in current.versions.indexed) if (i != index) v])));
  }

  /// Vacía el historial de la nota (la nota y su archivo del servidor no cambian).
  Future<void> clearHistory(Note note) async {
    final current = byId(note.id);
    if (current == null || current.versions.isEmpty) return;
    await _put(current.copyWith(versions: const []));
  }

  Note _withVersion(Note note, {required bool uploaded}) {
    final all = [...note.versions, NoteVersion(at: _now(), title: note.title, pages: note.pages, uploaded: uploaded)];
    return note.copyWith(versions: List.unmodifiable(all.length > Note.maxVersions ? all.sublist(all.length - Note.maxVersions) : all));
  }

  // ---------- las cápsulas ----------

  Future<Capsule?> addCapsule(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final capsule = Capsule(id: _newId(), name: clean, createdAt: _now());
    _capsules = [..._capsules, capsule];
    await _store.saveCapsules(_capsules);
    _tell();
    return capsule;
  }

  Future<void> renameCapsule(String id, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return;
    _capsules = [for (final c in _capsules) c.id == id ? c.copyWith(name: clean) : c];
    await _store.saveCapsules(_capsules);
    _tell();
  }

  /// Borra la cápsula; sus notas pasan a «General» (no se borra ninguna nota).
  Future<void> deleteCapsule(String id) async {
    _capsules = [for (final c in _capsules) if (c.id != id) c];
    _notes = [for (final n in _notes) n.capsuleId == id ? n.copyWith(capsuleId: null) : n];
    if (browsing == id) browsing = null;
    await _store.saveCapsules(_capsules);
    await _store.save(_notes);
    _tell();
  }

  /// Pasa la nota a otra cápsula ([general] = sin cápsula).
  Future<void> move(Note note, String capsule) async {
    final current = byId(note.id);
    if (current == null) return;
    await _put(current.copyWith(capsuleId: capsule == general ? null : capsule));
  }

  // ---------- por dentro ----------

  /// Una hora de cambio siempre posterior a la anterior (para que el orden y «cambió después de subirla» no fallen en el mismo instante).
  DateTime _after(Note? current) {
    final at = _now();
    if (current != null && !at.isAfter(current.updatedAt)) return current.updatedAt.add(const Duration(milliseconds: 1));
    return at;
  }

  Future<void> _put(Note next) async {
    _notes = [for (final n in _notes) if (n.id != next.id) n, next];
    await _store.save(_notes);
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    server?.removeListener(_serverChanged);
    super.dispose();
  }
}
