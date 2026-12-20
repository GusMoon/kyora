import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/KYORA/data/agenda_store.dart';
import 'package:kyora_mobile/KYORA/data/alarm_scheduler.dart';
import 'package:kyora_mobile/KYORA/data/calendar_list_store.dart';
import 'package:kyora_mobile/KYORA/models/agenda.dart';
import 'package:kyora_mobile/KYORA/state/agenda_controller.dart';
import 'package:kyora_mobile/KYORA/state/calendar_list_controller.dart';
import 'package:kyora_mobile/KYORA/state/event_controller.dart';
import 'package:kyora_mobile/KYORA/data/event_store.dart';
import 'package:kyora_mobile/KYORA/theme.dart';
import 'package:kyora_mobile/KYORA/ui/calendar/agenda_panes.dart';
import 'package:kyora_mobile/KYORA/ui/calendar/calendar_section.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sections.dart';

/// Las alarmas de mentira: guarda lo programado.
class FakeAlarms implements AlarmScheduler {
  final Map<int, String> planned = {};
  final List<int> cancelled = [];
  bool allow = true;
  int asks = 0;

  @override
  Future<bool> ensureAlarmPermissions() async {
    asks++;
    return allow;
  }

  @override
  Future<void> scheduleAt({required int id, required String title, String? body, required DateTime at}) async => planned[id] = '$title@${at.toIso8601String()}';

  @override
  Future<void> scheduleWeekly({required int id, required String title, String? body, required int weekday, required int hour, required int minute}) async =>
      planned[id] = '$title w$weekday $hour:$minute';

  @override
  Future<void> cancel(int id) async {
    cancelled.add(id);
    planned.remove(id);
  }
}

