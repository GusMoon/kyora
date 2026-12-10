const _keep = Object();

/// Una nota de la sección Notes. Vive **solo en el teléfono**; si quieres, se sube al servidor como un archivo `.md` (no se
/// sincroniza: subirla es una copia, no cambia dónde vive la nota).
class Note {
  const Note({required this.id, required this.title, required this.body, required this.createdAt, required this.updatedAt, this.uploadedAt});

  final String id;
  final String title;
  final String body;
  final DateTime createdAt;
  final DateTime updatedAt;

  /// Cuándo se subió la última copia al servidor (`null` si nunca).
  final DateTime? uploadedAt;

  /// Lo que se ve en la lista: el título o, sin título, la primera línea del texto.
  String get label {
    if (title.trim().isNotEmpty) return title.trim();
    final first = body.split('\n').map((l) => l.trim()).firstWhere((l) => l.isNotEmpty, orElse: () => '');
    return first.isEmpty ? 'Sin título' : first;
  }

  /// La nota ya se subió y no cambió desde entonces.
  bool get uploadedCurrent => uploadedAt != null && !updatedAt.isAfter(uploadedAt!);

  /// El nombre del archivo que se sube: el título sin caracteres raros, más `.md`.
  String get fileName {
    final clean = label.replaceAll(RegExp(r'[^\w\- áéíóúÁÉÍÓÚñÑüÜ()]'), '').trim();
    return '${clean.isEmpty ? 'nota' : clean}.md';
  }

  /// El contenido del archivo que se sube (Markdown: el título arriba y el texto debajo).
  String get fileText => title.trim().isEmpty ? body : '# ${title.trim()}\n\n$body';

  Note copyWith({String? title, String? body, DateTime? updatedAt, Object? uploadedAt = _keep}) => Note(
    id: id,
    title: title ?? this.title,
    body: body ?? this.body,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    uploadedAt: identical(uploadedAt, _keep) ? this.uploadedAt : uploadedAt as DateTime?,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'body': body,
    'created_at': createdAt.toUtc().toIso8601String(),
    'updated_at': updatedAt.toUtc().toIso8601String(),
    'uploaded_at': uploadedAt?.toUtc().toIso8601String(),
  };

  factory Note.fromJson(Map<String, Object?> json) => Note(
    id: json['id']! as String,
    title: (json['title'] as String?) ?? '',
    body: (json['body'] as String?) ?? '',
    createdAt: DateTime.parse(json['created_at']! as String).toUtc(),
    updatedAt: DateTime.parse(json['updated_at']! as String).toUtc(),
    uploadedAt: json['uploaded_at'] == null ? null : DateTime.parse(json['uploaded_at']! as String).toUtc(),
  );
}
