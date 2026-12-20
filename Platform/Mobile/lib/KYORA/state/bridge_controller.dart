import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/bridge_backend.dart';
import '../data/chat_backend.dart';
import '../data/data_usage.dart';
import '../models/bridge.dart';

/// Lo que se sabe de la PC.
enum PcPresence {
  /// Aún no se leyó (o no se pudo leer): no se sabe.
  unknown,

  /// Kyora de escritorio está funcionando: la PC está encendida y con sesión.
  online,

  /// Hace más de 90 s que no dice «sigo aquí» (o se despidió al cerrar).
  offline,

  /// Nunca dijo nada: Kyora de escritorio no se ha abierto con `puente.sql` puesto.
  never,
}

/// El puente con la PC en el móvil: si la PC está encendida, qué hace cada sesión de Claude Code y lo que va y viene (prompts, permisos,
/// preguntas), más el interruptor «Control desde el móvil». Se mantiene al día con Realtime, con una lectura cada [poll] y con un reloj que
/// recalcula cuánto hace del último latido cada [tick] (así la PC pasa a «apagada» aunque no llegue nada nuevo).
class BridgeController extends ChangeNotifier {
  BridgeController(
    this._backend, {
    DateTime Function()? now,
    this.poll = const Duration(seconds: 30),
    this.tick = const Duration(seconds: 10),
    this.debounce = const Duration(milliseconds: 300),
    this.commandPoll = const Duration(milliseconds: 600),
    this.commandTimeout = const Duration(seconds: 20),
    DataGate gate = DataGate.open,
  }) : _gate = gate, // ignore: prefer_initializing_formals
       _now = now ?? DateTime.now;

  final DataGate _gate;
  final BridgeBackend _backend;
  final DateTime Function() _now;
  final Duration poll;
  final Duration tick;
  final Duration debounce;

  /// Cada cuánto se mira si la PC hizo una orden (ver la carpeta, crear un proyecto) y cuánto se le espera.
  final Duration commandPoll;
  final Duration commandTimeout;

  /// Pasados tantos segundos sin latido, la PC se da por apagada (la misma proporción que la presencia del servidor: tres latidos).
  static const offlineAfter = 90;

  /// Una sesión que no se mueve en tanto tiempo ya no se enseña.
  static const staleAfter = Duration(hours: 12);

  /// Un estado que ya debió cambiar no se cree: el hook de la PC espera un prompt como mucho 10 min, un permiso 2 y, si Claude Code se cierra o
  /// se interrumpe con Esc, nadie apunta que terminó. Pasado este tiempo la sesión cuenta como inactiva.
  static const waitingFresh = Duration(minutes: 12);
  static const askingFresh = Duration(minutes: 5);
  static const workingFresh = Duration(hours: 1);

  List<DeviceStatus> devices = const [];
  List<ClaudeSession> sessions = const [];
  List<ClaudeRequest> requests = const [];
  bool remote = false;

  /// Lo que contó la PC de los proyectos abiertos, y las carpetas de los proyectos abiertos desde el móvil (un chat por proyecto).
  ClaudeCatalog? catalog;
  List<String> opened = const [];

  /// `true` si el servidor aún no sabe de proyectos (falta volver a ejecutar `puente.sql`).
  bool projectsMissing = false;
  bool loaded = false;
  bool loading = false;

  /// El último error al leer (`null` si salió bien) y si es porque falta ejecutar `puente.sql`.
  String? error;
  bool missing = false;

  DateTime? _fetchedAt;
  StreamSubscription<void>? _changes;
  Timer? _pollTimer;
  Timer? _tickTimer;
  Timer? _debounceTimer;
  bool _started = false;
  bool _again = false;
  bool _disposed = false;

  /// Empieza a mirar (una vez por sesión). Lee ya y se queda escuchando.
  Future<void> start() async {
    if (_started || _disposed) return;
    _started = true;
    _changes = _backend.changes().listen((_) => _later(), onError: (_) {});
    // con `Duration.zero` no hay reloj (las pruebas de pantalla no admiten relojes vivos)
    if (poll > Duration.zero) _pollTimer = Timer.periodic(poll, (_) => unawaited(refresh()));
    if (tick > Duration.zero) _tickTimer = Timer.periodic(tick, (_) => _tell());
    await refresh();
  }

  void _later() {
    _debounceTimer?.cancel();
    _debounceTimer = Timer(debounce, () => unawaited(refresh()));
  }

