/// Lo que el móvil sabe del puente con la PC: si Kyora de escritorio está encendida, qué hace cada sesión de Claude Code y lo que va y
/// viene entre los dos (prompts, permisos y preguntas). Todo sale de `Server/supabase/puente.sql`.
library;

/// Cómo está un dispositivo (la PC) según Supabase: contado por el servidor, así no importa la hora del móvil.
class DeviceStatus {
  const DeviceStatus({required this.device, required this.ageSeconds, required this.online, this.state = '', this.lan});

  final String device;

  /// Cuántos segundos hacía del último «sigo aquí» cuando se leyó.
  final int ageSeconds;

  /// `true` si el servidor lo ve en línea (visto hace menos de 90 s y no se despidió).
  final bool online;

  /// `on`, `bye`… lo que dijo el propio dispositivo.
  final String state;

  /// Dónde encontrar el Control de esa PC en la red local (lo pone Kyora de escritorio en su latido); null si no escucha.
  final LanAddress? lan;

  factory DeviceStatus.fromJson(Map<String, Object?> json) {
    final info = json['info'];
    return DeviceStatus(
      device: (json['device'] as String?) ?? '',
      ageSeconds: (json['age_seconds'] as num?)?.toInt() ?? 0,
      online: json['online'] == true,
      state: info is Map ? ((info['state'] as String?) ?? '') : '',
      lan: info is Map ? LanAddress.parse(info['lan']) : null,
    );
  }
}

/// La dirección del Control de la PC en la Wi-Fi y la clave para entrar (ver `Platform/Desktop/kyora/control/server.py`).
class LanAddress {
  const LanAddress({required this.host, required this.port, required this.key});

  final String host;
  final int port;
  final String key;

  static LanAddress? parse(Object? value) {
    if (value is! Map) return null;
    final host = value['host'];
    final port = value['port'];
    final key = value['key'];
    if (host is! String || host.isEmpty || port is! num || key is! String || key.isEmpty) return null;
    return LanAddress(host: host, port: port.toInt(), key: key);
  }

  @override
  bool operator ==(Object other) => other is LanAddress && other.host == host && other.port == port && other.key == key;

  @override
  int get hashCode => Object.hash(host, port, key);
}

/// Lo que hace una sesión de Claude Code.
enum SessionState {
  working,
  waiting,
  asking,
  idle,
  ended;

  static SessionState parse(Object? value) => SessionState.values.firstWhere((s) => s.name == value, orElse: () => SessionState.idle);
}

/// Una sesión de Claude Code de la PC (la escriben sus hooks).
class ClaudeSession {
  const ClaudeSession({required this.id, required this.project, required this.state, required this.updatedAt, this.cwd = '', this.detail = ''});

  final String id;
  final String project;
  final String cwd;
  final SessionState state;
  final String detail;
  final DateTime updatedAt;

  factory ClaudeSession.fromJson(Map<String, Object?> json) => ClaudeSession(
    id: (json['session_id'] as String?) ?? '',
    project: (json['project'] as String?) ?? '',
    cwd: (json['cwd'] as String?) ?? '',
    state: SessionState.parse(json['state']),
    detail: (json['detail'] as String?) ?? '',
    updatedAt: DateTime.tryParse('${json['updated_at'] ?? ''}')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
  );
}

enum RequestKind {
  prompt,
  permission,
  question;

  static RequestKind parse(Object? value) => RequestKind.values.firstWhere((k) => k.name == value, orElse: () => RequestKind.prompt);
}

enum RequestStatus {
  pending,
  answered,
  consumed,
  expired;

  static RequestStatus parse(Object? value) => RequestStatus.values.firstWhere((s) => s.name == value, orElse: () => RequestStatus.pending);
}

/// Cómo se contesta un permiso desde el móvil.
enum Decision {
  /// Dejar que Claude lo haga.
  allow,

  /// No dejarlo.
  deny,

  /// No decidir aquí: que salga el diálogo normal en la PC.
  delegate,
}

/// Algo que va y viene entre el móvil y Claude Code.
class ClaudeRequest {
  const ClaudeRequest({
    required this.id,
    required this.kind,
    required this.status,
    required this.summary,
    required this.createdAt,
    this.sessionId,
    this.project = '',
    this.toolName = '',
    this.options = const [],
    this.answer,
    this.expiresAt,
  });

  final String id;
  final RequestKind kind;
  final RequestStatus status;

  /// El texto del prompt, o lo que pide el permiso («Bash: npm test»), o la pregunta.
  final String summary;
  final DateTime createdAt;
  final String? sessionId;
  final String project;
  final String toolName;

  /// Las opciones de una pregunta.
  final List<String> options;

  /// Lo que se contestó: `{decision: allow|deny|delegate}` o `{option: …}`.
  final Map<String, Object?>? answer;

  /// Hasta cuándo vale (el servidor la da por caducada pasada esta hora, aunque nadie la haya marcado todavía).
  final DateTime? expiresAt;

  bool get pending => status == RequestStatus.pending;

  /// `true` si sigue esperando respuesta y aún no caducó.
  bool liveAt(DateTime now) => pending && (expiresAt == null || expiresAt!.isAfter(now.toUtc()));

  /// La decisión que se tomó sobre un permiso, si ya se contestó.
  Decision? get decision {
    final d = answer?['decision'];
    return Decision.values.where((v) => v.name == d).firstOrNull;
  }

  factory ClaudeRequest.fromJson(Map<String, Object?> json) {
    final raw = json['options'];
    final answer = json['answer'];
    return ClaudeRequest(
      id: '${json['id']}',
      kind: RequestKind.parse(json['kind']),
      status: RequestStatus.parse(json['status']),
      summary: (json['summary'] as String?) ?? '',
      createdAt: DateTime.tryParse('${json['created_at'] ?? ''}')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true),
      sessionId: json['session_id'] as String?,
      project: (json['project'] as String?) ?? '',
      toolName: (json['tool_name'] as String?) ?? '',
      options: raw is List ? [for (final o in raw) '$o'] : const [],
      answer: answer is Map ? Map<String, Object?>.from(answer) : null,
      expiresAt: DateTime.tryParse('${json['expires_at'] ?? ''}')?.toUtc(),
    );
  }
}
