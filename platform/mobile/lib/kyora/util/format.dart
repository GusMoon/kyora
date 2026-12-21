/// Textos y reglas pequeñas que comparten la app y la PC (el mismo nombre seguro de archivo, las mismas horas y tamaños).
library;

const _months = [
  'enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre',
  'diciembre',
];

/// Las letras de los días de la semana, de lunes a domingo (el índice es `DateTime.weekday - 1`).
const weekdayLetters = ['L', 'M', 'M', 'J', 'V', 'S', 'D'];

/// La fecha corta de Inicio: mes (con mayúscula), día y año: «Noviembre 3, 2026».
String shortDate(DateTime moment) {
  final local = moment.toLocal();
  final month = _months[local.month - 1];
  return '${month[0].toUpperCase()}${month.substring(1)} ${local.day}, ${local.year}';
}

/// El saludo según la hora local: de 05:00 a 11:59 «Buenos días», hasta las 18:59 «Buenas tardes» y el resto «Buenas noches».
String greetingFor(DateTime moment) {
  final hour = moment.toLocal().hour;
  if (hour >= 5 && hour < 12) return 'Buenos días';
  if (hour >= 12 && hour < 19) return 'Buenas tardes';
  return 'Buenas noches';
}

/// La hora local de un instante: `09:05`.
String clockText(DateTime moment) {
  final local = moment.toLocal();
  return '${local.hour.toString().padLeft(2, '0')}:${local.minute.toString().padLeft(2, '0')}';
}

/// Una fecha en palabras: «Hoy», «Ayer», «30 de octubre» (con el año si no es el actual).
String dayLabel(DateTime moment, {DateTime? now}) {
  final local = moment.toLocal();
  final today = (now ?? DateTime.now()).toLocal();
  final a = DateTime(local.year, local.month, local.day);
  final b = DateTime(today.year, today.month, today.day);
  final gap = b.difference(a).inDays;
  if (gap == 0) return 'Hoy';
  if (gap == 1) return 'Ayer';
  final text = '${local.day} de ${_months[local.month - 1]}';
  return local.year == today.year ? text : '$text de ${local.year}';
}

const _weekdaysShort = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// Hace cuánto pasó algo, en palabras: «hace unos segundos», «hace 5 min», «hace 2 h», «hace 3 días».
String agoText(int seconds) {
  if (seconds < 45) return 'hace unos segundos';
  final minutes = (seconds / 60).round();
  if (minutes < 60) return 'hace $minutes min';
  final hours = (seconds / 3600).round();
  if (hours < 24) return 'hace $hours h';
  final days = (seconds / 86400).round();
  return 'hace $days ${days == 1 ? 'día' : 'días'}';
}

const _weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

/// El nombre de un mes (1 = enero), con mayúscula: «Diciembre».
String monthName(int month) {
  final m = _months[(month - 1).clamp(0, 11)];
  return '${m[0].toUpperCase()}${m.substring(1)}';
}

/// El nombre de un día de la semana (`DateTime.weekday`: 1 = lunes), con mayúscula: «Jueves».
String weekdayName(int weekday) {
  final d = _weekdays[(weekday - 1).clamp(0, 6)];
  return '${d[0].toUpperCase()}${d.substring(1)}';
}

/// Las iniciales cortas de los días, de lunes a domingo («Lu», «Ma»…), para la cabecera del mes.
const weekdayShort = ['Lu', 'Ma', 'Mi', 'Ju', 'Vi', 'Sá', 'Do'];

/// La fecha de Inicio con el día de la semana: «Lun, 9 de noviembre».
String longDate(DateTime moment) {
  final local = moment.toLocal();
  return '${_weekdaysShort[local.weekday - 1]}, ${local.day} de ${_months[local.month - 1]}';
}

const _accents = {
  'á': 'a', 'à': 'a', 'ä': 'a', 'â': 'a', 'ã': 'a', 'å': 'a',
  'é': 'e', 'è': 'e', 'ë': 'e', 'ê': 'e',
  'í': 'i', 'ì': 'i', 'ï': 'i', 'î': 'i',
  'ó': 'o', 'ò': 'o', 'ö': 'o', 'ô': 'o', 'õ': 'o',
  'ú': 'u', 'ù': 'u', 'ü': 'u', 'û': 'u',
  'ñ': 'n', 'ç': 'c',
};

