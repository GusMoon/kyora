import 'dart:async';

import '../state/agenda_controller.dart';
import '../state/dock_controller.dart';
import '../state/player_controller.dart';
import '../state/system_controller.dart';
import '../state/weather_controller.dart';
import '../util/app_command.dart';
import 'voice_intent.dart';

/// Lo que Kyora contesta a un comando: el texto (se enseña y se dice en voz alta) y si se pudo hacer.
class VoiceReply {
  const VoiceReply(this.text, {this.ok = true});
  final String text;
  final bool ok;
}

/// Lo que se puede hacer por voz. Cada parte es opcional: sin ella, el comando contesta que no está disponible.
class VoiceTools {
  const VoiceTools({this.system, this.weather, this.player, this.agenda, this.dock});

  final SystemController? system;
  final WeatherController? weather;
  final PlayerController? player;
  final AgendaController? agenda;
  final DockController? dock;
}

const _months = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];
const _weekdays = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];

/// «las 9:05 de la mañana», «la 1:30 de la tarde».
String spokenClock(DateTime t) {
  final h12 = t.hour % 12 == 0 ? 12 : t.hour % 12;
  final part = t.hour < 6 ? 'de la madrugada' : (t.hour < 12 ? 'de la mañana' : (t.hour < 19 ? 'de la tarde' : 'de la noche'));
  return '${h12 == 1 ? 'la' : 'las'} $h12:${t.minute.toString().padLeft(2, '0')} $part';
}

/// «lunes 7 de diciembre».
String spokenDate(DateTime t) => '${_weekdays[t.weekday - 1]} ${t.day} de ${_months[t.month - 1]}';

/// «hoy», «mañana» o «el lunes 7 de diciembre».
String spokenDay(DateTime day, DateTime now) {
  final d = DateTime(day.year, day.month, day.day);
  final today = DateTime(now.year, now.month, now.day);
  final diff = d.difference(today).inDays;
  if (diff == 0) return 'hoy';
  if (diff == 1) return 'mañana';
  return 'el ${spokenDate(d)}';
}

String _gb(int bytes) => (bytes / (1024 * 1024 * 1024)).toStringAsFixed(1).replaceAll('.0', '');

/// Hace lo que se pidió por voz y dice qué hizo. Todo se resuelve en el teléfono, al instante (sin servidores ni IA).
class VoiceAssistant {
  VoiceAssistant(this.tools, {DateTime Function()? now}) : _now = now ?? DateTime.now;

  final VoiceTools tools;
  final DateTime Function() _now;

  /// Lo último que se hizo con la linterna (Android no deja leerla sin la cámara). Compartido: el asistente se vuelve a crear con la sesión.
  static bool _torch = false;

  /// Entiende lo que se oyó ([alternatives], de la más probable a la menos) y lo hace. [sections] son las secciones de Kyora (id → nombre) y
  /// [openSection] las abre (`null` = el inicio).
  Future<VoiceReply> handle(List<String> alternatives, {Map<String, String> sections = const {}, void Function(String? id)? openSection}) async {
    final heard = alternatives.where((a) => a.trim().isNotEmpty).toList();
    if (heard.isEmpty) return const VoiceReply('No te escuché.', ok: false);
    final now = _now();
    // la primera alternativa que se entienda; si ninguna, la más probable
    var intent = parseCommand(heard.first, now);
    for (final alt in heard.skip(1)) {
      if (intent is! Unknown) break;
      final next = parseCommand(alt, now);
      if (next is! Unknown) intent = next;
    }
    try {
      return await _do(intent, heard, now, sections, openSection);
    } catch (_) {
      return const VoiceReply('Algo falló al hacerlo.', ok: false);
    }
  }

