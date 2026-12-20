/// Los recordatorios de HERA: viven en el teléfono y avisan a su hora.
library;

import 'dart:convert';

import 'package:flutter/foundation.dart';

import '../../KYORA/data/alarm_scheduler.dart';
import '../data/store.dart';

class Reminder {
  const Reminder({required this.id, required this.title, this.note = '', this.at, this.done = false});

  final int id;
  final String title;
  final String note;

  /// Cuándo avisar (`null` = sin hora).
  final DateTime? at;
  final bool done;

  Reminder copyWith({String? title, String? note, DateTime? at, bool clearAt = false, bool? done}) =>
      Reminder(id: id, title: title ?? this.title, note: note ?? this.note, at: clearAt ? null : (at ?? this.at), done: done ?? this.done);

  Map<String, Object?> toJson() => {'id': id, 'title': title, 'note': note, 'at': at?.toIso8601String(), 'done': done};

  static Reminder? fromJson(Object? json) {
    if (json is! Map) return null;
    final id = json['id'], title = json['title'];
    if (id is! int || title is! String) return null;
    final at = json['at'];
    return Reminder(id: id, title: title, note: (json['note'] as String?) ?? '', at: at is String ? DateTime.tryParse(at) : null, done: json['done'] == true);
  }
}

class HeraReminders extends ChangeNotifier {
  HeraReminders(this._store, {AlarmScheduler? alarms, DateTime Function()? now}) : _alarms = alarms, _now = now ?? DateTime.now { // ignore: prefer_initializing_formals
    final raw = _store.get('reminders');
    if (raw != null) {
      try {
        _items = [for (final item in jsonDecode(raw) as List) ?Reminder.fromJson(item)];
      } on FormatException {
        _items = [];
      }
    }
  }

  /// Los avisos de HERA tienen sus números aparte.
  static const firstId = 500000;

  final HeraStore _store;
  final AlarmScheduler? _alarms;
  final DateTime Function() _now;
  List<Reminder> _items = [];

  /// Primero los pendientes, por hora (los sin hora al final); los hechos, abajo.
  List<Reminder> get items {
    final far = DateTime(9999);
    return [..._items]..sort((a, b) {
      if (a.done != b.done) return a.done ? 1 : -1;
      return (a.at ?? far).compareTo(b.at ?? far);
    });
  }

  int get pending => _items.where((r) => !r.done).length;

  Future<Reminder> add(String title, {String note = '', DateTime? at}) async {
    final id = _items.fold(firstId, (max, r) => r.id > max ? r.id : max) + 1;
    final reminder = Reminder(id: id, title: title.trim(), note: note.trim(), at: at);
    _items = [..._items, reminder];
    await _commit(reminder);
    return reminder;
  }

  Future<void> update(Reminder reminder) async {
    _items = [for (final r in _items) r.id == reminder.id ? reminder : r];
    await _commit(reminder);
  }

  Future<void> toggle(Reminder reminder) => update(reminder.copyWith(done: !reminder.done));

  Future<void> remove(Reminder reminder) async {
    _items = [for (final r in _items) if (r.id != reminder.id) r];
    await _save();
    notifyListeners();
    await _alarms?.cancel(reminder.id);
  }

  Future<void> _save() => _store.set('reminders', jsonEncode([for (final r in _items) r.toJson()]));

  Future<void> _commit(Reminder reminder) async {
    await _save();
    notifyListeners();
    final alarms = _alarms;
    if (alarms == null) return;
    try {
      await alarms.cancel(reminder.id);
      final at = reminder.at;
      if (reminder.done || at == null || !at.isAfter(_now())) return;
      await alarms.ensureAlarmPermissions();
      await alarms.scheduleAt(id: reminder.id, title: reminder.title, body: reminder.note.isEmpty ? null : reminder.note, at: at);
    } on Exception catch (e) {
      debugPrint('No se pudo programar el aviso: $e');
    }
  }
}
