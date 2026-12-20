import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/vault_source.dart';
import 'package:kyora_mobile/KYORA/state/vault_controller.dart';

/// Un PNG de un punto: lo justo para que haya bytes de imagen.
final _png = Uint8List.fromList(base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=='));

VaultEntry dir(String name, [String? uri]) => VaultEntry(uri: uri ?? 'dir://$name', name: name, isDir: true, mime: 'vnd.android.document/directory');
VaultEntry file(String name, {String mime = '', int size = 1500, String? uri}) => VaultEntry(uri: uri ?? 'file://$name', name: name, isDir: false, mime: mime, size: size);
VaultEntry image(String name) => file(name, mime: 'image/png');

/// Un Vault con: la raíz (una carpeta «Fotos», una «docs», un PDF y una imagen suelta) y dentro de «Fotos» otra carpeta y dos imágenes.
FakeVaultSource makeSource() => FakeVaultSource(
  folders: {
    '': [file('nota.pdf', mime: 'application/pdf'), dir('docs'), image('logo.png'), dir('Fotos')],
    'dir://Fotos': [image('b.png'), dir('2026'), image('a.png')],
    'dir://docs': [file('cv.txt', mime: 'text/plain')],
    'dir://2026': [image('c.png')],
  },
  files: {for (final n in ['logo.png', 'a.png', 'b.png', 'c.png']) 'file://$n': _png},
);

void main() {
  group('los archivos', () {
    test('una imagen se reconoce por su tipo o por su extensión', () {
      expect(image('x').isImage, isTrue);
      expect(file('foto.JPG').isImage, isTrue);
      expect(file('doc.pdf', mime: 'application/pdf').isImage, isFalse);
      expect(dir('imagenes.png').isImage, isFalse);
    });

    test('las HEIC son imágenes pero no se pueden enseñar aquí: se abren con otra app', () {
      expect(file('foto.heic', mime: 'image/heic').isImage, isTrue);
      expect(file('foto.heic', mime: 'image/heic').canShow, isFalse);
      expect(image('a.png').canShow, isTrue);
    });

    test('primero las carpetas y luego los archivos, de la A a la Z', () {
      final list = [file('b.txt'), dir('zeta'), file('A.txt'), dir('alfa')]..sort(compareVaultEntries);
      expect([for (final e in list) e.name], ['alfa', 'zeta', 'A.txt', 'b.txt']);
    });
  });

  group('el controlador', () {
    late FakeVaultSource source;
    late MemoryVaultStore store;
    late VaultController controller;

    setUp(() {
      source = makeSource();
      store = MemoryVaultStore();
      controller = VaultController(source, store);
    });

    tearDown(() => controller.dispose());

    test('sin carpeta elegida no hay nada; al elegir una se lee y se recuerda', () async {
      expect(controller.root, isNull);
      expect(await controller.pick(), isTrue);
      expect(controller.root?.name, 'Mi Vault');
      expect([for (final e in controller.entries) e.name], ['docs', 'Fotos', 'logo.png', 'nota.pdf']);
      expect(store.folder?.uri, 'tree://vault');
      // al abrir la app otra vez, la carpeta ya está
      final again = VaultController(source, store);
      addTearDown(again.dispose);
      expect(again.root?.uri, 'tree://vault');
    });

    test('cerrar el selector sin elegir no cambia nada', () async {
      source.picked = null;
      expect(await controller.pick(), isFalse);
      expect(controller.root, isNull);
    });

    test('se entra en una carpeta, se sube y se vuelve a un punto del camino', () async {
      await controller.pick();
      await controller.enter(controller.entries.firstWhere((e) => e.name == 'Fotos'));
      expect([for (final e in controller.trail) e.name], ['Fotos']);
      expect([for (final e in controller.entries) e.name], ['2026', 'a.png', 'b.png']);
      expect(controller.canGoUp, isTrue);
      await controller.enter(controller.entries.first);
      expect([for (final e in controller.trail) e.name], ['Fotos', '2026']);
      await controller.goTo(1);
      expect([for (final e in controller.trail) e.name], ['Fotos']);
      await controller.up();
      expect(controller.canGoUp, isFalse);
      expect(controller.entries.length, 4);
      await controller.goTo(0); // ya en la raíz: nada
      expect(controller.trail, isEmpty);
    });

    test('las imágenes de la carpeta de ahora son las que se pueden enseñar, en orden', () async {
      await controller.pick();
      await controller.enter(controller.entries.firstWhere((e) => e.name == 'Fotos'));
      expect([for (final e in controller.images) e.name], ['a.png', 'b.png']);
    });

    test('si la carpeta se perdió lo dice y pide elegirla otra vez; si no, deja reintentar', () async {
      await controller.pick();
      source
        ..failing = true
        ..lost = true;
      await controller.refresh();
      expect(controller.error, isNotNull);
      expect(controller.lost, isTrue);
      expect(controller.entries, isEmpty);
      source
        ..failing = false
        ..lost = false;
      await controller.refresh();
      expect(controller.error, isNull);
      expect(controller.entries, isNotEmpty);
    });

    test('olvidar la carpeta deja el Vault vacío', () async {
      await controller.pick();
      await controller.forget();
      expect(controller.root, isNull);
      expect(controller.entries, isEmpty);
      expect(store.folder, isNull);
    });

    test('el árbol: parte de la raíz, abre y cierra carpetas en su sitio y sangra a los hijos', () async {
      await controller.pick();
      await controller.setView(VaultView.tree);
      expect(store.tree, isTrue);
      expect([for (final r in controller.rows) r.entry.name], ['docs', 'Fotos', 'logo.png', 'nota.pdf']);
      final fotos = controller.rows.firstWhere((r) => r.entry.name == 'Fotos').entry;
      await controller.toggle(fotos);
      expect([for (final r in controller.rows) '${r.depth}:${r.entry.name}'], ['0:docs', '0:Fotos', '1:2026', '1:a.png', '1:b.png', '0:logo.png', '0:nota.pdf']);
      await controller.toggle(controller.rows.firstWhere((r) => r.entry.name == '2026').entry);
      expect(controller.rows.map((r) => r.entry.name), contains('c.png'));
      expect(controller.rows.firstWhere((r) => r.entry.name == 'c.png').depth, 2);
      await controller.toggle(fotos); // se cierra
      expect(controller.rows.map((r) => r.entry.name), ['docs', 'Fotos', 'logo.png', 'nota.pdf']);
      final before = source.listed.length;
      await controller.toggle(fotos); // al abrir otra vez no se vuelve a leer
      expect(source.listed.length, before);
      expect(controller.rows.map((r) => r.entry.name), contains('a.png'));
    });

    test('el modo se recuerda', () async {
      await controller.setView(VaultView.tree);
      final again = VaultController(source, store);
      addTearDown(again.dispose);
      expect(again.view, VaultView.tree);
      await again.toggleView();
      expect(store.tree, isFalse);
    });

    test('las imágenes reducidas se piden una sola vez cada una', () async {
      final a = image('a.png');
      await controller.thumb(a);
      await controller.thumb(a);
      expect(source.thumbs, ['file://a.png']);
    });
  });

}
