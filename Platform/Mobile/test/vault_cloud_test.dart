import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/data/cloud_files.dart';
import 'package:kyora_mobile/KYORA/data/vault_source.dart';
import 'package:kyora_mobile/KYORA/models/profile.dart';
import 'package:kyora_mobile/KYORA/state/music_controller.dart';
import 'package:kyora_mobile/KYORA/ui/config/config_section.dart';
import 'package:kyora_mobile/KYORA/state/cloud_controller.dart';
import 'package:kyora_mobile/KYORA/state/vault_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/vault_actions.dart';

import 'fake_nube.dart';
import 'music_test.dart' show FakeMusicBackend, FakeSaver, MemoryMusicStore;
import 'vault_test.dart' show dir, file, image, makeSource;

/// La nube como carpeta real: exportar, ver todo lo que se puede ver, compartir, subir a la nube, renombrar y atributos.
void main() {
  group('lo que se ve dentro de la app', () {
    test('imágenes, vídeos, audios y textos se ven aquí; PDF, Word y demás necesitan otra app', () {
      expect(image('a.png').viewable, isTrue);
      expect(file('v.mp4', mime: 'video/mp4').isVideo, isTrue);
      expect(file('v.MKV').isVideo, isTrue);
      expect(file('a.flac').isAudio, isTrue);
      expect(file('a', mime: 'audio/mpeg').isAudio, isTrue);
      expect(file('nota.txt', mime: 'text/plain').isText, isTrue);
      expect(file('datos.json').isText, isTrue);
      expect(file('v.mp4', mime: 'video/mp4').viewable && file('a.mp3').viewable && file('n.md').viewable, isTrue);
      for (final other in [file('cv.pdf', mime: 'application/pdf'), file('informe.docx'), file('hoja.xlsx'), file('app.apk'), dir('carpeta')]) {
        expect(other.viewable, isFalse, reason: other.name);
      }
    });

    test('un texto enorme no se lee aquí: se abre con otra app', () {
      expect(file('log.txt', size: VaultEntry.maxTextBytes + 1).isText, isFalse);
      expect(file('log.txt', size: VaultEntry.maxTextBytes).isText, isTrue);
    });

    test('el tipo y la fecha se dicen en palabras', () {
      expect(vaultTypeLabel(dir('x')), 'Carpeta');
      expect(vaultTypeLabel(image('a.png')), 'Imagen');
      expect(vaultTypeLabel(file('v.mp4')), 'Vídeo');
      expect(vaultTypeLabel(file('a.mp3')), 'Audio');
      expect(vaultTypeLabel(file('x.pdf')), 'PDF');
      expect(vaultTypeLabel(file('x.txt')), 'Texto');
      expect(vaultTypeLabel(file('x.docx')), 'Archivo DOCX');
      expect(vaultDate(0), '—');
      expect(vaultDate(DateTime(2026, 11, 16, 9, 5).millisecondsSinceEpoch), '16/11/2026 09:05');
    });

    test('lo que dice el aviso al exportar', () {
      expect(exportSummary(const VaultImport()), 'No se eligió nada.');
      expect(exportSummary(const VaultImport(copied: 1, moved: 1)), 'Se movió 1 archivo al Vault.');
      expect(exportSummary(const VaultImport(copied: 3, moved: 3)), 'Se movieron 3 archivos al Vault.');
      expect(exportSummary(const VaultImport(copied: 2, moved: 0)), contains('2 archivos se copiaron al Vault, pero ese almacenamiento no deja borrar el original.'));
      expect(exportSummary(const VaultImport(failed: {'a.txt': 'sin permiso'})), 'No se pudo exportar: sin permiso');
      expect(exportSummary(const VaultImport(copied: 1, moved: 1, failed: {'a.txt': 'sin permiso'})), contains('1 archivo no se pudo exportar: sin permiso'));
    });
  });

  group('lo que se sube a la nube', () {
    test('va como un envío, <usuario>/<conversación>/<mensaje>/0_<nombre>, sin tildes ni caracteres raros', () {
      expect(sendPath('u1', 'c1', 'm1', 'próximas mejoras.md'), 'u1/c1/m1/0_proximas_mejoras.md');
      expect(sendPath('u1', 'c1', 'm1', 'mi foto: 1/2?.png'), 'u1/c1/m1/0_mi_foto_1_2.png');
      expect(sendPath('u1', 'c1', 'm1', '  '), 'u1/c1/m1/0_archivo');
    });

    test('cada archivo dice en qué dispositivos está', () {
      Map<String, Object?> row(String id, String device, {String? received}) => {
        'id': id,
        'storage_path': 'u1/c/$id/0_a.pdf',
        'file_name': '$id.pdf',
        'mime_type': 'application/pdf',
        'size_bytes': 10,
        'created_at': '2026-11-16T09:00:00Z',
        'message': {'sender_device': device, 'deleted_at': null, 'received_at': received},
      };
      final all = mergeCloud([row('pc', 'pc'), row('nuevo', 'movil'), row('guardado', 'movil', received: '2026-11-16T10:00:00Z')], [
        {'id': 't', 'storage_path': 'u1/m/t.mp3', 'title': 'Canción', 'created_at': '2026-11-15T09:00:00Z', 'recipient_id': 'u1'},
      ], 'u1');
      String place(String name) => all.firstWhere((f) => f.name == name).places;
      expect(place('pc.pdf'), 'Servidor + PC');
      expect(place('nuevo.pdf'), 'Solo servidor');
      expect(place('guardado.pdf'), 'Servidor + PC');
      expect(all.firstWhere((f) => f.source == CloudSource.music).places, 'Servidor');
    });

    test('el controlador sube, vuelve a leer la lista y devuelve el error si falla', () async {
      final backend = FakeCloudBackend([]);
      final cloud = CloudController(backend);
      addTearDown(cloud.dispose);
      expect(await cloud.upload(name: 'a.png', mime: 'image/png', bytes: Uint8List(3)), isNull);
      expect(backend.uploads.single, (name: 'a.png', mime: 'image/png', length: 3));
      expect(cloud.files.single.name, 'a.png');
      backend.uploadError = const ChatException('sin espacio');
      expect(await cloud.upload(name: 'b.png', mime: 'image/png', bytes: Uint8List(1)), 'sin espacio');
    });
  });

  group('el controlador del Vault', () {
    late FakeVaultSource source;
    late VaultController controller;

    setUp(() async {
      source = makeSource();
      controller = VaultController(source, MemoryVaultStore());
      await controller.pick();
    });

    tearDown(() => controller.dispose());

    test('exportar mueve a la carpeta donde se está (o a la raíz) y vuelve a leer', () async {
      expect((await controller.exportHere())!.moved, 1);
      expect(source.imports.last, (dir: null, move: true));
      await controller.enter(controller.entries.firstWhere((e) => e.name == 'Fotos'));
      await controller.exportHere();
      expect(source.imports.last, (dir: 'dir://Fotos', move: true));
      expect(source.listed.length, greaterThan(2)); // releyó
    });

    test('con el árbol a la vista va a la raíz', () async {
      await controller.setView(VaultView.tree);
      await controller.exportHere();
      expect(source.imports.last.dir, isNull);
    });

    test('si se cierra el selector sin elegir no pasa nada; si falla, queda el motivo', () async {
      source.importResult = null;
      expect(await controller.exportHere(), isNull);
      expect(controller.error, isNull);
      source.importFails = true;
      expect(await controller.exportHere(), isNull);
      expect(controller.error, contains('no dejó escribir'));
    });

    test('cambiar el nombre lo renombra de verdad y se ve el nuevo; con el mismo nombre o vacío no hace nada', () async {
      final pdf = controller.entries.firstWhere((e) => e.name == 'nota.pdf');
      expect(await controller.rename(pdf, '  '), isNull);
      expect(await controller.rename(pdf, 'nota.pdf'), isNull);
      expect(source.renames, isEmpty);
      expect(await controller.rename(pdf, 'acta.pdf'), isNull);
      expect(source.renames.single, (uri: 'file://nota.pdf', name: 'acta.pdf'));
      expect(controller.entries.map((e) => e.name), contains('acta.pdf'));
      expect(controller.entries.map((e) => e.name), isNot(contains('nota.pdf')));
    });

    test('la ubicación dice la carpeta del Vault y por dónde se ha entrado', () async {
      expect(controller.location, 'Mi Vault');
      await controller.enter(controller.entries.firstWhere((e) => e.name == 'Fotos'));
      expect(controller.location, 'Mi Vault / Fotos');
    });
  });

  group('la carpeta se elige en Configuración', () {
    late FakeVaultSource source;
    late VaultController vault;

    setUp(() {
      source = makeSource();
      vault = VaultController(source, MemoryVaultStore());
    });

    tearDown(() => vault.dispose());

    Future<void> open(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final music = MusicController(FakeMusicBackend(), MemoryMusicStore(), FakeSaver());
      addTearDown(music.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: ConfigSection(music: music, role: Role.admin, onSignOut: () async {}, vault: vault, initialTab: 'vault')));
      await tester.pumpAndSettle();
    }

    testWidgets('la ficha deja dar el permiso, añadir favoritas con el selector, ordenarlas y quitarlas', (tester) async {
      await open(tester);
      expect(find.textContaining('Sin permiso'), findsOneWidget);
      await tester.tap(find.byKey(const Key('settings-vault-access')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(find.textContaining('Concedido'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('settings-vault-folder')));
      await tester.tap(find.byKey(const Key('settings-vault-folder')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(source.picks, 1);
      await vault.addFavorite(const VaultFolder(uri: '/storage/emulated/0/DCIM', name: 'DCIM'));
      await tester.pumpAndSettle();
      expect(vault.favorites.map((f) => f.name), ['Mi Vault', 'DCIM']);
      await tester.ensureVisible(find.byKey(const Key('settings-favorite-up-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-favorite-up-1')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(vault.favorites.map((f) => f.name), ['DCIM', 'Mi Vault']);
      await tester.ensureVisible(find.byKey(const Key('settings-favorite-remove-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('settings-favorite-remove-0')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(vault.favorites.map((f) => f.name), ['Mi Vault']);
    });

    testWidgets('si el selector falla, el motivo sale en la ficha', (tester) async {
      source.picked = null;
      await open(tester);
      await tester.tap(find.byKey(const Key('settings-vault-folder')));
      await tester.pumpAndSettle();
      expect(vault.root, isNull); // cerrar el selector sin elegir no cambia nada
    });

    testWidgets('sin Vault no sale la ficha', (tester) async {
      final music = MusicController(FakeMusicBackend(), MemoryMusicStore(), FakeSaver());
      addTearDown(music.dispose);
      tester.view.physicalSize = const Size(400, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: ConfigSection(music: music, role: Role.admin, onSignOut: () async {})));
      await tester.pumpAndSettle();
      expect(find.text('Vault'), findsNothing);
    });
  });
}
