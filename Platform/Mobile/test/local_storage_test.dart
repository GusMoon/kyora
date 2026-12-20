import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/fs_vault.dart';
import 'package:kyora_mobile/KYORA/data/vault_source.dart';
import 'package:kyora_mobile/KYORA/state/vault_controller.dart';

void main() {
  group('las carpetas por su ruta', () {
    late Directory dir;

    setUp(() {
      dir = Directory.systemTemp.createTempSync('kyora_fs_');
      Directory('${dir.path}/Fotos').createSync();
      File('${dir.path}/nota.pdf').writeAsBytesSync([1, 2, 3]);
      File('${dir.path}/.oculto').writeAsStringSync('x');
    });

    tearDown(() => dir.deleteSync(recursive: true));

    test('se listan sin los ocultos, con su tipo y su tamaño', () {
      final entries = listDirectorySync(dir.path)..sort(compareVaultEntries);
      expect(entries.map((e) => e.name), ['Fotos', 'nota.pdf']);
      expect(entries.first.isDir, isTrue);
      expect((entries.last.mime, entries.last.size), ('application/pdf', 3));
      expect(entries.last.uri, endsWith('nota.pdf'));
    });

    test('una carpeta que ya no existe se marca como perdida', () {
      expect(() => listDirectorySync('${dir.path}/no-existe'), throwsA(isA<VaultException>().having((e) => e.lost, 'lost', isTrue)));
    });

    test('cambiar el nombre devuelve la ruta nueva y no pisa otro archivo', () async {
      final renamed = await renamePath('${dir.path}/nota.pdf', 'informe.pdf');
      expect(File(renamed).existsSync(), isTrue);
      expect(renamed, endsWith('informe.pdf'));
      await expectLater(renamePath(renamed, 'Fotos'), throwsA(isA<VaultException>()));
    });

    test('las rutas se distinguen de las del selector de Android', () {
      expect(isFsPath('/storage/emulated/0'), isTrue);
      expect(isFsPath('content://com.android.externalstorage/tree/x'), isFalse);
      expect(mimeOfName('Foto.JPG'), 'image/jpeg');
      expect(baseName('/storage/emulated/0/DCIM/'), 'DCIM');
    });
  });

  group('las favoritas', () {
    test('la carpeta de antes pasa a ser la primera favorita (una sola vez)', () {
      final store = MemoryVaultStore(folder: const VaultFolder(uri: 'tree://a', name: 'A'));
      final vault = VaultController(FakeVaultSource(), store);
      addTearDown(vault.dispose);
      expect(vault.favorites.map((f) => f.name), ['A']);
      final again = VaultController(FakeVaultSource(), store);
      addTearDown(again.dispose);
      expect(again.favorites, hasLength(1));
    });

    test('sin permiso solo hay favoritas; con él, el almacenamiento primero; sin nada abierto abre la primera', () async {
      final source = FakeVaultSource();
      final vault = VaultController(source, MemoryVaultStore(favorites: [const VaultFolder(uri: '/storage/emulated/0/DCIM', name: 'DCIM')]));
      addTearDown(vault.dispose);
      await vault.checkAccess();
      expect(vault.allFiles, isFalse);
      expect(vault.sources.map((f) => f.name), ['DCIM']);
      expect(vault.root?.name, 'DCIM');
      await vault.askAllFiles();
      expect(vault.allFiles, isTrue);
      expect(vault.sources.map((f) => f.name), ['Almacenamiento interno', 'DCIM']);
    });

    test('se añaden sin repetir, se ordenan y se quitan', () async {
      final store = MemoryVaultStore();
      final vault = VaultController(FakeVaultSource(), store);
      addTearDown(vault.dispose);
      await vault.addFavorite(const VaultFolder(uri: '/a', name: 'a'));
      await vault.addFavorite(const VaultFolder(uri: '/b', name: 'b'));
      await vault.addFavorite(const VaultFolder(uri: '/a', name: 'a'));
      expect(vault.favorites.map((f) => f.uri), ['/a', '/b']);
      await vault.moveFavorite('/b', -1);
      expect(store.favorites.map((f) => f.uri), ['/b', '/a'], reason: 'se guarda el orden');
      await vault.removeFavorite('/b');
      expect(vault.favorites.map((f) => f.uri), ['/a']);
    });
  });
}
