import '../util/app_command.dart';
import 'spanish_time.dart';

/// Lo que se le pidió a Kyora por voz. Lo saca [parseCommand] de lo que se oyó (en el teléfono, al instante) y lo hace `VoiceAssistant`.
sealed class VoiceIntent {
  const VoiceIntent();
}

/// «Nada», «cancela».
class Cancel extends VoiceIntent {
  const Cancel();
}

/// «¿Qué hora es?» / «¿Qué día es hoy?»
class QueryTime extends VoiceIntent {
  const QueryTime({this.date = false});
  final bool date;
}

/// «Prende la linterna» (`on: true`), «apágala» (`false`) o solo «linterna» (`null`: la cambia).
class Torch extends VoiceIntent {
  const Torch(this.on);
  final bool? on;
}

/// «Apaga el celular»: una app no puede apagarlo; se bloquea la pantalla y se abre el menú de apagado.
class PowerOff extends VoiceIntent {
  const PowerOff();
}

/// «Bloquea / apaga la pantalla».
class LockScreen extends VoiceIntent {
  const LockScreen();
}

/// «¿Qué clima hace?»
class QueryWeather extends VoiceIntent {
  const QueryWeather();
}

enum StatusKind { all, battery, wifi, data, bluetooth, ram, storage }

/// «¿Cuánta batería tengo?», «¿cómo está el celular?»…
class QueryStatus extends VoiceIntent {
  const QueryStatus(this.kind);
  final StatusKind kind;
}

enum MusicAction { pause, resume, next, previous, shuffle }

class MusicControl extends VoiceIntent {
  const MusicControl(this.action);
  final MusicAction action;
}

/// «Recuérdame … mañana a las 9».
class CreateReminder extends VoiceIntent {
  const CreateReminder(this.title, this.when);
  final String title;
  final SpokenWhen when;
}

/// «Anota / nueva tarea … (para el viernes)».
class CreateTask extends VoiceIntent {
  const CreateTask(this.title, this.when);
  final String title;
  final SpokenWhen when;
}

/// «Abre el calendario»: una sección de Kyora (`null` = el inicio).
class OpenSection extends VoiceIntent {
  const OpenSection(this.id);
  final String? id;
}

/// «Abre WhatsApp»: una app del teléfono (lo que se dijo, ya sin el verbo).
class OpenApp extends VoiceIntent {
  const OpenApp(this.target);
  final String target;
}

class Unknown extends VoiceIntent {
  const Unknown(this.text);
  final String text;
}

// ---------------------------------------------------------------------------------------------------------------------------------------

const _wake = ['oye kyora', 'oye kiora', 'oye kora', 'hey kyora', 'ok kyora', 'kyora', 'kiora', 'oye kyra', 'oye kira', 'kyra', 'kira'];

/// [text] normalizado y sin el nombre de Kyora delante ni «por favor».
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

final _musicPause = RegExp(r'^(pausa|pausar|pausala|pon pausa|pausa la musica|para la musica|deten la musica|stop|calla la musica|quita la musica|apaga la musica)$');
final _musicResume = RegExp(r'^(continua|continuar|reanuda|reanudar|sigue|play|dale play|quita la pausa|continua la musica|reanuda la musica|sigue la musica|pon musica|pon la musica|ponme musica)$');
final _musicNext = RegExp(r'^(siguiente|la siguiente|siguiente cancion|otra cancion|salta|salta la cancion|cambia de cancion|cambia la cancion|la que sigue|pasa la cancion)$');
final _musicPrev = RegExp(r'^(anterior|la anterior|cancion anterior|regresa la cancion|la de antes|pon la anterior)$');
final _musicShuffle = RegExp(r'^(aleatorio|modo aleatorio|mezcla|mezcla la musica|revuelve|shuffle|en aleatorio|pon aleatorio)$');

const _phone = r'(el )?(celular|telefono|cel|movil|telefono movil)';
final _torch = RegExp(r'\b(linterna|lampara|foco|flash)\b');
final _on = RegExp(r'\b(prende|prendela|prender|enciende|enciendela|encender|activa|activala|activar|pon|ponme|abre)\b');
final _off = RegExp(r'\b(apaga|apagala|apagar|desactiva|desactivala|quita|quitala|cierra)\b');

/// Las secciones de Kyora por cómo se dicen (`null` = el inicio).
const sectionWords = <String, String?>{
  'inicio': null, 'el inicio': null, 'home': null, 'la pantalla principal': null,
  'calendario': 'calendar', 'el calendario': 'calendar', 'calendar': 'calendar', 'agenda': 'calendar', 'la agenda': 'calendar', 'mi agenda': 'calendar',
  'notas': 'notes', 'las notas': 'notes', 'mis notas': 'notes', 'notes': 'notes',
  'musica': 'music', 'la musica': 'music', 'music': 'music', 'mi musica': 'music',
  'servidor': 'server', 'el servidor': 'server', 'server': 'server', 'archivos': 'server', 'los archivos': 'server', 'mis archivos': 'server', 'la nube': 'server',
  'chat': 'chat', 'el chat': 'chat', 'claude': 'chat', 'contactos': 'chat', 'los contactos': 'chat', 'mis contactos': 'chat',
  'configuracion': 'config', 'la configuracion': 'config', 'config': 'config', 'ajustes': 'config', 'los ajustes': 'config',
};

const _openVerbs = [
  'quiero abrir', 'puedes abrir', 'me abres', 'entra a', 'entra en', 'ir a', 've a', 'vete a', 'llevame a', 'abreme', 'abrime', 'abrir', 'abre',
  'abra', 'iniciar', 'inicia', 'lanza', 'ejecuta', 'muestrame', 'muestra', 'ensename', 'open',
];

