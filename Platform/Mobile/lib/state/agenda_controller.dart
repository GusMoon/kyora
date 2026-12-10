import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';

import '../data/agenda_store.dart';
import '../data/alarm_scheduler.dart';
import '../models/agenda.dart';

/// Un paso o subtarea tal como sale del editor: con `id` si ya existía (conserva si estaba hecho), sin él si es nuevo.
typedef AgendaDraft = ({String? id, String title});

/// La **agenda del teléfono**: tareas, recordatorios y hábitos. Todo se guarda al instante en el teléfono (no se sincroniza) y los avisos
/// (los recordatorios pendientes y los hábitos con hora) quedan programados en Android, así suenan con la app cerrada y tras reiniciar. Al
/// empezar se vuelven a programar, por si el sistema los perdió.
class AgendaController extends ChangeNotifier {
  AgendaController(this._store, {AlarmScheduler? alarms, DateTime Function()? now, String Function()? newId})
    : _alarms = alarms, // ignore: prefer_initializing_formals
      _now = now ?? DateTime.now,
      _newId = newId ?? (() => const Uuid().v4());

  final AgendaStore _store;
  final AlarmScheduler? _alarms;
  final DateTime Function() _now;
  final String Function() _newId;

  List<Task> _tasks = const [];
  List<Reminder> _reminders = const [];
  List<Habit> _habits = const [];
  bool loaded = false;

  /// El teléfono no deja mostrar avisos (permiso negado): todo se guarda, pero no sonará.
  bool alarmsBlocked = false;

  /// Lo programado ahora mismo: número del aviso → lo que dice y cuándo (para llamar al teléfono solo con lo que cambió).
  final Map<int, String> _planned = {};
  Future<void>? _starting;
  bool _disposed = false;

  DateTime get now => _now();

  Future<void> start() => _starting ??= () async {
    final data = await _store.load();
    _tasks = data.tasks;
    _reminders = data.reminders;
    _habits = data.habits;
    loaded = true;
    _tell();
    await _plan(fresh: true);
  }();

  // ---------- lo que se ve ----------

  /// Las pendientes (las que vencen antes primero: por día y, ese día, por hora, con las sin hora al final del día; las sin fecha al
  /// final) y luego las hechas (la más reciente primero).
  List<Task> get tasks {
    final pending = [for (final t in _tasks) if (!t.done) t]
      ..sort((a, b) {
        if (a.due == null || b.due == null) return a.due == null ? (b.due == null ? a.createdAt.compareTo(b.createdAt) : 1) : -1;
        final byDay = a.due!.compareTo(b.due!);
        if (byDay != 0) return byDay;
        final byTime = (a.minute ?? 24 * 60).compareTo(b.minute ?? 24 * 60);
        return byTime != 0 ? byTime : a.createdAt.compareTo(b.createdAt);
      });
    final done = [for (final t in _tasks) if (t.done) t]..sort((a, b) => (b.doneAt ?? b.createdAt).compareTo(a.doneAt ?? a.createdAt));
    return [...pending, ...done];
  }

  /// Los pendientes por hora (el más próximo primero) y luego los hechos (el más reciente primero).
  List<Reminder> get reminders {
    final pending = [for (final r in _reminders) if (!r.done) r]..sort((a, b) => a.at.compareTo(b.at));
    final done = [for (final r in _reminders) if (r.done) r]..sort((a, b) => b.at.compareTo(a.at));
    return [...pending, ...done];
  }

  /// Por hora (los que se hacen antes primero; los sin hora al final) y, a igual hora, por antigüedad.
  List<Habit> get habits => [..._habits]
    ..sort((a, b) {
      final byTime = (a.timeMinute ?? 24 * 60).compareTo(b.timeMinute ?? 24 * 60);
      return byTime != 0 ? byTime : a.createdAt.compareTo(b.createdAt);
    });

