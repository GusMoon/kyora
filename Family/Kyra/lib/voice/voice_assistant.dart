import 'dart:async';

import '../data/installed_apps.dart';
import '../models/event.dart';
import '../models/reminder.dart';
import '../models/task.dart';
import '../models/track.dart';
import '../state/event_controller.dart';
import '../state/habit_controller.dart';
import '../state/local_music_controller.dart';
import '../state/player_controller.dart';
import '../state/reminder_controller.dart';
import '../state/system_controller.dart';
import '../state/task_controller.dart';
import '../util/agenda.dart' show AgendaKind;
import '../util/app_command.dart';
import 'spanish_time.dart';
import 'voice_commands.dart';
import 'voice_intent.dart';

/// Lo que contesta Kyra a un comando: lo que dice (y se ve), si salió bien y, si hace falta, **lo que hará si le dicen «sí»** ([confirm]).
/// Con [after] (abrir una app, una sección, una página) el panel de voz lo enseña un momento, lo hace y se cierra. [headline] es lo que se ve
/// en grande (el nombre de la app que se abre…).
class VoiceReply {
  const VoiceReply(this.text, {this.ok = true, this.confirm, this.after, this.headline});

  const VoiceReply.fail(this.text) : ok = false, confirm = null, after = null, headline = null;

  final String text;
  final bool ok;
  final Future<VoiceReply> Function()? confirm;
  final FutureOr<void> Function()? after;
  final String? headline;

  /// El panel se cierra en cuanto se haga [after].
  bool get leave => after != null;
}

/// Lo que la pantalla le deja hacer al asistente (lo da `SectionHost`): las apps, abrir una, la lista de apps con un buscador, las secciones
/// de Kyra, la Configuración y abrir una página.
class VoiceUi {
  const VoiceUi({
    required this.apps,
    required this.launch,
    required this.showApps,
    required this.sections,
    required this.openSection,
    required this.openSettings,
    required this.openUrl,
  });

  final List<InstalledApp> Function() apps;
  final Future<bool> Function(String package) launch;
  final void Function(String query) showApps;

  /// Las secciones que hay (su `id` y su nombre).
  final List<({String id, String label})> Function() sections;
  final void Function(String id) openSection;

  /// Abre la Configuración (en la ficha [tile], o `null` para la de siempre).
  final void Function(String? tile) openSettings;
  final Future<bool> Function(Uri url) openUrl;
}

/// Lo de la cuenta que puede usar el asistente (lo da `AuthGate`). Lo que falte, no se puede pedir.
class VoiceServices {
  const VoiceServices({this.tasks, this.reminders, this.events, this.habits, this.player, this.local, this.system, this.now = DateTime.now});

  final Future<TaskController>? tasks;
  final Future<ReminderController>? reminders;
  final Future<EventController>? events;
  final Future<HabitController>? habits;
  final PlayerController? player;
  final LocalMusicController? local;
  final SystemController? system;
  final DateTime Function() now;
}

/// Las fichas de Configuración que se abren por su nombre («abre la configuración de voz»).
const settingsTiles = {
  'voz': 'voice',
  'la voz': 'voice',
  'comandos': 'voice',
  'fondo': 'wallpaper',
  'fondo de pantalla': 'wallpaper',
  'el fondo': 'wallpaper',
  'clima': 'weather',
  'el clima': 'weather',
  'cuenta': 'account',
  'mi cuenta': 'account',
  'apps rapidas': 'quick-apps',
  'aplicaciones rapidas': 'quick-apps',
  'gestos': 'gestures',
  'servidor': 'server',
  'pantalla de inicio': 'launcher',
  'launcher': 'launcher',
  'usuarios': 'users',
  'vault': 'vault',
  'musica': 'music',
};

/// Otros nombres de las secciones.
const sectionAliases = {
  'inicio': 'home',
  'home': 'home',
  'pantalla principal': 'home',
  'calendario': 'home',
  'agenda': 'home',
  'musica': 'music',
  'canciones': 'music',
  'mi musica': 'music',
  'chats': 'chats',
  'chat': 'chats',
  'mensajes': 'chats',
  'contactos': 'contacts',
  'finanzas': 'finance',
  'dinero': 'finance',
  'gastos': 'finance',
  'reloj': 'clock',
  'alarmas': 'clock',
  'alarma': 'clock',
  'cronometro': 'clock',
};

