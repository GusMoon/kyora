import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/event.dart';

/// Un calendario de la lista (como «Personal» o «Trabajo»): su nombre, su color y si sus eventos se ven.
class CalendarInfo {
  const CalendarInfo({required this.name, required this.color, this.hidden = false});

  final String name;
  final String color;
  final bool hidden;

  CalendarInfo copyWith({String? color, bool? hidden}) => CalendarInfo(name: name, color: color ?? this.color, hidden: hidden ?? this.hidden);

  Map<String, Object?> toJson() => {'name': name, 'color': color, 'hidden': hidden};

  static CalendarInfo? fromJson(Object? json) {
    if (json is! Map) return null;
    final name = json['name'], color = json['color'];
    if (name is! String || name.trim().isEmpty) return null;
    return CalendarInfo(name: name, color: color is String ? color : eventColors.first, hidden: json['hidden'] == true);
  }
}

/// Los de siempre, la primera vez.
const defaultCalendars = [
  CalendarInfo(name: defaultCalendar, color: '#4fb4ff'),
  CalendarInfo(name: 'Trabajo', color: '#ff5a1f'),
  CalendarInfo(name: 'Estudio', color: '#c8f73a'),
];

/// Dónde se recuerdan los calendarios y cuáles están ocultos (en el teléfono).
abstract class CalendarListStore {
  List<CalendarInfo> load();
  Future<void> save(List<CalendarInfo> list);
}

class MemoryCalendarListStore implements CalendarListStore {
  MemoryCalendarListStore([List<CalendarInfo>? initial]) : list = [...?initial];

  List<CalendarInfo> list;

  @override
  List<CalendarInfo> load() => [...list];

  @override
  Future<void> save(List<CalendarInfo> value) async => list = [...value];
}

class PrefsCalendarListStore implements CalendarListStore {
  PrefsCalendarListStore._(this._prefs);

  static const key = 'calendar.list';
  final SharedPreferences _prefs;

  static Future<PrefsCalendarListStore> open() async => PrefsCalendarListStore._(await SharedPreferences.getInstance());

  @override
  List<CalendarInfo> load() {
    final text = _prefs.getString(key);
    if (text == null) return [];
    try {
      final list = jsonDecode(text);
      return list is List ? [for (final item in list) ?CalendarInfo.fromJson(item)] : [];
    } on FormatException {
      return [];
    }
  }

  @override
  Future<void> save(List<CalendarInfo> list) => _prefs.setString(key, jsonEncode([for (final c in list) c.toJson()]));
}
