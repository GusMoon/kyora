import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/chat_backend.dart';
import '../data/data_usage.dart';
import '../data/music_backend.dart';
import '../data/music_store.dart';
import '../models/track.dart';

enum TrackState { pending, saving, saved, failed }

/// La música que llega de la PC: la lista de canciones (las **Enviadas**), cuáles ya están en el teléfono y su guardado.
///
/// Con la app abierta escucha a Supabase (Realtime) para tener la lista al día. Las canciones **no se guardan solas**: esperan en el
/// servidor hasta que las mueves a un álbum ([moveToAlbum]), que las baja a esa carpeta del teléfono y las borra del servidor.
class MusicController extends ChangeNotifier {
  MusicController(this._backend, this._store, this._saver, {DataGate gate = DataGate.open}) : _gate = gate; // ignore: prefer_initializing_formals

  final DataGate _gate;

  /// ¿Los datos móviles tienen en pausa la música de la nube?
  bool get paused => !_gate.allows(DataUse.music);

  final MusicBackend _backend;
  final MusicStore _store;
  final TrackSaver _saver;

  List<Track> tracks = const [];
  MusicSettings settings = const MusicSettings();
  String? error;
  bool loading = true;

  final Set<String> _saved = {};
  final Set<String> _saving = {};
  final Set<String> _confirming = {};
  final Map<String, String> _failed = {};
  StreamSubscription<void>? _changes;
  bool _refreshing = false;
  bool _disposed = false;
  final _notices = StreamController<String>.broadcast();

  /// Avisos cortos (por ejemplo, «Guardada en Música/Kyora: …»): salen como una barra inferior.
  Stream<String> get notices => _notices.stream;

  /// Con `remote: false` (sin sesión) solo carga lo local: los ajustes y las canciones ya guardadas; no habla con Supabase hasta `connect()`.
  Future<void> start({bool remote = true}) async {
    settings = await _store.loadSettings();
    _saved.addAll(await _store.loadSaved());
    if (remote) {
      await connect();
    } else {
      loading = false;
      _tell();
    }
  }

  /// Empieza a escuchar a Supabase y pide la lista (al entrar con la cuenta). Si ya estaba conectada, no hace nada.
  Future<void> connect() async {
    if (_disposed || _changes != null) return;
    _changes = _backend.trackChanges().listen((_) => unawaited(refresh()), onError: (Object e) {
      error = e.toString();
      _tell();
    });
    await refresh();
  }

  /// Deja de hablar con Supabase (la sesión se cerró o caducó). Lo ya guardado en el teléfono sigue ahí.
  Future<void> disconnect() async {
    final sub = _changes;
    if (sub == null) return;
    _changes = null;
    await sub.cancel();
    tracks = const [];
    error = null;
    loading = false;
    _tell();
  }

  TrackState stateOf(Track track) {
    if (_saving.contains(track.id)) return TrackState.saving;
    if (_saved.contains(track.id)) return TrackState.saved;
    if (_failed.containsKey(track.id)) return TrackState.failed;
    return TrackState.pending;
  }

  String? failureOf(Track track) => _failed[track.id];

  /// Cuántas canciones ya están guardadas en el teléfono.
  int get savedCount => _saved.length;

  int get pendingCount => tracks.where((t) => stateOf(t) == TrackState.pending || stateOf(t) == TrackState.failed).length;

  /// Vuelve a pedir la lista y, si toca, guarda solas las canciones nuevas.
  Future<void> refresh() async {
    if (_refreshing) return;
    if (paused) {
      error = DataGate.pausedText;
      loading = false;
      _tell();
      return;
    }
    _refreshing = true;
    try {
      tracks = await _backend.listTracks();
      error = null;
    } on ChatException catch (e) {
      error = e.message;
    } finally {
      _refreshing = false;
      loading = false;
      _tell();
    }
  }