const _weekdayNames = ['lunes', 'martes', 'miércoles', 'jueves', 'viernes', 'sábado', 'domingo'];
const _monthNames = ['enero', 'febrero', 'marzo', 'abril', 'mayo', 'junio', 'julio', 'agosto', 'septiembre', 'octubre', 'noviembre', 'diciembre'];

String _hm(DateTime at) => '${at.hour}:${at.minute.toString().padLeft(2, '0')}';

/// Cómo se dice un momento: «hoy a las 18:30», «mañana a las 9:00», «el viernes 27 a las 17:00», «el 3 de diciembre».
String spokenMoment(DateTime at, DateTime now, {bool time = true}) {
  final local = at.toLocal();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  final gap = day.difference(today).inDays;
  final String d;
  if (gap == 0) {
    d = 'hoy';
  } else if (gap == 1) {
    d = 'mañana';
  } else if (gap == 2) {
    d = 'pasado mañana';
  } else if (gap > 0 && gap < 7) {
    d = 'el ${_weekdayNames[local.weekday - 1]} ${local.day}';
  } else {
    d = 'el ${local.day} de ${_monthNames[local.month - 1]}';
  }
  return time ? '$d a las ${_hm(local)}' : d;
}

String _cap(String s) => s.isEmpty ? s : '${s[0].toUpperCase()}${s.substring(1)}';

/// Algo de la agenda encontrado por su nombre.
typedef _Found = ({AgendaKind kind, String title, Object item, double score});

/// **El asistente de Kyra** (ronda 18): entiende lo que se oyó ([understand]) y lo hace ([run]) con lo que hay —las apps, las secciones, la
/// Configuración, la web, la agenda (tareas, recordatorios, eventos y hábitos), la música y el teléfono—, respetando lo que esté encendido en
/// Configuración → Voz → Comandos. Contesta con un [VoiceReply].
class KyraAssistant {
  KyraAssistant({required this.ui, required this.services, required this.commands});

  final VoiceUi ui;
  final VoiceServices services;
  final VoiceCommands commands;

  DateTime get _now => services.now();

  /// Lo que se pidió, mirando todas las [alternatives] del reconocedor (la más probable primero): la primera que se entiende. Si ninguna,
  /// se prueba si es el nombre de una app («WhatsApp»).
  VoiceIntent understand(List<String> alternatives) {
    VoiceIntent? first;
    for (final a in alternatives) {
      final intent = parseCommand(a, _now);
      first ??= intent;
      if (intent is! Unknown) return intent;
    }
    final match = matchAppCommand([for (final a in alternatives) stripWake(a)], ui.apps());
    if (match != null) return OpenTarget(match.app.label);
    return first ?? const Unknown('');
  }

  /// Lo hace. Nunca lanza: lo que falle se dice.
  Future<VoiceReply> run(VoiceIntent intent) async {
    if (!commands.active) return const VoiceReply.fail('La voz de Kyra está apagada. Enciéndela en Configuración → Voz.');
    final skill = intent.skill;
    if (skill != null && !commands.allows(skill)) return VoiceReply.fail('«${skill.label}» está apagado en Configuración de voz.');
    try {
      return await switch (intent) {
        OpenTarget(:final target) => _open(target),
        OpenWeb(:final url, :final spoken) => _web(url, 'Abriendo $spoken'),
        WebSearch(:final query, :final site) => _web(site?.query(query) ?? commands.engine.query(query), site == null ? 'Buscando $query' : 'Buscando $query en ${site.label}'),
        FindApp(:final query) => Future.value(_findApp(query)),
        CreateItem() => _create(intent),
        MoveItem() => _move(intent),
        CompleteItem() => _complete(intent),
        DeleteItem() => _delete(intent),
        QueryAgenda(when: final w) => _agenda(w),
        MusicControl(:final action) => _music(action),
        PlayMusic(:final query) => _play(query),
        QueryBattery() => _battery(),
        QueryTime(:final date) => Future.value(_time(date)),
        SystemAction(:final kind) => _system(kind),
        Cancel() => Future.value(const VoiceReply('Está bien.')),
        Unknown(:final text) => Future.value(VoiceReply.fail(text.isEmpty ? 'No te escuché.' : 'No entendí «$text».')),
      };
    } catch (_) {
      return const VoiceReply.fail('Algo salió mal. Inténtalo otra vez.');
    }
  }