  /// Lee todo otra vez. Si ya hay una lectura en curso, encadena otra al terminar.
  Future<void> refresh() async {
    if (_disposed) return;
    // con datos móviles y Claude en pausa se queda con lo último que se supo
    if (!_gate.allows(DataUse.claude)) {
      if (!loaded) {
        loaded = true;
        error = DataGate.pausedText;
        _tell();
      }
      return;
    }
    if (loading) {
      _again = true;
      return;
    }
    loading = true;
    do {
      _again = false;
      try {
        final results = await Future.wait<Object?>([
          _backend.deviceStatus(),
          _backend.sessions(),
          _backend.requests(),
          _backend.remoteControl(),
        ]);
        if (_disposed) return;
        devices = results[0]! as List<DeviceStatus>;
        sessions = results[1]! as List<ClaudeSession>;
        requests = results[2]! as List<ClaudeRequest>;
        remote = results[3]! as bool;
        _fetchedAt = _now();
        error = null;
        missing = false;
        // los proyectos van aparte: con un `puente.sql` viejo, lo de siempre sigue funcionando
        try {
          final more = await Future.wait<Object?>([_backend.catalog(), _backend.openProjects()]);
          if (_disposed) return;
          catalog = more[0] as ClaudeCatalog?;
          opened = more[1]! as List<String>;
          projectsMissing = false;
        } on ChatException catch (e) {
          projectsMissing = e.code == 'no_bridge';
        }
      } on ChatException catch (e) {
        error = e.message;
        missing = e.code == 'no_bridge';
      }
      loaded = true;
    } while (_again && !_disposed);
    loading = false;
    _tell();
  }

  // ---------- la PC ----------

  /// La PC: el dispositivo más reciente que no sea este móvil.
  DeviceStatus? get pc {
    final others = [for (final d in devices) if (d.device != 'movil') d]..sort((a, b) => a.ageSeconds.compareTo(b.ageSeconds));
    return others.firstOrNull;
  }

  /// Cuántos segundos hace del último «sigo aquí» de la PC, contando lo que pasó desde que se leyó.
  int? get pcAgeSeconds {
    final p = pc;
    final at = _fetchedAt;
    if (p == null || at == null) return null;
    return p.ageSeconds + _now().difference(at).inSeconds.clamp(0, 1 << 30);
  }

  PcPresence get presence {
    if (!loaded || (error != null && devices.isEmpty)) return PcPresence.unknown;
    final p = pc;
    if (p == null) return PcPresence.never;
    final age = pcAgeSeconds ?? p.ageSeconds;
    return p.online && p.state != 'bye' && age <= offlineAfter ? PcPresence.online : PcPresence.offline;
  }

  bool get pcOnline => presence == PcPresence.online;

  // ---------- Claude Code ----------

  /// Las sesiones que siguen vivas (sin las terminadas ni las abandonadas).
  List<ClaudeSession> get liveSessions {
    final limit = _now().toUtc().subtract(staleAfter);
    return [for (final s in sessions) if (s.state != SessionState.ended && s.updatedAt.isAfter(limit)) s];
  }

  /// Lo que hace una sesión de verdad: su estado, salvo que lleve tanto sin cambiar que ya no pueda ser cierto.
  SessionState stateOf(ClaudeSession s) {
    final age = _now().toUtc().difference(s.updatedAt);
    return switch (s.state) {
      SessionState.waiting when age > waitingFresh => SessionState.idle,
      SessionState.asking when age > askingFresh => SessionState.idle,
      SessionState.working when age > workingFresh => SessionState.idle,
      _ => s.state,
    };
  }

  /// Las que están esperando tu prompt.
  List<ClaudeSession> get waiting => [for (final s in liveSessions) if (stateOf(s) == SessionState.waiting) s];

  /// A las que se les puede mandar un prompt: las que esperan ya y las que están trabajando (lo recibirán al terminar su turno). Una sesión
  /// inactiva no lo recibiría nunca, así que no se ofrece.
  List<ClaudeSession> get reachable => [
    ...waiting,
    for (final s in liveSessions) if (stateOf(s) == SessionState.working || stateOf(s) == SessionState.asking) s,
  ];

  /// Las sesiones inactivas (nadie espera su prompt: el «Control móvil» estaba apagado cuando terminó su turno, o se agotó la espera). Con el
  /// control encendido, un prompt para una de ellas **la reanuda**: Kyora de escritorio la vuelve a abrir con `claude --resume` sin que escribas
  /// nada en la PC. Las más recientes primero.
  List<ClaudeSession> get resumable => [for (final s in liveSessions) if (stateOf(s) == SessionState.idle) s];

