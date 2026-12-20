import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/cloud_files.dart';
import 'package:kyora_mobile/KYORA/data/server_stats.dart';
import 'package:kyora_mobile/KYORA/data/vault_source.dart';
import 'package:kyora_mobile/KYORA/state/chat_controller.dart';
import 'package:kyora_mobile/KYORA/state/cloud_controller.dart';
import 'package:kyora_mobile/KYORA/state/server_controller.dart';
import 'package:kyora_mobile/KYORA/state/vault_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/server/file_navigator.dart';
import 'package:kyora_mobile/KYORA/ui/server/file_stage.dart';
import 'package:kyora_mobile/KYORA/ui/server/server_section.dart';

import 'auth_gate_test.dart' show FakeAccount;
import 'fake_backend.dart';
import 'fake_nube.dart';
import 'sections.dart';
import 'vault_test.dart' show file, makeSource;

/// El texto que se ve en un [Text] con esa clave (los rótulos con el efecto de escritura terminan en su texto).
String? textOf(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data;

void main() {
  late FakeVaultSource source;
  late VaultController vault;
  late FakeCloudBackend cloudBackend;
  late CloudController cloud;
  late ServerController server;
  final opened = <String>[];
  final played = <String>[];

  setUp(() {
    opened.clear();
    played.clear();
    source = makeSource();
    vault = VaultController(source, MemoryVaultStore(folder: const VaultFolder(uri: 'tree://vault', name: 'Mi Vault')));
    cloudBackend = FakeCloudBackend([
      cloudFile('1', 'informe.pdf', source: CloudSource.chat, from: 'PC'),
      cloudFile('2', 'foto.jpg', source: CloudSource.chat, mime: 'image/jpeg', from: 'móvil'),
      cloudFile('3', 'subido.pdf', source: CloudSource.chat, from: 'móvil', at: DateTime.utc(2026, 11, 1)),
      cloudFile('4', 'cancion.mp3', source: CloudSource.music, mime: 'audio/mpeg', from: 'para ti'),
      cloudFile('5', 'apuntes.txt', source: CloudSource.chat, mime: 'text/plain', from: 'PC', at: DateTime.utc(2026, 10, 1)),
    ]);
    cloud = CloudController(cloudBackend);
    server = ServerController(FakeServerBackend(const ServerStats(dbBytes: 10 * 1024 * 1024, storageBytes: 300 * 1024 * 1024)), MemoryServerStore());
  });

  tearDown(() {
    vault.dispose();
    cloud.dispose();
    server.dispose();
  });

  Future<void> settle(WidgetTester tester) async {
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
  }

  Widget section({bool signedIn = true, ChatController? chat, FilePick? pick, ServerFocus focus = ServerFocus.local}) => ServerSection(
    account: FakeAccount(uid: signedIn ? 'u1' : null),
    vault: vault,
    cloud: cloud,
    server: server,
    chat: chat,
    focus: focus,
    openUrl: (url) async {
      opened.add(url);
      return true;
    },
    pick: pick ?? (_) async => const [],
    fetch: (url) async => Uint8List.fromList(utf8.encode('hola desde el servidor')),
    media: (where) {
      played.add(where);
      throw StateError('sin reproductor en las pruebas');
    },
  );

  Future<void> open(WidgetTester tester, {bool signedIn = true, ChatController? chat, FilePick? pick, ServerFocus focus = ServerFocus.local}) async {
    useLandscape(tester);
    reduceMotion(tester);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: section(signedIn: signedIn, chat: chat, pick: pick, focus: focus))));
    await settle(tester);
  }

  Finder inList(String name) => find.descendant(of: find.byKey(const Key('nav-list')), matching: find.text(name));
  Finder inKey(String key, String text) => find.descendant(of: find.byKey(Key(key)), matching: find.text(text));

  group('local', () {
    testWidgets('arriba a la izquierda LOCAL y debajo las carpetas; a la derecha la lista; el centro despejado con el modelo', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('local-navigator')), findsOneWidget);
      expect(textOf(tester, 'files-side-label'), 'LOCAL');
      final side = tester.getRect(find.byKey(const Key('files-side')));
      expect(side.left, moreOrLessEquals(22, epsilon: 1), reason: 'donde empieza la marca de arriba');
      expect(side.top, lessThan(8), reason: 'justo debajo de la barra de arriba');
      final folder = tester.getRect(find.byKey(const Key('nav-folder-0')));
      expect(folder.top, greaterThanOrEqualTo(side.bottom - 1));
      expect(folder.top - side.bottom, lessThan(12), reason: 'sin dejar mucho espacio');
      expect(inKey('nav-folder-0', 'Mi Vault'), findsOneWidget);
      // la lista, a la derecha del centro; el centro tiene el modelo y nada encima
      final center = tester.getRect(find.byKey(const Key('nav-center')));
      final list = tester.getRect(find.byKey(const Key('nav-list')));
      expect(center.left, greaterThan(folder.right));
      expect(list.left, greaterThan(center.right));
      expect(find.descendant(of: find.byKey(const Key('nav-center')), matching: find.byKey(const Key('server-backdrop'))), findsOneWidget);
      expect(find.byKey(const Key('file-stage')), findsNothing);
      expect(textOf(tester, 'nav-heading'), 'MI VAULT');
      for (final name in ['docs', 'Fotos', 'logo.png', 'nota.pdf']) {
        expect(inList(name), findsOneWidget, reason: name);
      }
      expect(tester.takeException(), isNull);
    });

    testWidgets('en una carpeta: a la derecha lo que tiene; a la izquierda ella y las de su nivel, y la de arriba para volver', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('nav-row-1'))); // Fotos
      await settle(tester);
      expect(vault.trail.single.name, 'Fotos');
      expect(textOf(tester, 'nav-heading'), 'FOTOS');
      expect(inKey('nav-parent', 'MI VAULT'), findsOneWidget);
      expect(inKey('nav-folder-0', 'docs'), findsOneWidget);
      expect(inKey('nav-folder-1', 'Fotos'), findsOneWidget);
      expect(find.byKey(const Key('nav-folder-2')), findsNothing, reason: 'solo las carpetas del mismo nivel');
      for (final name in ['2026', 'a.png', 'b.png']) {
        expect(inList(name), findsOneWidget, reason: name);
      }
      // otra del mismo nivel, desde la izquierda
      await tester.tap(find.byKey(const Key('nav-folder-0')));
      await settle(tester);
      expect(vault.trail.single.name, 'docs');
      expect(inList('cv.txt'), findsOneWidget);
      // más adentro: Fotos › 2026, y la de arriba es Fotos
      await tester.tap(find.byKey(const Key('nav-folder-1')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('nav-row-0'))); // 2026
      await settle(tester);
      expect(vault.trail.map((e) => e.name), ['Fotos', '2026']);
      expect(inKey('nav-parent', 'FOTOS'), findsOneWidget);
      expect(inKey('nav-folder-0', '2026'), findsOneWidget);
      // la de arriba sube; «atrás» también, y en la raíz deja salir de la sección
      await tester.tap(find.byKey(const Key('nav-parent')));
      await settle(tester);
      expect(vault.trail.single.name, 'Fotos');
      final route = ModalRoute.of(tester.element(find.byKey(const Key('local-navigator'))))!;
      expect(route.popDisposition, RoutePopDisposition.doNotPop);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(vault.trail, isEmpty);
      expect(find.byKey(const Key('nav-parent')), findsNothing);
      expect(route.popDisposition, RoutePopDisposition.bubble, reason: 'en la raíz, «atrás» es de la sección');
    });

    testWidgets('tocar una imagen la enseña en el centro (sin su información); «atrás» la cierra', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('nav-row-2'))); // logo.png
      await settle(tester);
      expect(find.byKey(const Key('file-stage')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('nav-center')), matching: find.byKey(const Key('stage-image'))), findsOneWidget);
      expect(textOf(tester, 'stage-title'), 'logo.png');
      expect(find.byKey(const Key('nav-detail-name')), findsNothing, reason: 'la información, solo al mantener');
      expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('nav-model'))).opacity, FileNavigator.modelUnderStage, reason: 'el modelo se apaga debajo');
      final route = ModalRoute.of(tester.element(find.byKey(const Key('local-navigator'))))!;
      expect(route.popDisposition, RoutePopDisposition.doNotPop);
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byKey(const Key('file-stage')), findsNothing);
      expect(tester.widget<AnimatedOpacity>(find.byKey(const Key('nav-model'))).opacity, FileNavigator.modelOpacity);
    });

    testWidgets('un PDF se pinta en el centro, página a página', (tester) async {
      source.files['file://nota.pdf'] = source.files['file://logo.png']!;
      await open(tester);
      await tester.tap(find.byKey(const Key('nav-row-3'))); // nota.pdf
      await settle(tester);
      expect(find.byKey(const Key('stage-pdf')), findsOneWidget);
      expect(textOf(tester, 'stage-pdf-page'), '1 / 3');
      await tester.tap(find.byKey(const Key('stage-pdf-next')));
      await settle(tester);
      expect(textOf(tester, 'stage-pdf-page'), '2 / 3');
      expect(source.pdfs, ['file://nota.pdf#0', 'file://nota.pdf#1']);
      expect(source.opened, isEmpty, reason: 'ya no sale a otra app');
    });

    testWidgets('un texto y un .md se leen en el centro', (tester) async {
      source.files['file://cv.txt'] = Uint8List.fromList(utf8.encode('Mi CV'));
      source.folders['dir://docs']!.add(file('leeme.md', mime: 'text/markdown'));
      source.files['file://leeme.md'] = Uint8List.fromList(utf8.encode('# Kyora\n\n- uno\n- dos'));
      await open(tester);
      await tester.tap(find.byKey(const Key('nav-row-0'))); // docs
      await settle(tester);
      await tester.tap(inList('cv.txt'));
      await settle(tester);
      expect(inKey('stage-text', 'Mi CV'), findsOneWidget);
      await tester.tap(inList('leeme.md'));
      await settle(tester);
      expect(inKey('stage-text', 'Kyora'), findsOneWidget);
      expect(inKey('stage-text', 'dos'), findsOneWidget);
    });

    testWidgets('un vídeo usa el reproductor del centro (si falla, lo dice)', (tester) async {
      source.folders['']!.add(file('clip.mp4', mime: 'video/mp4'));
      await open(tester);
      await tester.tap(inList('clip.mp4'));
      await settle(tester);
      expect(played, ['file://clip.mp4']);
      expect(find.text('No se pudo reproducir este vídeo.'), findsOneWidget);
    });

    testWidgets('lo que no se ve aquí se puede abrir con otra app', (tester) async {
      source.folders['']!.add(file('plan.docx', mime: 'application/vnd.openxmlformats-officedocument.wordprocessingml.document'));
      await open(tester);
      await tester.tap(inList('plan.docx'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('stage-open-out')));
      await settle(tester);
      expect(source.opened, ['file://plan.docx']);
    });

    testWidgets('mantener un archivo enseña su información y sus acciones en el centro', (tester) async {
      await open(tester);
      await tester.longPress(find.byKey(const Key('nav-row-3'))); // nota.pdf
      await settle(tester);
      expect(find.byKey(const Key('stage-info')), findsOneWidget);
      expect(textOf(tester, 'nav-detail-name'), 'nota.pdf');
      expect(find.text('Este cel'), findsOneWidget); // en qué dispositivo está
      await tester.tap(find.byKey(const Key('nav-action-Compartir')));
      await settle(tester);
      expect(source.shared, ['file://nota.pdf']);
    });

    testWidgets('sin permiso lo pide; con él salen el almacenamiento y las favoritas, y se puede añadir la carpeta de ahora', (tester) async {
      await open(tester);
      expect(find.byKey(const Key('local-permission')), findsOneWidget);
      expect(vault.sources.map((f) => f.name), ['Mi Vault'], reason: 'la carpeta de antes es la primera favorita');
      await tester.tap(find.byKey(const Key('local-allow')));
      await settle(tester);
      expect(source.asks, 1);
      expect(find.byKey(const Key('local-permission')), findsNothing);
      expect(vault.sources.map((f) => f.name), ['Almacenamiento interno', 'Mi Vault']);
      expect(inKey('nav-folder-0', 'Almacenamiento interno'), findsOneWidget);
      await tester.tap(find.byKey(const Key('nav-folder-0')));
      await settle(tester);
      expect(vault.root!.uri, '/storage/emulated/0');
      await tester.tap(find.byKey(const Key('nav-tool-Añadir a favoritas')));
      await settle(tester);
      expect(vault.isFavorite('/storage/emulated/0'), isTrue);
    });
  });

  testWidgets('tocar LOCAL cambia a los archivos del servidor, y tocar SERVIDOR vuelve', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('files-side')));
    await settle(tester);
    expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
    expect(textOf(tester, 'files-side-label'), 'SERVIDOR');
    await tester.tap(find.byKey(const Key('files-side')));
    await settle(tester);
    expect(find.byKey(const Key('local-navigator')), findsOneWidget);
    expect(textOf(tester, 'files-side-label'), 'LOCAL');
  });

  testWidgets('en el hueco real del teléfono (entre las dos barras) todo cabe, también la información con sus acciones', (tester) async {
    useLandscape(tester);
    reduceMotion(tester);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: Center(child: SizedBox(width: 873, height: 273, child: section(focus: ServerFocus.cloud))))));
    await settle(tester);
    await tester.tap(inList('Documentos'));
    await settle(tester);
    await tester.longPress(inList('informe.pdf'));
    await settle(tester);
    final stage = tester.getRect(find.byKey(const Key('file-stage')));
    expect(tester.getRect(find.byKey(const Key('nav-action-Borrar'))).bottom, lessThanOrEqualTo(stage.bottom), reason: 'las acciones, siempre a la vista');
    expect(tester.takeException(), isNull);
  });

  group('servidor', () {
    testWidgets('a la izquierda Servidor y Música; a la derecha sus tipos; dentro de uno, los tipos quedan a la izquierda', (tester) async {
      await open(tester, focus: ServerFocus.cloud);
      expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
      expect(textOf(tester, 'files-side-label'), 'SERVIDOR');
      expect(inKey('nav-folder-0', 'Servidor'), findsOneWidget);
      expect(inKey('nav-folder-1', 'Música'), findsOneWidget);
      expect(inList('Fotos'), findsOneWidget);
      await tester.tap(inList('Documentos'));
      await settle(tester);
      expect(textOf(tester, 'nav-heading'), 'DOCUMENTOS');
      expect(inKey('nav-parent', 'SERVIDOR'), findsOneWidget);
      expect(inKey('nav-folder-0', 'Fotos'), findsOneWidget);
      expect(inKey('nav-folder-1', 'Documentos'), findsOneWidget);
      for (final name in ['informe.pdf', 'subido.pdf', 'apuntes.txt']) {
        expect(inList(name), findsOneWidget, reason: name);
      }
      final route = ModalRoute.of(tester.element(find.byKey(const Key('cloud-navigator'))))!;
      expect(route.popDisposition, RoutePopDisposition.doNotPop, reason: 'dentro de un tipo, «atrás» sale de él');
      await tester.binding.handlePopRoute();
      await settle(tester);
      expect(find.byKey(const Key('nav-parent')), findsNothing);
      expect(route.popDisposition, RoutePopDisposition.bubble);
      // Música
      await tester.tap(find.byKey(const Key('nav-folder-1')));
      await settle(tester);
      expect(textOf(tester, 'nav-heading'), 'MÚSICA');
      expect(find.byKey(const Key('nav-row-0')), findsOneWidget);
      expect(find.byKey(const Key('nav-row-1')), findsNothing);
    });

    testWidgets('un texto del servidor se baja y se lee en el centro', (tester) async {
      await open(tester, focus: ServerFocus.cloud);
      await tester.tap(inList('Documentos'));
      await settle(tester);
      await tester.tap(inList('apuntes.txt'));
      await settle(tester);
      expect(inKey('stage-text', 'hola desde el servidor'), findsOneWidget);
    });

    testWidgets('mantener un archivo: su origen y dónde está; «Abrir» pide su enlace y «Borrar» pide confirmación', (tester) async {
      await open(tester, focus: ServerFocus.cloud);
      await tester.tap(inList('Documentos'));
      await settle(tester);
      await tester.longPress(inList('informe.pdf'));
      await settle(tester);
      expect(textOf(tester, 'nav-detail-name'), 'informe.pdf');
      expect(inKey('stage-info', 'PC'), findsOneWidget); // el origen
      expect(inKey('stage-info', 'Servidor + PC'), findsOneWidget); // en qué dispositivos está
      await tester.tap(find.byKey(const Key('nav-action-Abrir')));
      await settle(tester);
      expect(opened, isNotEmpty);
      await tester.longPress(inList('subido.pdf'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('nav-action-Borrar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('holo-menu')), findsOneWidget);
      await tester.tap(find.descendant(of: find.byKey(const Key('holo-menu')), matching: find.text('Borrar')));
      await settle(tester);
      expect(cloudBackend.deleted, isNotEmpty);
      expect(cloud.files.where((f) => f.name == 'subido.pdf'), isEmpty);
      expect(find.byKey(const Key('file-stage')), findsNothing, reason: 'lo borrado deja el centro');
    });

    testWidgets('«Subir al servidor» lo manda como envío (la PC lo recibe)', (tester) async {
      final backend = FakeBackend();
      final chat = ChatController(backend, retryDelay: const Duration(milliseconds: 20), catchUpDelay: const Duration(milliseconds: 10));
      addTearDown(chat.dispose);
      await tester.runAsync(chat.start);
      final picked = OutgoingFile(path: 'C:/x/plano.pdf', name: 'plano.pdf', size: 1000);
      await open(tester, chat: chat, pick: (_) async => [picked], focus: ServerFocus.cloud);
      await tester.tap(find.byKey(const Key('nav-tool-Subir al servidor')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cualquier archivo'));
      await tester.pumpAndSettle();
      expect(chat.messages.any((m) => m.attachments.any((a) => a.fileName == 'plano.pdf')), isTrue);
    });

    testWidgets('sin sesión lo dice y no enseña archivos', (tester) async {
      await open(tester, signedIn: false, focus: ServerFocus.cloud);
      expect(find.byKey(const Key('cloud-signed-out')), findsOneWidget);
      expect(find.byKey(const Key('nav-row-0')), findsNothing);
    });
  });

  test('qué se ve en el centro según el archivo', () {
    expect(stageKindOf(name: 'a.PNG', mime: '', size: 10), StageKind.image);
    expect(stageKindOf(name: 'a.pdf', mime: '', size: 10), StageKind.pdf);
    expect(stageKindOf(name: 'notas.md', mime: '', size: 10), StageKind.text);
    expect(stageKindOf(name: 'x.mp4', mime: '', size: 10), StageKind.video);
    expect(stageKindOf(name: 'x.mp3', mime: '', size: 10), StageKind.audio);
    expect(stageKindOf(name: 'x.docx', mime: '', size: 10), StageKind.none);
    expect(stageKindOf(name: 'grande.txt', mime: '', size: VaultEntry.maxTextBytes + 1), StageKind.none);
  });
}