  /// Si la persona pidió confirmar, primero se pregunta; si no, se hace ya.
  Future<VoiceReply> _maybeConfirm(String question, Future<VoiceReply> Function() action, {bool always = false}) async {
    if (always || commands.confirm) return VoiceReply(question, confirm: action);
    return action();
  }

  // ---- abrir ----

  Future<VoiceReply> _open(String target) async {
    final t = normalizeSpeech(target);
    // la Configuración (y sus fichas)
    final settings = RegExp(r'^(?:la )?(?:configuracion|ajustes|preferencias)(?: (?:de|del|de la) (.+))?$').firstMatch(t);
    if (settings != null && commands.allows(VoiceSkill.sections)) {
      final name = settings[1];
      final tile = name == null ? null : settingsTiles[name];
      return VoiceReply(
        tile == null ? 'Abriendo la configuración' : 'Abriendo la configuración de $name',
        headline: 'CONFIGURACIÓN',
        after: () => ui.openSettings(tile),
      );
    }
    // una sección de Kyra
    final sections = ui.sections();
    if (commands.allows(VoiceSkill.sections)) {
      final alias = sectionAliases[t];
      final byAlias = alias == null ? null : sections.where((s) => s.id == alias).firstOrNull;
      final exact = byAlias ?? sections.where((s) => normalizeSpeech(s.label) == t).firstOrNull;
      if (exact != null) return VoiceReply('Abriendo ${exact.label}', headline: exact.label.toUpperCase(), after: () => ui.openSection(exact.id));
    }
    // una app del teléfono
    if (commands.allows(VoiceSkill.apps)) {
      final match = matchAppCommand([t], ui.apps());
      if (match != null) return VoiceReply('Abriendo ${match.app.label}', headline: match.app.label.toUpperCase(), after: () => ui.launch(match.app.package));
    }
    // una sección parecida
    if (commands.allows(VoiceSkill.sections)) {
      final near = [for (final s in sections) (s: s, score: appScore(t, s.label))]..sort((a, b) => b.score.compareTo(a.score));
      if (near.isNotEmpty && near.first.score >= 0.8) {
        final s = near.first.s;
        return VoiceReply('Abriendo ${s.label}', headline: s.label.toUpperCase(), after: () => ui.openSection(s.id));
      }
    }
    return VoiceReply.fail('No encontré «$target».');
  }

  Future<VoiceReply> _web(Uri url, String say) async => VoiceReply(say, headline: url.host.toUpperCase(), after: () => ui.openUrl(url));

  VoiceReply _findApp(String query) {
    final match = matchAppCommand([query], ui.apps());
    return VoiceReply(match == null ? 'Buscando $query en tus apps' : 'Aquí está ${match.app.label}', headline: query.toUpperCase(), after: () => ui.showApps(query));
  }

  // ---- la agenda ----

  Future<VoiceReply> _create(CreateItem intent) async {
    final title = _cap(intent.title.trim());
    final when = intent.when;
    final now = _now;
    switch (intent.kind) {
      case AgendaKind.reminder:
        final reminders = await services.reminders;
        if (reminders == null) return const VoiceReply.fail('No hay recordatorios en esta cuenta.');
        if (title.isEmpty) return const VoiceReply.fail('¿Qué te recuerdo? Di, por ejemplo: «recuérdame mañana a las 9 pagar la luz».');
        // sin cuándo: dentro de una hora
        final at = when.isEmpty ? now.add(const Duration(hours: 1)) : when.resolve(now);
        final moment = spokenMoment(at, now);
        return _maybeConfirm('¿Te recuerdo «$title» $moment?', () async {
          await reminders.add(title, at);
          return VoiceReply('Listo. Te recuerdo $moment: $title.');
        });
      case AgendaKind.task:
        final tasks = await services.tasks;
        if (tasks == null) return const VoiceReply.fail('No hay tareas en esta cuenta.');
        if (title.isEmpty) return const VoiceReply.fail('¿Qué tarea anoto?');
        final due = when.isEmpty ? null : when.resolve(now, defaultMinutes: 18 * 60);
        final suffix = due == null ? '' : ' para ${spokenMoment(due, now, time: when.hasTime)}';
        return _maybeConfirm('¿Anoto la tarea «$title»$suffix?', () async {
          await tasks.add(title, due: due?.toUtc());
          return VoiceReply('Anoté la tarea «$title»$suffix.');
        });
      case AgendaKind.event:
        final events = await services.events;
        if (events == null) return const VoiceReply.fail('No hay calendario en esta cuenta.');
        if (title.isEmpty) return const VoiceReply.fail('¿Qué agendo? Di, por ejemplo: «agenda el viernes a las 5 dentista».');
        if (when.isEmpty) return VoiceReply.fail('¿Para cuándo es «$title»? Dilo junto: «agenda $title el viernes a las 5».');
        final allDay = !when.hasTime;
        final start = when.resolve(now);
        final starts = allDay ? DateTime(start.year, start.month, start.day) : start;
        final moment = spokenMoment(starts, now, time: !allDay);
        return _maybeConfirm('¿Agendo «$title» $moment?', () async {
          await events.add(title, starts, endsAt: allDay ? null : starts.add(const Duration(hours: 1)), allDay: allDay);
          return VoiceReply('Agendé «$title» $moment.');
        });
      case AgendaKind.habit:
        final habits = await services.habits;
        if (habits == null) return const VoiceReply.fail('No hay hábitos en esta cuenta.');
        if (title.isEmpty) return const VoiceReply.fail('¿Qué hábito creo?');
        return _maybeConfirm('¿Creo el hábito «$title», todos los días?', () async {
          await habits.add(title);
          return VoiceReply('Creé el hábito «$title», todos los días.');
        });
    }
  }

