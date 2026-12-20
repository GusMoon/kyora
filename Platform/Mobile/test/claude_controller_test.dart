import 'package:flutter_local_notifications/flutter_local_notifications.dart' show BigTextStyleInformation;
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/data/local_notifier.dart';
import 'package:kyora_mobile/KYORA/models/message.dart';
import 'package:kyora_mobile/KYORA/state/claude_controller.dart';

import 'fake_backend.dart';
import 'fake_notifier.dart';

class _Listen implements ListenService {
  final List<String> calls = [];

  @override
  Future<void> start() async => calls.add('start');

  @override
  Future<void> stop() async => calls.add('stop');
}

Message _note(FakeBackend backend, String id, String body, {String device = 'claude'}) =>
    backend.add(id, body: body, device: device, attachments: const []);

Future<void> _settle() => Future<void>.delayed(const Duration(milliseconds: 5));

void main() {
  test('la notificación desplegada lleva el texto del aviso', () {
    final style = AndroidLocalNotifier.claudeDetails('Listo: todo en verde.').styleInformation;
    expect((style! as BigTextStyleInformation).bigText, 'Listo: todo en verde.');
  });

  test('lee el proyecto, qué pasó y el texto de cada aviso', () {
    final at = DateTime.utc(2026, 11, 30);
    Message message(String body) =>
        Message(id: 'm', conversationId: 'c', device: 'claude', kind: 'text', body: body, state: SendState.sent, sentAt: at, attachments: const []);
    final done = ClaudeNote.fromMessage(message('kyora · terminó\n\nListo: pruebas en verde.'));
    expect((done.project, done.kind, done.text, done.title), ('kyora', 'done', 'Listo: pruebas en verde.', 'kyora · terminó'));
    final ask = ClaudeNote.fromMessage(message('web · pide permiso\n\nClaude needs your permission'));
    expect((ask.kind, ask.title), ('permission', 'web · pide permiso'));
    expect(ClaudeNote.fromMessage(message('Kyora · prueba')).kind, 'other');
  });

  test('la primera vez no notifica lo que ya había; después, cada aviso nuevo una sola vez', () async {
    final backend = FakeBackend();
    final notifier = FakeNotifier();
    final store = MemoryClaudeStore();
    _note(backend, 'a1', 'kyora · terminó\n\nViejo');
    backend.add('f1'); // un archivo del Server: no es un aviso
    _note(backend, 'p1', 'algo', device: 'pc');
    final controller = ClaudeController(backend, store, notifier: notifier, settle: Duration.zero);
    await controller.start();
    expect(backend.calls, contains('ensure:Claude'));
    expect(controller.notes.map((n) => n.id), ['a1']);
    expect(notifier.shown, isEmpty);
    expect(store.seen, isNotNull);

    _note(backend, 'a2', 'kyora · terminó\n\nNuevo');
    backend.emit(const BackendSignal(SignalKind.changed));
    await _settle();
    await _settle();
    expect(controller.notes.map((n) => n.id), ['a2', 'a1']);
    expect(notifier.shown.values.single, ('kyora · terminó', 'Nuevo'));
    expect(notifier.details.values.single, (NotifyChannel.claude, ClaudeController.tapPayload));

    backend.emit(const BackendSignal(SignalKind.changed)); // otra señal sin nada nuevo: no repite
    await _settle();
    await _settle();
    expect(notifier.shown, hasLength(1));
    controller.dispose();
  });

  test('al volver a abrir avisa de lo que llegó con la app cerrada, como mucho unos pocos', () async {
    final backend = FakeBackend();
    final store = MemoryClaudeStore();
    _note(backend, 'a1', 'kyora · terminó\n\nVisto');
    final first = ClaudeController(backend, store, settle: Duration.zero);
    await first.start();
    first.dispose();
    for (var i = 0; i < 5; i++) {
      _note(backend, 'n$i', 'p$i · terminó\n\nTexto $i');
    }
    final notifier = FakeNotifier();
    final second = ClaudeController(backend, store, notifier: notifier, settle: Duration.zero);
    await second.start();
    expect(notifier.shown, hasLength(ClaudeController.maxBurst));
    expect(notifier.permissionAsks, 1);
    second.dispose();
  });

  test('borrar quita el aviso de la nube y escuchar en segundo plano se recuerda', () async {
    final backend = FakeBackend();
    final keep = _Listen();
    final store = MemoryClaudeStore();
    _note(backend, 'a1', 'kyora · terminó\n\nUno');
    _note(backend, 'a2', 'kyora · terminó\n\nDos');
    final controller = ClaudeController(backend, store, keepAlive: keep, settle: Duration.zero);
    await controller.start();
    expect(keep.calls, ['start']);
    await controller.delete('a1');
    expect(controller.notes.map((n) => n.id), ['a2']);
    await controller.deleteAll();
    expect(controller.notes, isEmpty);
    await controller.setListening(false);
    expect((store.listen, keep.calls.last), (false, 'stop'));
    controller.dispose();
  });

  test('sin claude.sql en Supabase lo dice y deja reintentar', () async {
    final backend = _Missing();
    final controller = ClaudeController(backend, MemoryClaudeStore());
    await controller.start();
    expect(controller.error, contains('claude.sql'));
    controller.dispose();
  });

}

class _Missing extends FakeBackend {
  @override
  Future<String> ensureConversation({String name = 'General'}) async =>
      throw const ChatException('Falta crear la base de datos: ejecuta Server/supabase/schema.sql en Supabase.', code: 'PGRST202');
}
