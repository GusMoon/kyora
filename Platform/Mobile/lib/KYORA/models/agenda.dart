/// Lo de la agenda que vive **solo en el teléfono** (no se sincroniza): las tareas, los recordatorios y los hábitos. Las horas se guardan
/// en la hora del teléfono; los días, como «2026-12-07».
library;

const _keep = Object();

/// «2026-12-07»: la clave de un día (sin hora).
String dayKey(DateTime day) => '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// El día (a medianoche) de una clave «2026-12-07», o `null` si no se entiende.
DateTime? dayOfKey(String? key) {
  if (key == null) return null;
  final parts = key.split('-');
  if (parts.length != 3) return null;
  final y = int.tryParse(parts[0]), m = int.tryParse(parts[1]), d = int.tryParse(parts[2]);
  return y == null || m == null || d == null ? null : DateTime(y, m, d);
}

/// El día (a medianoche) de un momento.
DateTime dayOnly(DateTime t) => DateTime(t.year, t.month, t.day);

int _fnv(String id) {
  var hash = 0x811C9DC5; // FNV-1a de 32 bits
  for (final unit in id.codeUnits) {
    hash = ((hash ^ unit) * 0x01000193) & 0xFFFFFFFF;
  }
  return hash;
}

/// El número del aviso de un recordatorio: siempre el mismo para el mismo id, entre 2²⁰ y 2³⁰ (lejos de los de los hábitos y de los
/// avisos del servidor y de Claude, que son números pequeños).
int reminderNotifIdFor(String id) => (1 << 20) + _fnv(id) % ((1 << 30) - (1 << 20));

/// El número del aviso de un hábito un día de la semana (1 = lunes): desde 2³⁰, ocho por hábito.
int habitNotifIdFor(String id, int weekday) => (1 << 30) + (_fnv(id) % (1 << 26)) * 8 + weekday;

/// «08:05» de unos minutos desde medianoche.
String minuteText(int minute) => '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';

/// Una **subtarea**: un paso de una tarea, con su casilla.
class Subtask {
  const Subtask({required this.id, required this.title, this.done = false});

  final String id;
  final String title;
  final bool done;

  Subtask copyWith({String? title, bool? done}) => Subtask(id: id, title: title ?? this.title, done: done ?? this.done);

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'done': done};

  factory Subtask.fromJson(Map<String, Object?> json) => Subtask(id: json['id']! as String, title: json['title']! as String, done: json['done'] == true);
}

/// Un **paso de una rutina**: lo que se hace dentro de un hábito (las series de un entrenamiento, los pasos del baño…).
class HabitStep {
  const HabitStep({required this.id, required this.title});

  final String id;
  final String title;

  Map<String, Object?> toJson() => {'id': id, 'title': title};

  factory HabitStep.fromJson(Map<String, Object?> json) => HabitStep(id: json['id']! as String, title: json['title']! as String);
}

List<T> _listOf<T>(Object? raw, T Function(Map<String, Object?>) parse) => [
  if (raw is List)
    for (final item in raw)
      if (item is Map<String, Object?>) parse(item),
];

/// Una **tarea**: algo por hacer, con un día límite (y una hora) si se quiere, y sus subtareas.
class Task {
  const Task({
    required this.id,
    required this.title,
    required this.createdAt,
    this.notes = '',
    this.due,
    this.minute,
    this.done = false,
    this.doneAt,
    this.subtasks = const [],
  });

  final String id;
  final String title;
  final String notes;

  /// El día límite (a medianoche), o `null` sin fecha.
  final DateTime? due;

  /// A qué hora de ese día (minutos desde medianoche), o `null` sin hora. Sin día no cuenta.
  final int? minute;
  final bool done;
  final DateTime createdAt;
  final DateTime? doneAt;
  final List<Subtask> subtasks;

  /// El momento exacto (día y hora), si tiene los dos: así sale en su hora en la Agenda.
  DateTime? get at => due == null || minute == null ? null : DateTime(due!.year, due!.month, due!.day, minute! ~/ 60, minute! % 60);

  int get subtasksDone => subtasks.where((s) => s.done).length;

  /// Pasó su día y no está hecha.
  bool overdueOn(DateTime today) => !done && due != null && due!.isBefore(dayOnly(today));

  Task copyWith({String? title, String? notes, Object? due = _keep, Object? minute = _keep, bool? done, Object? doneAt = _keep, List<Subtask>? subtasks}) => Task(
    id: id,
    title: title ?? this.title,
    notes: notes ?? this.notes,
    due: identical(due, _keep) ? this.due : due as DateTime?,
    minute: identical(minute, _keep) ? this.minute : minute as int?,
    done: done ?? this.done,
    createdAt: createdAt,
    doneAt: identical(doneAt, _keep) ? this.doneAt : doneAt as DateTime?,
    subtasks: subtasks ?? this.subtasks,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'notes': notes,
    'due': due == null ? null : dayKey(due!),
    'minute': minute,
    'done': done,
    'created_at': createdAt.toIso8601String(),
    'done_at': doneAt?.toIso8601String(),
    'subtasks': [for (final s in subtasks) s.toJson()],
  };

  factory Task.fromJson(Map<String, Object?> json) => Task(
    id: json['id']! as String,
    title: json['title']! as String,
    notes: (json['notes'] as String?) ?? '',
    due: dayOfKey(json['due'] as String?),
    minute: (json['minute'] as num?)?.toInt(),
    done: json['done'] == true,
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? DateTime(2026),
    doneAt: DateTime.tryParse(json['done_at'] as String? ?? ''),
    subtasks: _listOf(json['subtasks'], Subtask.fromJson),
  );
}

/// Un **recordatorio**: un aviso a una hora (suena aunque la app esté cerrada).
class Reminder {
  const Reminder({required this.id, required this.title, required this.at, required this.createdAt, this.notes = '', this.done = false});