  /// Lo de la agenda que más se parece a [target] (de la clase [kind], si se dijo), o `null`.
  Future<_Found?> _find(String target, AgendaKind? kind) async {
    final t = normalizeSpeech(target);
    if (t.isEmpty) return null;
    final found = <_Found>[];
    void add(AgendaKind k, String title, Object item) {
      final score = appScore(t, title);
      if (score >= 0.7) found.add((kind: k, title: title, item: item, score: score));
    }

    if (kind == null || kind == AgendaKind.event) {
      for (final e in (await services.events)?.items ?? const <CalendarEvent>[]) {
        add(AgendaKind.event, e.title, e);
      }
    }
    if (kind == null || kind == AgendaKind.reminder) {
      for (final r in (await services.reminders)?.items ?? const <Reminder>[]) {
        if (!r.done) add(AgendaKind.reminder, r.title, r);
      }
    }
    if (kind == null || kind == AgendaKind.task) {
      for (final task in (await services.tasks)?.roots() ?? const <TaskItem>[]) {
        if (!task.isDone) add(AgendaKind.task, task.name, task);
      }
    }
    if (kind == null || kind == AgendaKind.habit) {
      for (final h in (await services.habits)?.habits ?? const []) {
        add(AgendaKind.habit, h.name, h);
      }
    }
    if (found.isEmpty) return null;
    // lo más parecido; a igualdad, lo que está más cerca en el tiempo (los eventos y recordatorios que vienen)
    found.sort((a, b) => b.score.compareTo(a.score));
    return found.first;
  }

  static String _kindName(AgendaKind k) => switch (k) {
    AgendaKind.event => 'el evento',
    AgendaKind.reminder => 'el recordatorio',
    AgendaKind.task => 'la tarea',
    AgendaKind.habit => 'el hábito',
  };

  Future<VoiceReply> _move(MoveItem intent) async {
    final found = await _find(intent.target, intent.kind);
    if (found == null) return VoiceReply.fail('No encontré «${intent.target}» en tu agenda.');
    final now = _now;
    DateTime target(DateTime? original) {
      final w = intent.when;
      if (w.exact != null || w.hasTime || original == null) return w.resolve(now, defaultMinutes: original == null ? 9 * 60 : original.hour * 60 + original.minute);
      // solo un día: se queda a la misma hora
      final d = w.day!;
      return DateTime(d.year, d.month, d.day, original.hour, original.minute);
    }

    switch (found.item) {
      case final CalendarEvent e:
        final events = (await services.events)!;
        final at = target(e.allDay ? null : e.startsAt.toLocal());
        final length = e.endsAt?.difference(e.startsAt);
        final moment = spokenMoment(at, now, time: !e.allDay || intent.when.hasTime);
        return _maybeConfirm('¿Muevo «${e.title}» a $moment?', () async {
          await events.update(e, startsAt: at, endsAt: length == null ? null : at.add(length), allDay: e.allDay && !intent.when.hasTime);
          return VoiceReply('Moví «${e.title}» a $moment.');
        });
      case final Reminder r:
        final reminders = (await services.reminders)!;
        final at = target(r.at.toLocal());
        final moment = spokenMoment(at, now);
        return _maybeConfirm('¿Muevo «${r.title}» a $moment?', () async {
          await reminders.moveTo(r, at);
          return VoiceReply('Moví el recordatorio «${r.title}» a $moment.');
        });
      case final TaskItem task:
        final tasks = (await services.tasks)!;
        final at = target(task.due?.toLocal());
        final moment = spokenMoment(at, now, time: intent.when.hasTime || task.due != null);
        return _maybeConfirm('¿Cambio la entrega de «${task.name}» a $moment?', () async {
          await tasks.update(task, due: at.toUtc());
          return VoiceReply('La tarea «${task.name}» ahora es para $moment.');
        });
      default:
        return const VoiceReply.fail('Los hábitos no tienen fecha: cámbialos en el calendario.');
    }
  }

