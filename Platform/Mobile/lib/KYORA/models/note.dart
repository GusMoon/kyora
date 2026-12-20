const _keep = Object();

/// Una **página** de una nota: un trozo con su propio título (Introducción, Ideas…). Al subir la nota, cada página es una sección `##` del
/// `.md`.
class NotePage {
  const NotePage({required this.id, this.title = '', this.body = ''});

  final String id;
  final String title;
  final String body;

  bool get isEmpty => title.trim().isEmpty && body.trim().isEmpty;

  NotePage copyWith({String? title, String? body}) => NotePage(id: id, title: title ?? this.title, body: body ?? this.body);

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'body': body};

  factory NotePage.fromJson(Map<String, Object?> json) =>
      NotePage(id: json['id']! as String, title: (json['title'] as String?) ?? '', body: (json['body'] as String?) ?? '');

  @override
  bool operator ==(Object other) => other is NotePage && other.id == id && other.title == title && other.body == body;

  @override
  int get hashCode => Object.hash(id, title, body);
}

/// Una **cápsula**: un espacio con su nombre (Kyora, Ideas…) que agrupa varias notas. Las notas sin cápsula están en «General».
class Capsule {
  const Capsule({required this.id, required this.name, required this.createdAt});

  final String id;
  final String name;
  final DateTime createdAt;

  Capsule copyWith({String? name}) => Capsule(id: id, name: name ?? this.name, createdAt: createdAt);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'created_at': createdAt.toUtc().toIso8601String()};

  factory Capsule.fromJson(Map<String, Object?> json) =>
      Capsule(id: json['id']! as String, name: (json['name'] as String?) ?? '', createdAt: DateTime.parse(json['created_at']! as String).toUtc());
}

/// Una **versión** guardada de una nota (cada vez que se pulsa Subir o Actualizar): su título y sus páginas tal como estaban.
class NoteVersion {
  const NoteVersion({required this.at, required this.title, required this.pages, this.uploaded = false});

  final DateTime at;
  final String title;
  final List<NotePage> pages;

  /// Si esa versión se subió al servidor (si no, solo quedó guardada en el teléfono).
  final bool uploaded;

  bool sameContent(String otherTitle, List<NotePage> otherPages) {
    if (otherTitle != title || otherPages.length != pages.length) return false;
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].title != otherPages[i].title || pages[i].body != otherPages[i].body) return false;
    }
    return true;
  }

  Map<String, Object?> toJson() => {
    'at': at.toUtc().toIso8601String(),
    'title': title,
    'pages': [for (final p in pages) p.toJson()],
    'uploaded': uploaded,
  };

  factory NoteVersion.fromJson(Map<String, Object?> json) => NoteVersion(
    at: DateTime.parse(json['at']! as String).toUtc(),
    title: (json['title'] as String?) ?? '',
    pages: _pagesOf(json['pages']),
    uploaded: json['uploaded'] == true,
  );
}

List<NotePage> _pagesOf(Object? raw) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map) NotePage.fromJson(Map<String, Object?>.from(item)),
];

/// Una nota de la sección Notes. Vive **solo en el teléfono**, dentro de una cápsula, y tiene una o varias páginas. Si quieres, se sube al
/// servidor como un archivo `.md` (es una copia: la nota sigue siendo local) y se puede actualizar o quitar de allí. Cada Subir o Actualizar
/// deja una versión en su historial.
class Note {
  const Note({
    required this.id,
    required this.title,
    required this.pages,
    required this.createdAt,
    required this.updatedAt,
    this.uploadedAt,
    this.capsuleId,
    this.serverFileId,
    this.versions = const [],
  });

  /// Las versiones que se guardan como mucho por nota (se tiran las más antiguas).
  static const maxVersions = 50;

  final String id;
  final String title;
  final List<NotePage> pages;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Cuándo se subió la última copia al servidor (`null` si nunca): desde entonces el botón dice «Actualizar».
  final DateTime? uploadedAt;

  /// La cápsula donde está (`null` = «General»).
  final String? capsuleId;

  /// El archivo de la nota en el servidor (el id de la Nube, `chat:<id>`). `null` si no está allí.
  final String? serverFileId;