/// El nombre de una app para ordenarla: en minúsculas, sin acentos (la «ñ» cuenta como «n») y sin los símbolos del principio.
/// Lo que no empieza por una letra (un número, un símbolo) va al final.
String alphaKey(String name) {
  final lower = name.toLowerCase();
  final plain = StringBuffer();
  for (final rune in lower.runes) {
    final char = String.fromCharCode(rune);
    plain.write(_accents[char] ?? char);
  }
  var text = plain.toString();
  var start = 0;
  while (start < text.length && !RegExp(r'[a-z0-9]').hasMatch(text[start])) {
    start++;
  }
  text = text.substring(start);
  final isLetter = text.isNotEmpty && RegExp(r'[a-z]').hasMatch(text[0]);
  return isLetter ? text : '~$text';
}

/// La letra con la que se agrupa una app: «A»…«Z», o «#» si no empieza por una letra.
String letterOf(String name) {
  final key = alphaKey(name);
  return key.startsWith('~') || key.isEmpty ? '#' : key[0].toUpperCase();
}

/// Compara dos nombres de app para ordenarlas de la A a la Z (con lo que no empieza por letra al final).
int compareAppNames(String a, String b) {
  final byKey = alphaKey(a).compareTo(alphaKey(b));
  return byKey != 0 ? byKey : a.compareTo(b);
}

/// ¿Es el mismo día (en la hora local)?
bool sameDay(DateTime a, DateTime b) {
  final x = a.toLocal(), y = b.toLocal();
  return x.year == y.year && x.month == y.month && x.day == y.day;
}

/// Un tamaño legible, como en la PC (`kyora/search/folders.py::human_size`): base 1024, un decimal y coma: `23,5 MB`.
String humanSize(int bytes) {
  if (bytes < 1024) return '$bytes B';
  const units = ['KB', 'MB', 'GB', 'TB'];
  var value = bytes / 1024.0;
  var unit = 0;
  while (value >= 1024 && unit < units.length - 1) {
    value /= 1024;
    unit++;
  }
  return '${value.toStringAsFixed(1).replaceAll('.', ',')} ${units[unit]}';
}

/// El nombre de un archivo apto para la ruta de Storage: solo letras, números, punto, guion y guion bajo (igual que la
/// PC, en `kyora/chat/service.py::safe_name`).
String safeName(String name) {
  String clean(String text) {
    var plain = text;
    const accents = {'á': 'a', 'é': 'e', 'í': 'i', 'ó': 'o', 'ú': 'u', 'ü': 'u', 'ñ': 'n',
        'Á': 'A', 'É': 'E', 'Í': 'I', 'Ó': 'O', 'Ú': 'U', 'Ü': 'U', 'Ñ': 'N'};
    accents.forEach((from, to) => plain = plain.replaceAll(from, to));
    return plain.replaceAll(RegExp(r'[^A-Za-z0-9._-]+'), '_').replaceAll(RegExp(r'^[._]+|[._]+$'), '');
  }

  final dot = name.lastIndexOf('.');
  var stem = clean(dot > 0 ? name.substring(0, dot) : name);
  final suffix = dot > 0 ? clean(name.substring(dot + 1)) : '';
  if (stem.isEmpty) stem = 'archivo';
  final room = suffix.isEmpty ? 120 : 100;
  if (stem.length > room) stem = stem.substring(stem.length - room);
  return suffix.isEmpty ? stem : '$stem.$suffix';
}

/// «0:07», «3:42» o «1:02:10».
String clock(Duration d) {
  final total = d.inSeconds < 0 ? 0 : d.inSeconds;
  final h = total ~/ 3600;
  final m = (total % 3600) ~/ 60;
  final s = total % 60;
  final two = s.toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$two' : '$m:$two';
}

/// Parte «Artista - Título» (como se llaman los videos de YouTube) por el primer « - » (también con raya larga). Sin ese
/// separador, o si un lado queda vacío, todo es el título y no hay artista.
({String? artist, String title}) splitArtistTitle(String name) {
  final text = name.trim();
  final match = RegExp(r'\s[-–—]\s').firstMatch(text);
  if (match == null) return (artist: null, title: text);
  final artist = text.substring(0, match.start).trim();
  final title = text.substring(match.end).trim();
  if (artist.isEmpty || title.isEmpty) return (artist: null, title: text);
  return (artist: artist, title: title);
}

/// La línea de abajo de una canción en la lista: «Artista • 4:21». Lo que no se sepa se omite.
String songLine({String? artist, Duration? duration}) {
  final a = artist?.trim() ?? '';
  return [if (a.isNotEmpty) a, if (duration != null && duration > Duration.zero) clock(duration)].join(' • ');
}

/// La clase de mensaje según el tipo del primer adjunto (la misma regla que `send_message` en el SQL).
String kindOfMime(String? mime) {
  final value = (mime ?? '').toLowerCase();
  if (value.isEmpty) return 'other';
  if (value.startsWith('image/')) return 'image';
  if (value.startsWith('audio/')) return 'audio';
  if (value.startsWith('video/')) return 'video';
  return 'file';
}
