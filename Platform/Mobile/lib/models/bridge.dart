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
  const ClaudeSession({required this.id, required this.project, required this.state, required this.updatedAt, this.cwd = '', this.detail = '', this.model = ''});

  final String id;
  final String project;
  final String cwd;
  final SessionState state;
  final String detail;

  /// El modelo con el que la abrió o reanudó el móvil (vacío: el de siempre de Claude Code).
  final String model;
  final DateTime updatedAt;

  factory ClaudeSession.fromJson(Map<String, Object?> json) => ClaudeSession(
    id: (json['session_id'] as String?) ?? '',
    project: (json['project'] as String?) ?? '',
    cwd: (json['cwd'] as String?) ?? '',
    state: SessionState.parse(json['state']),
    detail: (json['detail'] as String?) ?? '',
    model: (json['model'] as String?) ?? '',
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
    this.newChat = false,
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

  /// Un prompt que abre (o reabre) un chat en la PC, en vez de ir a una sesión que espera.
  final bool newChat;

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
      newChat: json['new_chat'] == true,
    );
  }
}

// ---------- CLAUDE: proyectos, chats y modelos ----------

DateTime _date(Object? value) => DateTime.tryParse('${value ?? ''}')?.toUtc() ?? DateTime.fromMillisecondsSinceEpoch(0, isUtc: true);

/// Un chat de Claude Code guardado en la PC (un `.jsonl` de `~/.claude/projects`): su id es el de la sesión.
class ClaudeChat {
  const ClaudeChat({required this.id, required this.title, required this.updatedAt, this.cwd = ''});

  final String id;

  /// El primer mensaje que se le escribió (vacío si no se encontró).
  final String title;

  /// La carpeta donde se abrió (puede ser una de dentro del proyecto): para reabrirlo, Claude Code arranca ahí.
  final String cwd;
  final DateTime updatedAt;

  factory ClaudeChat.fromJson(Map<String, Object?> json) => ClaudeChat(
    id: '${json['id'] ?? ''}',
    title: (json['title'] as String?) ?? '',
    cwd: (json['cwd'] as String?) ?? '',
    updatedAt: _date(json['updated_at']),
  );
}

/// Un proyecto de la PC: una subcarpeta de la carpeta de proyectos, con sus chats (el más reciente primero).
class ClaudeProject {
  const ClaudeProject({required this.name, required this.path, required this.updatedAt, this.chats = const []});

  final String name;
  final String path;
  final DateTime updatedAt;
  final List<ClaudeChat> chats;

  factory ClaudeProject.fromJson(Map<String, Object?> json) {
    final chats = json['chats'];
    return ClaudeProject(
      name: '${json['name'] ?? ''}',
      path: '${json['path'] ?? ''}',
      updatedAt: _date(json['updated_at']),
      chats: chats is List ? [for (final c in chats) if (c is Map) ClaudeChat.fromJson(Map<String, Object?>.from(c))] : const [],
    );
  }
}

/// Lo que la PC cuenta de sus proyectos (`claude_catalog`).
class ClaudeCatalog {
  const ClaudeCatalog({this.root = '', this.projects = const [], this.error = '', this.updatedAt});

  final String root;
  final List<ClaudeProject> projects;

  /// Lo que salió mal al leerlos en la PC («La carpeta de proyectos no existe en la PC»), o vacío.
  final String error;
  final DateTime? updatedAt;

  factory ClaudeCatalog.fromJson(Map<String, Object?> json) {
    final projects = json['projects'];
    return ClaudeCatalog(
      root: (json['root'] as String?) ?? '',
      projects: projects is List ? [for (final p in projects) if (p is Map) ClaudeProject.fromJson(Map<String, Object?>.from(p))] : const [],
      error: (json['error'] as String?) ?? '',
      updatedAt: DateTime.tryParse('${json['updated_at'] ?? ''}')?.toUtc(),
    );
  }
}

/// Una orden del móvil para la PC (`claude_commands`) y cómo acabó.
class ClaudeCommand {
  const ClaudeCommand({required this.id, required this.status, this.result = const {}});

  final String id;

  /// `pending`, `done` o `failed`.
  final String status;
  final Map<String, Object?> result;

  bool get done => status != 'pending';
  bool get ok => status == 'done';

  /// El error que dejó la PC, si falló.
  String? get error => ok ? null : ((result['error'] as String?) ?? (done ? 'La PC no pudo hacerlo.' : null));

  factory ClaudeCommand.fromJson(Map<String, Object?> json) {
    final result = json['result'];
    return ClaudeCommand(id: '${json['id']}', status: (json['status'] as String?) ?? 'pending', result: result is Map ? Map<String, Object?>.from(result) : const {});
  }
}

/// Una carpeta de la PC al elegir la carpeta de proyectos.
typedef PcFolder = ({String name, String path});

/// Lo que se ve de una ruta de la PC: sus carpetas, sus archivos (si se pidieron) y la de arriba (`null` en la lista de unidades, vacía en
/// la raíz de una unidad).
class PcFolderList {
  const PcFolderList({required this.path, required this.parent, required this.dirs, this.files = const []});

  final String path;
  final String? parent;
  final List<PcFolder> dirs;
  final List<PcFolder> files;

  factory PcFolderList.fromJson(Map<String, Object?> json) {
    List<PcFolder> list(Object? raw) => raw is List ? [for (final d in raw) if (d is Map) (name: '${d['name'] ?? ''}', path: '${d['path'] ?? ''}')] : const [];
    return PcFolderList(path: (json['path'] as String?) ?? '', parent: json['parent'] as String?, dirs: list(json['dirs']), files: list(json['files']));
  }
}

/// Un modelo que se puede elegir para Claude Code (`claude --model <id>`). El id vacío es el que Claude Code use por defecto.
typedef ClaudeModel = ({String id, String label});

const claudeModels = <ClaudeModel>[
  (id: '', label: 'Por defecto'),
  (id: 'claude-fable-5-2', label: 'Fable 5.2'),
  (id: 'claude-opus-5-5', label: 'Opus 5.5'),
  (id: 'claude-sonnet-5-5', label: 'Sonnet 5.5'),
  (id: 'claude-haiku-5-5', label: 'Haiku 5.5'),
  (id: 'claude-opus-5', label: 'Opus 5'),
  (id: 'claude-sonnet-5', label: 'Sonnet 5'),
  (id: 'claude-opus-4-8', label: 'Opus 4.8'),
  (id: 'claude-haiku-4-5', label: 'Haiku 4.5'),
];

/// El nombre corto de un modelo (o su id, si no está en la lista).
String modelLabel(String id) => claudeModels.where((m) => m.id == id).firstOrNull?.label ?? id;
