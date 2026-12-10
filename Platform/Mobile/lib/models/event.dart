import '../data/sync_rows.dart';

const _keep = Object();

/// Los colores que se pueden elegir para un calendario, como `#rrggbb` (el primero es el azul del holograma).
const eventColors = ['#4fb4ff', '#c8f73a', '#ff5a1f', '#ff4fd8', '#ffd23f', '#7ce38b', '#b48cff'];

/// El calendario por defecto.
const defaultCalendar = 'Personal';

/// Un evento del calendario: algo que pasa a una hora (o todo el día). Vive en el teléfono y en Supabase (tabla `events`, ver
/// `Server/supabase/calendar.sql`). Ids uuid del dispositivo, horas en UTC, gana el `updatedAt` más reciente y el borrado es suave.
class CalendarEvent implements SyncRow {
  const CalendarEvent({
    required this.id,
    required this.title,
    required this.startsAt,
    required this.createdAt,
    required this.updatedAt,
    this.description = '',
    this.endsAt,
    this.allDay = false,
    this.calendar = defaultCalendar,
    this.color = '#4fb4ff',
    this.deletedAt,
    this.syncedAt,
    this.dirty = false,
  });

  @override
  final String id;
  final String title;
  final String description;

  /// Cuándo empieza (UTC). Con [allDay], el día de calendario local de ese instante.
  final DateTime startsAt;
  final DateTime? endsAt;
  final bool allDay;

  /// El calendario al que pertenece («Personal», «Trabajo»…).
  final String calendar;
  final String color;
  final DateTime createdAt;
  @override
  final DateTime updatedAt;
  @override
  final DateTime? deletedAt;
  @override
  final String? syncedAt;
  @override
  final bool dirty;

  @override
  bool get isDeleted => deletedAt != null;

  /// Cuándo termina (sin fin: lo mismo que empieza, o el día entero si es de todo el día).
  DateTime get end => endsAt ?? (allDay ? startsAt.add(const Duration(days: 1)) : startsAt);

  CalendarEvent copyWith({
    String? title,
    String? description,
    DateTime? startsAt,
    Object? endsAt = _keep,
    bool? allDay,
    String? calendar,
    String? color,
    DateTime? updatedAt,
    Object? deletedAt = _keep,
    bool? dirty,
  }) => CalendarEvent(
    id: id,
    title: title ?? this.title,
    description: description ?? this.description,
    startsAt: startsAt ?? this.startsAt,
    endsAt: identical(endsAt, _keep) ? this.endsAt : endsAt as DateTime?,
    allDay: allDay ?? this.allDay,
    calendar: calendar ?? this.calendar,
    color: color ?? this.color,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    deletedAt: identical(deletedAt, _keep) ? this.deletedAt : deletedAt as DateTime?,
    syncedAt: syncedAt,
    dirty: dirty ?? this.dirty,
  );

  @override
  CalendarEvent withDirty(bool value) => copyWith(dirty: value);

  @override
  CalendarEvent get fromServer => copyWith(dirty: false);

  /// Las columnas, tal cual van a Supabase.
  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'description': description,
    'starts_at': isoOf(startsAt),
    'ends_at': isoOf(endsAt),
    'all_day': allDay,
    'calendar': calendar,
    'color': color,
    'created_at': isoOf(createdAt),
    'updated_at': isoOf(updatedAt),
    'deleted_at': isoOf(deletedAt),
  };

  /// Lo que se guarda en el teléfono: las columnas más lo que solo vale aquí.
  Map<String, Object?> toLocalJson() => {...toJson(), 'synced_at': syncedAt, 'dirty': dirty};

  factory CalendarEvent.fromJson(Map<String, Object?> json) => CalendarEvent(
    id: json['id']! as String,
    title: json['title']! as String,
    description: (json['description'] as String?) ?? '',
    startsAt: parseTime(json['starts_at'])!,
    endsAt: parseTime(json['ends_at']),
    allDay: json['all_day'] == true || json['all_day'] == 1,
    calendar: (json['calendar'] as String?) ?? defaultCalendar,
    color: (json['color'] as String?) ?? eventColors.first,
    createdAt: parseTime(json['created_at'])!,
    updatedAt: parseTime(json['updated_at'])!,
    deletedAt: parseTime(json['deleted_at']),
    syncedAt: json['synced_at'] as String?,
    dirty: json['dirty'] == true || json['dirty'] == 1,
  );
}
