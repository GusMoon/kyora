import '../util/agenda.dart' show AgendaKind;
import '../util/app_command.dart';
import 'spanish_time.dart';
import 'voice_commands.dart';

/// Lo que se le pidió a Kyra por voz (ronda 18). Lo saca [parseCommand] de lo que se oyó y lo hace `KyraAssistant`.
sealed class VoiceIntent {
  const VoiceIntent();

  /// La capacidad que hace falta tener encendida (Configuración → Voz → Comandos), o `null` si siempre vale.
  VoiceSkill? get skill;
}

/// «Abre …»: una app, una función de Kyra, una ficha de Configuración o una página. Qué es lo decide el asistente (con lo que haya).
class OpenTarget extends VoiceIntent {
  const OpenTarget(this.target);
  final String target;
  @override
  VoiceSkill? get skill => null;
}

class OpenWeb extends VoiceIntent {
  const OpenWeb(this.url, this.spoken);
  final Uri url;

  /// Cómo se dice (para contestar: «Abriendo youtube.com»).
  final String spoken;
  @override
  VoiceSkill get skill => VoiceSkill.web;
}

/// Los sitios en los que se puede buscar directamente («busca en YouTube …»).
enum SearchSite {
  youtube('YouTube', 'https://www.youtube.com/results?search_query='),
  maps('Maps', 'https://www.google.com/maps/search/'),
  wikipedia('Wikipedia', 'https://es.wikipedia.org/w/index.php?search='),
  amazon('Amazon', 'https://www.amazon.com.mx/s?k='),
  mercadolibre('Mercado Libre', 'https://listado.mercadolibre.com.mx/');

  const SearchSite(this.label, this.prefix);
  final String label;
  final String prefix;

  Uri query(String q) => Uri.parse('$prefix${Uri.encodeComponent(q)}');

  static SearchSite? named(String words) => switch (words) {
    'youtube' || 'yutub' || 'you tube' => SearchSite.youtube,
    'maps' || 'mapas' || 'google maps' || 'el mapa' || 'mapa' => SearchSite.maps,
    'wikipedia' => SearchSite.wikipedia,
    'amazon' => SearchSite.amazon,
    'mercado libre' || 'mercadolibre' => SearchSite.mercadolibre,
    _ => null,
  };
}

class WebSearch extends VoiceIntent {
  const WebSearch(this.query, {this.site});
  final String query;
  final SearchSite? site;
  @override
  VoiceSkill get skill => VoiceSkill.search;
}

/// «Busca la app …»: la lista de apps con eso en el buscador.
class FindApp extends VoiceIntent {
  const FindApp(this.query);
  final String query;
  @override
  VoiceSkill get skill => VoiceSkill.apps;
}

/// Crear un recordatorio, una tarea, un evento o un hábito.
class CreateItem extends VoiceIntent {
  const CreateItem(this.kind, this.title, this.when);
  final AgendaKind kind;
  final String title;
  final SpokenWhen when;
  @override
  VoiceSkill get skill => VoiceSkill.agenda;
}

/// Cambiar de fecha u hora algo de la agenda («mueve dentista al lunes»).
class MoveItem extends VoiceIntent {
  const MoveItem(this.target, this.when, {this.kind});
  final String target;
  final SpokenWhen when;
  final AgendaKind? kind;
  @override
  VoiceSkill get skill => VoiceSkill.agenda;
}

/// Marcar como hecho («marca pagar la luz como hecha»).
class CompleteItem extends VoiceIntent {
  const CompleteItem(this.target, {this.kind});
  final String target;
  final AgendaKind? kind;
  @override
  VoiceSkill get skill => VoiceSkill.agenda;
}

class DeleteItem extends VoiceIntent {
  const DeleteItem(this.target, {this.kind});
  final String target;
  final AgendaKind? kind;
  @override
  VoiceSkill get skill => VoiceSkill.agenda;
}

/// «¿Qué tengo mañana?»
class QueryAgenda extends VoiceIntent {
  const QueryAgenda(this.when);
  final SpokenWhen when;
  @override
  VoiceSkill get skill => VoiceSkill.info;
}

enum MusicAction { pause, resume, next, previous, shuffle }

class MusicControl extends VoiceIntent {
  const MusicControl(this.action);
  final MusicAction action;
  @override
  VoiceSkill get skill => VoiceSkill.music;
}

/// «Pon …» / «Reproduce …»: [query] vacío es «pon música» (todo, al azar).
class PlayMusic extends VoiceIntent {
  const PlayMusic(this.query);
  final String query;
  @override
  VoiceSkill get skill => VoiceSkill.music;
}