  /// Lo de un día: las tareas que vencen ese día (y, si es hoy, las atrasadas), los recordatorios de ese día y los hábitos que tocan.
  List<Task> tasksOn(DateTime day) {
    final d = dayOnly(day);
    final today = dayOnly(_now());
    return [
      for (final t in tasks)
        if (t.due == d || (d == today && t.overdueOn(today))) t,
    ];
  }

  List<Reminder> remindersOn(DateTime day) {
    final d = dayOnly(day);
    return [for (final r in reminders) if (dayOnly(r.at) == d) r]..sort((a, b) => a.at.compareTo(b.at));
  }

  List<Habit> habitsOn(DateTime day) => [for (final h in habits) if (h.isOn(day)) h];

  /// ¿Hay algo de la agenda ese día? (para el punto del mes).
  bool hasSomethingOn(DateTime day) {
    final d = dayOnly(day);
    return _reminders.any((r) => !r.done && dayOnly(r.at) == d) || _tasks.any((t) => !t.done && t.due == d);
  }

  bool isOverdue(Reminder r) => !r.done && !r.at.isAfter(_now());

  int get pendingTasks => _tasks.where((t) => !t.done).length;
  int get pendingReminders => _reminders.where((r) => !r.done).length;

  // ---------- tareas ----------

  Future<Task?> addTask(String title, {DateTime? due, int? minute, String notes = '', List<AgendaDraft> subtasks = const []}) async {
    final clean = title.trim();
    if (clean.isEmpty) return null;
    final t = Task(
      id: _newId(),
      title: clean,
      notes: notes.trim(),
      due: due == null ? null : dayOnly(due),
      minute: due == null ? null : minute,
      createdAt: _now(),
      subtasks: _subtasks(const [], subtasks),
    );
    _tasks = [..._tasks, t];
    await _save();
    return t;
  }

  /// Cambia el título, la nota, el día límite (`clearDue` lo quita, y con él la hora), la hora (`clearMinute` la quita) o las subtareas.
  Future<void> updateTask(
    Task task, {
    String? title,
    String? notes,
    DateTime? due,
    bool clearDue = false,
    int? minute,
    bool clearMinute = false,
    List<AgendaDraft>? subtasks,
  }) async {
    final clean = title?.trim();
    if (clean != null && clean.isEmpty) return;
    _replaceTask(task.id, (t) {
      final day = clearDue ? null : (due == null ? t.due : dayOnly(due));
      final time = day == null || clearMinute ? null : (minute ?? t.minute);
      final subs = subtasks == null ? t.subtasks : _subtasks(t.subtasks, subtasks);
      final allDone = subs.isNotEmpty && subs.every((s) => s.done);
      final changed = subs.isNotEmpty && allDone != t.done && subtasks != null;
      return t.copyWith(
        title: clean,
        notes: notes?.trim(),
        due: day,
        minute: time,
        subtasks: subs,
        done: changed ? allDone : null,
        doneAt: changed ? (allDone ? _now() : null) : t.doneAt,
      );
    });
    await _save();
  }

  List<Subtask> _subtasks(List<Subtask> old, List<AgendaDraft> drafts) => [
    for (final d in drafts)
      if (d.title.trim().isNotEmpty)
        Subtask(id: d.id ?? _newId(), title: d.title.trim(), done: old.where((s) => s.id == d.id).firstOrNull?.done ?? false),
  ];

  /// Hecha o pendiente otra vez; con subtareas, todas pasan a lo mismo.
  Future<void> toggleTask(Task task) async {
    _replaceTask(task.id, (t) => t.copyWith(done: !t.done, doneAt: t.done ? null : _now(), subtasks: [for (final s in t.subtasks) s.copyWith(done: !t.done)]));
    await _save();
  }