/// Lo que se pidió en [heard] (lo que oyó el reconocedor), respecto a [now] para las fechas.
VoiceIntent parseCommand(String heard, DateTime now) {
  final t = stripWake(heard);
  if (t.isEmpty) return const Unknown('');

  if (RegExp(r'^(nada|cancelar|cancela|cancelalo|olvidalo|olvida|ninguno|no gracias|dejalo)$').hasMatch(t)) return const Cancel();

  // crear: recordatorios y tareas
  final reminder = _after(t, [
    'recuerdame', 'recordarme', 'me recuerdas', 'ponme un recordatorio', 'pon un recordatorio', 'crea un recordatorio', 'haz un recordatorio',
    'agrega un recordatorio', 'nuevo recordatorio', 'un recordatorio', 'recordatorio', 'avisame', 'me avisas',
  ]);
  if (reminder != null) {
    final when = parseSpokenWhen(_dropLeading(reminder, const ['de', 'para', 'que']), now);
    return CreateReminder(_dropLeading(when.rest, const ['de', 'para', 'que']), when);
  }
  final task = _after(t, [
    'crea una tarea', 'agrega una tarea', 'anade una tarea', 'nueva tarea', 'anota una tarea', 'pon una tarea', 'una tarea', 'tarea', 'anota',
    'apunta', 'agrega a mis pendientes', 'tengo pendiente',
  ]);
  if (task != null) {
    final when = parseSpokenWhen(_dropLeading(task, const ['de', 'para', 'que']), now);
    return CreateTask(_dropLeading(when.rest, const ['de', 'para', 'que']), when);
  }

  // la hora y la fecha
  if (RegExp(r'\b(que hora es|que horas son|dime la hora|me dices la hora|me das la hora)\b').hasMatch(t) || t == 'la hora' || t == 'hora') {
    return const QueryTime();
  }
  if (RegExp(r'\b(que dia es|que fecha es|a que estamos|la fecha de hoy|que dia es hoy|dime la fecha)\b').hasMatch(t) || t == 'la fecha' || t == 'fecha') {
    return const QueryTime(date: true);
  }

  // la linterna
  if (_torch.hasMatch(t)) {
    if (_off.hasMatch(t)) return const Torch(false);
    if (_on.hasMatch(t)) return const Torch(true);
    return const Torch(null);
  }

  // los mandos de la música (frases cortas y cerradas)
  if (_musicPause.hasMatch(t)) return const MusicControl(MusicAction.pause);
  if (_musicResume.hasMatch(t)) return const MusicControl(MusicAction.resume);
  if (_musicNext.hasMatch(t)) return const MusicControl(MusicAction.next);
  if (_musicPrev.hasMatch(t)) return const MusicControl(MusicAction.previous);
  if (_musicShuffle.hasMatch(t)) return const MusicControl(MusicAction.shuffle);

  // apagar el teléfono y la pantalla
  if (RegExp('\\b(apaga|apagar|apagame|reinicia|reiniciar) $_phone\\b').hasMatch(t) || RegExp(r'^(apagate|apagalo|apaga todo)$').hasMatch(t)) {
    return const PowerOff();
  }
  if (RegExp(r'\b(apaga|apagar|bloquea|bloquear) (la )?pantalla\b').hasMatch(t) || RegExp('^(bloquea|bloquear) $_phone\$').hasMatch(t)) {
    return const LockScreen();
  }

  // el clima
  if (RegExp(r'\b(clima|que tiempo hace|como esta el tiempo|el tiempo hoy|temperatura|va a llover|llueve|hace frio|hace calor|pronostico)\b').hasMatch(t)) {
    return const QueryWeather();
  }

  // el estado del teléfono
  if (RegExp(r'\b(bateria|pila|carga)\b').hasMatch(t) && !t.startsWith('abre')) return const QueryStatus(StatusKind.battery);
  if (RegExp(r'\b(wifi|wi fi|wai fai|guaifai|internet|red)\b').hasMatch(t) && !t.startsWith('abre')) return const QueryStatus(StatusKind.wifi);
  if (RegExp(r'\b(datos|datos moviles|senal|cobertura)\b').hasMatch(t)) return const QueryStatus(StatusKind.data);
  if (RegExp(r'\b(bluetooth|blutut|audifonos|auriculares)\b').hasMatch(t) && !t.startsWith('abre')) return const QueryStatus(StatusKind.bluetooth);
  if (RegExp(r'\b(ram|memoria)\b').hasMatch(t)) return const QueryStatus(StatusKind.ram);
  if (RegExp(r'\b(almacenamiento|espacio libre|espacio|cuanto espacio)\b').hasMatch(t)) return const QueryStatus(StatusKind.storage);
  if (RegExp('\\b(estado|como esta|como va) (del |el )?(celular|telefono|cel|movil|sistema)\\b').hasMatch(t) || RegExp(r'^(estado|estado del sistema|diagnostico)$').hasMatch(t)) {
    return const QueryStatus(StatusKind.all);
  }

  // abrir: una sección de Kyora o una app
  final open = _after(t, _openVerbs);
  final target = open ?? t;
  final section = sectionWords[target] ?? sectionWords[_dropLeading(target, const ['la seccion de', 'la seccion', 'seccion'])];
  if (sectionWords.containsKey(target) || section != null) return OpenSection(section);
  if (open != null && open.isNotEmpty) return OpenApp(commandTarget(open));

  return Unknown(t);
}
