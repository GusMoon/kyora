/// Las imágenes y los documentos del teléfono (con el permiso de «acceso a todos los archivos») y lo que se puede hacer con ellos:
/// copiar, duplicar, mover, renombrar y borrar. Todo con `dart:io`, sobre rutas normales.
library;

import 'dart:io';
import 'dart:isolate';

import '../../KYORA/data/fs_vault.dart';
import '../../KYORA/data/vault_source.dart';

/// Qué clase de archivo es.
enum FileKind { image, pdf, document, archive }

const _imageExtensions = {'jpg', 'jpeg', 'png', 'webp', 'gif', 'bmp', 'heic', 'heif'};
const _documentExtensions = {'doc', 'docx', 'txt', 'md', 'rtf', 'odt', 'xls', 'xlsx', 'ods', 'csv', 'ppt', 'pptx', 'odp'};
const _archiveExtensions = {'zip', 'rar', '7z', 'tar', 'gz', 'apk'};

String extensionOf(String name) {
  final dot = name.lastIndexOf('.');
  return dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
}

/// La clase de un nombre de archivo, o `null` si no es de los que se enseñan.
FileKind? kindOfFile(String name) {
  final ext = extensionOf(name);
  if (_imageExtensions.contains(ext)) return FileKind.image;
  if (ext == 'pdf') return FileKind.pdf;
  if (_documentExtensions.contains(ext)) return FileKind.document;
  if (_archiveExtensions.contains(ext)) return FileKind.archive;
  return null;
}

/// Un archivo del teléfono.
class PhoneFile {
  const PhoneFile({required this.path, required this.name, required this.size, required this.modified, required this.kind});

  final String path;
  final String name;
  final int size;
  final DateTime modified;
  final FileKind kind;

  /// La carpeta que lo contiene (ruta) y su nombre.
  String get folderPath => path.substring(0, path.lastIndexOf('/'));
  String get folderName => baseName(folderPath);
  String get mime => mimeOfName(name);

  /// Como lo entiende el visor de archivos.
  VaultEntry get entry => VaultEntry(uri: path, name: name, isDir: false, mime: mime, size: size, modified: modified.millisecondsSinceEpoch);
}

/// Lo encontrado al recorrer el teléfono, lo más nuevo primero.
class PhoneIndex {
  const PhoneIndex({this.images = const [], this.files = const []});

  final List<PhoneFile> images;

  /// PDF, documentos y comprimidos.
  final List<PhoneFile> files;
}

const _maxDepth = 6;
const _maxFound = 20000;

/// Recorre las carpetas de [roots] (sin las ocultas ni `Android/`, que es de las apps).
PhoneIndex scanSync(List<String> roots) {
  final images = <PhoneFile>[];
  final files = <PhoneFile>[];
  var count = 0;

  void walk(Directory dir, int depth) {
    if (depth > _maxDepth || count >= _maxFound) return;
    final List<FileSystemEntity> items;
    try {
      items = dir.listSync(followLinks: false);
    } on FileSystemException {
      return; // una carpeta que Android no deja leer
    }
    for (final item in items) {
      final path = item.path.replaceAll('\\', '/');
      final name = baseName(path);
      if (name.startsWith('.')) continue;
      if (item is Directory) {
        if (depth == 0 && name == 'Android') continue;
        walk(item, depth + 1);
      } else if (item is File) {
        final kind = kindOfFile(name);
        if (kind == null) continue;
        final FileStat stat;
        try {
          stat = item.statSync();
        } on FileSystemException {
          continue;
        }
        (kind == FileKind.image ? images : files).add(PhoneFile(path: path, name: name, size: stat.size, modified: stat.modified, kind: kind));
        if (++count >= _maxFound) return;
      }
    }
  }

  for (final root in roots) {
    walk(Directory(root), 0);
  }
  int newest(PhoneFile a, PhoneFile b) => b.modified.compareTo(a.modified);
  return PhoneIndex(images: images..sort(newest), files: files..sort(newest));
}