void main() {
  // lunes 7 de diciembre de 2026, 10:00
  var clock = DateTime(2026, 12, 7, 10);
  var n = 0;
  late FakeAlarms alarms;
  late MemoryAgendaStore store;

  AgendaController make() => AgendaController(store, alarms: alarms, now: () => clock, newId: () => 'id-${n++}');

  setUp(() {
    clock = DateTime(2026, 12, 7, 10);
    n = 0;
    alarms = FakeAlarms();
    store = MemoryAgendaStore();
  });

  group('datos', () {
    test('la clave de un día va y vuelve', () {
      expect(dayKey(DateTime(2026, 3, 9, 15)), '2026-03-09');
      expect(dayOfKey('2026-03-09'), DateTime(2026, 3, 9));
      expect(dayOfKey('nada'), isNull);
    });

    test('los números de aviso no se pisan entre recordatorios y hábitos', () {
      final r = reminderNotifIdFor('abc');
      final h = habitNotifIdFor('abc', 3);
      expect(r, inInclusiveRange(1 << 20, (1 << 30) - 1));
      expect(h, greaterThanOrEqualTo(1 << 30));
      expect(h, lessThan(1 << 31));
      expect(habitNotifIdFor('abc', 1), isNot(habitNotifIdFor('abc', 2)));
    });

    test('la racha cuenta los días que tocaban y se hicieron; hoy sin hacer no la rompe', () {
      final h = Habit(id: 'h', title: 'Leer', days: const {1, 3, 5}, createdAt: DateTime(2026, 11, 1), checks: const {'2026-12-02', '2026-12-04', '2026-11-30'});
      // hoy lunes 7: toca y no está hecho → cuenta desde el viernes 4: 4, 2 (mié), 30 nov (lun)
      expect(h.streak(DateTime(2026, 12, 7, 10)), 3);
      final missed = h.copyWith(checks: const {'2026-12-04', '2026-11-30'}); // faltó el miércoles 2
      expect(missed.streak(DateTime(2026, 12, 7)), 1);
    });

    test('se guarda y se lee igual en el teléfono', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await PrefsAgendaStore.open();
      final data = AgendaData(
        tasks: [Task(id: 't', title: 'Comprar', due: DateTime(2026, 12, 8), createdAt: DateTime(2026, 12, 1))],
        reminders: [Reminder(id: 'r', title: 'Llamar', at: DateTime(2026, 12, 7, 18, 30), createdAt: DateTime(2026, 12, 1))],
        habits: [Habit(id: 'h', title: 'Leer', days: const {1, 2}, alertMinute: 480, createdAt: DateTime(2026, 12, 1), checks: const {'2026-12-01'})],
      );
      await prefs.save(data);
      final back = await prefs.load();
      expect(back.tasks.single.due, DateTime(2026, 12, 8));
      expect(back.reminders.single.at, DateTime(2026, 12, 7, 18, 30));
      expect(back.habits.single.days, {1, 2});
      expect(back.habits.single.alertMinute, 480);
      expect(back.habits.single.checks, {'2026-12-01'});
    });
  });

  group('horas, rutinas y subtareas (datos)', () {
    test('la hora, las subtareas y los pasos se guardan y se leen igual', () async {
      SharedPreferences.setMockInitialValues({});
      final prefs = await PrefsAgendaStore.open();
      await prefs.save(AgendaData(
        tasks: [
          Task(
            id: 't',
            title: 'Mudanza',
            due: DateTime(2026, 12, 8),
            minute: 17 * 60 + 30,
            createdAt: DateTime(2026, 12, 1),
            subtasks: const [Subtask(id: 's1', title: 'Cajas', done: true), Subtask(id: 's2', title: 'Camión')],
          ),
        ],
        habits: [
          Habit(
            id: 'h',
            title: 'Ejercicio',
            days: const {1},
            minute: 420,
            createdAt: DateTime(2026, 12, 1),
            steps: const [HabitStep(id: 'a', title: 'Calentar'), HabitStep(id: 'b', title: 'Sentadillas')],
            stepChecks: const {'2026-12-07': {'a'}},
          ),
        ],
      ));
      final back = await prefs.load();
      final t = back.tasks.single;
      expect(t.at, DateTime(2026, 12, 8, 17, 30));
      expect(t.subtasks.map((s) => (s.title, s.done)), [('Cajas', true), ('Camión', false)]);
      final h = back.habits.single;
      expect((h.minute, h.timeMinute, h.alertMinute), (420, 420, null));
      expect(h.steps.map((s) => s.title), ['Calentar', 'Sentadillas']);
      expect(h.stepsDoneOn(DateTime(2026, 12, 7)), {'a'});
    });

    test('un hábito de antes (solo con aviso) toma la hora del aviso', () {
      final h = Habit.fromJson({'id': 'h', 'title': 'Leer', 'days': [1], 'alert_minute': 480, 'created_at': '2026-12-01T00:00:00.000'});
      expect((h.minute, h.timeMinute, h.steps.length), (null, 480, 0));
      final t = Task.fromJson({'id': 't', 'title': 'Vieja', 'due': '2026-12-08', 'done': false, 'created_at': '2026-12-01T00:00:00.000'});
      expect((t.minute, t.at, t.subtasks.length), (null, null, 0));
    });
  });

  group('controlador', () {
    test('los hábitos van por hora (los que se hacen antes primero, sin hora al final); las tareas del mismo día también', () async {
      final agenda = make();
      await agenda.start();
      await agenda.addHabit('Sin hora', {1});
      await agenda.addHabit('Noche', {1}, minute: 22 * 60);
      await agenda.addHabit('Mañana', {1}, minute: 7 * 60);
      expect(agenda.habits.map((h) => h.title), ['Mañana', 'Noche', 'Sin hora']);
      await agenda.addTask('Sin hora', due: clock);
      await agenda.addTask('Tarde', due: clock, minute: 18 * 60);
      await agenda.addTask('Pronto', due: clock, minute: 11 * 60);
      expect(agenda.tasks.map((t) => t.title), ['Pronto', 'Tarde', 'Sin hora']);
      final t = agenda.tasks.first;
      expect(t.at, DateTime(2026, 12, 7, 11));
      await agenda.updateTask(t, clearMinute: true);
      expect(agenda.tasks.firstWhere((x) => x.id == t.id).minute, isNull);
      expect((await agenda.addTask('Sin día', minute: 600))!.minute, isNull, reason: 'sin día, la hora no cuenta');
    });

    test('una rutina: marcar todos sus pasos hace el hábito; marcar el hábito marca los pasos', () async {
      final agenda = make();
      await agenda.start();
      var h = (await agenda.addHabit('Baño', {1, 2, 3, 4, 5, 6, 7}, steps: [(id: null, title: 'Ducha'), (id: null, title: 'Crema'), (id: null, title: '  ')]))!;
      expect(h.steps.map((s) => s.title), ['Ducha', 'Crema']);
      await agenda.toggleHabitStep(h, h.steps[0].id, clock);
      h = agenda.habits.single;
      expect((h.stepsDoneOn(clock).length, h.doneOn(clock)), (1, false));
      await agenda.toggleHabitStep(h, h.steps[1].id, clock);
      h = agenda.habits.single;
      expect(h.doneOn(clock), isTrue);
      expect(h.streak(clock), 1);
      await agenda.toggleHabitStep(h, h.steps[0].id, clock);
      expect(agenda.habits.single.doneOn(clock), isFalse);
      await agenda.toggleHabit(agenda.habits.single, clock);
      h = agenda.habits.single;
      expect((h.doneOn(clock), h.stepsDoneOn(clock).length), (true, 2));
      // cambiar la rutina conserva los pasos que siguen
      await agenda.updateHabit(h, steps: [(id: h.steps[1].id, title: 'Crema'), (id: null, title: 'Peinarse')]);
      h = agenda.habits.single;
      expect(h.steps.map((s) => s.title), ['Crema', 'Peinarse']);
      expect(h.stepsDoneOn(clock), {h.steps[0].id});
    });

    test('subtareas: hechas todas, la tarea queda hecha; desmarcar una la deja pendiente; marcar la tarea las marca todas', () async {
      final agenda = make();
      await agenda.start();
      var t = (await agenda.addTask('Viaje', subtasks: [(id: null, title: 'Maleta'), (id: null, title: 'Billetes')]))!;
      await agenda.toggleSubtask(t, t.subtasks[0].id);
      t = agenda.tasks.single;
      expect((t.subtasksDone, t.done), (1, false));
      await agenda.toggleSubtask(t, t.subtasks[1].id);
      t = agenda.tasks.single;
      expect((t.done, t.doneAt), (true, clock));
      await agenda.toggleSubtask(t, t.subtasks[1].id);
      expect(agenda.tasks.single.done, isFalse);
      await agenda.toggleTask(agenda.tasks.single);
      t = agenda.tasks.single;
      expect((t.done, t.subtasksDone), (true, 2));
      await agenda.updateTask(t, subtasks: [(id: t.subtasks[0].id, title: 'Maleta'), (id: null, title: 'Pasaporte')]);
      t = agenda.tasks.single;
      expect(t.subtasks.map((s) => (s.title, s.done)), [('Maleta', true), ('Pasaporte', false)]);
      expect(t.done, isFalse, reason: 'una subtarea nueva sin hacer la deja pendiente');
    });

    test('un recordatorio pide permiso, se programa, se cancela al hacerlo y se reprograma al deshacerlo', () async {
      final agenda = make();
      await agenda.start();
      final r = (await agenda.addReminder('Llamar', DateTime(2026, 12, 7, 18)))!;
      expect(alarms.asks, 1);
      expect(alarms.planned[r.notifId], startsWith('Llamar@'));
      await agenda.toggleReminder(r);
      expect(alarms.planned.containsKey(r.notifId), isFalse);
      await agenda.toggleReminder(r);
      expect(alarms.planned.containsKey(r.notifId), isTrue);
      await agenda.deleteReminder(r);
      expect(alarms.planned, isEmpty);
      expect(await agenda.addReminder('   ', DateTime(2026, 12, 8)), isNull);
    });

    test('un recordatorio que ya pasó no se programa y sale atrasado', () async {
      final agenda = make();
      await agenda.start();
      final r = (await agenda.addReminder('Tarde', DateTime(2026, 12, 7, 8)))!;
      expect(alarms.planned, isEmpty);
      expect(agenda.isOverdue(r), isTrue);
    });

    test('sin permiso de avisos lo dice, y se guarda igual', () async {
      alarms.allow = false;
      final agenda = make();
      await agenda.start();
      await agenda.addReminder('Algo', DateTime(2026, 12, 9, 9));
      expect(agenda.alarmsBlocked, isTrue);
      expect(store.data.reminders, hasLength(1));
    });

    test('un hábito con hora programa un aviso semanal por cada día; quitar la hora los cancela', () async {
      final agenda = make();
      await agenda.start();
      final h = (await agenda.addHabit('Correr', {1, 3}, alertMinute: 7 * 60 + 30))!;
      expect(alarms.planned[habitNotifIdFor(h.id, 1)], 'Correr w1 7:30');
      expect(alarms.planned[habitNotifIdFor(h.id, 3)], 'Correr w3 7:30');
      expect(alarms.planned, hasLength(2));
      await agenda.updateHabit(agenda.habits.single, clearAlert: true);
      expect(alarms.planned, isEmpty);
      expect(await agenda.addHabit('Sin días', const {}), isNull);
    });

    test('marcar un hábito hoy suma a la racha', () async {
      final agenda = make();
      await agenda.start();
      final h = (await agenda.addHabit('Leer', {1, 2, 3, 4, 5, 6, 7}))!;
      expect(agenda.habits.single.streak(clock), 0);
      await agenda.toggleHabit(h, clock);
      expect(agenda.habits.single.doneOn(clock), isTrue);
      expect(agenda.habits.single.streak(clock), 1);
      await agenda.toggleHabit(agenda.habits.single, clock);
      expect(agenda.habits.single.doneOn(clock), isFalse);
    });

    test('las tareas: las que vencen antes primero, sin fecha después y las hechas al final; hoy enseña las atrasadas', () async {
      final agenda = make();
      await agenda.start();
      await agenda.addTask('Sin fecha');
      final late = (await agenda.addTask('Atrasada', due: DateTime(2026, 12, 5)))!;
      await agenda.addTask('Mañana', due: DateTime(2026, 12, 8));
      final done = (await agenda.addTask('Hecha'))!;
      await agenda.toggleTask(done);
      expect(agenda.tasks.map((t) => t.title), ['Atrasada', 'Mañana', 'Sin fecha', 'Hecha']);
      expect(agenda.tasksOn(clock).map((t) => t.title), ['Atrasada']);
      expect(agenda.tasksOn(DateTime(2026, 12, 8)).map((t) => t.title), ['Mañana']);
      expect(agenda.hasSomethingOn(DateTime(2026, 12, 8)), isTrue);
      await agenda.updateTask(late, clearDue: true);
      expect(agenda.tasks.firstWhere((t) => t.id == late.id).due, isNull);
      await agenda.clearDoneTasks();
      expect(agenda.tasks.any((t) => t.done), isFalse);
    });

    test('al empezar se vuelve a programar lo pendiente', () async {
      store = MemoryAgendaStore(AgendaData(reminders: [Reminder(id: 'r', title: 'Guardado', at: DateTime(2026, 12, 9, 9), createdAt: DateTime(2026, 12, 1))]));
      final agenda = make();
      await agenda.start();
      expect(alarms.planned[reminderNotifIdFor('r')], startsWith('Guardado@'));
    });
  });

  test('cuándo, en palabras', () {
    final now = DateTime(2026, 12, 7, 10);
    expect(agendaWhen(DateTime(2026, 12, 7, 18, 5), now), 'hoy 18:05');
    expect(agendaWhen(DateTime(2026, 12, 8, 9), now), 'mañana 09:00');
    expect(agendaWhen(DateTime(2026, 12, 6, 9), now), 'ayer 09:00');
    expect(agendaWhen(DateTime(2027, 1, 12, 9), now), startsWith('12 ene 2027'));
    expect(agendaDay(DateTime(2026, 12, 20), now), '20 dic');
  });

  group('pantalla', () {
    late AgendaController agenda;
    late EventController events;
    late CalendarListController calendars;

    Future<void> open(WidgetTester tester) async {
      useLandscape(tester);
      reduceMotion(tester);
      agenda = make();
      events = EventController(MemoryEventStore(), null);
      calendars = CalendarListController(MemoryCalendarListStore());
      addTearDown(agenda.dispose);
      addTearDown(events.dispose);
      await tester.runAsync(agenda.start);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Scaffold(
          body: Center(
            child: SizedBox(width: 873, height: 273, child: CalendarSection(events: events, calendars: calendars, agenda: agenda, now: () => clock)),
          ),
        ),
      ));
      await tester.pumpAndSettle();
    }

    Future<void> tab(WidgetTester tester, String name) async {
      await tester.tap(find.byKey(Key('calendar-tab-$name')));
      await tester.pumpAndSettle();
    }

    testWidgets('cuatro pestañas a la derecha; cada una cabe sin desbordarse', (tester) async {
      await open(tester);
      for (final t in ['agenda', 'habits', 'reminders', 'tasks']) {
        expect(find.byKey(Key('calendar-tab-$t')), findsOneWidget);
        await tab(tester, t);
        expect(tester.takeException(), isNull, reason: t);
      }
      expect(find.byKey(const Key('agenda-tasks')), findsOneWidget);
    });

    testWidgets('crear una tarea para hoy: sale en Tareas y en el día de la Agenda; tocarla en el día la marca', (tester) async {
      await open(tester);
      await tab(tester, 'tasks');
      await tester.tap(find.byKey(const Key('task-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('task-title')), 'Pagar la luz');
      await tester.tap(find.byKey(const Key('task-due-today')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-save')));
      await tester.pumpAndSettle();
      expect(find.text('Pagar la luz'), findsOneWidget);
      expect(find.text('para hoy'), findsOneWidget);
      await tab(tester, 'agenda');
      final chip = find.byKey(Key('day-task-${agenda.tasks.single.id}'));
      expect(chip, findsOneWidget);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(agenda.tasks.single.done, isTrue);
    });

    testWidgets('un recordatorio nuevo empieza en el día elegido, a la próxima hora', (tester) async {
      await open(tester);
      await tab(tester, 'reminders');
      await tester.tap(find.byKey(const Key('reminder-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('reminder-title')), 'Llamar a mamá');
      await tester.tap(find.byKey(const Key('reminder-save')));
      await tester.pumpAndSettle();
      expect(agenda.reminders.single.at, DateTime(2026, 12, 7, 11));
      expect(find.text('hoy 11:00'), findsOneWidget);
      expect(alarms.planned, hasLength(1));
      await tester.tap(find.byKey(const Key('reminder-check-0')));
      await tester.pumpAndSettle();
      expect(agenda.reminders.single.done, isTrue);
    });

    testWidgets('un hábito nuevo (todos los días de entrada): se marca hoy y la racha sube', (tester) async {
      await open(tester);
      await tab(tester, 'habits');
      await tester.tap(find.byKey(const Key('habit-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('habit-title')), 'Beber agua');
      await tester.tap(find.byKey(const Key('habit-day-7'))); // sin domingos
      await tester.tap(find.byKey(const Key('habit-save')));
      await tester.pumpAndSettle();
      expect(agenda.habits.single.days, {1, 2, 3, 4, 5, 6});
      await tester.tap(find.byKey(const Key('habit-check-0')));
      await tester.pumpAndSettle();
      expect(tester.widget<Text>(find.byKey(const Key('habit-streak-0'))).data, 'RACHA 1');
    });

    testWidgets('en la Agenda, lo que tiene hora sale como tarjeta a esa hora; lo que no, arriba', (tester) async {
      await open(tester);
      final r = (await tester.runAsync(() => agenda.addReminder('Llamar', DateTime(2026, 12, 7, 15, 30))))!;
      final t = (await tester.runAsync(() => agenda.addTask('Pagar', due: clock, minute: 12 * 60, subtasks: [(id: null, title: 'Luz'), (id: null, title: 'Agua')])))!;
      final h = (await tester.runAsync(() => agenda.addHabit('Correr', {1}, minute: 19 * 60, steps: [(id: null, title: 'Calentar')])))!;
      final loose = (await tester.runAsync(() => agenda.addHabit('Agua', {1})))!;
      await tester.pumpAndSettle();
      for (final (key, hour) in [('slot-reminder-${r.id}', 15.5), ('slot-task-${t.id}', 12.0), ('slot-habit-${h.id}', 19.0)]) {
        final card = find.byKey(Key(key));
        await tester.ensureVisible(card);
        await tester.pumpAndSettle();
        expect(card, findsOneWidget, reason: key);
        // la tarjeta empieza a la altura de su hora en la línea del día
        final top = tester.getTopLeft(card).dy;
        final hourTop = tester.getTopLeft(find.byKey(Key('hour-${hour.floor()}'))).dy;
        expect(top - hourTop, closeTo((hour - hour.floor()) * CalendarSection.hourHeight + 8, 2), reason: key);
      }
      expect(find.text('0/2 subtareas'), findsNothing);
      expect(find.textContaining('0/2 subtareas'), findsOneWidget);
      expect(find.textContaining('rutina 0/1'), findsOneWidget);
      expect(find.byKey(Key('day-habit-${loose.id}')), findsOneWidget, reason: 'sin hora: en la franja de arriba');
      expect(find.byKey(Key('day-task-${t.id}')), findsNothing, reason: 'con hora: solo en su hora');
      await tester.tap(find.byKey(Key('slot-habit-${h.id}-check')));
      await tester.pumpAndSettle();
      expect(agenda.habits.firstWhere((x) => x.id == h.id).doneOn(clock), isTrue);
    });

    testWidgets('deslizar a la izquierda pasa a la pestaña siguiente y a la derecha vuelve', (tester) async {
      await open(tester);
      final right = find.byKey(const Key('calendar-right'));
      await tester.flingFrom(tester.getCenter(right), const Offset(-200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('agenda-habits')), findsOneWidget);
      await tester.flingFrom(tester.getCenter(right), const Offset(-200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('agenda-reminders')), findsOneWidget);
      await tester.flingFrom(tester.getCenter(right), const Offset(200, 0), 800);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('agenda-habits')), findsOneWidget);
    });

    testWidgets('crear una rutina con sus pasos y marcarlos desde Hábitos', (tester) async {
      await open(tester);
      await tab(tester, 'habits');
      await tester.tap(find.byKey(const Key('habit-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('habit-title')), 'Ejercicio');
      final field = find.byKey(const Key('habit-step-new'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Calentar');
      await tester.tap(find.byKey(const Key('habit-step-add')));
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Sentadillas'); // sin pulsar «Añadir»: cuenta igual al guardar
      await tester.tap(find.byKey(const Key('habit-save')));
      await tester.pumpAndSettle();
      expect(agenda.habits.single.steps.map((s) => s.title), ['Calentar', 'Sentadillas']);
      await tester.tap(find.byKey(const Key('habit-steps-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('habit-step-0-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('habit-step-0-1')));
      await tester.pumpAndSettle();
      expect(agenda.habits.single.doneOn(clock), isTrue);
      expect(find.text('RUTINA 2/2'), findsOneWidget);
    });

    testWidgets('una tarea con hora y subtareas: se crea en el editor y se marcan desde Tareas', (tester) async {
      await open(tester);
      await tab(tester, 'tasks');
      await tester.tap(find.byKey(const Key('task-add')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('task-title')), 'Mudanza');
      await tester.tap(find.byKey(const Key('task-due-today')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('task-time')), findsOneWidget);
      final field = find.byKey(const Key('task-sub-new'));
      await tester.ensureVisible(field);
      await tester.enterText(field, 'Cajas');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      await tester.enterText(field, 'Camión');
      await tester.tap(find.byKey(const Key('task-sub-add')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-sub-remove-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-save')));
      await tester.pumpAndSettle();
      final t = agenda.tasks.single;
      expect(t.subtasks.map((s) => s.title), ['Camión']);
      await tester.tap(find.byKey(const Key('task-subs-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-sub-0-0')));
      await tester.pumpAndSettle();
      expect(agenda.tasks.single.done, isTrue);
    });

    testWidgets('borrar pide confirmación', (tester) async {
      await open(tester);
      await tester.runAsync(() => agenda.addTask('Borrable'));
      await tab(tester, 'tasks');
      await tester.tap(find.text('Borrable'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('task-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar').last);
      await tester.pumpAndSettle();
      expect(agenda.tasks, isEmpty);
    });
  });
}
