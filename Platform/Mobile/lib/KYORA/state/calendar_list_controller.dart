import 'package:flutter/foundation.dart';

import '../data/calendar_list_store.dart';
import '../models/event.dart';

/// La lista de calendarios (Personal, Trabajo…): su color, si se ven y crear uno nuevo. Un calendario que llega en un evento y no está en la
/// lista se añade solo (con un color libre).
class CalendarListController extends ChangeNotifier {
  CalendarListController(this._store) : _list = _initial(_store);

  final CalendarListStore _store;
  List<CalendarInfo> _list;

  static List<CalendarInfo> _initial(CalendarListStore store) {
    final saved = store.load();
    return saved.isEmpty ? [...defaultCalendars] : saved;
  }

  List<CalendarInfo> get calendars => List.unmodifiable(_list);

  CalendarInfo? byName(String name) => _list.where((c) => c.name == name).firstOrNull;

  /// ¿Se ven los eventos de ese calendario?
  bool shows(String name) => !(byName(name)?.hidden ?? false);

  /// El color de un calendario (`#rrggbb`).
  String colorOf(String name) => byName(name)?.color ?? eventColors.first;

  Future<void> _commit(List<CalendarInfo> next) async {
    _list = next;
    notifyListeners();
    await _store.save(next);
  }

  Future<void> toggle(String name) => _commit([for (final c in _list) c.name == name ? c.copyWith(hidden: !c.hidden) : c]);

  /// Crea un calendario (si no existe ya) con el siguiente color libre.
  Future<void> add(String name, {String? color}) async {
    final clean = name.trim();
    if (clean.isEmpty || byName(clean) != null) return;
    final used = {for (final c in _list) c.color};
    final free = color ?? eventColors.firstWhere((c) => !used.contains(c), orElse: () => eventColors[_list.length % eventColors.length]);
    await _commit([..._list, CalendarInfo(name: clean, color: free)]);
  }

  /// Se asegura de que estén en la lista los calendarios que usan los eventos.
  Future<void> adopt(Iterable<String> names) async {
    for (final n in names) {
      if (byName(n) == null) await add(n);
    }
  }
}
