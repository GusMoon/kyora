import 'dart:io';
import 'dart:isolate';

import 'vault_source.dart';

/// Las carpetas del teléfono **por su ruta** (con el permiso de «acceso a todos los archivos»): `/storage/emulated/0/…` o una tarjeta. El
/// Vault las distingue de las del selector de Android (`content://…`) porque empiezan por `/`.
bool isFsPath(String uri) => uri.startsWith('/');

/// Lo más que se lista de una carpeta (como el selector de Android).
const maxFsEntries = 5000;

const _mimes = {
  'jpg': 'image/jpeg', 'jpeg': 'image/jpeg', 'png': 'image/png', 'webp': 'image/webp', 'gif': 'image/gif', 'bmp': 'image/bmp',
  'heic': 'image/heic', 'heif': 'image/heif',
  'mp4': 'video/mp4', 'mkv': 'video/x-matroska', 'mov': 'video/quicktime', 'webm': 'video/webm', '3gp': 'video/3gpp', 'avi': 'video/x-msvideo', 'm4v': 'video/mp4',
  'mp3': 'audio/mpeg', 'wav': 'audio/wav', 'flac': 'audio/flac', 'm4a': 'audio/mp4', 'ogg': 'audio/ogg', 'aac': 'audio/aac', 'opus': 'audio/opus',
  'pdf': 'application/pdf', 'zip': 'application/zip', 'apk': 'application/vnd.android.package-archive', 'json': 'application/json',
  'txt': 'text/plain', 'md': 'text/markdown', 'csv': 'text/csv', 'html': 'text/html', 'xml': 'application/xml',
  'doc': 'application/msword', 'docx': 'application/vnd.openxmlformats-officedocument.wordprocessingml.document',
  'xls': 'application/vnd.ms-excel', 'xlsx': 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
  'ppt': 'application/vnd.ms-powerpoint', 'pptx': 'application/vnd.openxmlformats-officedocument.presentationml.presentation',
};

/// El tipo de un archivo por su extensión (`''` si no se sabe).
String mimeOfName(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : (_mimes[name.substring(dot + 1).toLowerCase()] ?? '');
}

/// Lo que hay directamente dentro de `path` (sin los ocultos, que empiezan por punto), en otro hilo para no trabar la pantalla.
Future<List<VaultEntry>> listDirectory(String path) => Isolate.run(() => listDirectorySync(path));

List<VaultEntry> listDirectorySync(String path) {
  final dir = Directory(path);
  if (!dir.existsSync()) throw const VaultException('Esa carpeta ya no existe.', lost: true);
  final out = <VaultEntry>[];
  try {
    for (final item in dir.listSync(followLinks: false)) {
      if (out.length >= maxFsEntries) break;
      final name = item.uri.pathSegments.where((s) => s.isNotEmpty).lastOrNull ?? item.path;
      if (name.startsWith('.')) continue;
      final stat = item.statSync();
      final folder = stat.type == FileSystemEntityType.directory;
      out.add(VaultEntry(
        uri: item.path,
        name: name,
        isDir: folder,
        mime: folder ? '' : mimeOfName(name),
        size: folder ? 0 : stat.size,
        modified: stat.modified.millisecondsSinceEpoch,
      ));
    }
  } on FileSystemException catch (e) {
    throw VaultException(e.osError?.errorCode == 13 ? 'Android no deja leer esta carpeta (falta el permiso de acceso a todos los archivos).' : 'No se pudo leer la carpeta.');
  }
  return out;
}

/// El nombre de una ruta (lo último).
String baseName(String path) => path.split('/').where((s) => s.isNotEmpty).lastOrNull ?? path;

/// Le cambia el nombre a un archivo o carpeta. Devuelve la ruta nueva.
Future<String> renamePath(String path, String name) async {
  if (name.contains('/')) throw const VaultException('El nombre no puede llevar «/».');
  final parent = path.substring(0, path.lastIndexOf('/'));
  final target = '$parent/$name';
  if (FileSystemEntity.typeSync(target) != FileSystemEntityType.notFound) throw VaultException('Ya hay algo llamado «$name» en esta carpeta.');
  try {
    final type = FileSystemEntity.typeSync(path);
    final renamed = type == FileSystemEntityType.directory ? await Directory(path).rename(target) : await File(path).rename(target);
    return renamed.path;
  } on FileSystemException {
    throw const VaultException('No se pudo cambiar el nombre.');
  }
}

/// El archivo entero.
Future<List<int>> readPath(String path) async {
  try {
    return await File(path).readAsBytes();
  } on FileSystemException {
    throw const VaultException('No se pudo leer el archivo.');
  }
}