  /// **Mover a un álbum** una canción enviada: la baja, la guarda dentro de la carpeta del álbum (en el teléfono) y solo entonces la borra
  /// del servidor (si la cuenta no puede borrarla, la marca como recibida). Si no se puede bajar o guardar, **no se borra nada**. Devuelve
  /// el aviso para la persona.
  ///
  /// Con [keepOnServer] no se borra del servidor, solo se marca como recibida (HERA: la canción la envió otra persona).
  Future<String> moveToAlbum(Track track, LocalFolder album, {bool keepOnServer = false}) async {
    if (_saving.contains(track.id)) return 'Ya se está guardando.';
    if (paused) return DataGate.pausedText;
    final tree = settings.treeUri;
    if (tree == null || tree.isEmpty) return 'Primero elige la carpeta de tu música.';
    _saving.add(track.id);
    _failed.remove(track.id);
    _tell();
    try {
      final bytes = await _backend.downloadTrack(track.storagePath);
      await _saver.save(fileName: track.fileName, bytes: bytes, base: settings.base, folder: settings.folder, treeUri: tree, dirUri: album.uri);
      _saved.add(track.id);
      await _store.markSaved(track.id);
    } on ChatException catch (e) {
      _failed[track.id] = e.message;
      return e.message;
    } on TrackSaveException catch (e) {
      _failed[track.id] = e.message;
      return e.message;
    } finally {
      _saving.remove(track.id);
      _tell();
    }
    try {
      if (keepOnServer) {
        await _backend.confirmReceived(track.id);
        await refresh();
        return 'Guardada en «${album.name}».';
      }
      final removed = await _backend.deleteTrack(track);
      tracks = [for (final t in tracks) if (t.id != track.id) t];
      _tell();
      return removed ? 'Movida a «${album.name}» y borrada del servidor.' : 'Movida a «${album.name}» (el servidor no dejó borrarla: quedó como recibida).';
    } on ChatException catch (e) {
      return 'Movida a «${album.name}», pero no se pudo borrar del servidor: ${e.message}';
    }
  }

  /// Baja una canción y la deja en la carpeta elegida.
  Future<void> save(Track track, {bool quiet = false}) async {
    if (_saving.contains(track.id) || _saved.contains(track.id)) return;
    if (paused) {
      _failed[track.id] = DataGate.pausedText;
      _tell();
      return;
    }
    _saving.add(track.id);
    _failed.remove(track.id);
    _tell();
    try {
      final bytes = await _backend.downloadTrack(track.storagePath);
      final where = await _saver.save(
        fileName: track.fileName,
        bytes: bytes,
        base: settings.base,
        folder: settings.folder,
        treeUri: settings.treeUri,
      );
      _saved.add(track.id);
      await _store.markSaved(track.id);
      if (!_disposed) _notices.add('Guardada en $where: ${track.title}');
    } on ChatException catch (e) {
      _failed[track.id] = e.message;
      if (!quiet && !_disposed) _notices.add(e.message);
    } on TrackSaveException catch (e) {
      _failed[track.id] = e.message;
      if (!quiet && !_disposed) _notices.add(e.message);
    } finally {
      _saving.remove(track.id);
      _tell();
    }
  }

  /// ¿Ya confirmaste con «Recibido» esta canción?
  bool isReceived(Track track) => track.receivedAt != null;

  /// ¿Se está confirmando ahora mismo?
  bool isConfirming(Track track) => _confirming.contains(track.id);

  /// «Recibido»: avisa a Supabase de que la canción ya está guardada en este teléfono. Si todavía no lo está, la guarda primero; y
  /// si no se puede guardar, **no** avisa (Supabase no borra nada sin esta confirmación). `true` si quedó confirmada.
  Future<bool> confirmReceived(Track track) async {
    if (isReceived(track)) return true;
    if (_confirming.contains(track.id)) return false;
    _confirming.add(track.id);
    _tell();
    try {
      if (stateOf(track) == TrackState.saving) {
        if (!_disposed) _notices.add('Espera a que termine de guardarse.');
        return false;
      }
      if (stateOf(track) != TrackState.saved) await save(track);
      if (stateOf(track) != TrackState.saved) return false; // no se pudo guardar: el motivo ya salió como aviso
      await _backend.confirmReceived(track.id);
      final at = DateTime.now().toUtc();
      tracks = [for (final t in tracks) t.id == track.id ? t.withReceived(at) : t];
      if (!_disposed) _notices.add('Recibida: ${track.title}');
      return true;
    } on ChatException catch (e) {
      if (!_disposed) _notices.add(e.message);
      return false;
    } finally {
      _confirming.remove(track.id);
      _tell();
    }
  }

  /// «Guardar todas»: las pendientes y las que fallaron, una detrás de otra.
  Future<void> saveAll() async {
    for (final track in List.of(tracks)) {
      if (_disposed) return;
      final state = stateOf(track);
      if (state == TrackState.pending || state == TrackState.failed) await save(track);
    }
  }

  /// Abre el selector de carpetas de Android (lo usa la hoja de ajustes). `null` si no se eligió ninguna.
  Future<PickedFolder?> pickFolder() => _saver.pickFolder();

  Future<void> updateSettings(MusicSettings next) async {
    settings = next;
    await _store.saveSettings(next);
    _tell();
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    unawaited(_notices.close());
    super.dispose();
  }
}
