import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/chat_backend.dart';
import 'package:kyora_mobile/data/speech_input.dart';
import 'package:kyora_mobile/models/bridge.dart';
import 'package:kyora_mobile/state/bridge_controller.dart';
import 'package:kyora_mobile/state/claude_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/chat/chat_section.dart';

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

  testWidgets('los proyectos a la izquierda (y «Todos») con cuántos avisos tienen; las burbujas a la derecha', (tester) async {
    await open(tester);
    expect(find.byKey(const Key('chat-thread-all')), findsOneWidget);
    expect(find.byKey(const Key('chat-thread-kyora')), findsOneWidget);
    expect(find.byKey(const Key('chat-thread-web')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('chat-thread-kyora')), matching: find.text('2')), findsOneWidget);
    expect(find.text('Listo: pruebas en verde.'), findsOneWidget);
    expect(find.text('Claude needs your permission to use Bash'), findsOneWidget);
    final thread = tester.getRect(find.byKey(const Key('chat-thread-all')));
    final bubble = tester.getRect(find.byKey(const Key('chat-note-a1')));
    expect(thread.right, lessThan(bubble.left));
  });

  testWidgets('elegir un proyecto deja solo sus avisos', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('chat-thread-web')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('chat-note-a2')), findsOneWidget);
    expect(find.byKey(const Key('chat-note-a1')), findsNothing);
    expect(find.text('Pide permiso'), findsOneWidget);
  });

  testWidgets('mantener una burbuja deja borrarla', (tester) async {
    await open(tester);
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

    Future<void> openBridge(WidgetTester tester, {FakeBridgeBackend? fake, SpeechInput? speech}) async {
      useLandscape(tester);
      reduceMotion(tester);
      clock = DateTime.utc(2026, 12, 6, 12);
      backend = FakeBackend();
      controller = ClaudeController(backend, MemoryClaudeStore(), settle: Duration.zero);
      addTearDown(controller.dispose);
      await tester.runAsync(controller.start);
      bridgeBackend = fake ?? (FakeBridgeBackend(devices: [pcDevice(age: 5)])..remote = true);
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

    testWidgets('sin ninguna sesión de Claude a la vista (solo terminadas) no se escribe: el prompt no iría a ninguna parte', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s2', SessionState.ended)])..remote = true;
      await openBridge(tester, fake: b);
      final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
      expect(input.enabled, isFalse);
      expect(input.decoration!.hintText, contains('Ninguna sesión'));
    });

    testWidgets('al volver a encender «Control móvil», una sesión inactiva deja escribir: la PC la reanuda y va a esa sesión', (tester) async {
      final b = FakeBridgeBackend(devices: [pcDevice(age: 5)], sessionList: [session('s1', SessionState.idle), session('s2', SessionState.ended)])..remote = true;
      await openBridge(tester, fake: b);
      final input = tester.widget<TextField>(find.byKey(const Key('chat-input')));
      expect(input.enabled, isTrue);
      expect(input.decoration!.hintText, contains('reanuda'));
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
  });
}