  Future<VoiceReply> _do(VoiceIntent intent, List<String> heard, DateTime now, Map<String, String> sections, void Function(String?)? openSection) async {
    switch (intent) {
      case Cancel():
        return const VoiceReply('Va, nada.');
      case QueryTime(date: false):
        return VoiceReply('Son ${spokenClock(now)}.'.replaceFirst('Son la ', 'Es la '));
      case QueryTime(date: true):
        return VoiceReply('Hoy es ${spokenDate(now)} de ${now.year}.');
      case Torch(:final on):
        final system = tools.system;
        if (system == null) return const VoiceReply('No puedo usar la linterna.', ok: false);
        final want = on ?? !_torch;
        if (!await system.setTorch(want)) return const VoiceReply('No pude usar la linterna.', ok: false);
        _torch = want;
        return VoiceReply(want ? 'Linterna encendida.' : 'Linterna apagada.');
      case PowerOff():
        final system = tools.system;
        if (system == null) return const VoiceReply('No puedo apagar el teléfono.', ok: false);
        // una app no puede apagar el teléfono: se abre el menú de apagado (con él se apaga o se reinicia)
        if (await system.powerDialog()) return const VoiceReply('Te abro el menú de apagado: toca Apagar.');
        return const VoiceReply('Para eso activa el servicio de Kyora en Accesibilidad (Config → Gestos).', ok: false);
      case LockScreen():
        final system = tools.system;
        if (system != null && await system.lockScreen()) return const VoiceReply('Pantalla apagada.');
        return const VoiceReply('Para apagar la pantalla activa el servicio de Kyora en Accesibilidad (Config → Gestos).', ok: false);
      case QueryWeather():
        return _weather(now);
      case QueryStatus(:final kind):
        return _status(kind);
      case MusicControl(:final action):
        final player = tools.player;
        if (player == null) return const VoiceReply('La música no está disponible.', ok: false);
        if (!player.hasCurrent && action != MusicAction.shuffle) return const VoiceReply('No hay nada sonando: elige algo en Music.', ok: false);
        switch (action) {
          case MusicAction.pause:
            await player.pause();
            return const VoiceReply('En pausa.');
          case MusicAction.resume:
            await player.resume();
            return const VoiceReply('Sigue la música.');
          case MusicAction.next:
            await player.next();
            return const VoiceReply('La siguiente.');
          case MusicAction.previous:
            await player.previous();
            return const VoiceReply('La anterior.');
          case MusicAction.shuffle:
            await player.toggleShuffle();
            return VoiceReply(player.shuffle ? 'Aleatorio encendido.' : 'Aleatorio apagado.');
        }
      case CreateReminder(:final title, when: final spoken):
        final agenda = tools.agenda;
        if (agenda == null) return const VoiceReply('La agenda no está disponible.', ok: false);
        if (title.isEmpty) return const VoiceReply('¿Qué te recuerdo? Dilo así: «recuérdame llamar a mamá mañana a las 5».', ok: false);
        final at = spoken.isEmpty ? now.add(const Duration(hours: 1)) : spoken.resolve(now);
        if (!at.isAfter(now)) return const VoiceReply('Esa hora ya pasó.', ok: false);
        await agenda.addReminder(_capital(title), at);
        return VoiceReply('Te recuerdo «$title» ${spokenDay(at, now)} a ${spokenClock(at)}.');
      case CreateTask(:final title, when: final spoken):
        final agenda = tools.agenda;
        if (agenda == null) return const VoiceReply('La agenda no está disponible.', ok: false);
        if (title.isEmpty) return const VoiceReply('¿Qué anoto? Dilo así: «nueva tarea comprar pan».', ok: false);
        final due = spoken.hasDay ? spoken.resolve(now) : null;
        await agenda.addTask(_capital(title), due: due);
        return VoiceReply(due == null ? 'Anotado: «$title».' : 'Anotado: «$title» para ${spokenDay(due, now)}.');
      case OpenSection(:final id):
        if (openSection == null) return const VoiceReply('Aquí no puedo cambiar de sección.', ok: false);
        if (id == null) {
          openSection(null);
          return const VoiceReply('Al inicio.');
        }
        final label = sections[id];
        if (label == null) return const VoiceReply('Esa sección no está.', ok: false);
        openSection(id);
        return VoiceReply('Abriendo $label.');
      case OpenApp():
        final dock = tools.dock;
        if (dock == null) return const VoiceReply('No puedo abrir apps.', ok: false);
        if (!dock.loaded) await dock.refresh();
        final match = matchAppCommand(heard, dock.installed);
        if (match == null) return VoiceReply('No encontré la app «${intent.target}».', ok: false);
        if (!await dock.launch(match.app.package)) return VoiceReply('No pude abrir ${match.app.label}.', ok: false);
        return VoiceReply('Abriendo ${match.app.label}.');
      case Unknown(:final text):
        return VoiceReply(text.isEmpty ? 'No te escuché.' : 'No sé hacer «$text» todavía.', ok: false);
    }
  }

