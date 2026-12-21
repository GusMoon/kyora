/// **Fechas y horas habladas en español** para los comandos de voz (ronda 18): «mañana a las 9», «el viernes a las 5 de la tarde», «el 3 de
/// diciembre», «en 20 minutos», «hoy al mediodía», «pasado mañana en la noche», «a las 18 30»…
///
/// Trabaja sobre el texto ya normalizado (`normalizeSpeech`: minúsculas, sin acentos ni signos, «18:30» → «18 30»). Devuelve lo que entendió
/// y **el resto del texto** (lo que no era fecha ni hora: el título de lo que se crea).
library;

/// Lo que se entendió de una fecha u hora hablada.
class SpokenWhen {
  const SpokenWhen({this.day, this.minutes, this.exact, required this.rest});

  /// El día (a medianoche) si se dijo uno.
  final DateTime? day;

  /// La hora del día en minutos (0–1439) si se dijo una.
  final int? minutes;

  /// Un momento exacto («en 20 minutos»): manda sobre [day] y [minutes].
  final DateTime? exact;

  /// Lo que queda del texto sin la fecha ni la hora.
  final String rest;

  bool get hasDay => day != null || exact != null;
  bool get hasTime => minutes != null || exact != null;
  bool get isEmpty => !hasDay && !hasTime;

  /// El momento: el exacto, o el día (hoy si no se dijo) a la hora (o [defaultMinutes] si no se dijo). Si solo se dijo una hora y hoy ya
  /// pasó, mañana a esa hora.
  DateTime resolve(DateTime now, {int defaultMinutes = 9 * 60}) {
    final e = exact;
    if (e != null) return e;
    final base = day ?? DateTime(now.year, now.month, now.day);
    final m = minutes ?? defaultMinutes;
    var at = DateTime(base.year, base.month, base.day, m ~/ 60, m % 60);
    if (day == null && minutes != null && !at.isAfter(now)) at = at.add(const Duration(days: 1));
    return at;
  }
}

const _numberWords = {
  'cero': 0, 'un': 1, 'una': 1, 'uno': 1, 'dos': 2, 'tres': 3, 'cuatro': 4, 'cinco': 5, 'seis': 6, 'siete': 7, 'ocho': 8, 'nueve': 9,
  'diez': 10, 'once': 11, 'doce': 12, 'trece': 13, 'catorce': 14, 'quince': 15, 'dieciseis': 16, 'diecisiete': 17, 'dieciocho': 18,
  'diecinueve': 19, 'veinte': 20, 'veintiuno': 21, 'veintiun': 21, 'veintidos': 22, 'veintitres': 23, 'veinticuatro': 24, 'veinticinco': 25,
  'treinta': 30, 'cuarenta': 40, 'cuarenta y cinco': 45, 'cincuenta': 50,
};

const _months = {
  'enero': 1, 'febrero': 2, 'marzo': 3, 'abril': 4, 'mayo': 5, 'junio': 6, 'julio': 7, 'agosto': 8, 'septiembre': 9, 'setiembre': 9,
  'octubre': 10, 'noviembre': 11, 'diciembre': 12,
};

const _weekdays = {'lunes': 1, 'martes': 2, 'miercoles': 3, 'jueves': 4, 'viernes': 5, 'sabado': 6, 'domingo': 7};

/// Un número escrito o dicho («5», «cinco», «veinte»), o `null`.
int? spokenNumber(String word) => int.tryParse(word) ?? _numberWords[word];

final _num = '(\\d{1,2}|${(_numberWords.keys.toList()..sort((a, b) => b.length.compareTo(a.length))).join('|')})';
final _monthAlt = _months.keys.join('|');
final _weekAlt = _weekdays.keys.join('|');

final _relative = RegExp('\\b(?:dentro de|en) (?:(media) hora|(un rato)|$_num (minutos?|horas?))\\b');
final _pasado = RegExp(r'\bpasado manana\b');
final _manana = RegExp(r'(?<!de la )(?<!en la )(?<!por la )\bmanana\b');
final _hoy = RegExp(r'\bhoy\b');
final _weekday = RegExp('\\b(?:el |este |el proximo |el siguiente |proximo )?($_weekAlt)(?: que viene| siguiente)?\\b');
final _date = RegExp('\\b(?:el )?$_num de ($_monthAlt)(?: de (\\d{4}))?\\b');
final _dayOfMonth = RegExp('\\bel dia $_num\\b');
final _clock = RegExp(
  '\\b(?:a las|a la|para las|para la|alas|las|a eso de las) $_num(?: (\\d{2})(?! de (?:$_monthAlt)))?'
  '(?: (y media|y cuarto|menos cuarto|y $_num))?'
  '(?: (?:horas|hrs|en punto))?'
  '(?: (de la manana|de la tarde|de la noche|de la madrugada|del mediodia|am|pm|a m|p m))?\\b',
);
final _noon = RegExp(r'\b(?:al|a|para el) mediodia\b');
final _midnight = RegExp(r'\b(?:a la|a) medianoche\b');
final _partOfDay = RegExp(r'\b(?:en|por|de) la (manana|tarde|noche)\b|\besta (noche|tarde)\b');

