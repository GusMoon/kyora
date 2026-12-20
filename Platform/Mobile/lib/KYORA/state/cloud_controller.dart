import 'package:flutter/foundation.dart';

import '../data/chat_backend.dart';
import '../data/data_usage.dart';
import '../data/cloud_files.dart';

/// Los archivos que hay en el servidor (ver [CloudBackend]): se leen, se filtran por tipo, se abren y se borran de verdad.
class CloudController extends ChangeNotifier {
  CloudController(this._backend, {DataGate gate = DataGate.open}) : _gate = gate; // ignore: prefer_initializing_formals

  final CloudBackend _backend;
  final DataGate _gate;

  /// ¿Los datos móviles tienen en pausa el servidor?
  bool get paused => !_gate.allows(DataUse.server);

  List<CloudFile> files = const [];
  bool loading = false;
  bool loaded = false;
  String? error;

  /// El tipo que se ve (`null` = todos).
  CloudKind? filter;
  bool _disposed = false;

  List<CloudFile> get visible => filter == null ? files : [for (final f in files) if (f.kind == filter) f];

  CloudTotals get totals => cloudTotals(files);

  void setFilter(CloudKind? kind) {
    filter = kind;
    _tell();
  }

  /// Vuelve a leer el servidor.
  Future<void> load() async {
    if (loading || _disposed) return;
    if (paused) {
      error = DataGate.pausedText;
      _tell();
      return;
    }
    loading = true;
    _tell();
    try {
      files = await _backend.listCloud();
      error = null;
      loaded = true;
    } on ChatException catch (e) {
      error = e.message;
    } finally {
      loading = false;
      _tell();
    }
  }

  /// Una dirección temporal para abrir el archivo (o bajarlo con su nombre). `null` si no se pudo.
  Future<String?> url(CloudFile file, {bool download = false}) async {
    if (paused) return null;
    try {
      return await _backend.cloudUrl(file.path, download: download ? file.name : null);
    } on ChatException {
      return null;
    }
  }

  /// La dirección de la miniatura (o del archivo, si es una foto sin miniatura). `null` si no se pudo.
  Future<String?> thumbUrl(CloudFile file) async {
    if (paused) return null;
    try {
      return await _backend.cloudUrl(file.thumbPath ?? file.path);
    } on ChatException {
      return null;
    }
  }

  /// Sube un archivo al servidor (como un envío: la PC lo recibe). Devuelve el texto del error si no se pudo, o `null` si salió bien (y la lista se vuelve a leer).
  Future<String?> upload({required String name, required String mime, required Uint8List bytes}) async =>
      (await uploadFile(name: name, mime: mime, bytes: bytes)).error;

  /// Como [upload], pero además dice el id del archivo subido en la Nube (el de [CloudFile.id]).
  Future<({String? error, String? id})> uploadFile({required String name, required String mime, required Uint8List bytes}) async {
    if (paused) return (error: DataGate.pausedText, id: null);
    final String id;
    try {
      id = await _backend.uploadCloudFile(name, mime, bytes);
    } on ChatException catch (e) {
      return (error: e.message, id: null);
    }
    loading = false; // por si había una lectura a medias: la lista nueva manda
    await load();
    return (error: null, id: id);
  }

  /// Borra del servidor el archivo con ese id (si la lista no está leída, la lee antes). Si ya no estaba, no es un error.
  Future<String?> deleteById(String id) async {
    if (!loaded) await load();
    if (!loaded) return error ?? 'No se pudo leer el servidor.';
    final file = files.where((f) => f.id == id).firstOrNull;
    if (file == null) return null;
    return delete(file);
  }

  /// Borra el archivo del servidor. Devuelve el texto del error si no se pudo, o `null` si salió bien.
  Future<String?> delete(CloudFile file) async {
    if (paused) return DataGate.pausedText;
    try {
      await _backend.deleteCloudFile(file);
    } on ChatException catch (e) {
      return e.message;
    }
    files = [for (final f in files) if (f.id != file.id && f.path != file.path) f];
    _tell();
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
