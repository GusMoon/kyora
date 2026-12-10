import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/cloud_files.dart';
import 'package:kyora_mobile/data/server_stats.dart';
import 'package:kyora_mobile/data/vault_source.dart';
import 'package:kyora_mobile/state/chat_controller.dart';
import 'package:kyora_mobile/state/cloud_controller.dart';
import 'package:kyora_mobile/state/server_controller.dart';
import 'package:kyora_mobile/state/vault_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/server/server_model.dart';
import 'package:kyora_mobile/ui/server/server_section.dart';
import 'package:kyora_mobile/util/picker.dart';

import 'auth_gate_test.dart' show FakeAccount;
import 'fake_backend.dart';
import 'fake_nube.dart';
import 'sections.dart';
import 'vault_test.dart' show makeSource;

void main() {
  late FakeVaultSource source;
  late VaultController vault;
  late FakeCloudBackend cloudBackend;
  late CloudController cloud;
  late ServerController server;
  final opened = <String>[];

  setUp(() {
    opened.clear();
    source = makeSource();
    vault = VaultController(source, MemoryVaultStore(folder: const VaultFolder(uri: 'tree://vault', name: 'Mi Vault')));
    cloudBackend = FakeCloudBackend([
      cloudFile('1', 'informe.pdf', source: CloudSource.chat, from: 'PC'),
      cloudFile('2', 'foto.jpg', source: CloudSource.chat, mime: 'image/jpeg', from: 'móvil'),
      cloudFile('3', 'subido.pdf', source: CloudSource.chat, from: 'móvil', at: DateTime.utc(2026, 11, 1)),
      cloudFile('4', 'cancion.mp3', source: CloudSource.music, mime: 'audio/mpeg', from: 'para ti'),
    ]);
    cloud = CloudController(cloudBackend);
    server = ServerController(FakeServerBackend(const ServerStats(dbBytes: 10 * 1024 * 1024, storageBytes: 300 * 1024 * 1024)), MemoryServerStore());
  });

  tearDown(() {
    vault.dispose();
    cloud.dispose();
    server.dispose();
  });

  Future<void> open(WidgetTester tester, {bool signedIn = true, ChatController? chat, FilePick? pick, ServerFocus? focus, VoidCallback? onExit}) async {
    useLandscape(tester);
    reduceMotion(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: ServerSection(
          account: FakeAccount(uid: signedIn ? 'u1' : null),
          vault: vault,
          cloud: cloud,
          server: server,
          chat: chat,
          openUrl: (url) async {
            opened.add(url);
            return true;
          },
          pick: pick ?? (_) async => const [],
          focus: focus,
          onExit: onExit,
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
  }

  testWidgets('al entrar se ven los dos modelos sobre un mismo suelo: el teléfono (local) y el servidor', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('server-scene')), findsOneWidget);
    final phone = tester.getRect(find.byKey(const Key('server-phone')));
    final servers = tester.getRect(find.byKey(const Key('server-cloud')));
    expect(phone.center.dx, lessThan(servers.center.dx)); // el teléfono a la izquierda
    expect(find.byKey(const Key('holo-floor')), findsOneWidget, reason: 'un solo suelo para los dos');
    final floor = tester.getRect(find.byKey(const Key('holo-floor')));
    expect(floor.left, lessThanOrEqualTo(phone.left));
    expect(floor.right, greaterThanOrEqualTo(servers.right));
    expect(find.text('LOCAL'), findsOneWidget);
    expect(find.text('SERVIDOR'), findsOneWidget);
    expect(find.textContaining('4 archivos'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('al abrir uno, su modelo queda de fondo (atenuado) y se cambia entre Local y Servidor desde el panel de la derecha', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('server-phone-label')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('local-navigator')), findsOneWidget);
    expect(find.byKey(const Key('server-scene')), findsNothing);
    // el modelo de fondo: detrás, apagado, a la izquierda del panel y sin recibir toques
    final backdrop = find.byKey(const Key('server-backdrop'));
    expect(backdrop, findsOneWidget);
    final dim = tester.widget<Opacity>(find.ancestor(of: backdrop, matching: find.byType(Opacity)).first);
    expect(dim.opacity, lessThan(0.5));
    final panel = tester.getRect(find.byKey(const Key('nav-detail')));
    expect(tester.getRect(backdrop).right, lessThanOrEqualTo(panel.left));
    expect(find.byKey(const Key('nav-roulette')), findsOneWidget);
    // Local · Servidor, arriba del panel
    final mode = tester.getRect(find.byKey(const Key('nav-mode-1')));
    expect(mode.left, greaterThanOrEqualTo(panel.left));
    await tester.tap(find.byKey(const Key('nav-mode-1')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
    await tester.tap(find.byKey(const Key('nav-mode-0')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('local-navigator')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  group('una sola de las dos (las fichas Archivos y Servidor del inicio)', () {
    testWidgets('Archivos abre directamente Local: sin la escena ni el cambio a Servidor; volver sale de la sección', (tester) async {
      var exits = 0;
      await open(tester, focus: ServerFocus.local, onExit: () => exits++);
      expect(find.byKey(const Key('local-navigator')), findsOneWidget);
      expect(find.byKey(const Key('server-scene')), findsNothing);
      expect(find.byKey(const Key('nav-mode-1')), findsNothing);
      await tester.tap(find.byKey(const Key('nav-back')));
      await tester.pumpAndSettle();
      expect(exits, 1);
      expect(find.byKey(const Key('local-navigator')), findsOneWidget, reason: 'nunca vuelve a la escena');
    });

    testWidgets('Servidor abre directamente el servidor; «atrás» sale de un tipo y después deja salir de la sección', (tester) async {
      await open(tester, focus: ServerFocus.cloud);
      expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
      expect(find.byKey(const Key('nav-mode-0')), findsNothing);
      final route = ModalRoute.of(tester.element(find.byKey(const Key('cloud-navigator'))))!;
      expect(route.popDisposition, RoutePopDisposition.bubble, reason: 'en su raíz, «atrás» es de la sección');
      await tester.tap(find.byKey(const Key('nav-row-1')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-action-Entrar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-crumb-1')), findsOneWidget);
      expect(route.popDisposition, RoutePopDisposition.doNotPop, reason: 'dentro de un tipo, «atrás» sale de él');
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('nav-crumb-1')), findsNothing);
      expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
    });
  });

  testWidgets('en el hueco real del teléfono (entre las dos barras) el navegador cabe sin desbordarse', (tester) async {
    useLandscape(tester);
    reduceMotion(tester);
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: Center(
          child: SizedBox(
            width: 873,
            height: 273,
            child: ServerSection(account: FakeAccount(uid: 'u1'), vault: vault, cloud: cloud, server: server, openUrl: (_) async => true, pick: (_) async => const []),
          ),
        ),
      ),
    ));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('server-cloud-label')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('nav-action-Entrar')), findsOneWidget);
    final panel = tester.getRect(find.byKey(const Key('nav-detail')));
    expect(tester.getRect(find.byKey(const Key('nav-action-Entrar'))).bottom, lessThanOrEqualTo(panel.bottom), reason: 'las acciones, siempre a la vista');
    expect(tester.takeException(), isNull);
  });

  testWidgets('tocar un módulo del servidor abre solo los archivos de ese tipo', (tester) async {
    await open(tester);
    final box = tester.getRect(find.byKey(const Key('server-cloud')));
    // el módulo de Imágenes (el de arriba): su centro en pantalla
    final model = tester.getSize(find.descendant(of: find.byKey(const Key('server-cloud')), matching: find.byType(CustomPaint)).first);
    final plan = serverPlan(model, labels: true);
    final shape = plan.shapes[ServerModule.images]!;
    final center = shape.reduce((a, b) => a + b) / shape.length.toDouble();
    await tester.tapAt(box.topLeft + center);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
    expect(find.text('foto.jpg'), findsWidgets);
    expect(find.text('informe.pdf'), findsNothing);
  });

  group('local', () {
    Future<void> openLocal(WidgetTester tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('server-phone-label')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }

    testWidgets('tocar el teléfono abre sus carpetas: entrar en una, el índice, la ruta y volver', (tester) async {
      await openLocal(tester);
      expect(find.byKey(const Key('local-navigator')), findsOneWidget);
      expect(find.text(' / 4'), findsOneWidget);
      // las carpetas primero: la elegida es «docs»
      expect(tester.widget<Text>(find.byKey(const Key('nav-detail-name'))).data, 'docs');
      await tester.tap(find.byKey(const Key('nav-row-1')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('nav-detail-name'))).data, 'Fotos');
      expect(find.text('Este cel'), findsOneWidget); // en qué dispositivo está
      await tester.tap(find.byKey(const Key('nav-row-1'))); // tocar la elegida entra
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(vault.trail.single.name, 'Fotos');
      expect(find.text('FOTOS'), findsOneWidget); // en la ruta
      // «atrás» sube de carpeta y luego vuelve a la escena
      await tester.binding.handlePopRoute();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(vault.trail, isEmpty);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('server-scene')), findsOneWidget);
    });

    testWidgets('un PDF se abre con otra app del teléfono', (tester) async {
      await openLocal(tester);
      await tester.tap(find.byKey(const Key('nav-row-3'))); // nota.pdf
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-action-Abrir')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(source.opened, isNotEmpty);
    });

    testWidgets('sin permiso lo pide; con él salen el almacenamiento y las favoritas, y se puede añadir la carpeta de ahora', (tester) async {
      await openLocal(tester);
      expect(find.byKey(const Key('local-permission')), findsOneWidget);
      expect(vault.sources.map((f) => f.name), ['Mi Vault'], reason: 'la carpeta de antes es la primera favorita');
      await tester.tap(find.byKey(const Key('local-allow')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(source.asks, 1);
      expect(find.byKey(const Key('local-permission')), findsNothing);
      expect(vault.sources.map((f) => f.name), ['Almacenamiento interno', 'Mi Vault']);
      await tester.tap(find.byKey(const Key('nav-source-0')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(vault.root!.uri, '/storage/emulated/0');
      await tester.tap(find.byKey(const Key('nav-tool-Añadir a favoritas')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(vault.isFavorite('/storage/emulated/0'), isTrue);
    });
  });

  group('supabase', () {
    Future<void> openCloud(WidgetTester tester, {ChatController? chat, FilePick? pick}) async {
      await open(tester, chat: chat, pick: pick);
      await tester.tap(find.byKey(const Key('server-cloud-label')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }

    testWidgets('dos fuentes (servidor y música); el servidor abre con todo lo de la PC y del móvil, por tipo; abrir un archivo pide su enlace', (tester) async {
      await openCloud(tester);
      expect(find.byKey(const Key('cloud-navigator')), findsOneWidget);
      for (final label in ['SERVIDOR', 'MÚSICA']) {
        expect(find.text(label), findsWidgets, reason: label);
      }
      expect(find.text('MI NUBE'), findsNothing);
      expect(find.text('No hay nada aquí.'), findsNothing); // abre ya en el servidor, con sus archivos
      expect(find.text('Fotos'), findsWidgets);
      expect(find.text('Documentos'), findsWidgets);
      final docs = find.byKey(const Key('nav-row-1'));
      await tester.tap(docs);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-action-Entrar')));
      await tester.pumpAndSettle();
      expect(find.text('subido.pdf'), findsWidgets);
      await tester.tap(find.text('informe.pdf').first);
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('nav-detail-name'))).data, 'informe.pdf');
      expect(find.text('PC'), findsWidgets); // el origen
      expect(find.text('Servidor + PC'), findsOneWidget); // en qué dispositivos está
      await tester.tap(find.byKey(const Key('nav-action-Abrir')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(opened, isNotEmpty);
    });

    testWidgets('borrar pide confirmación y lo quita del servidor', (tester) async {
      await openCloud(tester);
      await tester.tap(find.byKey(const Key('nav-row-1'))); // Documentos
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-action-Entrar')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('subido.pdf').first);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('nav-action-Borrar')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('nav-action-Borrar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('holo-menu')), findsOneWidget);
      await tester.tap(find.text('Borrar'));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(cloudBackend.deleted, isNotEmpty);
      expect(cloud.files.where((f) => f.name == 'subido.pdf'), isEmpty);
    });

    testWidgets('«Subir al servidor» lo manda como envío (la PC lo recibe)', (tester) async {
      final backend = FakeBackend();
      final chat = ChatController(backend, retryDelay: const Duration(milliseconds: 20), catchUpDelay: const Duration(milliseconds: 10));
      addTearDown(chat.dispose);
      await tester.runAsync(chat.start);
      final picked = OutgoingFile(path: 'C:/x/plano.pdf', name: 'plano.pdf', size: 1000);
      await openCloud(tester, chat: chat, pick: (_) async => [picked]);
      await tester.tap(find.byKey(const Key('nav-tool-Subir al servidor')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cualquier archivo'));
      await tester.pumpAndSettle();
      expect(chat.messages.any((m) => m.attachments.any((a) => a.fileName == 'plano.pdf')), isTrue);
      expect(PickSource.values, contains(PickSource.file));
    });

    testWidgets('sin sesión lo dice y no enseña archivos', (tester) async {
      await open(tester, signedIn: false);
      await tester.tap(find.byKey(const Key('server-cloud-label')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Sin sesión'), findsWidgets);
      expect(find.byKey(const Key('nav-row-0')), findsNothing);
    });
  });
}
