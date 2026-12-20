import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/data/claude_model_store.dart';
import 'package:kyora_mobile/KYORA/data/speech_input.dart';
import 'package:kyora_mobile/KYORA/models/bridge.dart';
import 'package:kyora_mobile/KYORA/state/bridge_controller.dart';
import 'package:kyora_mobile/KYORA/state/claude_controller.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/chat/chat_section.dart';
import 'package:kyora_mobile/KYORA/ui/holo/holo_menu.dart';

import 'fake_backend.dart';
import 'fake_bridge.dart';
import 'sections.dart';

void main() {
  late FakeBackend backend;
  late ClaudeController controller;

  Future<void> open(WidgetTester tester, {bool withNotes = true}) async {
    useLandscape(tester);
    reduceMotion(tester);
    backend = FakeBackend();
    if (withNotes) {
      backend.add('a1', body: 'kyora · terminó\n\nListo: pruebas en verde.', device: 'claude', attachments: const []);
      backend.add('a2', body: 'web · pide permiso\n\nClaude needs your permission to use Bash', device: 'claude', attachments: const []);
      backend.add('a3', body: 'kyora · terminó\n\nSegundo aviso.', device: 'claude', attachments: const []);
    }
    controller = ClaudeController(backend, MemoryClaudeStore(), settle: Duration.zero);
    addTearDown(controller.dispose);
    await tester.runAsync(controller.start);
    await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ChatSection(controller: controller))));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
  }

  testWidgets('los proyectos a la izquierda (uno por nombre, el más reciente primero); su chat a la derecha', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('chat-thread-all')), findsNothing); // ya no hay «Todos»: un chat por proyecto
    expect(find.byKey(const Key('claude-project-kyora')), findsOneWidget);
    expect(find.byKey(const Key('claude-project-web')), findsOneWidget);
    // el primero elegido: solo sus avisos
    final first = controller.notes.first.project;
    final other = first == 'kyora' ? 'web' : 'kyora';
    expect(find.byKey(Key('chat-note-${controller.notes.first.id}')), findsOneWidget);
    expect(find.byKey(Key('chat-note-${controller.notes.firstWhere((n) => n.project == other).id}')), findsNothing);
    final tile = tester.getRect(find.byKey(const Key('claude-project-kyora')));
    final bubble = tester.getRect(find.byKey(Key('chat-note-${controller.notes.first.id}')));
    expect(tile.right, lessThan(bubble.left));
  });

  testWidgets('elegir un proyecto deja solo sus avisos', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('claude-project-web')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-note-a2')), findsOneWidget);
    expect(find.byKey(const Key('chat-note-a1')), findsNothing);
    expect(find.text('Pide permiso'), findsOneWidget);
    await tester.tap(find.byKey(const Key('claude-project-kyora')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-note-a1')), findsOneWidget);
    expect(find.byKey(const Key('chat-note-a3')), findsOneWidget);
  });

  testWidgets('mantener una burbuja deja borrarla', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('claude-project-kyora')));
    await tester.pumpAndSettle();
    await tester.longPress(find.byKey(const Key('chat-note-a1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Borrar este aviso'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(controller.notes.map((n) => n.id), isNot(contains('a1')));
    expect(find.byKey(const Key('chat-note-a1')), findsNothing);
  });

  testWidgets('la campana apaga y enciende la escucha en segundo plano', (tester) async {
    await open(tester);
    expect(controller.listening, isTrue);
    await tester.tap(find.byKey(const Key('chat-listen')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
    await tester.pumpAndSettle();
    expect(controller.listening, isFalse);
  });

  testWidgets('sin avisos lo dice', (tester) async {
    await open(tester, withNotes: false);
    expect(find.byKey(const Key('chat-empty')), findsOneWidget);
  });

  group('con el puente', () {
    late FakeBridgeBackend bridgeBackend;
    late BridgeController bridge;
    var clock = DateTime.utc(2026, 12, 6, 12);

    Future<void> openBridge(WidgetTester tester, {FakeBridgeBackend? fake, SpeechInput? speech, bool open = true}) async {
      useLandscape(tester);
      reduceMotion(tester);
      clock = DateTime.utc(2026, 12, 6, 12);
      backend = FakeBackend();
      controller = ClaudeController(backend, MemoryClaudeStore(), settle: Duration.zero);
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      bridgeBackend = fake ?? (FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true);
      if (open && bridgeBackend.opened.isEmpty) bridgeBackend.opened = ['C:\\repos\\kyora']; // el proyecto «kyora» abierto
      bridge = BridgeController(bridgeBackend, now: () => clock, poll: Duration.zero, tick: Duration.zero, debounce: Duration.zero);
      addTearDown(bridge.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ChatSection(controller: controller, bridge: bridge, speech: speech, now: () => clock))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
    }

    String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data!;

    testWidgets('PC en línea: lo dice, y dice qué hace Claude', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      await openBridge(tester, fake: b);
      expect(text(tester, 'chat-pc-label'), 'PC EN LÍNEA');
      expect(text(tester, 'chat-claude-status'), 'Esperando tu prompt · kyora');
      expect(find.byKey(const Key('chat-pc-detail')), findsNothing); // en línea: solo el texto, sin descripciones
      expect(find.textContaining('Kyora de escritorio'), findsNothing);
    });

    testWidgets('PC apagada: solo lo dice (sin descripciones) y no deja escribir', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 600, online: false)])..remote = true;
      await openBridge(tester, fake: b);
      expect(text(tester, 'chat-pc-label'), 'PC APAGADA');
      expect(find.byKey(const Key('chat-pc-detail')), findsNothing);
      expect(find.textContaining('Visto'), findsNothing);
      expect(find.textContaining('puente.sql'), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).enabled, isFalse);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).decoration!.hintText, contains('apagada'));
    });

    testWidgets('con el control apagado no hay campo para escribir: solo una franja que lo enciende', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)]);
      await openBridge(tester, fake: b);
      expect(find.byKey(const Key('chat-input')), findsNothing);
      expect(find.byKey(const Key('chat-send')), findsNothing);
      expect(find.byKey(const Key('chat-remote-off')), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-remote-on')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(b.remote, isTrue);
      expect(find.byKey(const Key('chat-remote-off')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).enabled, isTrue);
    });

    testWidgets('el interruptor de la cabecera también muestra y quita el campo', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      await openBridge(tester, fake: b);
      expect(find.byKey(const Key('chat-input')), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-remote')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pumpAndSettle();
      expect(b.remote, isFalse);
      expect(find.byKey(const Key('chat-input')), findsNothing);
    });

    testWidgets('un prompt escrito sale a la sesión que espera, se vacía el campo y aparece como burbuja tuya', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      await openBridge(tester, fake: b);
      await tester.enterText(find.byKey(const Key('chat-input')), 'corre las pruebas');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.text, 'corre las pruebas');
      expect(b.prompts.single.session, 's1');
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).controller!.text, isEmpty);
      expect(find.byKey(const Key('chat-prompt-p1')), findsOneWidget);
      expect(find.textContaining('Esperando a que Claude termine'), findsOneWidget);
    });

    testWidgets('sin proyectos abiertos, el panel del chat ya enseña las carpetas de la PC para abrir uno', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s2', SessionState.working, project: 'Mobile', cwd: 'C:\\repos\\kyora\\Platform\\Mobile')])..remote = true;
      b.replies['browse'] = (id, payload) => ClaudeCommand(id: id, status: 'done', result: const {'path': '', 'parent': null, 'dirs': [{'name': 'C:', 'path': 'C:\\'}]});
      await openBridge(tester, fake: b, open: false);
      expect(find.byKey(const Key('pc-browser')), findsOneWidget);
      expect(find.byKey(const Key('pc-browser-cancel')), findsNothing); // no hay chat al que volver
      expect(find.byKey(const Key('chat-input')), findsNothing);
      expect(find.byKey(const Key('claude-project-Mobile')), findsNothing); // una sesión suelta no es un proyecto
      expect(find.byKey(const Key('claude-projects-empty')), findsOneWidget);
    });

    testWidgets('al volver a encender «Control móvil», una sesión inactiva deja escribir: la PC la reanuda y va a esa sesión', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.idle), session('s2', SessionState.ended)])..remote = true;
      await openBridge(tester, fake: b);
      final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
      expect(input.enabled, isTrue);
      expect(input.decoration!.hintText, contains('retoma'));
      await tester.enterText(find.byKey(const Key('chat-input')), 'sigue donde ibas');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.text, 'sigue donde ibas');
      expect(b.prompts.single.session, 's1');
    });

    testWidgets('con Claude trabajando sí se escribe: lo recibirá al terminar su turno, y va a esa sesión', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s7', SessionState.working)])..remote = true;
      await openBridge(tester, fake: b);
      final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
      expect(input.enabled, isTrue);
      expect(input.decoration!.hintText, contains('al terminar su turno'));
      await tester.enterText(find.byKey(const Key('chat-input')), 'luego sube la versión');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.session, 's7');
    });

    testWidgets('un prompt que no se entregó a tiempo se ve caducado, no «esperando» para siempre; un permiso caducado no tiene botones', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      final past = DateTime.utc(2026, 12, 6, 11, 59);
      b.requestList.addAll([
        pendingPrompt('old', expiresAt: past),
        ClaudeRequest(id: 'perm', kind: RequestKind.permission, status: RequestStatus.pending, summary: 'ls', createdAt: testNow, project: 'kyora', toolName: 'Bash', expiresAt: past),
      ]);
      await openBridge(tester, fake: b);
      expect(find.textContaining('Caducó sin entregarse'), findsOneWidget);
      expect(find.byKey(const Key('chat-allow-perm')), findsNothing);
      expect(text(tester, 'chat-result-perm'), contains('Caducó'));
    });

    testWidgets('un permiso: Aceptar lo contesta y queda anotado', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.requestList.add(permission('r1', summary: 'rm -rf build'));
      await openBridge(tester, fake: b);
      expect(find.text('rm -rf build'), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-allow-r1')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.answers['r1'], {'decision': 'allow'});
      expect(text(tester, 'chat-result-r1'), 'Aceptado desde el móvil');
      expect(find.byKey(const Key('chat-allow-r1')), findsNothing);
    });

    testWidgets('un permiso: Denegar y «En la PC»', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.requestList.addAll([permission('r1'), permission('r2')]);
      await openBridge(tester, fake: b);
      await tester.tap(find.byKey(const Key('chat-deny-r1')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('chat-delegate-r2')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.answers, {
        'r1': {'decision': 'deny'},
        'r2': {'decision': 'delegate'},
      });
      expect(text(tester, 'chat-result-r1'), 'Denegado desde el móvil');
      expect(text(tester, 'chat-result-r2'), 'Dejado en la PC');
    });

    testWidgets('una pregunta se contesta con sus opciones', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.requestList.add(question('q1', ['SQLite', 'Postgres']));
      await openBridge(tester, fake: b);
      await tester.tap(find.byKey(const Key('chat-option-q1-1')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.answers['q1'], {'option': 'Postgres'});
      expect(text(tester, 'chat-result-q1'), 'Elegiste: Postgres');
    });

    testWidgets('dictar: lo que se oye llena el campo y NO se envía solo', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      final speech = FakeSpeechInput(script: const [SpeechPartial('corre'), SpeechFinal(['corre las pruebas', 'corre la prueba'])]);
      await openBridge(tester, fake: b, speech: speech);
      await tester.tap(find.byKey(const Key('chat-mic')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(speech.listens, 1);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).controller!.text, 'corre las pruebas');
      expect(b.prompts, isEmpty); // el usuario revisa y envía
    });

    testWidgets('sin reconocedor de voz lo dice', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      await openBridge(tester, fake: b, speech: FakeSpeechInput(available: false));
      await tester.tap(find.byKey(const Key('chat-mic')));
      await tester.pumpAndSettle();
      expect(find.textContaining('no tiene reconocimiento de voz'), findsOneWidget);
    });

    testWidgets('si no se puede leer la PC (sin red o sin puente.sql) solo dice que no hay conexión, sin la descripción del servidor', (tester) async {
      final b = FakeBridgeBackend()..error = const ChatException('Falta crear el puente con la PC', code: 'no_bridge');
      await openBridge(tester, fake: b);
      expect(text(tester, 'chat-pc-label'), 'SIN CONEXIÓN');
      expect(find.textContaining('puente'), findsNothing);
      expect(find.byKey(const Key('chat-claude-status')), findsNothing);
    });
    testWidgets('un solo chat por proyecto: sin lista de chats; se sigue el último y, sin sesión viva, la PC lo retoma donde se abrió', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.catalogValue = ClaudeCatalog(projects: [
        ClaudeProject(name: 'kyora', path: 'C:\\repos\\kyora', updatedAt: testNow, chats: [
          ClaudeChat(id: 'c2', title: 'el último', cwd: 'C:\\repos\\kyora\\Platform\\Mobile', updatedAt: testNow),
          ClaudeChat(id: 'c1', title: 'el viejo', cwd: 'C:\\repos\\kyora', updatedAt: testNow.subtract(const Duration(hours: 1))),
        ]),
      ]);
      await openBridge(tester, fake: b);
      expect(find.byKey(const Key('claude-chat')), findsNothing);
      expect(text(tester, 'claude-title'), 'KYORA');
      await tester.enterText(find.byKey(const Key('chat-input')), 'retoma esto');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.session, 'c2');
      expect(b.prompts.single.newChat, isTrue);
      expect(b.prompts.single.cwd, 'C:\\repos\\kyora\\Platform\\Mobile');
      expect(find.textContaining('La PC está abriendo el chat'), findsOneWidget);
    });

    testWidgets('un proyecto sin chat: el primer mensaje lo abre en su carpeta', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      await openBridge(tester, fake: b);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).decoration!.hintText, contains('Primer mensaje de kyora'));
      await tester.enterText(find.byKey(const Key('chat-input')), 'empieza');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect((b.prompts.single.session, b.prompts.single.newChat, b.prompts.single.cwd), (null, true, 'C:\\repos\\kyora'));
    });

    testWidgets('«@» deja mencionar una carpeta o un archivo del proyecto, sin salir de él', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      b.replies['browse'] = (id, payload) {
        final path = payload['path'] as String;
        expect(payload['files'], isTrue);
        return ClaudeCommand(id: id, status: 'done', result: path == 'C:\\repos\\kyora'
            ? {'path': path, 'parent': 'C:\\repos', 'dirs': [{'name': 'lib', 'path': 'C:\\repos\\kyora\\lib'}], 'files': [{'name': 'README.md', 'path': 'C:\\repos\\kyora\\README.md'}]}
            : {'path': path, 'parent': 'C:\\repos\\kyora', 'dirs': [], 'files': [{'name': 'main.dart', 'path': '$path\\main.dart'}]});
      };
      await openBridge(tester, fake: b);
      await tester.enterText(find.byKey(const Key('chat-input')), 'revisa');
      await tester.tap(find.byKey(const Key('claude-mention')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pc-browser-up')), findsNothing); // no se sube por encima del proyecto
      expect(tester.widget<HoloTextButton>(find.byKey(const Key('pc-browser-pick'))).onTap, isNull); // el proyecto entero no se menciona
      await tester.tap(find.byKey(const Key('pc-browser-dir-0'))); // lib
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pc-browser-file-0'))); // main.dart
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pc-browser')), findsNothing);
      expect(tester.widget<TextField>(find.byKey(const Key('chat-input'))).controller!.text, 'revisa @lib/main.dart ');
    });

    testWidgets('el modelo elegido va con el prompt y se recuerda', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      b.opened = ['C:\\repos\\kyora'];
      final store = MemoryClaudeModelStore();
      useLandscape(tester);
      reduceMotion(tester);
      backend = FakeBackend();
      controller = ClaudeController(backend, MemoryClaudeStore(), settle: Duration.zero);
      addTearDown(controller.dispose);
      bridge = BridgeController(b, now: () => clock, poll: Duration.zero, tick: Duration.zero, debounce: Duration.zero);
      addTearDown(bridge.dispose);
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: ChatSection(controller: controller, bridge: bridge, now: () => clock, models: store))));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('claude-model')), matching: find.text('POR DEFECTO')), findsOneWidget);
      await tester.tap(find.byKey(const Key('claude-model')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('holo-menu-Opus 5.5')));
      await tester.pumpAndSettle();
      expect(store.model, 'claude-opus-5-5');
      expect(find.descendant(of: find.byKey(const Key('claude-model')), matching: find.text('OPUS 5.5')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('chat-input')), 'hola');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.model, 'claude-opus-5-5');
    });

    testWidgets('abrir un proyecto en el panel del chat: se elige una carpeta de dentro y se abre el proyecto principal; y crear uno', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.replies['browse'] = (id, payload) {
        final path = payload['path'] as String;
        return ClaudeCommand(id: id, status: 'done', result: switch (path) {
          '' => {'path': '', 'parent': null, 'dirs': [{'name': 'C:', 'path': 'C:\\'}]},
          'C:\\' => {'path': path, 'parent': '', 'dirs': [{'name': 'kyora', 'path': 'C:\\kyora'}]},
          _ => {'path': path, 'parent': 'C:\\', 'dirs': [{'name': 'Platform', 'path': '$path\\Platform'}]},
        });
      };
      b.replies['open_project'] = (id, payload) => ClaudeCommand(id: id, status: 'done', result: const {'name': 'kyora', 'path': 'C:\\kyora'});
      b.replies['new_project'] = (id, payload) => ClaudeCommand(id: id, status: 'done', result: {'name': payload['name'], 'path': '${payload['parent']}\\${payload['name']}'});
      await openBridge(tester, fake: b, open: false);
      expect(find.byKey(const Key('pc-browser')), findsOneWidget); // dentro del panel, no en una ventana aparte
      expect(find.byKey(const Key('holo-menu')), findsNothing);
      for (final step in ['pc-browser-dir-0', 'pc-browser-dir-0', 'pc-browser-dir-0']) { // C: → kyora → Platform
        await tester.tap(find.byKey(Key(step)));
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
        await tester.pumpAndSettle();
      }
      expect(text(tester, 'pc-browser-path'), 'C:\\kyora\\Platform');
      await tester.tap(find.byKey(const Key('pc-browser-pick')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.commands.firstWhere((c) => c.kind == 'open_project').payload, {'path': 'C:\\kyora\\Platform'});
      expect(b.opened, ['C:\\kyora']); // el proyecto principal, no la subcarpeta
      expect(find.byKey(const Key('claude-project-kyora')), findsOneWidget);
      expect(text(tester, 'claude-title'), 'KYORA');
      // otro proyecto: «+» y «Nueva carpeta»
      await tester.tap(find.byKey(const Key('claude-open')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('pc-browser-new')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('holo-prompt-field')), 'tienda');
      await tester.tap(find.byKey(const Key('holo-prompt-ok')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.commands.lastWhere((c) => c.kind == 'new_project').payload, {'parent': 'C:\\', 'name': 'tienda'});
      expect(b.opened, ['C:\\\\tienda', 'C:\\kyora']);
      expect(text(tester, 'claude-title'), 'TIENDA');
    });

    testWidgets('mantener un proyecto lo quita de la lista', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      b.opened = ['C:\\repos\\kyora', 'C:\\repos\\web'];
      await openBridge(tester, fake: b);
      await tester.longPress(find.byKey(const Key('claude-project-web')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('holo-menu-Quitar de la lista')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.opened, ['C:\\repos\\kyora']);
      expect(find.byKey(const Key('claude-project-web')), findsNothing);
    });

    testWidgets('si la PC no contesta una orden lo dice', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true;
      final bc = BridgeController(b, now: () => clock, poll: Duration.zero, tick: Duration.zero, debounce: Duration.zero, commandPoll: const Duration(milliseconds: 1), commandTimeout: const Duration(milliseconds: 3));
      addTearDown(bc.dispose);
      await tester.runAsync(bc.refresh);
      final seen = await tester.runAsync(() => bc.browse(''));
      expect(seen!.list, isNull);
      expect(seen.error, contains('no contestó'));
    });
    testWidgets('las sesiones y avisos de subcarpetas (Mobile, Desktop, Platform) van al proyecto, no salen sueltos', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [
        session('m1', SessionState.waiting, project: 'Mobile', cwd: 'C:\\repos\\kyora\\Platform\\Mobile'),
        session('d1', SessionState.idle, project: 'Desktop', cwd: 'c:/repos/kyora/Platform/Desktop'),
        session('p1', SessionState.idle, project: 'Platform', cwd: 'C:\\repos\\kyora\\Platform'),
      ])..remote = true;
      b.catalogValue = ClaudeCatalog(projects: [pcProject('kyora', chats: [('k1', 'raíz')], at: testNow.subtract(const Duration(hours: 1)))]);
      b.opened = ['C:\\repos\\kyora'];
      b.requestList.add(permission('r1', project: 'Mobile'));
      await openBridge(tester, fake: b);
      expect(find.byKey(const Key('claude-project-kyora')), findsOneWidget);
      for (final loose in ['Mobile', 'Desktop', 'Platform']) {
        expect(find.byKey(Key('claude-project-$loose')), findsNothing);
      }
      expect(find.byKey(const Key('claude-asks-kyora')), findsOneWidget); // su permiso se ve en el proyecto
      expect(find.byKey(const Key('chat-request-r1')), findsOneWidget);
      // el último chat es el de Mobile (espera): el prompt va a esa sesión
      await tester.enterText(find.byKey(const Key('chat-input')), 'hola');
      await tester.tap(find.byKey(const Key('chat-send')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pumpAndSettle();
      expect(b.prompts.single.session, 'm1');
    });

    testWidgets('la papelera borra todos los mensajes: avisos, prompts y permisos', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.waiting)])..remote = true;
      b.requestList.addAll([permission('r1'), pendingPrompt('p0')]);
      await openBridge(tester, fake: b);
      backend.add('n1', body: 'kyora · terminó\n\nListo.', device: 'claude', attachments: const []);
      await tester.runAsync(controller.catchUp);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('chat-note-n1')), findsOneWidget);
      await tester.tap(find.byKey(const Key('chat-clear')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('holo-menu-Borrar todo')));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
      await tester.pumpAndSettle();
      expect(b.requestList, isEmpty);
      expect(controller.notes, isEmpty);
      expect(find.byKey(const Key('chat-request-r1')), findsNothing);
      expect(find.byKey(const Key('chat-prompt-p0')), findsNothing);
      expect(find.byKey(const Key('chat-note-n1')), findsNothing);
    });
  });
}
