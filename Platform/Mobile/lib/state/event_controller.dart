import 'package:uuid/uuid.dart';

import '../models/event.dart';
import 'row_controller.dart';

const _unchanged = Object();

/// Los eventos del calendario: se guardan en el teléfono y se sincronizan con Supabase (ver [RowController]).
class EventController extends RowController<CalendarEvent> {
  EventController(super.store, super.backend, {super.now, super.retry, super.gate, String Function()? newId}) : _newId = newId ?? (() => const Uuid().v4());

  final String Function() _newId;

  /// Los eventos sin borrar, por hora de inicio.
  List<CalendarEvent> get items => rows..sort((a, b) => a.startsAt.compareTo(b.startsAt));

  CalendarEvent? byId(String id) => rowById(id);

  /// Los eventos que tocan el día local [day] (los de todo el día primero, luego por hora).
  List<CalendarEvent> on(DateTime day) {
    final start = DateTime(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    bool touches(CalendarEvent e) {
      final s = e.startsAt.toLocal();
      final f = e.end.toLocal();
      if (e.allDay) return !DateTime(s.year, s.month, s.day).isAfter(start) && f.isAfter(start);
      return s.isBefore(end) && (f.isAfter(start) || (!f.isAfter(s) && !s.isBefore(start)));
    }

    final found = [for (final e in items) if (touches(e)) e];
    found.sort((a, b) => a.allDay == b.allDay ? a.startsAt.compareTo(b.startsAt) : (a.allDay ? -1 : 1));
    return found;
  }

  /// Los calendarios que tienen eventos (sin repetir, por orden alfabético).
  Set<String> get calendars => {for (final e in items) e.calendar};

  /// Un evento nuevo. Un título vacío no crea nada.
  Future<CalendarEvent?> add(
    String title,
    DateTime startsAt, {
    DateTime? endsAt,
    bool allDay = false,
    String description = '',
    String calendar = defaultCalendar,
    String color = '#4fb4ff',
  }) async {
    final clean = title.trim();
    if (clean.isEmpty) return null;
    final t = now();
    final event = CalendarEvent(
      id: _newId(),
      title: clean,
      description: description.trim(),
      startsAt: startsAt.toUtc(),
      endsAt: endsAt?.toUtc(),
      allDay: allDay,
      calendar: calendar.trim().isEmpty ? defaultCalendar : calendar.trim(),
      color: color,
      createdAt: t,
      updatedAt: t,
    );
    await put([event]);
    return event;
  }

  /// Cambia lo que se dé. `endsAt: null` quita el fin; sin darlo, se queda igual. Un título vacío no cambia nada.
  Future<void> update(
    CalendarEvent event, {
    String? title,
    String? description,
    DateTime? startsAt,
    Object? endsAt = _unchanged,
    bool? allDay,
    String? calendar,
    String? color,
  }) async {
    final current = byId(event.id) ?? event;
    final clean = title?.trim();
    if (clean != null && clean.isEmpty) return;
    final next = current.copyWith(
      title: clean,
      description: description?.trim(),
      startsAt: startsAt?.toUtc(),
      endsAt: identical(endsAt, _unchanged) ? current.endsAt : (endsAt as DateTime?)?.toUtc(),
      allDay: allDay,
      calendar: calendar,
      color: color,
      updatedAt: stamp(current.updatedAt),
    );
    await put([next]);
  }

  /// Borra el evento (borrado suave: llega también a Supabase y a los demás dispositivos).
  Future<void> delete(CalendarEvent event) async {
    final current = byId(event.id) ?? event;
    await put([current.copyWith(deletedAt: now(), updatedAt: stamp(current.updatedAt))]);
  }
}