  /// A quien puede ir un prompt ahora: las que esperan o trabajan y, si no hay ninguna, las inactivas (que se reanudan).
  bool get canPrompt => pcOnline && remote && (reachable.isNotEmpty || resumable.isNotEmpty);

  /// Los permisos y preguntas que esperan tu respuesta (los más viejos primero).
  List<ClaudeRequest> get asks => [
    for (final r in requests.reversed)
      if (r.kind != RequestKind.prompt && r.liveAt(_now())) r,
  ];

  /// Un resumen para la cabecera: lo más urgente que hace Claude.
  SessionState? get headline {
    final live = liveSessions;
    if (live.isEmpty || !pcOnline) return null;
    for (final state in const [SessionState.asking, SessionState.working, SessionState.waiting, SessionState.idle]) {
      if (live.any((s) => stateOf(s) == state)) return state;
    }
    return null;
  }

  // ---------- CLAUDE: proyectos y chats ----------

  /// Los proyectos abiertos desde el móvil, **uno por proyecto**: lo que se hace en sus subcarpetas (una sesión en `kyora\Platform\Mobile`)
  /// cuenta como suyo. El usado más hace poco primero. Cada chat lleva su sesión si la PC la está siguiendo; el móvil sigue siempre el último.
  List<ProjectView> get projects {
    final told = {for (final p in catalog?.projects ?? const <ClaudeProject>[]) _norm(p.path): p};
    final list = <ProjectView>[];
    final seen = <String>{};
    for (final path in opened) {
      if (path.isEmpty || !seen.add(_norm(path))) continue;
      final p = told[_norm(path)];
      list.add(ProjectView(
        p?.name ?? _baseName(path),
        path,
        p?.updatedAt ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
        [for (final c in p?.chats ?? const <ClaudeChat>[]) ProjectChat(c.id, c.title, c.updatedAt, cwd: c.cwd)],
      ));
    }
    final limit = _now().toUtc().subtract(staleAfter);
    for (final s in sessions) {
      final project = _ownerOf(s, list);
      if (project == null || s.id.isEmpty) continue;
      final recent = s.updatedAt.isAfter(limit) && s.state != SessionState.ended;
      if (s.updatedAt.isAfter(project.updatedAt)) project.updatedAt = s.updatedAt;
      final chat = project.chats.where((c) => c.id == s.id).firstOrNull;
      if (chat != null) {
        chat.session = s;
        if (s.updatedAt.isAfter(chat.updatedAt)) chat.updatedAt = s.updatedAt;
      } else if (recent) {
        project.chats.add(ProjectChat(s.id, '', s.updatedAt, cwd: s.cwd)..session = s);
      }
    }
    for (final p in list) {
      p.chats.sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
    }
    return list..sort((a, b) => b.updatedAt.compareTo(a.updatedAt));
  }