  String _capital(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

  Future<VoiceReply> _weather(DateTime now) async {
    final weather = tools.weather;
    if (weather == null || weather.city == null) return const VoiceReply('No tengo ciudad para el clima: elígela en Config → Clima.', ok: false);
    try {
      await weather.refresh().timeout(const Duration(seconds: 4));
    } catch (_) {
      // sin conexión: lo último que se supo
    }
    final w = weather.weather;
    if (w == null) return VoiceReply('No pude saber el clima de ${weather.city}.', ok: false);
    final parts = <String>['En ${w.city}: ${w.temperature.round()} grados, ${w.label.toLowerCase()}'];
    if (w.high != null && w.low != null) parts.add('máxima de ${w.high!.round()} y mínima de ${w.low!.round()}');
    var text = '${parts.join('; ')}.';
    final time = w.time;
    if (weather.stale && time != null) {
      final minutes = now.difference(time).inMinutes;
      text += minutes < 60 ? ' Sin conexión: es de hace $minutes minutos.' : ' Sin conexión: es de hace ${minutes ~/ 60} horas.';
    }
    return VoiceReply(text);
  }

  Future<VoiceReply> _status(StatusKind kind) async {
    final system = tools.system;
    if (system == null) return const VoiceReply('No puedo leer el estado del teléfono.', ok: false);
    await system.refresh();
    final s = system.stats;
    if (s == null) return const VoiceReply('No pude leer el estado del teléfono.', ok: false);
    String battery() => s.battery == null
        ? 'batería desconocida'
        : 'batería al ${s.battery} por ciento${s.charging ? ', cargando' : ''}${s.batteryTemp == null ? '' : ', a ${s.batteryTemp!.round()} grados'}';
    String wifi() => s.wifiConnected
        ? 'Wi-Fi conectado${s.ssid == null ? '' : ' a ${s.ssid}'}${s.wifiLevel == null ? '' : ', señal ${s.wifiLevel} de 4'}'
        : (s.wifi == true ? 'Wi-Fi encendido pero sin conectar' : 'Wi-Fi apagado');
    String data() => s.mobileData == true
        ? 'datos móviles en uso${s.carrier == null ? '' : ' con ${s.carrier}'}'
        : 'datos móviles sin usar${s.carrier == null ? '' : ' (${s.carrier}${s.cellLevel == null ? '' : ', señal ${s.cellLevel} de 4'})'}';
    String bt() => s.bluetooth == null ? 'Bluetooth desconocido' : (s.bluetooth! ? 'Bluetooth encendido' : 'Bluetooth apagado');
    String ram() => s.ramUsed == null ? 'memoria desconocida' : 'memoria al ${(s.ramUsed! * 100).round()} por ciento';
    String storage() => s.storageFree == null || s.storageTotal == null
        ? 'almacenamiento desconocido'
        : '${_gb(s.storageFree!)} gigas libres de ${_gb(s.storageTotal!)}';
    final text = switch (kind) {
      StatusKind.battery => battery(),
      StatusKind.wifi => wifi(),
      StatusKind.data => data(),
      StatusKind.bluetooth => bt(),
      StatusKind.ram => ram(),
      StatusKind.storage => storage(),
      StatusKind.all => [battery(), wifi(), data(), bt(), ram(), storage()].join('; '),
    };
    return VoiceReply('${_capital(text)}.');
  }
}