  final String id;
  final String title;
  final String notes;

  /// Cuándo avisa (hora del teléfono).
  final DateTime at;
  final bool done;
  final DateTime createdAt;

  int get notifId => reminderNotifIdFor(id);

  Reminder copyWith({String? title, String? notes, DateTime? at, bool? done}) =>
      Reminder(id: id, title: title ?? this.title, notes: notes ?? this.notes, at: at ?? this.at, done: done ?? this.done, createdAt: createdAt);

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'notes': notes, 'at': at.toIso8601String(), 'done': done, 'created_at': createdAt.toIso8601String()};

  factory Reminder.fromJson(Map<String, Object?> json) => Reminder(
    id: json['id']! as String,
    title: json['title']! as String,
    notes: (json['notes'] as String?) ?? '',
    at: DateTime.parse(json['at']! as String).toLocal(),
    done: json['done'] == true,
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? DateTime(2026),
  );
}

/// Un **hábito**: algo que se hace ciertos días de la semana. Cada día hecho se marca; la **racha** cuenta los días seguidos que tocaba
/// y se hizo. Puede tener una **hora** (`minute`: sale a esa hora en la Agenda) y, con `alertMinute`, avisa esos días a esa hora. Si es
/// una **rutina**, tiene sus pasos (`steps`): se marcan uno a uno y, hechos todos, el hábito queda hecho.
class Habit {
  const Habit({
    required this.id,
    required this.title,
    required this.days,
    required this.createdAt,
    this.alertMinute,
    this.minute,
    this.checks = const {},
    this.steps = const [],
    this.stepChecks = const {},
  });

  final String id;
  final String title;

  /// Los días de la semana que toca (1 = lunes … 7 = domingo).
  final Set<int> days;

  /// A qué hora avisa (minutos desde medianoche), o `null` sin aviso.
  final int? alertMinute;

  /// A qué hora se hace (minutos desde medianoche), o `null` sin hora.
  final int? minute;
  final DateTime createdAt;

  /// Los días hechos («2026-12-07»).
  final Set<String> checks;

  /// Los pasos de la rutina (vacío: un hábito simple).
  final List<HabitStep> steps;

  /// Los pasos hechos cada día («2026-12-07» → ids).
  final Map<String, Set<String>> stepChecks;

  /// Su hora en el día: la suya o, en los hábitos de antes, la del aviso.
  int? get timeMinute => minute ?? alertMinute;

  bool isOn(DateTime day) => days.contains(day.weekday);
  bool doneOn(DateTime day) => checks.contains(dayKey(day));

  /// Los pasos hechos ese día (solo los que siguen en la rutina).
  Set<String> stepsDoneOn(DateTime day) {
    final done = stepChecks[dayKey(day)] ?? const {};
    return {for (final s in steps) if (done.contains(s.id)) s.id};
  }

  /// Los días seguidos que tocaba y se hicieron, hasta hoy. Si hoy toca y aún no está hecho, no rompe la racha (todavía hay tiempo).
  int streak(DateTime today) {
    if (days.isEmpty) return 0;
    var day = dayOnly(today);
    if (isOn(day) && !doneOn(day)) day = day.subtract(const Duration(days: 1));
    final start = dayOnly(createdAt);
    var count = 0;
    for (var guard = 0; guard < 3660 && !day.isBefore(start); guard++) {
      if (isOn(day)) {
        if (!doneOn(day)) break;
        count++;
      }
      day = DateTime(day.year, day.month, day.day - 1);
    }
    return count;
  }

  Habit copyWith({
    String? title,
    Set<int>? days,
    Object? alertMinute = _keep,
    Object? minute = _keep,
    Set<String>? checks,
    List<HabitStep>? steps,
    Map<String, Set<String>>? stepChecks,
  }) => Habit(
    id: id,
    title: title ?? this.title,
    days: days ?? this.days,
    alertMinute: identical(alertMinute, _keep) ? this.alertMinute : alertMinute as int?,
    minute: identical(minute, _keep) ? this.minute : minute as int?,
    createdAt: createdAt,
    checks: checks ?? this.checks,
    steps: steps ?? this.steps,
    stepChecks: stepChecks ?? this.stepChecks,
  );

  Map<String, Object?> toJson() => {
    'id': id,
    'title': title,
    'days': days.toList()..sort(),
    'alert_minute': alertMinute,
    'minute': minute,
    'created_at': createdAt.toIso8601String(),
    'checks': checks.toList()..sort(),
    'steps': [for (final s in steps) s.toJson()],
    'step_checks': {
      for (final MapEntry(:key, :value) in stepChecks.entries)
        if (value.isNotEmpty) key: value.toList()..sort(),
    },
  };

  factory Habit.fromJson(Map<String, Object?> json) => Habit(
    id: json['id']! as String,
    title: json['title']! as String,
    days: {for (final d in (json['days'] as List?) ?? const []) (d as num).toInt()},
    alertMinute: (json['alert_minute'] as num?)?.toInt(),
    minute: (json['minute'] as num?)?.toInt(),
    createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ?? DateTime(2026),
    checks: {for (final d in (json['checks'] as List?) ?? const []) d as String},
    steps: _listOf(json['steps'], HabitStep.fromJson),
    stepChecks: {
      if (json['step_checks'] case final Map<String, Object?> map)
        for (final MapEntry(:key, :value) in map.entries)
          if (value is List) key: {for (final id in value) '$id'},
    },
  );
}

/// Todo lo de la agenda, junto.
class AgendaData {
  const AgendaData({this.tasks = const [], this.reminders = const [], this.habits = const []});

  final List<Task> tasks;
  final List<Reminder> reminders;
  final List<Habit> habits;
}