  static String _norm(String path) {
    var out = path.replaceAll('/', '\\').toLowerCase();
    while (out.endsWith('\\')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  static String _baseName(String path) {
    final parts = path.replaceAll('/', '\\').split('\\').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? path : parts.last;
  }

  /// El proyecto abierto en cuya carpeta se abrió una sesión, si alguno la contiene.
  static ProjectView? _ownerOf(ClaudeSession s, Iterable<ProjectView> projects) {
    if (s.cwd.isEmpty) return null;
    return projects.where((p) => pathInside(s.cwd, p.path)).firstOrNull;
  }

  /// El nombre del proyecto abierto al que pertenece algo que dice ser de `name` (un aviso, una petición): el mismo si es uno abierto, el
  /// de su proyecto si es el de una sesión abierta dentro de uno («Mobile» dentro de `kyora`), o `null` si no es de ninguno abierto.
  String? projectFor(String name, [List<ProjectView>? among]) {
    final list = among ?? projects;
    final key = name.toLowerCase();
    final same = list.where((p) => p.name.toLowerCase() == key).firstOrNull;
    if (same != null) return same.name;
    for (final s in sessions) {
      if (s.project.toLowerCase() != key) continue;
      final owner = _ownerOf(s, list);
      if (owner != null) return owner.name;
    }
    return null;
  }

  /// Si se le puede escribir a Claude desde el móvil ahora: la PC encendida y el «Control móvil» encendido.
  bool get canWrite => pcOnline && remote;

  /// Manda un prompt al chat de un proyecto: **siempre el último** (un chat por proyecto). Si la PC lo sigue, va a su sesión (si espera, lo
  /// recibe al momento; si está inactiva, la PC la reanuda; con otro modelo, la PC la reanuda con ese). Si no, la PC lo reabre (o, si el
  /// proyecto aún no tiene chat, abre uno) en segundo plano. Devuelve el error, o `null`.
  Future<String?> sendToProject(String text, {required ProjectView project, String model = ''}) async {
    final clean = text.trim();
    if (clean.isEmpty) return 'Escribe algo para Claude.';
    if (!pcOnline) return 'La PC está apagada: no se puede enviar.';
    if (!remote) return 'Enciende «Control móvil» para escribirle a Claude.';
    final chat = project.chats.firstOrNull;
    final s = chat?.session;
    try {
      if (s != null && liveSessions.contains(s)) {
        await _backend.sendPrompt(text: clean, sessionId: s.id, project: s.project, model: model);
      } else {
        // un chat viejo se reabre donde se abrió (Claude Code lo busca por su carpeta); uno nuevo, en la del proyecto
        final cwd = chat == null ? project.path : [chat.cwd, s?.cwd ?? '', project.path].firstWhere((c) => c.isNotEmpty, orElse: () => '');
        if (cwd.isEmpty) return 'No sé en qué carpeta de la PC está este proyecto.';
        await _backend.sendPrompt(text: clean, sessionId: chat?.id, project: project.name, cwd: cwd, model: model, newChat: true);
      }
      unawaited(refresh());
      return null;
    } on ChatException catch (e) {
      return e.message;
    }
  }

  /// Borra todos los mensajes del puente (prompts, permisos y preguntas, y las sesiones que ya no hacen nada). Devuelve el error, o `null`.
  Future<String?> clearMessages() async {
    try {
      await _backend.clearRequests();
      requests = const [];
      _tell();
      unawaited(refresh());
      return null;
    } on ChatException catch (e) {
      return e.message;
    }
  }

  /// Le pide algo a la PC y espera a que lo haga (o a [commandTimeout]). Devuelve la orden terminada o el error.
  Future<({ClaudeCommand? command, String? error})> runCommand(String kind, [Map<String, Object?> payload = const {}]) async {
    if (!pcOnline) return (command: null, error: 'La PC está apagada: enciéndela para hacerlo.');
    try {
      final id = await _backend.command(kind, payload);
      final tries = commandPoll > Duration.zero ? commandTimeout.inMilliseconds ~/ commandPoll.inMilliseconds : 1;
      for (var i = 0; i <= tries; i++) {
        final state = await _backend.commandState(id);
        if (state == null) return (command: null, error: 'La orden se perdió: vuelve a intentarlo.');
        if (state.done) return (command: state, error: state.error);
        if (_disposed) break;
        await Future<void>.delayed(commandPoll);
      }
      return (command: null, error: 'La PC no contestó: ¿está Kyora de escritorio abierta?');
    } on ChatException catch (e) {
      return (command: null, error: e.message);
    }
  }

  /// Lo que hay en una ruta de la PC (sin ruta, sus unidades): sus carpetas y, con `files`, sus archivos.
  Future<({PcFolderList? list, String? error})> browse(String path, {bool files = false}) async {
    final done = await runCommand('browse', {'path': path, if (files) 'files': true});
    final command = done.command;
    if (done.error != null || command == null) return (list: null, error: done.error ?? 'La PC no pudo abrir esa carpeta.');
    return (list: PcFolderList.fromJson(command.result), error: null);
  }

  /// Abre un proyecto: la PC dice cuál es la carpeta principal de la elegida (`kyora\Platform\Mobile` → `kyora`) y queda en la lista.
  /// Devuelve el nombre del proyecto, o el error.
  Future<({String? name, String? error})> openProject(String path) async {
    final done = await runCommand('open_project', {'path': path});
    final result = done.command?.result ?? const {};
    final folder = result['path'] as String?;
    if (done.error != null || folder == null || folder.isEmpty) return (name: null, error: done.error ?? 'La PC no pudo abrir esa carpeta.');
    final error = await _remember(folder);
    return (name: error == null ? ((result['name'] as String?) ?? _baseName(folder)) : null, error: error);
  }

  /// Crea la carpeta de un proyecto nuevo dentro de `parent` y lo abre. Devuelve el nombre, o el error.
  Future<({String? name, String? error})> newProject(String parent, String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return (name: null, error: 'Ponle un nombre al proyecto.');
    if (parent.isEmpty) return (name: null, error: 'Primero entra en la carpeta donde va el proyecto.');
    final done = await runCommand('new_project', {'parent': parent, 'name': clean});
    final folder = done.command?.result['path'] as String?;
    if (done.error != null || folder == null) return (name: null, error: done.error ?? 'La PC no pudo crear la carpeta.');
    final error = await _remember(folder);
    return (name: error == null ? clean : null, error: error);
  }

  /// Quita un proyecto de la lista (no borra nada en la PC). Devuelve el error, o `null`.
  Future<String?> closeProject(ProjectView project) async {
    final before = opened;
    opened = [for (final p in opened) if (_norm(p) != _norm(project.path)) p];
    _tell();
    try {
      await _backend.setOpenProjects(opened);
      return null;
    } on ChatException catch (e) {
      opened = before;
      _tell();
      return e.message;
    }
  }

  Future<String?> _remember(String folder) async {
    try {
      if (!opened.any((p) => _norm(p) == _norm(folder))) {
        opened = [folder, ...opened];
        await _backend.setOpenProjects(opened);
      }
      _tell();
      await _backend.command('refresh');
      unawaited(refresh());
      return null;
    } on ChatException catch (e) {
      return e.message;
    }
  }

  // ---------- acciones ----------

  /// Enciende o apaga el «Control desde el móvil». Se refleja al momento y vuelve atrás si falla. Devuelve el error, o `null`.
  Future<String?> setRemote(bool on) async {
    final before = remote;
    remote = on;
    _tell();
    try {
      await _backend.setRemoteControl(on);
      return null;
    } on ChatException catch (e) {
      remote = before;
      _tell();
      return e.message;
    }
  }

  /// Manda un prompt a una sesión concreta (siempre a una: así no puede entrar en otra sesión que no era). Devuelve el error, o `null`.
  Future<String?> sendPrompt(String text, {required ClaudeSession? session}) async {
    final clean = text.trim();
    if (clean.isEmpty) return 'Escribe algo para Claude.';
    if (session == null) return 'Ninguna sesión de Claude espera tu prompt: ábrela en la PC.';
    try {
      await _backend.sendPrompt(text: clean, sessionId: session.id, project: session.project);
      unawaited(refresh());
      return null;
    } on ChatException catch (e) {
      return e.message;
    }
  }

  /// Contesta un permiso (aceptar, denegar o dejarlo en la PC). Devuelve el error, o `null`.
  Future<String?> decide(ClaudeRequest request, Decision decision) => _answer(request, {'decision': decision.name});

  /// Contesta una pregunta con una de sus opciones.
  Future<String?> choose(ClaudeRequest request, String option) => _answer(request, {'option': option});

  Future<String?> _answer(ClaudeRequest request, Map<String, Object?> answer) async {
    try {
      final done = await _backend.answer(request.id, answer);
      unawaited(refresh());
      return done ? null : 'Ya no se puede contestar: caducó o se contestó en la PC.';
    } on ChatException catch (e) {
      return e.message;
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    unawaited(_changes?.cancel());
    _pollTimer?.cancel();
    _tickTimer?.cancel();
    _debounceTimer?.cancel();
    super.dispose();
  }
}

/// Un proyecto en la sección CLAUDE: su nombre, su carpeta en la PC y sus chats (el más reciente primero).
class ProjectView {
  ProjectView(this.name, this.path, this.updatedAt, this.chats);

  final String name;
  String path;
  DateTime updatedAt;
  final List<ProjectChat> chats;
}

/// Un chat de un proyecto: su id (el de la sesión de Claude Code), su título y su sesión si la PC la sigue.
class ProjectChat {
  ProjectChat(this.id, this.title, this.updatedAt, {this.cwd = ''});

  final String id;
  final String title;

  /// Dónde se abrió (vacío si no se sabe).
  final String cwd;
  DateTime updatedAt;
  ClaudeSession? session;
}

/// Si la ruta `path` es `folder` o está dentro (rutas de Windows: sin distinguir mayúsculas ni el tipo de barra).
bool pathInside(String path, String folder) {
  String norm(String p) {
    var out = p.replaceAll('/', '\\').toLowerCase();
    while (out.endsWith('\\')) {
      out = out.substring(0, out.length - 1);
    }
    return out;
  }

  final a = norm(path), b = norm(folder);
  return b.isNotEmpty && (a == b || a.startsWith('$b\\'));
}
