import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kyora_mobile/data/calendar_list_store.dart';
import 'package:kyora_mobile/data/chat_backend.dart';
import 'package:kyora_mobile/data/event_store.dart';
import 'package:kyora_mobile/data/sync_rows.dart';
import 'package:kyora_mobile/models/event.dart';
import 'package:kyora_mobile/state/calendar_list_controller.dart';
import 'package:kyora_mobile/state/event_controller.dart';
import 'package:kyora_mobile/state/row_controller.dart';
import 'package:kyora_mobile/theme.dart';
import 'package:kyora_mobile/ui/calendar/calendar_section.dart';

import 'sections.dart';

/// Supabase de mentira para los eventos: guarda lo subido y devuelve lo que se le diga.
class FakeEventBackend implements RowBackend<CalendarEvent> {
  final List<CalendarEvent> pushed = [];
  List<CalendarEvent> remote = [];
  ChatException? error;

  @override
  Future<void> push(List<CalendarEvent> rows) async {
    if (error != null) throw error!;
    pushed.addAll(rows);
  }

  @override
  Future<List<CalendarEvent>> pull(String? since) async {
    if (error != null) throw error!;
    return remote;
  }
}

void main() {
  final now = DateTime(2026, 12, 4, 10, 30);
  var ids = 0;

  EventController controller(FakeEventBackend? backend, {MemoryEventStore? store}) {
    final c = EventController(store ?? MemoryEventStore(), backend, now: () => now.toUtc(), newId: () => 'e${++ids}', retry: const Duration(hours: 1));
    addTearDown(c.dispose);
    return c;
  }

  group('los eventos', () {
    test('se crean, se editan y se borran (borrado suave), y lo hecho aquí sube a Supabase', () async {
      final backend = FakeEventBackend();
      final c = controller(backend);
      await c.start();
      expect(await c.add('  ', now), isNull);
      final e = (await c.add(' Reunión ', DateTime(2026, 12, 4, 15), endsAt: DateTime(2026, 12, 4, 16), calendar: 'Trabajo'))!;
      await c.sync();
      expect(backend.pushed.map((r) => r.title), contains('Reunión'));
      expect(c.pending, 0);
      await c.update(e, title: 'Reunión de equipo', endsAt: null);
      expect(c.byId(e.id)!.title, 'Reunión de equipo');
      expect(c.byId(e.id)!.endsAt, isNull);
      expect(c.byId(e.id)!.updatedAt.isAfter(e.updatedAt), isTrue);
      await c.delete(e);
      expect(c.items, isEmpty);
      await c.sync();
      expect(backend.pushed.last.deletedAt, isNotNull);
    });

    test('lo que llega de otro dispositivo entra; gana lo más reciente', () async {
      final backend = FakeEventBackend();
      final c = controller(backend);
      await c.start();
      final remote = CalendarEvent(id: 'r1', title: 'Desde la PC', startsAt: DateTime.utc(2026, 12, 4, 18), createdAt: DateTime.utc(2026, 12, 1), updatedAt: DateTime.utc(2026, 12, 1), calendar: 'Familia', syncedAt: '2026-12-01T00:00:00Z');
      backend.remote = [remote];
      await c.sync();
      expect(c.byId('r1')!.title, 'Desde la PC');
      expect(c.calendars, contains('Familia'));
      // una versión más vieja no pisa la de aquí
      await c.update(c.byId('r1')!, title: 'Cambiado aquí');
      backend.remote = [remote];
      await c.sync();
      expect(c.byId('r1')!.title, 'Cambiado aquí');
    });

    test('sin internet se queda guardado «por subir» y lo dice', () async {
      final backend = FakeEventBackend()..error = const ChatException('Sin conexión', retryable: true, code: 'offline');
      final c = controller(backend);
      await c.start();
      await c.add('Cita', DateTime(2026, 12, 5, 9));
      await c.sync();
      expect(c.syncState, SyncState.offline);
      expect(c.pending, 1);
    });

    test('los de un día: los de todo el día primero y luego por hora; uno sin fin cuenta en su día', () async {
      final c = controller(null);
      await c.start();
      await c.add('Tarde', DateTime(2026, 12, 4, 17));
      await c.add('Mañana', DateTime(2026, 12, 4, 8), endsAt: DateTime(2026, 12, 4, 9));
      await c.add('Fiesta', DateTime(2026, 12, 4), allDay: true);
      await c.add('Otro día', DateTime(2026, 12, 5, 8));
      expect(c.on(DateTime(2026, 12, 4)).map((e) => e.title), ['Fiesta', 'Mañana', 'Tarde']);
      expect(c.on(DateTime(2026, 12, 5)).map((e) => e.title), ['Otro día']);
    });

    test('se recuerdan en el teléfono entre aperturas', () async {
      final store = MemoryEventStore();
      final a = controller(null, store: store);
      await a.start();
      await a.add('Guardado', DateTime(2026, 12, 6, 12));
      final b = controller(null, store: store);
      await b.start();
      expect(b.items.single.title, 'Guardado');
    });
  });

  group('los calendarios', () {
    test('salen los de siempre; uno nuevo toma un color libre; ocultar y mostrar', () async {
      final store = MemoryCalendarListStore();
      final c = CalendarListController(store);
      expect(c.calendars.map((x) => x.name), ['Personal', 'Trabajo', 'Estudio']);
      await c.add('Gimnasio');
      expect(c.byName('Gimnasio')!.color, isNot(anyOf(c.colorOf('Personal'), c.colorOf('Trabajo'), c.colorOf('Estudio'))));
      await c.toggle('Trabajo');
      expect(c.shows('Trabajo'), isFalse);
      expect(store.list.firstWhere((x) => x.name == 'Trabajo').hidden, isTrue);
      await c.adopt(['Familia', 'Personal']);
      expect(c.calendars.map((x) => x.name), contains('Familia'));
    });
  });

  group('la pantalla', () {
    late EventController events;
    late CalendarListController calendars;

    Future<void> open(WidgetTester tester, {FakeEventBackend? backend}) async {
      useLandscape(tester);
      reduceMotion(tester);
      events = controller(backend);
      calendars = CalendarListController(MemoryCalendarListStore());
      await tester.runAsync(events.start);
      await tester.runAsync(() => events.add('Reunión', DateTime(2026, 12, 4, 15), endsAt: DateTime(2026, 12, 4, 16), description: 'Sala 3', calendar: 'Trabajo'));
      await tester.runAsync(() => events.add('Cena', DateTime(2026, 12, 8, 21), calendar: 'Personal'));
      await tester.pumpWidget(MaterialApp(theme: buildTheme(), home: Scaffold(body: CalendarSection(events: events, calendars: calendars, now: () => now))));
      await tester.pumpAndSettle();
    }

    testWidgets('la fecha grande, el mes con sus días y la lista de calendarios a la izquierda; el día por horas a la derecha', (tester) async {
      await open(tester);
      expect(find.text('Diciembre 4, 2026'), findsOneWidget);
      expect(find.text('DICIEMBRE 2026'), findsOneWidget);
      expect(find.byKey(const Key('day-2026-12-25')), findsOneWidget);
      for (final name in ['Personal', 'Trabajo', 'Estudio']) {
        expect(find.text(name), findsOneWidget);
      }
      expect(find.text('Reunión'), findsOneWidget);
      expect(find.text('Sala 3'), findsOneWidget);
      expect(find.text('15:00–16:00'), findsOneWidget);
      expect(find.byKey(const Key('calendar-now')), findsOneWidget); // hoy: la línea de la hora
      final left = tester.getRect(find.byKey(const Key('calendar-month')));
      final event = tester.getRect(find.text('Reunión'));
      expect(left.center.dx, lessThan(event.left));
    });

    testWidgets('tocar otro día lo enseña; ya no sale la línea de ahora', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('day-2026-12-8')));
      await tester.pumpAndSettle();
      expect(find.text('Cena'), findsOneWidget);
      expect(find.text('Reunión'), findsNothing);
      expect(find.byKey(const Key('calendar-now')), findsNothing);
      expect(find.text('Diciembre 8, 2026'), findsOneWidget);
    });

    testWidgets('ocultar un calendario quita sus eventos del día', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.byKey(const Key('calendar-toggle-Trabajo')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('calendar-toggle-Trabajo')));
      await tester.pumpAndSettle();
      expect(find.text('Reunión'), findsNothing);
      expect(find.text('MOSTRAR'), findsOneWidget);
    });

    testWidgets('tocar una hora vacía abre el editor a esa hora y guardar crea el evento', (tester) async {
      await open(tester);
      final hour = find.byKey(const Key('hour-11'));
      await tester.ensureVisible(hour);
      await tester.pumpAndSettle();
      await tester.tapAt(tester.getTopLeft(hour) + const Offset(300, 40));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-editor')), findsOneWidget);
      expect(find.text('11:00'), findsWidgets);
      await tester.enterText(find.byKey(const Key('event-title')), 'Dentista');
      await tester.tap(find.byKey(const Key('event-calendar-Estudio')));
      await tester.tap(find.byKey(const Key('event-save')));
      await tester.pumpAndSettle();
      final created = events.items.firstWhere((e) => e.title == 'Dentista');
      expect(created.startsAt.toLocal(), DateTime(2026, 12, 4, 11));
      expect(created.endsAt!.toLocal(), DateTime(2026, 12, 4, 12));
      expect(created.calendar, 'Estudio');
      expect(find.text('Dentista'), findsOneWidget);
    });

    testWidgets('tocar un evento deja editarlo y borrarlo (con confirmación)', (tester) async {
      await open(tester);
      await tester.ensureVisible(find.text('Reunión'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Reunión'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('event-delete')), findsOneWidget);
      await tester.tap(find.byKey(const Key('event-delete')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Borrar').last);
      await tester.pumpAndSettle();
      expect(events.items.where((e) => e.title == 'Reunión'), isEmpty);
      expect(find.text('Reunión'), findsNothing);
    });

    testWidgets('si falta la tabla en Supabase lo dice', (tester) async {
      final backend = FakeEventBackend()..error = const ChatException('Falta crear el calendario: ejecuta Server/supabase/calendar.sql en Supabase.', code: 'no_events');
      await open(tester, backend: backend);
      await tester.runAsync(events.sync);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('calendar-missing')), findsOneWidget);
      expect(find.textContaining('calendar.sql'), findsOneWidget);
    });
  });
}
