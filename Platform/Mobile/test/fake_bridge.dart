import 'dart:async';

import 'package:kyora_mobile/KYORA/data/bridge_backend.dart';
import 'package:kyora_mobile/KYORA/data/chat_backend.dart';
import 'package:kyora_mobile/KYORA/models/bridge.dart';

/// El puente de mentira: la PC, las sesiones y las peticiones que el test quiera, y lo que el móvil mande queda anotado.
class FakeBridgeBackend implements BridgeBackend {
  FakeBridgeBackend({this.devices = const [], this.sessionList = const []});

  List<DeviceStatus> devices;
  List<ClaudeSession> sessionList;
  final List<ClaudeRequest> requestList = [];
  bool remote = false;
  ChatException? error;

  final List<({String text, String? session, String project, String cwd, String model, bool newChat})> prompts = [];

  /// Lo que contó la PC de sus proyectos, la carpeta elegida y las órdenes que se le mandan.
  ClaudeCatalog? catalogValue;
  List<String> opened = [];
  final List<({String kind, Map<String, Object?> payload})> commands = [];

  /// Cómo contesta la PC a cada orden (por su tipo); sin respuesta, la orden se queda pendiente.
  final Map<String, ClaudeCommand Function(String id, Map<String, Object?> payload)> replies = {};
  final Map<String, ClaudeCommand> _commandStates = {};
  final Map<String, Map<String, Object?>> answers = {};
  int reads = 0;
  final _changes = StreamController<void>.broadcast();

  /// Simula que Supabase avisó de un cambio (Realtime).
  void announce() => _changes.add(null);

  @override
  Future<List<DeviceStatus>> deviceStatus() async {
    reads++;
    if (error != null) throw error!;
    return devices;
  }

  @override
  Future<List<ClaudeSession>> sessions() async {
    if (error != null) throw error!;
    return sessionList;
  }

  @override
  Future<List<ClaudeRequest>> requests({int limit = 60}) async {
    if (error != null) throw error!;
    return [...requestList]..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  }

  @override
  Future<bool> remoteControl() async {
    if (error != null) throw error!;
    return remote;
  }

  @override
  Future<void> setRemoteControl(bool on) async {
    if (error != null) throw error!;
    remote = on;
  }

  @override
  Future<String> sendPrompt({required String text, String? sessionId, String project = '', String cwd = '', String model = '', bool newChat = false}) async {
    if (error != null) throw error!;
    prompts.add((text: text, session: sessionId, project: project, cwd: cwd, model: model, newChat: newChat));
    final id = 'p${prompts.length}';
    requestList.add(ClaudeRequest(id: id, kind: RequestKind.prompt, status: RequestStatus.pending, summary: text, createdAt: DateTime.now().toUtc(), sessionId: sessionId, project: project, newChat: newChat));
    return id;
  }

  @override
  Future<void> clearRequests() async {
    if (error != null) throw error!;
    requestList.clear();
    sessionList = [for (final s in sessionList) if (s.state != SessionState.idle && s.state != SessionState.ended) s];
  }

  @override
  Future<ClaudeCatalog?> catalog() async {
    if (error != null) throw error!;
    return catalogValue;
  }

  @override
  Future<List<String>> openProjects() async {
    if (error != null) throw error!;
    return [...opened];
  }

  @override
  Future<void> setOpenProjects(List<String> paths) async {
    if (error != null) throw error!;
    opened = [...paths];
  }

  @override
  Future<String> command(String kind, [Map<String, Object?> payload = const {}]) async {
    if (error != null) throw error!;
    commands.add((kind: kind, payload: payload));
    final id = 'c${commands.length}';
    final reply = replies[kind];
    _commandStates[id] = reply == null ? ClaudeCommand(id: id, status: 'pending') : reply(id, payload);
    return id;
  }

  @override
  Future<ClaudeCommand?> commandState(String id) async {
    if (error != null) throw error!;
    return _commandStates[id];
  }

  @override
  Future<bool> answer(String requestId, Map<String, Object?> answer) async {
    if (error != null) throw error!;
    final i = requestList.indexWhere((r) => r.id == requestId);
    if (i < 0 || !requestList[i].pending) return false;
    answers[requestId] = answer;
    final r = requestList[i];
    requestList[i] = ClaudeRequest(
      id: r.id,
      kind: r.kind,
      status: RequestStatus.answered,
      summary: r.summary,
      createdAt: r.createdAt,
      sessionId: r.sessionId,
      project: r.project,
      toolName: r.toolName,
      options: r.options,
      answer: answer,
    );
    return true;
  }

  @override
  Stream<void> changes() => _changes.stream;
}

ClaudeRequest permission(String id, {String tool = 'Bash', String summary = 'npm test', String project = 'kyora', DateTime? at, RequestStatus status = RequestStatus.pending}) => ClaudeRequest(
  id: id,
  kind: RequestKind.permission,
  status: status,
  summary: summary,
  createdAt: at ?? DateTime.now().toUtc(),
  sessionId: 's1',
  project: project,
  toolName: tool,
);

ClaudeRequest question(String id, List<String> options, {String summary = '¿Qué base de datos uso?', String project = 'kyora'}) => ClaudeRequest(
  id: id,
  kind: RequestKind.question,
  status: RequestStatus.pending,
  summary: summary,
  createdAt: DateTime.now().toUtc(),
  sessionId: 's1',
  project: project,
  options: options,
);

/// La hora «de hoy» de las pruebas de reloj fijo (las sesiones se crean en este instante salvo que se diga otro).
final testNow = DateTime.utc(2026, 12, 6, 12);

ClaudeSession session(String id, SessionState state, {String project = 'kyora', DateTime? at, String? cwd, String model = ''}) =>
    ClaudeSession(id: id, project: project, state: state, updatedAt: at ?? testNow, cwd: cwd ?? 'C:\\repos\\$project', model: model);

/// Un proyecto de la PC con sus chats (ids y títulos), el más reciente primero.
ClaudeProject pcProject(String name, {List<(String, String)> chats = const [], DateTime? at}) => ClaudeProject(
  name: name,
  path: 'C:\\repos\\$name',
  updatedAt: at ?? testNow,
  chats: [for (var i = 0; i < chats.length; i++) ClaudeChat(id: chats[i].$1, title: chats[i].$2, cwd: 'C:\\repos\\$name', updatedAt: (at ?? testNow).subtract(Duration(minutes: i)))],
);

/// Un prompt tuyo que sigue pendiente, con la hora a la que caduca.
ClaudeRequest pendingPrompt(String id, {String summary = 'corre las pruebas', DateTime? expiresAt}) => ClaudeRequest(
  id: id,
  kind: RequestKind.prompt,
  status: RequestStatus.pending,
  summary: summary,
  createdAt: testNow,
  sessionId: 's1',
  project: 'kyora',
  expiresAt: expiresAt,
);

DeviceStatus pcDevice({int age = 5, bool online = true, String state = 'on', String device = 'pc'}) => DeviceStatus(device: device, ageSeconds: age, online: online, state: state);
