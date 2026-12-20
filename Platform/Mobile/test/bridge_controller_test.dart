import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/models/bridge.dart';
import 'package:kyora_mobile/KYORA/state/bridge_controller.dart';

import 'fake_bridge.dart';

void main() {
  var clock = DateTime.utc(2026, 12, 6, 12);
  late FakeBridgeBackend backend;
  late BridgeController bridge;

  BridgeController make() {
    final c = BridgeController(backend, now: () => clock, poll: const Duration(hours: 1), tick: const Duration(hours: 1), debounce: Duration.zero);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    clock = DateTime.utc(2026, 12, 6, 12);
    backend = FakeBridgeBackend(devices: [pcDevice(age: 10)]);
    bridge = make();
  });

  group('la PC', () {
    test('antes de leer no se sabe; con un latido reciente está en línea', () async {
      expect(bridge.presence, PcPresence.unknown);
      await bridge.start();
      expect(bridge.presence, PcPresence.online);
      expect(bridge.pcOnline, isTrue);
    });

    test('sin latidos nuevos pasa a apagada a los 90 s, aunque no llegue nada del servidor', () async {
      await bridge.start();
      clock = clock.add(const Duration(seconds: 70)); // 10 + 70 = 80 s
      expect(bridge.presence, PcPresence.online);
      clock = clock.add(const Duration(seconds: 15)); // 95 s
      expect(bridge.presence, PcPresence.offline);
      expect(bridge.pcAgeSeconds, 95);
    });

    test('si el servidor la ve apagada, o se despidió al cerrar, está apagada', () async {
      backend.devices = [pcDevice(age: 5, online: false)];
      await bridge.start();
      expect(bridge.presence, PcPresence.offline);
      backend.devices = [pcDevice(age: 5, state: 'bye')];
      await bridge.refresh();
      expect(bridge.presence, PcPresence.offline);
    });

    test('el propio móvil no cuenta como la PC; sin ningún otro dispositivo, nunca avisó', () async {
      backend.devices = [pcDevice(device: 'movil', age: 1)];
      await bridge.start();
      expect(bridge.presence, PcPresence.never);
      backend.devices = [pcDevice(device: 'movil', age: 1), pcDevice(age: 20)];
      await bridge.refresh();
      expect(bridge.pc!.device, 'pc');
      expect(bridge.presence, PcPresence.online);
    });

    test('si falta puente.sql lo dice y no sabe nada', () async {
      backend.error = const ChatException('Falta crear el puente con la PC', code: 'no_bridge');
      await bridge.start();
      expect(bridge.missing, isTrue);
      expect(bridge.presence, PcPresence.unknown);
      expect(bridge.error, contains('puente'));
      backend.error = null;
      await bridge.refresh();
      expect(bridge.missing, isFalse);
      expect(bridge.presence, PcPresence.online);
    });

    test('un aviso de Realtime vuelve a leer', () async {
      await bridge.start();
      final before = backend.reads;
      backend.devices = [pcDevice(age: 1, online: false)];
      backend.announce();
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(backend.reads, greaterThan(before));
      expect(bridge.presence, PcPresence.offline);
    });
  });

  group('Claude Code', () {
    test('las sesiones vivas, las que esperan y el resumen (lo más urgente primero)', () async {
      backend.sessionList = [
        session('a', SessionState.waiting),
        session('b', SessionState.working, project: 'web'),
        session('c', SessionState.ended),
        session('d', SessionState.working, at: clock.subtract(const Duration(days: 2))), // abandonada
      ];
      await bridge.start();
      expect(bridge.liveSessions.map((s) => s.id), ['a', 'b']);
      expect(bridge.waiting.map((s) => s.id), ['a']);
      expect(bridge.headline, SessionState.working);
      backend.sessionList = [session('a', SessionState.waiting), session('b', SessionState.asking)];
      await bridge.refresh();
      expect(bridge.headline, SessionState.asking);
    });

    test('un estado que ya debió cambiar no se cree: la sesión pasa a inactiva', () async {
      backend.sessionList = [
        session('w', SessionState.waiting, at: clock.subtract(const Duration(minutes: 11))),
        session('w2', SessionState.waiting, at: clock.subtract(const Duration(minutes: 13))), // el hook espera 10 min: ya no espera
        session('k', SessionState.asking, at: clock.subtract(const Duration(minutes: 6))),
        session('t', SessionState.working, at: clock.subtract(const Duration(minutes: 90))),  // un Esc nunca avisa de que terminó
        session('t2', SessionState.working, at: clock.subtract(const Duration(minutes: 30))),
      ];
      await bridge.start();
      expect(bridge.waiting.map((s) => s.id), ['w']);
      expect(bridge.reachable.map((s) => s.id), ['w', 't2']);   // las que esperan primero; las inactivas no reciben prompts por el camino de siempre
      expect(bridge.resumable.map((s) => s.id), unorderedEquals(['w2', 'k', 't']));   // …pero se pueden reanudar desde la PC
      expect(bridge.stateOf(bridge.liveSessions.firstWhere((s) => s.id == 'k')), SessionState.idle);
    });

    test('un permiso que ya pasó de su hora no se ofrece aunque el servidor aún no lo marque', () async {
      backend.requestList.addAll([
        ClaudeRequest(id: 'viejo', kind: RequestKind.permission, status: RequestStatus.pending, summary: 'ls', createdAt: clock, expiresAt: clock.subtract(const Duration(seconds: 1))),
        ClaudeRequest(id: 'vivo', kind: RequestKind.permission, status: RequestStatus.pending, summary: 'ls', createdAt: clock, expiresAt: clock.add(const Duration(minutes: 1))),
      ]);
      await bridge.start();
      expect(bridge.asks.map((r) => r.id), ['vivo']);
    });

    test('con la PC apagada no se afirma nada de Claude', () async {
      backend.devices = [pcDevice(age: 500, online: false)];
      backend.sessionList = [session('a', SessionState.working)];
      await bridge.start();
      expect(bridge.headline, isNull);
    });

    test('los permisos que esperan, los más viejos primero; los prompts y los contestados no', () async {
      backend.requestList.addAll([
        permission('p2', at: clock.add(const Duration(minutes: 2))),
        permission('p1', at: clock.add(const Duration(minutes: 1))),
        permission('done', status: RequestStatus.answered),
        question('q', ['SQLite', 'Postgres']),
      ]);
      await bridge.start();
      expect(bridge.asks.map((r) => r.id).take(2), ['p1', 'p2']);
      expect(bridge.asks.map((r) => r.id), isNot(contains('done')));
      expect(bridge.asks.map((r) => r.id), contains('q'));
    });
  });

  group('acciones', () {
    test('el interruptor se refleja al momento y vuelve atrás si falla', () async {
      await bridge.start();
      expect(await bridge.setRemote(true), isNull);
      expect(bridge.remote, isTrue);
      expect(backend.remote, isTrue);
      backend.error = const ChatException('Sin conexión', retryable: true);
      expect(await bridge.setRemote(false), 'Sin conexión');
      expect(bridge.remote, isTrue);
    });

    test('un prompt vacío no sale; uno con texto va a la sesión elegida', () async {
      backend.sessionList = [session('s1', SessionState.waiting)];
      await bridge.start();
      expect(await bridge.sendPrompt('   ', session: bridge.waiting.first), isNotNull);
      expect(backend.prompts, isEmpty);
      expect(await bridge.sendPrompt('hola', session: null), contains('Ninguna sesión'));   // sin sesión no sale a ciegas
      expect(backend.prompts, isEmpty);
      expect(await bridge.sendPrompt('  corre las pruebas  ', session: bridge.waiting.first), isNull);
      expect(backend.prompts.single.text, 'corre las pruebas');
      expect(backend.prompts.single.session, 's1');
    });

    test('contestar un permiso: aceptar, denegar y dejarlo en la PC; contestarlo dos veces avisa', () async {
      backend.requestList.addAll([permission('a'), permission('b'), permission('c')]);
      await bridge.start();
      expect(await bridge.decide(bridge.requests.firstWhere((r) => r.id == 'a'), Decision.allow), isNull);
      expect(await bridge.decide(bridge.requests.firstWhere((r) => r.id == 'b'), Decision.deny), isNull);
      expect(await bridge.decide(bridge.requests.firstWhere((r) => r.id == 'c'), Decision.delegate), isNull);
      expect(backend.answers, {
        'a': {'decision': 'allow'},
        'b': {'decision': 'deny'},
        'c': {'decision': 'delegate'},
      });
      expect(await bridge.decide(permission('a'), Decision.allow), contains('Ya no se puede'));
    });

    test('una pregunta se contesta con su opción', () async {
      backend.requestList.add(question('q', ['SQLite', 'Postgres']));
      await bridge.start();
      expect(await bridge.choose(bridge.requests.single, 'Postgres'), isNull);
      expect(backend.answers['q'], {'option': 'Postgres'});
      await Future<void>.delayed(const Duration(milliseconds: 10)); // la lectura que sigue a contestar
      expect(bridge.requests.single.answer?['option'], 'Postgres');
    });
  });

  group('CLAUDE: proyectos', () {
    test('solo los proyectos abiertos, uno por carpeta principal: lo de sus subcarpetas es suyo y las sesiones sueltas no salen', () async {
      backend.opened = ['C:\\repos\\kyora', 'c:/repos/kyora/', 'C:\\repos\\web'];
      backend.sessionList = [
        session('m1', SessionState.working, project: 'Mobile', cwd: 'C:\\repos\\kyora\\Platform\\Mobile', at: clock),
        session('x1', SessionState.working, project: 'otro', cwd: 'D:\\otro', at: clock),
      ];
      backend.catalogValue = ClaudeCatalog(projects: [
        pcProject('kyora', chats: [('k1', 'raíz')], at: clock.subtract(const Duration(hours: 1))),
        pcProject('web', at: clock.subtract(const Duration(hours: 2))),
      ]);
      await bridge.start();
      final projects = bridge.projects;
      expect(projects.map((p) => p.name), ['kyora', 'web']);
      expect(projects.first.chats.map((c) => c.id), ['m1', 'k1']); // el de Mobile es el último del proyecto
      expect(bridge.projectFor('Mobile'), 'kyora');
      expect(bridge.projectFor('otro'), isNull);
    });

    test('sin «Control móvil» no se envía; se sigue el último chat y, sin sesión viva, la PC lo retoma donde se abrió', () async {
      backend.opened = ['C:\\repos\\web'];
      backend.catalogValue = ClaudeCatalog(projects: [pcProject('web', chats: [('c1', 'algo'), ('c0', 'viejo')])]);
      await bridge.start();
      final web = bridge.projects.single;
      expect(await bridge.sendToProject('hola', project: web), contains('Control móvil'));
      backend.remote = true;
      await bridge.refresh();
      expect(await bridge.sendToProject('hola', project: web, model: 'claude-haiku-5-5'), isNull);
      final sent = backend.prompts.single;
      expect((sent.session, sent.newChat, sent.cwd, sent.model), ('c1', true, 'C:\\repos\\web', 'claude-haiku-5-5'));
    });

    test('abrir un proyecto guarda su carpeta principal (sin repetir); crear uno y quitarlo', () async {
      backend.replies['open_project'] = (id, payload) => ClaudeCommand(id: id, status: 'done', result: const {'name': 'kyora', 'path': 'C:\\repos\\kyora'});
      backend.replies['new_project'] = (id, payload) => ClaudeCommand(id: id, status: 'failed', result: const {'error': 'Ya hay una carpeta con ese nombre'});
      await bridge.start();
      expect((await bridge.openProject('C:\\repos\\kyora\\Platform')).name, 'kyora');
      expect((await bridge.openProject('C:\\repos\\kyora\\Docs')).name, 'kyora');
      expect(backend.opened, ['C:\\repos\\kyora']);
      expect((await bridge.newProject('C:\\repos', 'x')).error, 'Ya hay una carpeta con ese nombre');
      expect((await bridge.newProject('', 'x')).error, contains('carpeta'));
      expect(await bridge.closeProject(bridge.projects.single), isNull);
      expect(backend.opened, isEmpty);
    });

    test('borrar los mensajes los quita todos', () async {
      backend.requestList.addAll([permission('r1'), pendingPrompt('p1')]);
      await bridge.start();
      expect(bridge.requests, hasLength(2));
      expect(await bridge.clearMessages(), isNull);
      expect(bridge.requests, isEmpty);
      expect(backend.requestList, isEmpty);
    });

    test('pathInside: rutas de Windows sin importar mayúsculas ni barras, y sin confundir carpetas hermanas', () {
      expect(pathInside('c:/Repos/Kyora/Platform', 'C:\\repos\\kyora\\'), isTrue);
      expect(pathInside('C:\\repos\\kyora', 'C:\\repos\\kyora'), isTrue);
      expect(pathInside('C:\\repos\\kyora-web', 'C:\\repos\\kyora'), isFalse);
    });
  });
}
