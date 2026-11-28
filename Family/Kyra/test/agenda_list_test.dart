import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_chat/data/event_store.dart';
import 'package:kyora_chat/data/habit_store.dart';
import 'package:kyora_chat/data/reminder_store.dart';
import 'package:kyora_chat/data/task_store.dart';
import 'package:kyora_chat/models/event.dart';
import 'package:kyora_chat/models/habit.dart';
import 'package:kyora_chat/state/event_controller.dart';
import 'package:kyora_chat/state/habit_controller.dart';
import 'package:kyora_chat/state/reminder_controller.dart';
import 'package:kyora_chat/state/task_controller.dart';
import 'package:kyora_chat/theme.dart';
import 'package:kyora_chat/ui/agenda_view.dart';
import 'package:kyora_chat/ui/cyber/cyber_grid.dart';
import 'package:kyora_chat/ui/task_detail_page.dart';
import 'package:kyora_chat/ui/widgets/focus_space.dart';

import 'calendar_sync_test.dart' show FakeRowBackend;
import 'habit_test.dart' show FakeHabitBackend;
import 'reminders_test.dart' show FakeScheduler;
import 'sections.dart';
import 'task_controller_test.dart' show FakeTaskBackend;

/// El calendario como **lista de tarjetas** (CyberKyora) sobre la retícula del fondo: una tarjeta por día con algo (la de hoy abierta), SIN FECHA y
/// TERMINADOS, con tareas, recordatorios, hábitos y eventos; tocar o deslizar abre ahí mismo; doble toque en cualquier parte crea algo nuevo. Y los
/// paneles flotantes sin fondo oscuro.
void main() {
  // un jueves a media mañana
  final now = DateTime(2026, 11, 5, 10, 30);
  late TaskController tasks;
  late ReminderController reminders;
  late HabitController habits;
  late EventController events;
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
    final scheduler = FakeScheduler();
    tasks = TaskController(MemoryTaskStore(), FakeTaskBackend(), now: () => now.toUtc(), newId: () => 't${++n}', retry: const Duration(hours: 1));
    reminders = ReminderController(MemoryReminderStore(), scheduler, now: () => now.toUtc(), newId: () => 'r${++n}');
    habits = HabitController(MemoryHabitStore(), FakeHabitBackend(), scheduler: scheduler, now: () => now.toUtc(), newId: () => 'h${++n}', retry: const Duration(hours: 1));
    events = EventController(MemoryEventStore(), FakeRowBackend<CalendarEvent>(stamp), now: () => now.toUtc(), newId: () => 'e${++n}', retry: const Duration(hours: 1));
  });

  tearDown(() {
    tasks.dispose();
    reminders.dispose();
    habits.dispose();
    events.dispose();
  });

  Future<void> open(WidgetTester tester, {Future<void> Function()? seed, double height = 900}) async {
    tester.view.physicalSize = Size(400, height);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await tasks.start();
      await reminders.start();
      await habits.start();
      await events.start();
      await seed?.call();
    });
    await tester.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: Scaffold(
        body: AgendaView(tasks: Future.value(tasks), reminders: Future.value(reminders), habits: Future.value(habits), events: Future.value(events), now: () => now),
      ),
    ));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
  }

  Future<void> seedAll() async {
    await tasks.add('Informe viejo', due: DateTime(2026, 11, 3, 18).toUtc()); // t1: vencida
    await tasks.add('Informe', due: DateTime(2026, 11, 5, 18).toUtc()); // t2: hoy
    await tasks.add('Ordenar el Vault', description: 'Fotos y PDF'); // t3: sin fecha
    await habits.add('Leer', weekdays: Habit.maskOf([4]), remindAt: 21 * 60); // h4: hoy (jueves)
    await reminders.add('Llamar', DateTime(2026, 11, 5, 15).toUtc()); // r5: hoy
    await events.add('Dentista', DateTime(2026, 11, 7, 10).toUtc(), endsAt: DateTime(2026, 11, 7, 11).toUtc()); // e6: el sábado
  }

  double top(WidgetTester tester, String key) => tester.getRect(find.byKey(Key(key))).top;

  // la retícula de la pantalla de 400 px: cuatro columnas entre márgenes de 16 → cuadros de 92 px
  const cell = 92.0;
  bool onGrid(double length) => (length / cell - (length / cell).round()).abs() < 0.01;

  testWidgets('una tarjeta por día con algo, en orden; solo la de hoy abierta; sin semana, mes ni botones arriba', (tester) async {
    await open(tester, seed: seedAll);
    const ids = ['day-2026-11-03', 'day-2026-11-05', 'day-2026-11-07', 'undated']; // el 4 y el 6 no tienen nada: no salen
    for (final id in ids) {
      expect(find.byKey(Key('cal-card-$id')), findsOneWidget, reason: id);
    }
    expect(find.byKey(const Key('cal-card-day-2026-11-04')), findsNothing);
    expect(find.byKey(const Key('cal-card-day-2026-11-06')), findsNothing);
    expect(find.byKey(const Key('cal-card-done')), findsNothing); // nada terminado todavía
    for (var i = 0; i + 1 < ids.length; i++) {
      expect(top(tester, 'cal-card-${ids[i]}'), lessThan(top(tester, 'cal-card-${ids[i + 1]}')));
    }
    // hoy, abierta: con la tarea, el hábito y el recordatorio
    for (final key in ['cal-task-t2', 'cal-habit-h4', 'cal-reminder-r5']) {
      expect(find.descendant(of: find.byKey(const Key('cal-card-day-2026-11-05')), matching: find.byKey(Key(key))), findsOneWidget, reason: key);
    }
    // las demás, cerradas: sus filas no se ven hasta abrirlas
    for (final key in ['cal-task-t1', 'cal-event-e6', 'cal-task-t3']) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
    expect(find.text('HOY'), findsOneWidget);
    expect(find.text('SÁBADO'), findsOneWidget);
    expect(find.text('SIN FECHA'), findsOneWidget);
    await tapLater(tester, find.byKey(const Key('cal-head-day-2026-11-03')));
    expect(find.descendant(of: find.byKey(const Key('cal-card-day-2026-11-03')), matching: find.byKey(const Key('cal-task-t1'))), findsOneWidget);
    await tapLater(tester, find.byKey(const Key('cal-head-day-2026-11-07')));
    expect(find.byKey(const Key('cal-event-e6')), findsOneWidget);
    await tapLater(tester, find.byKey(const Key('cal-head-day-2026-11-07'))); // otra vez: se cierra
    expect(find.byKey(const Key('cal-event-e6')), findsNothing);
    for (final key in ['cal-today', 'cal-title', 'cal-refresh', 'cal-add', 'cal-week', 'cal-month-day']) {
      expect(find.byKey(Key(key)), findsNothing, reason: key);
    }
  });

  testWidgets('todo va sobre la retícula del fondo: tarjetas y filas de cuadros enteros, entre los márgenes, y desde su origen', (tester) async {
    await open(tester, seed: seedAll);
    final list = tester.getRect(find.byKey(const Key('cal-list')));
    var expectedTop = list.top + CyberGrid.boardTop;
    for (final id in ['day-2026-11-03', 'day-2026-11-05', 'day-2026-11-07', 'undated']) {
      final r = tester.getRect(find.byKey(Key('cal-card-$id')));
      expect(r.left, CyberGrid.defaultMargin, reason: id);
      expect(r.width, 400 - 2 * CyberGrid.defaultMargin, reason: id);
      expect(r.top, closeTo(expectedTop, 0.5), reason: id); // pegadas una tras otra, cada una empieza en una línea
      expect(onGrid(r.height), isTrue, reason: '$id mide ${r.height}');
      expectedTop += r.height;
    }
    // una fila de hoy: un cuadro de alto, con la casilla centrada en la primera columna y la etiqueta en la cuarta
    final row = tester.getRect(find.byKey(const Key('cal-task-t2')));
    expect(row.height, cell);
    final check = tester.getCenter(find.byKey(const Key('cal-task-check-t2')));
    expect(check.dx, closeTo(CyberGrid.defaultMargin + cell / 2, 0.5));
    final tag = tester.getCenter(find.byKey(const Key('card-tag-task-t2')));
    expect(tag.dx, closeTo(CyberGrid.defaultMargin + cell * 3.5, 0.5));
    // abierta, sigue en cuadros enteros
    await tapLater(tester, find.text('Informe'));
    expect(onGrid(tester.getRect(find.byKey(const Key('cal-card-day-2026-11-05'))).height), isTrue);
  });

  testWidgets('al soltar, la lista se detiene sobre una línea de la retícula', (tester) async {
    await open(tester, seed: seedAll, height: 500);
    await tester.drag(find.byKey(const Key('cal-list')), const Offset(0, -130));
    await tester.pumpAndSettle();
    final offset = tester.state<ScrollableState>(find.byType(Scrollable).first).position.pixels;
    expect(offset, greaterThan(0));
    expect(onGrid(offset), isTrue, reason: 'quedó en $offset');
  });

  testWidgets('tocar una fila la abre con sus datos; abrir otra cierra la anterior', (tester) async {
    await open(tester, seed: seedAll);
    await tapLater(tester, find.byKey(const Key('cal-head-undated')));
    await tapLater(tester, find.text('Ordenar el Vault'));
    expect(find.byKey(const Key('cal-details-t3')), findsOneWidget);
    expect(find.text('Fotos y PDF'), findsOneWidget);
    expect(find.text('Sin fecha'), findsOneWidget);
    await tapLater(tester, find.text('Leer'));
    expect(find.byKey(const Key('cal-details-h4')), findsOneWidget);
    expect(find.byKey(const Key('cal-details-t3')), findsNothing);
    expect(find.descendant(of: find.byKey(const Key('cal-details-h4')), matching: find.text('21:00')), findsOneWidget); // la hora del aviso del hábito
    // «Marcar hoy» lo cumple (y el hábito se queda en hoy)
    await tapLater(tester, find.byKey(const Key('cal-action-done-h4')));
    expect(habits.isDone(habits.byId('h4')!, now), isTrue);
    expect(find.byKey(const Key('cal-habit-h4')), findsOneWidget);
  });

  testWidgets('lo que se termina pasa a TERMINADOS (lo último primero) y desde ahí se puede devolver a pendiente', (tester) async {
    await open(tester, seed: seedAll);
    expect(find.byKey(const Key('cal-card-done')), findsNothing);
    await tapLater(tester, find.byKey(const Key('cal-task-check-t2')));
    await tapLater(tester, find.byKey(const Key('cal-reminder-check-r5')));
    // sale de HOY y aparece la tarjeta TERMINADOS, cerrada, con la cuenta
    expect(find.descendant(of: find.byKey(const Key('cal-card-day-2026-11-05')), matching: find.byKey(const Key('cal-task-t2'))), findsNothing);
    expect(find.byKey(const Key('cal-card-done')), findsOneWidget);
    expect(find.text('TERMINADOS'), findsOneWidget);
    expect(find.text('HECHOS'), findsOneWidget);
    expect(find.byKey(const Key('cal-task-t2')), findsNothing);
    await tapLater(tester, find.byKey(const Key('cal-head-done')));
    expect(find.descendant(of: find.byKey(const Key('cal-card-done')), matching: find.byKey(const Key('cal-task-t2'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('cal-card-done')), matching: find.byKey(const Key('cal-reminder-r5'))), findsOneWidget);
    expect(top(tester, 'cal-reminder-r5'), lessThan(top(tester, 'cal-task-t2'))); // el último que se terminó, primero
    expect(top(tester, 'cal-card-done'), greaterThan(top(tester, 'cal-card-undated')));
    // devolver a pendiente: vuelve a su día
    await tapLater(tester, find.byKey(const Key('cal-task-check-t2')));
    expect(find.descendant(of: find.byKey(const Key('cal-card-day-2026-11-05')), matching: find.byKey(const Key('cal-task-t2'))), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('cal-card-done')), matching: find.byKey(const Key('cal-task-t2'))), findsNothing);
  });

  testWidgets('la tarea abierta lleva a su ficha', (tester) async {
    await open(tester, seed: seedAll);
    await tapLater(tester, find.text('Informe'));
    await tapLater(tester, find.byKey(const Key('cal-action-edit-t2')));
    expect(find.byType(TaskDetailPage), findsOneWidget);
  });

  testWidgets('doble toque —también sobre una tarjeta— abre el panel de crear, con las cuatro clases', (tester) async {
    await open(tester, seed: seedAll);
    await doubleTapList(tester, at: tester.getCenter(find.byKey(const Key('cal-reminder-r5'))));
    expect(find.byKey(const Key('cal-create')), findsOneWidget);
    for (final k in ['task', 'reminder', 'habit', 'event']) {
      expect(find.byKey(Key('cal-add-$k')), findsOneWidget, reason: k);
    }
    expect(find.byKey(const Key('cal-details-r5')), findsNothing); // el doble toque no abre la tarjeta
    await tester.tap(find.byKey(const Key('cal-add-habit')));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const Key('habit-name')), 'Beber agua');
    await tester.tap(find.byKey(const Key('habit-save')));
    await tester.runAsync(pumpEventQueue);
    await tester.pumpAndSettle();
    expect(find.text('Beber agua'), findsOneWidget);
  });

  group('paneles flotantes', () {
    Future<void> panel(WidgetTester tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        theme: buildTheme(),
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                key: const Key('open'),
                onPressed: () => showFocusPanel<void>(context, builder: (_) => const SizedBox(key: Key('content'), height: 120)),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('open')));
      await tester.pumpAndSettle();
    }

    testWidgets('con CyberKyora: solo el panel (sin fondo oscuro), del alto de su contenido, y tocar fuera lo cierra', (tester) async {
      useCyberStyle(true);
      addTearDown(() => useCyberStyle(false));
      await panel(tester);
      expect(find.byType(FocusVeil), findsNothing);
      expect(find.byWidgetPredicate((w) => w is ColoredBox && w.color.a > 0.2 && w.color.r < 0.1), findsNothing);
      final content = tester.getSize(find.byKey(const Key('content'))).height;
      expect(tester.getSize(find.byKey(const Key('focus-panel'))).height, closeTo(content + 16, 0.5)); // su contenido y el aire de 8 + 8
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('content')), findsNothing);
    });

    testWidgets('sin CyberKyora (KyraFamily): con el velo de siempre', (tester) async {
      await panel(tester);
      expect(find.byType(FocusVeil), findsOneWidget);
    });
  });
}
