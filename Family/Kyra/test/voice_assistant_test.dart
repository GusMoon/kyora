import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/event_store.dart';
import 'package:kyora_chat/data/habit_store.dart';
import 'package:kyora_chat/data/installed_apps.dart';
import 'package:kyora_chat/data/reminder_store.dart';
import 'package:kyora_chat/data/task_store.dart';
import 'package:kyora_chat/models/event.dart';
import 'package:kyora_chat/models/task.dart';
import 'package:kyora_chat/state/event_controller.dart';
import 'package:kyora_chat/state/habit_controller.dart';
import 'package:kyora_chat/state/reminder_controller.dart';
import 'package:kyora_chat/state/task_controller.dart';
import 'package:kyora_chat/voice/voice_assistant.dart';
import 'package:kyora_chat/voice/voice_commands.dart';
import 'package:kyora_chat/voice/voice_intent.dart';

import 'calendar_sync_test.dart' show FakeRowBackend;
import 'habit_test.dart' show FakeHabitBackend;
import 'reminders_test.dart' show FakeScheduler;
import 'task_controller_test.dart' show FakeTaskBackend;

final _png = base64Decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

/// El **asistente de voz**: lo que se pide se hace con lo que hay (apps, secciones, Configuración, web, agenda), respetando lo encendido.
void main() {
  // martes 24 de noviembre de 2026, 10:00
  final now = DateTime(2026, 11, 24, 10);
  late TaskController tasks;
  late ReminderController reminders;
  late HabitController habits;
  late EventController events;
  late VoiceCommands commands;
  late KyraAssistant assistant;
  final launched = <String>[];
  final opened = <String>[];
  final settings = <String?>[];
  final urls = <Uri>[];
  final appQueries = <String>[];
  var n = 0;

  CalendarEvent stamp(CalendarEvent e, String at) => CalendarEvent(
    id: e.id,
    title: e.title,
    description: e.description,
    startsAt: e.startsAt,
    endsAt: e.endsAt,
    allDay: e.allDay,
    color: e.color,
    createdAt: e.createdAt,
    updatedAt: e.updatedAt,
    deletedAt: e.deletedAt,
    syncedAt: at,
  );

  setUp(() {
    n = 0;
    launched.clear();
    opened.clear();
    settings.clear();
    urls.clear();
    appQueries.clear();
    final scheduler = FakeScheduler();
    tasks = TaskController(MemoryTaskStore(), FakeTaskBackend(), now: () => now.toUtc(), newId: () => 't${++n}', retry: const Duration(hours: 1));
    reminders = ReminderController(MemoryReminderStore(), scheduler, now: () => now.toUtc(), newId: () => 'r${++n}');
    habits = HabitController(MemoryHabitStore(), FakeHabitBackend(), scheduler: scheduler, now: () => now.toUtc(), newId: () => 'h${++n}', retry: const Duration(hours: 1));
    events = EventController(MemoryEventStore(), FakeRowBackend<CalendarEvent>(stamp), now: () => now.toUtc(), newId: () => 'e${++n}', retry: const Duration(hours: 1));
    commands = VoiceCommands.memory();
    assistant = KyraAssistant(
      commands: commands,
      services: VoiceServices(tasks: Future.value(tasks), reminders: Future.value(reminders), events: Future.value(events), habits: Future.value(habits), now: () => now),
      ui: VoiceUi(
        apps: () => [
          InstalledApp(package: 'com.whatsapp', label: 'WhatsApp', icon: Uint8List.fromList(_png)),
          InstalledApp(package: 'com.spotify.music', label: 'Spotify', icon: Uint8List.fromList(_png)),
        ],
        launch: (p) async {
          launched.add(p);
          return true;
        },
        showApps: appQueries.add,
        sections: () => const [(id: 'home', label: 'Inicio'), (id: 'music', label: 'Música'), (id: 'finance', label: 'Finanzas')],
        openSection: opened.add,
        openSettings: settings.add,
        openUrl: (u) async {
          urls.add(u);
          return true;
        },
      ),
    );
  });

  tearDown(() {
    tasks.dispose();
    reminders.dispose();
    habits.dispose();
    events.dispose();
  });

  Future<VoiceReply> say(String text) async {
    final reply = await assistant.run(assistant.understand([text]));
    await reply.after?.call();
    return reply;
  }

  test('abre apps, secciones, la Configuración y páginas (después de enseñarlo)', () async {
    final r = await assistant.run(assistant.understand(['abre WhatsApp']));
    expect(r.headline, 'WHATSAPP');
    expect(launched, isEmpty); // todavía no: lo hace el panel tras enseñarlo
    await r.after!();
    expect(launched, ['com.whatsapp']);
    await say('abre finanzas');
    expect(opened, ['finance']);
    await say('abre la configuración de voz');
    expect(settings, ['voice']);
    await say('abre youtube punto com');
    expect(urls.single.toString(), 'https://youtube.com');
    await say('busca la app de spotify');
    expect(appQueries, ['spotify']);
    // solo el nombre de una app también la abre
    await say('Spotify');
    expect(launched.last, 'com.spotify.music');
  });

  test('busca en la web con el buscador elegido', () async {
    await commands.setEngine(SearchEngine.duckduckgo);
    await say('busca recetas de pozole');
    expect(urls.single.host, 'duckduckgo.com');
    expect(urls.single.queryParameters['q'], 'recetas de pozole');
  });

  test('crea un recordatorio, una tarea, un evento y un hábito', () async {
    final r = await say('Kira, recuérdame mañana a las 9 pagar la luz');
    expect(r.ok, isTrue);
    expect(r.text, 'Listo. Te recuerdo mañana a las 9:00: Pagar la luz.');
    expect(reminders.items.single.title, 'Pagar la luz');
    expect(reminders.items.single.at.toLocal(), DateTime(2026, 11, 25, 9));

    await say('crea una tarea de comprar pilas para el viernes');
    final task = tasks.roots().single;
    expect(task.name, 'Comprar pilas');
    expect(task.due!.toLocal(), DateTime(2026, 11, 27, 18));

    final e = await say('agenda el viernes a las 5 dentista');
    expect(e.text, 'Agendé «Dentista» el viernes 27 a las 17:00.');
    expect(events.items.single.startsAt.toLocal(), DateTime(2026, 11, 27, 17));

    await say('nuevo hábito de leer');
    expect(habits.habits.single.name, 'Leer');
  });

  test('sin cuándo, un evento pregunta; sin qué, lo pide', () async {
    final a = await say('agenda dentista');
    expect(a.ok, isFalse);
    expect(events.items, isEmpty);
    final b = await say('recuérdame');
    expect(b.ok, isFalse);
  });

  test('mueve, marca y borra (borrar siempre pregunta)', () async {
    await say('agenda el viernes a las 5 dentista');
    await say('mueve dentista al lunes');
    expect(events.items.single.startsAt.toLocal(), DateTime(2026, 11, 30, 17)); // el mismo horario, otro día

    await say('crea una tarea de comprar pilas');
    final done = await say('marca comprar pilas como hecha');
    expect(done.ok, isTrue);
    expect(tasks.roots().single.status, TaskStatus.done);

    final ask = await say('borra el evento dentista');
    expect(ask.confirm, isNotNull);
    expect(events.items, hasLength(1));
    final deleted = await ask.confirm!();
    expect(deleted.text, 'Borré el evento «Dentista».');
    expect(events.items, isEmpty);
  });

  test('con «preguntar antes», crear espera el «sí»', () async {
    await commands.setConfirm(true);
    final ask = await say('recuérdame en 20 minutos sacar la ropa');
    expect(ask.confirm, isNotNull);
    expect(reminders.items, isEmpty);
    await ask.confirm!();
    expect(reminders.items, hasLength(1));
    expect(isYes('sí'), isTrue);
    expect(isYes('Kira, sí hazlo'), isTrue);
    expect(isYes('no'), isFalse);
  });

  test('dice lo que hay en la agenda', () async {
    await say('agenda mañana a las 4 de la tarde junta');
    await say('recuérdame mañana a las 9 pagar la luz');
    final r = await say('¿qué tengo mañana?');
    expect(r.text, 'Mañana tienes 2 cosas: Pagar la luz a las 9:00, Junta a las 16:00.');
    final empty = await say('qué tengo hoy');
    expect(empty.text, 'Hoy no tienes nada en la agenda.');
  });

  test('lo apagado en Configuración no se hace', () async {
    await commands.setSkill(VoiceSkill.agenda, false);
    final r = await say('recuérdame mañana a las 9 pagar la luz');
    expect(r.ok, isFalse);
    expect(reminders.items, isEmpty);
    await commands.setSkill(VoiceSkill.apps, false);
    final a = await say('abre WhatsApp');
    expect(a.ok, isFalse);
    expect(launched, isEmpty);
  });

  test('con el interruptor general apagado, la voz no hace nada', () async {
    await commands.setActive(false);
    final r = await say('abre WhatsApp');
    expect(r.ok, isFalse);
    expect(r.text, contains('apagada'));
    expect(launched, isEmpty);
    await commands.setActive(true);
    expect((await say('abre WhatsApp')).ok, isTrue);
    expect(launched, ['com.whatsapp']);
  });

  test('la hora y lo que no entiende', () async {
    expect((await say('qué hora es')).text, 'Son las 10:00.');
    expect((await say('qué día es hoy')).text, 'Hoy es martes 24 de noviembre de 2026.');
    expect((await say('abre el banco')).ok, isFalse);
    expect(parseCommand('xyz', now), isA<Unknown>());
  });
}