  Future<VoiceReply> _complete(CompleteItem intent) async {
    final found = await _find(intent.target, intent.kind);
    if (found == null) return VoiceReply.fail('No encontré «${intent.target}» pendiente.');
    switch (found.item) {
      case final TaskItem task:
        await (await services.tasks)!.setStatus(task, TaskStatus.done);
        return VoiceReply('Marqué «${task.name}» como hecha.');
      case final Reminder r:
        await (await services.reminders)!.toggleDone(r);
        return VoiceReply('Marqué «${r.title}» como hecho.');
      default:
        return VoiceReply.fail('${_cap(_kindName(found.kind))} «${found.title}» se marca en el calendario.');
    }
  }

  Future<VoiceReply> _delete(DeleteItem intent) async {
    final found = await _find(intent.target, intent.kind);
    if (found == null) return VoiceReply.fail('No encontré «${intent.target}» en tu agenda.');
    // borrar siempre se confirma de palabra (no hay deshacer)
    return _maybeConfirm('¿Borro ${_kindName(found.kind)} «${found.title}»?', always: true, () async {
      switch (found.item) {
        case final CalendarEvent e:
          await (await services.events)!.delete(e);
        case final Reminder r:
          await (await services.reminders)!.delete(r);
        case final TaskItem task:
          await (await services.tasks)!.delete(task);
        default:
          final habits = (await services.habits)!;
          await habits.delete(habits.habits.firstWhere((h) => identical(h, found.item)));
      }
      return VoiceReply('Borré ${_kindName(found.kind)} «${found.title}».');
    });
  }

  Future<VoiceReply> _agenda(SpokenWhen when) async {
    final now = _now;
    final day = when.day ?? DateTime(now.year, now.month, now.day);
    final next = day.add(const Duration(days: 1));
    bool on(DateTime at) {
      final l = at.toLocal();
      return !l.isBefore(day) && l.isBefore(next);
    }

    final lines = <({DateTime at, String text})>[];
    for (final e in (await services.events)?.items ?? const <CalendarEvent>[]) {
      if (on(e.startsAt)) lines.add((at: e.startsAt.toLocal(), text: e.allDay ? e.title : '${e.title} a las ${_hm(e.startsAt.toLocal())}'));
    }
    for (final r in (await services.reminders)?.items ?? const <Reminder>[]) {
      if (!r.done && on(r.at)) lines.add((at: r.at.toLocal(), text: '${r.title} a las ${_hm(r.at.toLocal())}'));
    }
    for (final task in (await services.tasks)?.roots() ?? const <TaskItem>[]) {
      final due = task.due;
      if (!task.isDone && due != null && on(due)) lines.add((at: due.toLocal(), text: 'la tarea ${task.name}'));
    }
    final label = spokenMoment(day, now, time: false);
    if (lines.isEmpty) return VoiceReply('${_cap(label)} no tienes nada en la agenda.');
    lines.sort((a, b) => a.at.compareTo(b.at));
    final shown = lines.take(5).map((l) => l.text).toList();
    final more = lines.length > 5 ? ' y ${lines.length - 5} más' : '';
    final count = lines.length == 1 ? 'una cosa' : '${lines.length} cosas';
    return VoiceReply('${_cap(label)} tienes $count: ${shown.join(', ')}$more.');
  }

  // ---- la música ----

  Future<VoiceReply> _music(MusicAction action) async {
    final player = services.player;
    if (player == null) return const VoiceReply.fail('La música no está disponible.');
    switch (action) {
      case MusicAction.pause:
        await player.pause();
        return const VoiceReply('Pausé la música.');
      case MusicAction.resume:
        if (!player.hasCurrent) return _play('');
        await player.resume();
        return const VoiceReply('Sigue la música.');
      case MusicAction.next:
        await player.next();
        return const VoiceReply('Siguiente.');
      case MusicAction.previous:
        await player.previous();
        return const VoiceReply('Anterior.');
      case MusicAction.shuffle:
        await player.toggleShuffle();
        return VoiceReply(player.shuffle ? 'Modo aleatorio.' : 'En orden.');
    }
  }