/// Lee la fecha y la hora de [text] (ya normalizado) respecto a [now].
SpokenWhen parseSpokenWhen(String text, DateTime now) {
  var t = ' $text ';
  final today = DateTime(now.year, now.month, now.day);
  DateTime? day;
  int? minutes;
  DateTime? exact;

  String cut(Match m) {
    t = t.replaceRange(m.start, m.end, ' ');
    return m[0]!;
  }

  // «en 20 minutos», «dentro de una hora», «en media hora», «en un rato»
  final rel = _relative.firstMatch(t);
  if (rel != null) {
    Duration? d;
    if (rel[1] != null) {
      d = const Duration(minutes: 30);
    } else if (rel[2] != null) {
      d = const Duration(minutes: 15);
    } else {
      final n = spokenNumber(rel[3]!);
      if (n != null) d = rel[4]!.startsWith('hora') ? Duration(hours: n) : Duration(minutes: n);
    }
    if (d != null) {
      exact = now.add(d);
      cut(rel);
    }
  }

  // el día
  if (exact == null) {
    final date = _date.firstMatch(t);
    final pasado = _pasado.firstMatch(t);
    final week = _weekday.firstMatch(t);
    final dom = _dayOfMonth.firstMatch(t);
    if (date != null) {
      final d = spokenNumber(date[1]!);
      final month = _months[date[2]!]!;
      final year = date[3] != null ? int.parse(date[3]!) : now.year;
      if (d != null && d >= 1 && d <= 31) {
        var candidate = DateTime(year, month, d);
        if (date[3] == null && candidate.isBefore(today)) candidate = DateTime(year + 1, month, d);
        day = candidate;
        cut(date);
      }
    } else if (pasado != null) {
      day = today.add(const Duration(days: 2));
      cut(pasado);
    } else if (week != null) {
      final target = _weekdays[week[1]!]!;
      var delta = (target - now.weekday + 7) % 7;
      if (delta == 0) delta = 7;
      day = today.add(Duration(days: delta));
      cut(week);
    } else if (dom != null) {
      final d = spokenNumber(dom[1]!);
      if (d != null && d >= 1 && d <= 31) {
        var candidate = DateTime(now.year, now.month, d);
        if (candidate.isBefore(today)) candidate = DateTime(now.year, now.month + 1, d);
        day = candidate;
        cut(dom);
      }
    }
    if (day == null) {
      final man = _manana.firstMatch(t);
      if (man != null) {
        day = today.add(const Duration(days: 1));
        cut(man);
      }
    }
    final hoy = _hoy.firstMatch(t);
    if (hoy != null) {
      day ??= today;
      cut(hoy);
    }
  }

  // la hora
  if (exact == null) {
    final clock = _clock.firstMatch(t);
    if (clock != null) {
      var h = spokenNumber(clock[1]!);
      var m = clock[2] != null ? int.parse(clock[2]!) : 0;
      final extra = clock[3];
      if (h != null && h <= 24 && m < 60) {
        if (extra == 'y media') {
          m = 30;
        } else if (extra == 'y cuarto') {
          m = 15;
        } else if (extra == 'menos cuarto') {
          h = (h + 23) % 24;
          m = 45;
        } else if (extra != null && clock[4] != null) {
          m = spokenNumber(clock[4]!) ?? m;
        }
        final marker = clock[5];
        var hour = h % 24;
        if (marker != null) {
          final pm = marker.contains('tarde') || marker.contains('noche') || marker == 'pm' || marker == 'p m';
          if (pm && hour < 12) hour += 12;
          if ((marker.contains('manana') || marker.contains('madrugada') || marker == 'am' || marker == 'a m') && hour == 12) hour = 0;
          if (marker.contains('mediodia') && hour < 12) hour = hour == 12 ? 12 : hour + 12;
        } else if (hour < 12) {
          // sin «de la tarde»: la próxima vez que sean esas horas (hoy), o de tarde si es otro día y es muy temprano
          final pmByContext = _partOfDay.firstMatch(t)?.let((p) => (p[1] ?? p[2]) != 'manana') ?? false;
          if (pmByContext) {
            hour += 12;
          } else if (day == null || day == today) {
            final asIs = DateTime(today.year, today.month, today.day, hour, m);
            final later = asIs.add(const Duration(hours: 12));
            if (!asIs.isAfter(now) && later.isAfter(now)) hour += 12;
          } else if (hour <= 6) {
            hour += 12;
          }
        }
        minutes = hour * 60 + m;
        cut(clock);
      }
    }
    if (minutes == null) {
      final noon = _noon.firstMatch(t);
      final mid = _midnight.firstMatch(t);
      if (noon != null) {
        minutes = 12 * 60;
        cut(noon);
      } else if (mid != null) {
        minutes = 0;
        day = (day ?? today).add(const Duration(days: 1));
        cut(mid);
      }
    }
    final part = _partOfDay.firstMatch(t);
    if (part != null) {
      if (minutes == null) {
        final which = part[1] ?? part[2];
        minutes = switch (which) {
          'manana' => 9 * 60,
          'tarde' => 16 * 60,
          _ => 20 * 60,
        };
        if (part[2] != null) day ??= today;
      }
      cut(part);
    }
  }

  return SpokenWhen(day: day, minutes: minutes, exact: exact, rest: _tidy(t));
}

/// Lo que queda, sin los conectores sueltos que dejó la fecha («para», «el», «a», «de») en los extremos.
String _tidy(String t) {
  var s = t.replaceAll(RegExp(r'\s+'), ' ').trim();
  const edges = ['para el', 'para la', 'para', 'el dia', 'el', 'a las', 'a la', 'a', 'de', 'que', 'y', 'en', 'del', 'al', 'las', 'la'];
  var changed = true;
  while (changed && s.isNotEmpty) {
    changed = false;
    for (final w in edges) {
      if (s == w) {
        s = '';
        changed = true;
        break;
      }
      if (s.endsWith(' $w')) {
        s = s.substring(0, s.length - w.length - 1).trim();
        changed = true;
        break;
      }
    }
  }
  return s;
}

extension _Let<T> on T {
  R let<R>(R Function(T) f) => f(this);
}
