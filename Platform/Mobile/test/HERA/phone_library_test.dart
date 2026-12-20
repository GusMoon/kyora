/// Buscar, copiar, mover y borrar archivos, sobre una carpeta temporal de verdad.
library;

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/HERA/data/phone_library.dart';
import 'package:kyora_mobile/KYORA/data/vault_source.dart';

void main() {
  late String root;

  setUp(() async {
    root = (await Directory.systemTemp.createTemp('hera')).path.replaceAll('\\', '/');
  });
  tearDown(() async => Directory(root).delete(recursive: true));

  String write(String path, [String content = 'x']) {
    final file = File('$root/$path')..createSync(recursive: true);
    file.writeAsStringSync(content);
    return '$root/$path';
  }

  test('separa imágenes de documentos y no mira lo oculto ni Android', () {
    write('DCIM/a.jpg');
    write('Download/b.pdf');
    write('Download/c.zip');
    write('Download/nota.xyz');
    write('.papelera/d.jpg');
    write('Android/data/e.jpg');
    final found = scanSync([root]);
    expect(found.images.map((f) => f.name), ['a.jpg']);
    expect(found.files.map((f) => f.name).toSet(), {'b.pdf', 'c.zip'});
  });

  test('copiar no pisa y mover quita el original', () async {
    final source = write('uno/foto.jpg', 'original');
    write('dos/foto.jpg', 'otra');
    final copy = await copyFile(source, '$root/dos');
    expect(copy, '$root/dos/foto (1).jpg');
    expect(File('$root/dos/foto.jpg').readAsStringSync(), 'otra');

    final moved = await moveFile(source, '$root/dos');
    expect(moved, '$root/dos/foto (2).jpg');
    expect(File(source).existsSync(), isFalse);
    expect(File(moved).readAsStringSync(), 'original');

    expect(() => moveFile(moved, '$root/dos'), throwsA(isA<VaultException>()));
    await deletePath(moved);
    expect(File(moved).existsSync(), isFalse);
  });

  test('carpetas nuevas: se crean, se listan con su cuenta y no aceptan nombres raros', () async {
    write('Fotos/a.jpg');
    final made = await createFolderIn(root, ' Viaje ');
    expect(made, '$root/Viaje');
    final folders = await foldersIn(root);
    expect([for (final f in folders) (f.name, f.count)], [('Fotos', 1), ('Viaje', 0)]);
    for (final bad in ['', 'a/b', '.oculta', 'Viaje']) {
      await expectLater(createFolderIn(root, bad), throwsA(isA<VaultException>()), reason: bad);
    }
  });
}