  /// Marca o desmarca una subtarea. Hechas todas, la tarea queda hecha; desmarcar una la deja pendiente.
  Future<void> toggleSubtask(Task task, String subtaskId) async {
    _replaceTask(task.id, (t) {
      final subs = [for (final s in t.subtasks) s.id == subtaskId ? s.copyWith(done: !s.done) : s];
      final all = subs.isNotEmpty && subs.every((s) => s.done);
      return t.copyWith(subtasks: subs, done: all, doneAt: all ? (t.doneAt ?? _now()) : null);
    });
    await _save();
  }

  Future<void> deleteTask(Task task) async {
    _tasks = [for (final t in _tasks) if (t.id != task.id) t];
    await _save();
  }

  /// Borra todas las hechas.
  Future<void> clearDoneTasks() async {
    _tasks = [for (final t in _tasks) if (!t.done) t];
    await _save();
  }

  void _replaceTask(String id, Task Function(Task) change) => _tasks = [for (final t in _tasks) t.id == id ? change(t) : t];

  // ---------- recordatorios ----------

  /// Un recordatorio nuevo (pide el permiso de avisos la primera vez). Un título vacío no crea nada.
  Future<Reminder?> addReminder(String title, DateTime at, {String notes = ''}) async {
    final clean = title.trim();
    if (clean.isEmpty) return null;
    await _askPermission();
    final r = Reminder(id: _newId(), title: clean, notes: notes.trim(), at: at, createdAt: _now());
    _reminders = [..._reminders, r];
    await _save();
    return r;
  }

  Future<void> updateReminder(Reminder reminder, {String? title, String? notes, DateTime? at}) async {
    final clean = title?.trim();
    if (clean != null && clean.isEmpty) return;
    _reminders = [for (final r in _reminders) r.id == reminder.id ? r.copyWith(title: clean, notes: notes?.trim(), at: at) : r];
    await _save();
  }

  /// Hecho (su aviso se cancela) o pendiente otra vez (se programa si todavía no pasó).
  Future<void> toggleReminder(Reminder reminder) async {
    _reminders = [for (final r in _reminders) r.id == reminder.id ? r.copyWith(done: !r.done) : r];
    await _save();
  }

  Future<void> deleteReminder(Reminder reminder) async {
    _reminders = [for (final r in _reminders) if (r.id != reminder.id) r];
    await _save();
  }

  // ---------- hábitos ----------

  /// Un hábito nuevo que toca esos días (1 = lunes); con `minute`, sale a esa hora en la Agenda; con `alertMinute`, avisa esos días a esa
  /// hora; con `steps`, es una rutina.
  Future<Habit?> addHabit(String title, Set<int> days, {int? alertMinute, int? minute, List<AgendaDraft> steps = const []}) async {
    final clean = title.trim();
    if (clean.isEmpty || days.isEmpty) return null;
    if (alertMinute != null) await _askPermission();
    final h = Habit(id: _newId(), title: clean, days: {...days}, alertMinute: alertMinute, minute: minute, createdAt: dayOnly(_now()), steps: _steps(steps));
    _habits = [..._habits, h];
    await _save();
    return h;
  }

  Future<void> updateHabit(
    Habit habit, {
    String? title,
    Set<int>? days,
    int? alertMinute,
    bool clearAlert = false,
    int? minute,
    bool clearMinute = false,
    List<AgendaDraft>? steps,
  }) async {
    final clean = title?.trim();
    if ((clean != null && clean.isEmpty) || (days != null && days.isEmpty)) return;
    if (alertMinute != null) await _askPermission();
    _replaceHabit(
      habit.id,
      (h) => h.copyWith(
        title: clean,
        days: days == null ? null : {...days},
        alertMinute: clearAlert ? null : (alertMinute ?? h.alertMinute),
        minute: clearMinute ? null : (minute ?? h.minute),
        steps: steps == null ? null : _steps(steps),
      ),
    );
    await _save();
  }

  List<HabitStep> _steps(List<AgendaDraft> drafts) => [
    for (final d in drafts)
      if (d.title.trim().isNotEmpty) HabitStep(id: d.id ?? _newId(), title: d.title.trim()),
  ];