class QueryBattery extends VoiceIntent {
  const QueryBattery();
  @override
  VoiceSkill get skill => VoiceSkill.system;
}

class QueryTime extends VoiceIntent {
  const QueryTime({this.date = false});
  final bool date;
  @override
  VoiceSkill get skill => VoiceSkill.info;
}

enum SystemKind { wifi, bluetooth, data, lock }

class SystemAction extends VoiceIntent {
  const SystemAction(this.kind);
  final SystemKind kind;
  @override
  VoiceSkill get skill => VoiceSkill.system;
}

/// «Nada», «cancela».
class Cancel extends VoiceIntent {
  const Cancel();
  @override
  VoiceSkill? get skill => null;
}

class Unknown extends VoiceIntent {
  const Unknown(this.text);
  final String text;
  @override
  VoiceSkill? get skill => null;
}

// ---------------------------------------------------------------------------------------------------------------------------------------

const _wake = ['oye kyra', 'oye kira', 'oye quira', 'hey kira', 'hey kyra', 'ok kira', 'kyra', 'kira', 'quira', 'kaira', 'kiara'];

/// [text] normalizado y sin el nombre de Kyra delante ni «por favor».
String stripWake(String text) {
  var t = normalizeSpeech(text).replaceAll(RegExp(r'\bpor favor\b'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  for (final w in _wake) {
    if (t == w) return '';
    if (t.startsWith('$w ')) {
      t = t.substring(w.length + 1).trim();
      break;
    }
  }
  return t;
}

/// Si [t] empieza por una de [prefixes] (de la más larga a la más corta), lo que sigue; si no, `null`.
String? _after(String t, List<String> prefixes) {
  final sorted = [...prefixes]..sort((a, b) => b.length.compareTo(a.length));
  for (final p in sorted) {
    if (t == p) return '';
    if (t.startsWith('$p ')) return t.substring(p.length + 1).trim();
  }
  return null;
}

String _dropLeading(String t, List<String> words) {
  var s = t;
  for (var changed = true; changed;) {
    changed = false;
    for (final w in words) {
      if (s.startsWith('$w ')) {
        s = s.substring(w.length + 1).trim();
        changed = true;
      }
    }
  }
  return s;
}

const _kindWords = {
  'la tarea': AgendaKind.task,
  'tarea': AgendaKind.task,
  'el evento': AgendaKind.event,
  'evento': AgendaKind.event,
  'la cita': AgendaKind.event,
  'el recordatorio': AgendaKind.reminder,
  'recordatorio': AgendaKind.reminder,
  'el habito': AgendaKind.habit,
  'habito': AgendaKind.habit,
};

({String target, AgendaKind? kind}) _kindOf(String t) {
  for (final e in _kindWords.entries) {
    if (t.startsWith('${e.key} ')) return (target: _dropLeading(t.substring(e.key.length + 1).trim(), const ['de', 'del', 'que']), kind: e.value);
  }
  return (target: _dropLeading(t, const ['el', 'la', 'lo', 'los', 'las', 'mi']), kind: null);
}

final _musicPause = RegExp(r'^(pausa|pausar|pausala|pon pausa|pausa la musica|para la musica|para|deten la musica|deten|detener|stop|silencio|calla la musica|quita la musica|apaga la musica)$');
final _musicResume = RegExp(r'^(continua|continuar|reanuda|reanudar|sigue|play|dale play|reproduce|reproducir|quita la pausa|continua la musica|reanuda la musica|sigue la musica)$');
final _musicNext = RegExp(r'^(siguiente|la siguiente|siguiente cancion|otra cancion|otra|salta|saltar|salta la cancion|cambia de cancion|cambia la cancion|la que sigue|adelanta|pasa la cancion)$');
final _musicPrev = RegExp(r'^(anterior|la anterior|cancion anterior|regresa|regresa la cancion|la de antes|vuelve a la anterior|pon la anterior)$');
final _musicShuffle = RegExp(r'^(aleatorio|modo aleatorio|mezcla|mezclar|revuelve|shuffle|en aleatorio|pon aleatorio)$');

const _tlds = 'com|net|org|io|app|dev|mx|es|tv|co|ai|me|edu|gob|info';
final _domain = RegExp('^([a-z0-9 ]+?)[ .]($_tlds)(?:[ .](mx|es|ar|co|us|uk))?\$');

/// Si [target] es una dirección dicha («youtube punto com», «google com mx»), su URL.
Uri? spokenUrl(String target) {
  final t = target.replaceAll(' punto ', '.').replaceAll(RegExp(r'^(www|w w w) '), '').trim();
  final m = _domain.firstMatch(t);
  if (m == null) return null;
  final host = m[1]!.replaceAll(' ', '').replaceAll('.', '');
  if (host.isEmpty) return null;
  final cc = m[3];
  return Uri.parse('https://$host.${m[2]}${cc == null ? '' : '.$cc'}');
}

const _openVerbs = [
  'quiero abrir', 'puedes abrir', 'me abres', 'entra a', 'entra en', 'ir a', 've a', 'llevame a', 'abreme', 'abrime', 'abrir', 'abre', 'abra',
  'iniciar', 'inicia', 'lanzar', 'lanza', 'ejecutar', 'ejecuta', 'muestrame', 'muestra', 'ensename', 'open',
];

/// Lo que se pidió en [heard] (lo que oyó el reconocedor), respecto a [now] para las fechas.
VoiceIntent parseCommand(String heard, DateTime now) {
  final t = stripWake(heard);
  if (t.isEmpty) return const Unknown('');

  // cancelar
  if (RegExp(r'^(nada|cancelar|cancela|cancelalo|olvidalo|olvida|ninguno|ninguna|no gracias|dejalo)$').hasMatch(t)) return const Cancel();

  // la hora y la fecha
  if (RegExp(r'^(que hora es|que horas son|dime la hora|la hora|me dices la hora|me das la hora|sabes que hora es)$').hasMatch(t)) return const QueryTime();
  if (RegExp(r'\b(que dia es|que fecha es|a que estamos|que dia es hoy|la fecha de hoy)\b').hasMatch(t)) return const QueryTime(date: true);

  // los mandos de la música (frases cortas y cerradas)
  if (_musicPause.hasMatch(t)) return const MusicControl(MusicAction.pause);
  if (_musicResume.hasMatch(t)) return const MusicControl(MusicAction.resume);
  if (_musicNext.hasMatch(t)) return const MusicControl(MusicAction.next);
  if (_musicPrev.hasMatch(t)) return const MusicControl(MusicAction.previous);
  if (_musicShuffle.hasMatch(t)) return const MusicControl(MusicAction.shuffle);

  // crear: recordatorios, tareas, eventos y hábitos
  final reminder = _after(t, [
    'recuerdame', 'recordarme', 'me recuerdas', 'ponme un recordatorio', 'pon un recordatorio', 'crea un recordatorio', 'haz un recordatorio',
    'agrega un recordatorio', 'nuevo recordatorio', 'un recordatorio', 'recordatorio', 'avisame', 'me avisas',
  ]);
  if (reminder != null) {
    final when = parseSpokenWhen(_dropLeading(reminder, const ['de', 'para', 'que']), now);
    return CreateItem(AgendaKind.reminder, _dropLeading(when.rest, const ['de', 'para', 'que']), when);
  }
  final habit = _after(t, ['crea un habito', 'nuevo habito', 'agrega un habito', 'anade un habito', 'pon un habito', 'un habito']);
  if (habit != null) {
    final when = parseSpokenWhen(_dropLeading(habit, const ['de', 'para', 'que']), now);
    return CreateItem(AgendaKind.habit, _dropLeading(when.rest, const ['de', 'para']), when);
  }
  final event = _after(t, [
    'agenda', 'agendame', 'agendar', 'crea un evento', 'nuevo evento', 'agrega un evento', 'pon un evento', 'un evento', 'programa', 'programame',
    'anota en el calendario', 'agrega al calendario', 'pon en el calendario', 'apunta en el calendario', 'tengo una cita', 'tengo cita', 'hazme una cita',
  ]);
  if (event != null) {
    final when = parseSpokenWhen(_dropLeading(event, const ['de', 'para', 'que', 'una', 'un']), now);
    return CreateItem(AgendaKind.event, _dropLeading(when.rest, const ['de', 'para', 'que', 'con']), when);
  }

  final task = _after(t, [
    'crea una tarea', 'agrega una tarea', 'anade una tarea', 'nueva tarea', 'anota una tarea', 'pon una tarea', 'haz una tarea', 'una tarea',
    'tarea', 'anota', 'apunta', 'agrega a mis pendientes', 'tengo pendiente',
  ]);
  if (task != null) {
    final when = parseSpokenWhen(_dropLeading(task, const ['de', 'para', 'que']), now);
    return CreateItem(AgendaKind.task, _dropLeading(when.rest, const ['de', 'para', 'que']), when);
  }
  // editar: mover, marcar como hecho y borrar
  final move = _after(t, ['mueve', 'muevelo', 'cambia', 'pasa', 'reprograma', 'recorre', 'pospon', 'aplaza', 'cambia la fecha de', 'cambia la hora de']);
  if (move != null) {
    final when = parseSpokenWhen(move, now);
    if (!when.isEmpty) {
      final k = _kindOf(when.rest);
      return MoveItem(k.target, when, kind: k.kind);
    }
  }
  final done = RegExp(r'^marca (.+?) como (hecha|hecho|completada|completado|terminada|terminado|lista|listo|realizada|realizado)$').firstMatch(t);
  if (done != null) {
    final k = _kindOf(done[1]!);
    return CompleteItem(k.target, kind: k.kind);
  }
  final finished = _after(t, ['ya hice', 'ya termine', 'termine', 'complete', 'acabe', 'ya acabe', 'ya cumpli', 'tacha']);
  if (finished != null && finished.isNotEmpty) {
    final k = _kindOf(finished);
    return CompleteItem(k.target, kind: k.kind);
  }
  final delete = _after(t, ['borra', 'borrar', 'elimina', 'eliminar', 'quita', 'cancela', 'cancelar']);
  if (delete != null && delete.isNotEmpty) {
    final k = _kindOf(delete);
    return DeleteItem(k.target, kind: k.kind);
  }

  // la agenda
  if (RegExp(r'\b(que tengo|que hay en mi agenda|mi agenda|tengo algo|que pendientes|mis pendientes|que me toca|que tengo que hacer)\b').hasMatch(t)) {
    return QueryAgenda(parseSpokenWhen(t, now));
  }

  // buscar
  final findApp = _after(t, ['busca la app', 'busca la aplicacion', 'busca app', 'encuentra la app', 'encuentra la aplicacion', 'buscar la app']);
  if (findApp != null) return FindApp(_dropLeading(findApp, const ['de', 'del']));
  final search = _after(t, ['busca en internet', 'busca en google', 'buscar en internet', 'buscar en google', 'busca en la web', 'googlea', 'investiga', 'busca', 'buscar', 'search']);
  if (search != null && search.isNotEmpty) {
    // «busca en YouTube …» / «busca … en YouTube»
    final lead = RegExp(r'^en (youtube|yutub|maps|mapas|google maps|el mapa|wikipedia|amazon|mercado libre|mercadolibre) (.+)$').firstMatch(search);
    if (lead != null) return WebSearch(lead[2]!, site: SearchSite.named(lead[1]!));
    final tail = RegExp(r'^(.+) en (youtube|yutub|maps|mapas|google maps|el mapa|wikipedia|amazon|mercado libre|mercadolibre)$').firstMatch(search);
    if (tail != null) return WebSearch(tail[1]!, site: SearchSite.named(tail[2]!));
    return WebSearch(_dropLeading(search, const ['que es', 'sobre']));
  }

  // el teléfono
  if (RegExp(r'\b(apaga|bloquea|apagar|bloquear) (la )?pantalla\b').hasMatch(t)) return const SystemAction(SystemKind.lock);
  if (RegExp(r'\b(wifi|wi fi|wai fai|guaifai)\b').hasMatch(t)) return const SystemAction(SystemKind.wifi);
  if (t.contains('bluetooth') || t.contains('blutut')) return const SystemAction(SystemKind.bluetooth);
  if (t.contains('datos moviles') || t.contains('datos del celular')) return const SystemAction(SystemKind.data);
  if (RegExp(r'\bbateria\b').hasMatch(t)) return const QueryBattery();

  // la música: «pon …», «reproduce …»
  final play = _after(t, ['quiero escuchar', 'pon musica de', 'ponme musica de', 'reproduce', 'reproducir', 'ponme', 'pon', 'toca', 'escuchar', 'play']);
  if (play != null) {
    final q = _dropLeading(play, const ['la cancion', 'cancion', 'el album', 'album', 'canciones de', 'musica de', 'algo de', 'de', 'la', 'el', 'a', 'mi']);
    if (RegExp(r'^(musica|la musica|algo|una cancion|cualquier cosa|musica aleatoria|lo que sea|mi musica)?$').hasMatch(q)) return const PlayMusic('');
    return PlayMusic(q);
  }

  // abrir
  final open = _after(t, _openVerbs);
  if (open != null && open.isNotEmpty) {
    final web = RegExp(r'^(?:la pagina|el sitio|la web|el sitio web|la pagina web) (?:de |del )?(.+)$').firstMatch(open);
    if (web != null) {
      final url = spokenUrl(web[1]!) ?? Uri.parse('https://www.${web[1]!.replaceAll(' ', '')}.com');
      return OpenWeb(url, url.host);
    }
    final url = spokenUrl(open);
    if (url != null) return OpenWeb(url, url.host);
    return OpenTarget(commandTarget(open));
  }
  final url = spokenUrl(t);
  if (url != null) return OpenWeb(url, url.host);

  return Unknown(t);
}