  Future<VoiceReply> _play(String query) async {
    final player = services.player;
    final local = services.local;
    if (player == null || local == null) return const VoiceReply.fail('La música no está disponible.');
    final tracks = await local.allTracks();
    if (query.isEmpty) {
      if (tracks.isEmpty) return const VoiceReply.fail('No tienes música en el teléfono.');
      await player.playShuffled(tracks);
      return const VoiceReply('Poniendo tu música en aleatorio.');
    }
    final q = normalizeSpeech(query);
    // la carpeta (álbum o artista) o la canción que más se parezca
    final byFolder = <String, List<Track>>{};
    for (final t in tracks) {
      final folder = t.playlist;
      if (folder != null) (byFolder[folder] ??= []).add(t);
    }
    String? bestFolder;
    var folderScore = 0.0;
    for (final f in byFolder.keys) {
      final s = appScore(q, f.split('/').last);
      if (s > folderScore) {
        folderScore = s;
        bestFolder = f;
      }
    }
    Track? bestTrack;
    var trackScore = 0.0;
    for (final t in tracks) {
      final s = appScore(q, t.title);
      if (s > trackScore) {
        trackScore = s;
        bestTrack = t;
      }
    }
    if (bestFolder != null && folderScore >= 0.75 && folderScore >= trackScore) {
      final list = byFolder[bestFolder]!;
      await player.play(list.first, list);
      return VoiceReply('Poniendo ${bestFolder.split('/').last}.');
    }
    if (bestTrack != null && trackScore >= 0.75) {
      await player.play(bestTrack, tracks);
      return VoiceReply('Poniendo ${bestTrack.title}.');
    }
    // quizá era una app («pon Spotify»)
    if (commands.allows(VoiceSkill.apps)) {
      final app = matchAppCommand([q], ui.apps());
      if (app != null && app.score >= 0.85) {
        return VoiceReply('Abriendo ${app.app.label}', headline: app.app.label.toUpperCase(), after: () => ui.launch(app.app.package));
      }
    }
    return VoiceReply.fail('No encontré «$query» en tu música.');
  }

  // ---- el teléfono ----

  Future<VoiceReply> _battery() async {
    final system = services.system;
    if (system == null) return const VoiceReply.fail('No puedo leer la batería.');
    await system.refresh();
    final stats = system.stats;
    if (stats == null) return const VoiceReply.fail('No puedo leer la batería.');
    return VoiceReply('Tienes ${stats.battery} % de batería${stats.charging ? ' y se está cargando' : ''}.');
  }

  VoiceReply _time(bool date) {
    final now = _now;
    if (date) return VoiceReply('Hoy es ${_weekdayNames[now.weekday - 1]} ${now.day} de ${_monthNames[now.month - 1]} de ${now.year}.');
    return VoiceReply('Son las ${_hm(now)}.');
  }

  Future<VoiceReply> _system(SystemKind kind) async {
    final system = services.system;
    if (system == null) return const VoiceReply.fail('No puedo hacer eso en este teléfono.');
    switch (kind) {
      case SystemKind.wifi:
        return VoiceReply('Abriendo el wifi.', headline: 'WI-FI', after: system.openWifi);
      case SystemKind.bluetooth:
        return VoiceReply('Abriendo el Bluetooth.', headline: 'BLUETOOTH', after: system.openBluetooth);
      case SystemKind.data:
        return VoiceReply('Abriendo los datos móviles.', headline: 'DATOS', after: system.openMobileData);
      case SystemKind.lock:
        if (!await system.canLockScreen()) return const VoiceReply.fail('Activa «Kyra: apagar la pantalla» en los ajustes de accesibilidad.');
        return VoiceReply('Apagando la pantalla.', headline: 'PANTALLA', after: system.lockScreen);
    }
  }
}

/// Si [text] es un «sí» (para las confirmaciones).
bool isYes(String text) => RegExp(r'^(si|sip|claro|dale|va|ok|okay|okey|de acuerdo|hazlo|correcto|asi es|por supuesto|adelante|confirmo|afirmativo)\b').hasMatch(stripWake(text));