  /// Las versiones guardadas, la más antigua primero.
  final List<NoteVersion> versions;

  /// Todo el texto de la nota (las páginas una tras otra).
  String get body => pages.map((p) => p.body).where((b) => b.isNotEmpty).join('\n\n');

  /// Lo que se ve en la lista: el título o, sin título, la primera línea del texto.
  String get label {
    if (title.trim().isNotEmpty) return title.trim();
    final first = body.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return first.isEmpty ? 'Sin título' : first;
  }

  bool get isEmpty => title.trim().isEmpty && pages.every((p) => p.isEmpty);

  /// Ya se subió alguna vez (el botón dice «Actualizar»).
  bool get uploadedOnce => uploadedAt != null;

  /// Está ahora en el servidor.
  bool get onServer => serverFileId != null;

  /// La nota ya se subió y no cambió desde entonces.
  bool get uploadedCurrent => uploadedAt != null && !updatedAt.isAfter(uploadedAt!);

  /// El nombre del archivo que se sube: el título sin caracteres raros, más `.md`.
  String get fileName {
    final clean = label.replaceAll(RegExp(r'[^\w\- áéíóúÁÉÍÓÚñÑüÜ()]'), '').trim();
    return '${clean.isEmpty ? 'nota' : clean}.md';
  }

  /// El contenido del archivo que se sube (Markdown): el título arriba y, si hay páginas con título o más de una, cada página como una
  /// sección `##`.
  String get fileText {
    final sections = pages.length > 1 || pages.any((p) => p.title.trim().isNotEmpty);
    final parts = <String>[
      if (title.trim().isNotEmpty) '# ${title.trim()}',
      for (final (i, p) in pages.indexed)
        if (!sections)
          p.body
        else if (!p.isEmpty)
          ['## ${p.title.trim().isEmpty ? 'Página ${i + 1}' : p.title.trim()}', if (p.body.isNotEmpty) p.body].join('\n\n'),
    ];
    return parts.where((s) => s.isNotEmpty).join('\n\n');
  }

  Note copyWith({
    String? title,
    List<NotePage>? pages,
    DateTime? updatedAt,
    Object? uploadedAt = _keep,
    Object? capsuleId = _keep,
    Object? serverFileId = _keep,
    List<NoteVersion>? versions,
  }) => Note(
    id: id,
    title: title ?? this.title,
    pages: pages ?? this.pages,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    uploadedAt: identical(uploadedAt, _keep) ? this.uploadedAt : uploadedAt as DateTime?,
    capsuleId: identical(capsuleId, _keep) ? this.capsuleId : capsuleId as String?,
    serverFileId: identical(serverFileId, _keep) ? this.serverFileId : serverFileId as String?,
    versions: versions ?? this.versions,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'pages': [for (final p in pages) p.toJson()],
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'uploaded_at': uploadedAt?.toUtc().toIso8601String(),
    'capsule_id': capsuleId,
    'server_file_id': serverFileId,
    'versions': [for (final v in versions) v.toJson()],
  };

  /// Lee una nota. Las de antes (solo `body`, sin páginas) se quedan con una página sin título con ese texto.
  factory Note.fromJson(Map<String, Object?> json) {
    final id = json['id']! as String;
    var pages = _pagesOf(json['pages']);
    if (pages.isEmpty) pages = [NotePage(id: '$id-p1', body: (json['body'] as String?) ?? '')];
    return Note(
      id: id,
      title: (json['title'] as String?) ?? '',
      pages: pages,
      createdAt: DateTime.parse(json['created_at']! as String).toUtc(),
      updatedAt: DateTime.parse(json['updated_at']! as String).toUtc(),
      uploadedAt: json['uploaded_at'] == null ? null : DateTime.parse(json['uploaded_at']! as String).toUtc(),
      capsuleId: json['capsule_id'] as String?,
      serverFileId: json['server_file_id'] as String?,
      versions: [
        if (json['versions'] is List)
          for (final v in json['versions']! as List)
            if (v is Map) NoteVersion.fromJson(Map<String, Object?>.from(v)),
      ],
    );
  }
}