/// Lo mismo en otro hilo, para no trabar la pantalla.
Future<PhoneIndex> scanPhone(List<String> roots) => Isolate.run(() => scanSync(roots));

/// Una carpeta a la que se puede copiar o mover.
class TargetFolder {
  const TargetFolder({required this.path, required this.name, required this.count});

  final String path;
  final String name;

  /// Cuántos archivos tiene directamente.
  final int count;
}

/// Las carpetas que hay dentro de [path] (sin las ocultas ni `Android`), de la A a la Z.
Future<List<TargetFolder>> foldersIn(String path) async {
  final out = <TargetFolder>[];
  try {
    await for (final item in Directory(path).list(followLinks: false)) {
      if (item is! Directory) continue;
      final clean = item.path.replaceAll('\\', '/');
      final name = baseName(clean);
      if (name.startsWith('.') || name == 'Android') continue;
      var count = 0;
      try {
        count = await item.list(followLinks: false).where((e) => e is File && !baseName(e.path.replaceAll('\\', '/')).startsWith('.')).length;
      } on FileSystemException {
        // sin permiso para mirar dentro: se enseña sin número
      }
      out.add(TargetFolder(path: clean, name: name, count: count));
    }
  } on FileSystemException {
    throw const VaultException('No se pudo leer la carpeta.');
  }
  return out..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
}

/// Un nombre libre en [dir]: `foto.jpg`, `foto (1).jpg`, `foto (2).jpg`…
String freeName(String dir, String name) {
  bool taken(String candidate) => FileSystemEntity.typeSync('$dir/$candidate') != FileSystemEntityType.notFound;
  if (!taken(name)) return name;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 1; ; i++) {
    final candidate = '$stem ($i)$ext';
    if (!taken(candidate)) return candidate;
  }
}

/// Copia el archivo a la carpeta [dir] sin pisar nada. Devuelve la ruta de la copia.
Future<String> copyFile(String path, String dir) async {
  final target = '$dir/${freeName(dir, baseName(path))}';
  try {
    await File(path).copy(target);
    return target;
  } on FileSystemException {
    throw const VaultException('No se pudo copiar el archivo.');
  }
}

/// Mueve el archivo a la carpeta [dir]. Si es otro almacenamiento, lo copia y después borra el original.
Future<String> moveFile(String path, String dir) async {
  if (path.substring(0, path.lastIndexOf('/')) == dir) throw const VaultException('Ya está en esa carpeta.');
  final target = '$dir/${freeName(dir, baseName(path))}';
  try {
    await File(path).rename(target);
    return target;
  } on FileSystemException {
    try {
      await File(path).copy(target);
      await File(path).delete();
      return target;
    } on FileSystemException {
      throw const VaultException('No se pudo mover el archivo.');
    }
  }
}

Future<void> deletePath(String path) async {
  try {
    await File(path).delete();
  } on FileSystemException {
    throw const VaultException('No se pudo eliminar el archivo.');
  }
}

/// Crea una carpeta dentro de [parent]. Devuelve su ruta.
Future<String> createFolderIn(String parent, String name) async {
  final clean = name.trim();
  if (clean.isEmpty) throw const VaultException('Escribe un nombre para la carpeta.');
  if (clean.contains('/') || clean.contains('\\') || clean.startsWith('.')) throw const VaultException('Ese nombre no sirve para una carpeta.');
  final path = '$parent/$clean';
  if (FileSystemEntity.typeSync(path) != FileSystemEntityType.notFound) throw VaultException('Ya hay algo llamado «$clean».');
  try {
    await Directory(path).create();
    return path;
  } on FileSystemException {
    throw const VaultException('No se pudo crear la carpeta.');
  }
}

/// La ruta como se le enseña a la persona: sin `/storage/emulated/0`.
String shortPath(String path) {
  final clean = path.replaceFirst(RegExp(r'^/storage/emulated/0'), '').replaceFirst(RegExp(r'^/storage/'), '/');
  return clean.isEmpty ? '/' : clean;
}
