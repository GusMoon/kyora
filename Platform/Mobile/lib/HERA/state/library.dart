/// Las imágenes y los documentos del teléfono, y las acciones sobre ellos.
library;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../KYORA/data/fs_vault.dart';
import '../../KYORA/data/vault_source.dart';
import '../data/phone_library.dart';

/// Avisa a Android de lo que cambió (para que la galería y las demás apps se enteren).
typedef MediaScan = Future<void> Function(List<String> paths);

Future<void> androidMediaScan(List<String> paths) async {
  try {
    await const MethodChannel('kyora/vault').invokeMethod<void>('scan', {'paths': paths});
  } on PlatformException {
    // la galería se enterará sola más tarde
  } on MissingPluginException {
    // fuera de Android
  }
}

class HeraLibrary extends ChangeNotifier {
  HeraLibrary(this.source, {this.scan = scanPhone, this.mediaScan = androidMediaScan});

  /// Para mirar, abrir, compartir y miniaturas.
  final VaultSource source;
  final Future<PhoneIndex> Function(List<String> roots) scan;
  final MediaScan mediaScan;

  /// `null` = aún no se sabe.
  bool? access;
  List<VaultFolder> volumes = const [];
  PhoneIndex index = const PhoneIndex();
  bool loading = false;
  String? error;
  Future<void>? _running;
  bool _again = false;
  bool _disposed = false;

  List<PhoneFile> get images => index.images;
  List<PhoneFile> get files => index.files;

  /// La carpeta principal del teléfono.
  String? get root => volumes.firstOrNull?.uri;

  /// Mira el permiso y, si lo hay, recorre el teléfono.
  Future<void> refresh() {
    final running = _running;
    if (running != null) {
      _again = true;
      return running;
    }
    return _running = _refresh().whenComplete(() {
      _running = null;
      if (_again && !_disposed) {
        _again = false;
        unawaited(refresh());
      }
    });
  }

  Future<void> _refresh() async {
    loading = true;
    _tell();
    try {
      access = await source.hasAllFiles();
      if (access == true) {
        volumes = await source.volumes();
        index = await scan([for (final v in volumes) v.uri]);
      } else {
        volumes = const [];
        index = const PhoneIndex();
      }
      error = null;
    } on Exception catch (e) {
      error = 'No se pudo leer el teléfono: $e';
    } finally {
      loading = false;
      _tell();
    }
  }

  Future<void> askAccess() async {
    await source.askAllFiles();
    await refresh();
  }

  Future<List<TargetFolder>> folders(String path) => foldersIn(path);

  Future<String> createFolder(String parent, String name) => createFolderIn(parent, name);

  Future<void> _changed(List<String> paths) async {
    await mediaScan(paths);
    await refresh();
  }

  Future<String> copy(PhoneFile file, String dir) async {
    final target = await copyFile(file.path, dir);
    await _changed([target]);
    return target;
  }

  Future<String> duplicate(PhoneFile file) => copy(file, file.folderPath);

  Future<String> move(PhoneFile file, String dir) async {
    final target = await moveFile(file.path, dir);
    await _changed([file.path, target]);
    return target;
  }

  Future<String> rename(PhoneFile file, String name) async {
    final clean = name.trim();
    if (clean.isEmpty || clean.startsWith('.')) throw const VaultException('Ese nombre no sirve.');
    // sin extensión escrita, se conserva la que tenía
    final ext = extensionOf(file.name);
    final full = ext.isEmpty || extensionOf(clean) == ext ? clean : '$clean.$ext';
    if (full == file.name) return file.path;
    final target = await renamePath(file.path, full);
    await _changed([file.path, target]);
    return target;
  }

  Future<void> delete(PhoneFile file) async {
    await deletePath(file.path);
    await _changed([file.path]);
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
