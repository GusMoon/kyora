import 'dart:async';

import 'package:flutter/foundation.dart';

import '../data/bridge_backend.dart';
import '../data/chat_backend.dart';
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
  }) : _now = now ?? DateTime.now;

  final BridgeBackend _backend;
  final DateTime Function() _now;
  final Duration poll;
  final Duration tick;
  final Duration debounce;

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