  /// Marca o desmarca el hábito ese día; si es una rutina, todos sus pasos pasan a lo mismo.
  Future<void> toggleHabit(Habit habit, DateTime day) async {
    final key = dayKey(day);
    _replaceHabit(habit.id, (h) {
      final done = !h.checks.contains(key);
      return h.copyWith(
        checks: done ? {...h.checks, key} : ({...h.checks}..remove(key)),
        stepChecks: h.steps.isEmpty ? null : {...h.stepChecks, key: done ? {for (final s in h.steps) s.id} : <String>{}},
      );
    });
    await _save();
  }

  /// Marca o desmarca un paso de la rutina ese día. Hechos todos, el hábito queda hecho; desmarcar uno lo deja sin hacer.
  Future<void> toggleHabitStep(Habit habit, String stepId, DateTime day) async {
    final key = dayKey(day);
    _replaceHabit(habit.id, (h) {
      final done = h.stepsDoneOn(day);
      if (!done.remove(stepId)) done.add(stepId);
      final all = h.steps.isNotEmpty && done.length == h.steps.length;
      return h.copyWith(stepChecks: {...h.stepChecks, key: done}, checks: all ? {...h.checks, key} : ({...h.checks}..remove(key)));
    });
    await _save();
  }

  Future<void> deleteHabit(Habit habit) async {
    _habits = [for (final h in _habits) if (h.id != habit.id) h];
    await _save();
  }

  void _replaceHabit(String id, Habit Function(Habit) change) => _habits = [for (final h in _habits) h.id == id ? change(h) : h];

  // ---------- guardar y avisar ----------

  Future<void> _save() async {
    _tell();
    await _store.save(AgendaData(tasks: _tasks, reminders: _reminders, habits: _habits));
    await _plan();
  }

  Future<void> _askPermission() async {
    final alarms = _alarms;
    if (alarms == null) return;
    try {
      alarmsBlocked = !await alarms.ensureAlarmPermissions();
    } catch (_) {
      alarmsBlocked = true;
    }
  }

  /// Deja programado exactamente lo que toca (cada recordatorio pendiente que no pasó y cada hábito con hora, sus días) y cancela lo que ya
  /// no. Solo llama al teléfono con lo que cambió. `fresh`: al empezar, se programa todo otra vez.
  Future<void> _plan({bool fresh = false}) async {
    final alarms = _alarms;
    if (alarms == null) return;
    final now = _now();
    final wanted = <int, (String, Future<void> Function())>{};
    for (final r in _reminders) {
      if (r.done || !r.at.isAfter(now)) continue;
      wanted[r.notifId] = ('r|${r.title}|${r.notes}|${r.at.millisecondsSinceEpoch}', () => alarms.scheduleAt(id: r.notifId, title: r.title, body: r.notes.isEmpty ? null : r.notes, at: r.at));
    }
    for (final h in _habits) {
      final minute = h.alertMinute;
      if (minute == null) continue;
      for (final day in h.days) {
        final id = habitNotifIdFor(h.id, day);
        wanted[id] = (
          'h|${h.title}|$day|$minute',
          () => alarms.scheduleWeekly(id: id, title: h.title, body: 'Hoy toca', weekday: day, hour: minute ~/ 60, minute: minute % 60),
        );
      }
    }
    try {
      for (final id in [..._planned.keys]) {
        if (wanted.containsKey(id)) continue;
        await alarms.cancel(id);
        _planned.remove(id);
      }
      for (final MapEntry(key: id, value: (sign, schedule)) in wanted.entries) {
        if (!fresh && _planned[id] == sign) continue;
        await schedule();
        _planned[id] = sign;
      }
    } catch (_) {
      alarmsBlocked = true; // sin avisos, la agenda se guarda igual
      _tell();
    }
  }

  void _tell() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
