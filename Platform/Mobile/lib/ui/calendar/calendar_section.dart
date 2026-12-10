import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/event.dart';
import '../../state/agenda_controller.dart';
import '../../state/calendar_list_controller.dart';
import '../../state/event_controller.dart';
import '../../state/row_controller.dart';
import '../../state/weather_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import 'agenda_panes.dart';
import 'event_editor.dart';

/// Convierte `#rrggbb` en un color (el azul del holograma si no se entiende).
Color colorFromHex(String hex) {
  final clean = hex.replaceAll('#', '');
  final value = int.tryParse(clean.length == 6 ? 'ff$clean' : clean, radix: 16);
  return value == null ? holoBlue : Color(value);
}

/// **Calendar** (como la referencia 10, en el estilo del holograma):
///
/// * **Izquierda**: la fecha grande con el día de la semana y el clima; el **mes** en cuadrícula con sus flechas (los días con eventos llevan un
///   punto; el elegido va encendido y hoy lleva un aro), y la **lista de calendarios** con su color y «OCULTAR» / «MOSTRAR». «+» crea uno.
/// * **Derecha**: **el día elegido por horas**, con los eventos como tarjetas (título, nota y hora) y la **línea de la hora actual** si es hoy.
///   Tocar una hora vacía crea un evento a esa hora; tocar uno lo edita o lo borra.
///
/// Los eventos se guardan en el teléfono y se sincronizan con Supabase (`Server/supabase/calendar.sql`); si falta la tabla, lo dice.
///
/// Con la [agenda], la derecha tiene **pestañas**: «Agenda» (el día, con sus recordatorios y tareas encima), «Hábitos», «Recordatorios» y
/// «Tareas». Eso se guarda **solo en el teléfono**; los recordatorios y los hábitos con hora avisan aunque la app esté cerrada.
class CalendarSection extends StatefulWidget {
  const CalendarSection({super.key, required this.events, required this.calendars, this.agenda, this.weather, this.now});

  final EventController events;
  final CalendarListController calendars;
  final AgendaController? agenda;
  final WeatherController? weather;
  final DateTime Function()? now;

  /// El alto de una hora en la línea del día.
  static const hourHeight = 64.0;

  @override
  State<CalendarSection> createState() => _CalendarSectionState();
}

/// Las pestañas de la derecha.
enum CalendarTab { agenda, habits, reminders, tasks }

const calendarTabLabel = {CalendarTab.agenda: 'Agenda', CalendarTab.habits: 'Hábitos', CalendarTab.reminders: 'Recordatorios', CalendarTab.tasks: 'Tareas'};

class _CalendarSectionState extends State<CalendarSection> with WidgetsBindingObserver {
  CalendarTab _tab = CalendarTab.agenda;
  late DateTime _today = _dayOf(_now());
  late DateTime _selected = _today;
  late DateTime _month = DateTime(_today.year, _today.month);
  final _timeline = ScrollController();
  Timer? _tick;

  DateTime _now() => (widget.now?.call() ?? DateTime.now()).toLocal();
  static DateTime _dayOf(DateTime t) => DateTime(t.year, t.month, t.day);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(widget.events.sync());
    unawaited(widget.agenda?.start());
    widget.events.addListener(_adopt);
    // la línea de la hora se mueve con el reloj
    _tick = Timer.periodic(const Duration(minutes: 1), (_) {
      if (mounted) setState(() => _today = _dayOf(_now()));
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNow());
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(widget.events.sync());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.events.removeListener(_adopt);
    _tick?.cancel();
    _timeline.dispose();
    super.dispose();
  }

  /// Los calendarios que llegan en los eventos (de otro dispositivo) entran en la lista.
  void _adopt() => unawaited(widget.calendars.adopt(widget.events.calendars));

  /// Lleva la línea del día a la hora de ahora (o a las 8 si no es hoy).
  void _scrollToNow() {
    if (!_timeline.hasClients) return;
    final hour = _selected == _today ? _now().hour - 1 : 7;
    final target = (hour.clamp(0, 23) * CalendarSection.hourHeight).clamp(0.0, _timeline.position.maxScrollExtent);
    _timeline.jumpTo(target);
  }

  void _pick(DateTime day) {
    setState(() {
      _selected = day;
      if (day.month != _month.month || day.year != _month.year) _month = DateTime(day.year, day.month);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _scrollToNow());
  }

  Future<void> _newAt(int hour) => showEventEditor(context, events: widget.events, calendars: widget.calendars, day: _selected, startHour: hour);

  Future<void> _edit(CalendarEvent event) => showEventEditor(context, events: widget.events, calendars: widget.calendars, day: _selected, event: event);

  Future<void> _newCalendar() async {
    final name = await askHoloText(context, title: 'Nuevo calendario', hint: 'Nombre (Gimnasio, Familia…)', confirm: 'Crear');
    if (name != null) await widget.calendars.add(name);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.events, widget.calendars, ?widget.weather, ?widget.agenda]),
      builder: (context, _) => Padding(
        key: const Key('calendar-section'),
        padding: const EdgeInsets.fromLTRB(16, 2, 16, 6),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SizedBox(width: 300, child: _left(context)),
            const SizedBox(width: 14),
            Expanded(child: _right(context)),
          ],
        ),
      ),
    );
  }

  // ---------- la derecha: las pestañas ----------

  Widget _right(BuildContext context) {
    final agenda = widget.agenda;
    if (agenda == null) return _day(context);
    final body = switch (_tab) {
      CalendarTab.agenda => _day(context),
      CalendarTab.habits => HoloPanel(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: HabitsPane(agenda: agenda, day: _selected)),
      CalendarTab.reminders => HoloPanel(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: RemindersPane(agenda: agenda, day: _selected)),
      CalendarTab.tasks => HoloPanel(padding: const EdgeInsets.fromLTRB(12, 8, 12, 4), child: TasksPane(agenda: agenda, day: _selected)),
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _tabs(context, agenda),
        const SizedBox(height: 6),
        Expanded(child: body),
      ],
    );
  }

  Widget _tabs(BuildContext context, AgendaController agenda) {
    final c = context.colors;
    String? count(CalendarTab tab) => switch (tab) {
      CalendarTab.agenda => null,
      CalendarTab.habits => () {
        final due = agenda.habitsOn(_today);
        return due.isEmpty ? null : '${due.where((h) => h.doneOn(_today)).length}/${due.length}';
      }(),
      CalendarTab.reminders => agenda.pendingReminders == 0 ? null : '${agenda.pendingReminders}',
      CalendarTab.tasks => agenda.pendingTasks == 0 ? null : '${agenda.pendingTasks}',
    };
    return Container(
      height: 30,
      decoration: BoxDecoration(border: Border.all(color: c.accent.withValues(alpha: 0.5)), borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          for (final tab in CalendarTab.values)
            Expanded(
              child: GestureDetector(
                key: Key('calendar-tab-${tab.name}'),
                behavior: HitTestBehavior.opaque,
                onTap: () => setState(() => _tab = tab),
                child: AnimatedContainer(
                  duration: Holo.fast,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: tab == _tab ? c.accent.withValues(alpha: 0.85) : Colors.transparent, borderRadius: BorderRadius.circular(7)),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Flexible(
                        child: FittedBox(
                          fit: BoxFit.scaleDown,
                          child: Text(calendarTabLabel[tab]!.toUpperCase(), style: Holo.label(size: 9.5, spacing: 1.2, color: tab == _tab ? Holo.deep : c.ink, glow: false)),
                        ),
                      ),
                      if (count(tab) != null) ...[
                        const SizedBox(width: 6),
                        Text(count(tab)!, style: Holo.mono(size: 10, color: tab == _tab ? Holo.deep : c.accent, weight: FontWeight.w700)),
                      ],
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  // ---------- la izquierda ----------

  List<CalendarEvent> _visibleOn(DateTime day) => [
    for (final e in widget.events.on(day))
      if (widget.calendars.shows(e.calendar)) e,
  ];

  Widget _left(BuildContext context) {
    final c = context.colors;
    final weather = widget.weather?.weather;
    final first = DateTime(_month.year, _month.month);
    final lead = first.weekday - 1; // los días del mes anterior que se ven al principio (empieza en lunes)
    final start = first.subtract(Duration(days: lead));
    // todo se desplaza: en un teléfono en horizontal no cabe de una vez
    return ListView(
      key: const Key('calendar-left'),
      padding: EdgeInsets.zero,
      children: [
        // la fecha grande y el clima
        Row(
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${monthName(_selected.month)} ${_selected.day}, ${_selected.year}',
                    key: const Key('calendar-date'),
                    style: Holo.text(size: 20, weight: FontWeight.w700),
                  ),
                  Text(weekdayName(_selected.weekday).toUpperCase(), style: Holo.label(size: 11, color: c.accent)),
                ],
              ),
            ),
            if (weather != null)
              Row(
                children: [
                  const HoloIcon(HoloGlyph.weather, size: 22),
                  const SizedBox(width: 6),
                  Text(
                    '${weather.temperature.round()}°',
                    key: const Key('calendar-weather'),
                    style: Holo.label(size: 16, color: c.ink),
                  ),
                ],
              ),
          ],
        ),
        const SizedBox(height: 8),
        // el mes
        HoloPanel(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  HoloIconButton(
                    key: const Key('calendar-prev'),
                    size: 32,
                    icon: HoloIcon(HoloGlyph.back, size: 14, color: c.ink),
                    onTap: () => setState(() => _month = DateTime(_month.year, _month.month - 1)),
                  ),
                  Expanded(
                    child: Text(
                      '${monthName(_month.month)} ${_month.year}'.toUpperCase(),
                      key: const Key('calendar-month'),
                      textAlign: TextAlign.center,
                      style: Holo.label(size: 12, color: c.ink),
                    ),
                  ),
                  HoloIconButton(
                    key: const Key('calendar-next'),
                    size: 32,
                    icon: HoloIcon(HoloGlyph.forward, size: 14, color: c.ink),
                    onTap: () => setState(() => _month = DateTime(_month.year, _month.month + 1)),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              Row(
                children: [
                  for (final d in weekdayShort)
                    Expanded(
                      child: Center(
                        child: Text(d, style: Holo.mono(size: 11, color: c.dim)),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 4),
              for (var week = 0; week < 6; week++)
                Row(
                  children: [
                    for (var d = 0; d < 7; d++)
                      Expanded(
                        child: Builder(
                          builder: (context) {
                            final day = DateTime(start.year, start.month, start.day + week * 7 + d);
                            final inMonth = day.month == _month.month;
                            final selected = day == _selected;
                            final today = day == _today;
                            final events = _visibleOn(day);
                            return GestureDetector(
                              key: Key('day-${day.year}-${day.month}-${day.day}'),
                              behavior: HitTestBehavior.opaque,
                              onTap: () => _pick(day),
                              child: SizedBox(
                                height: 30,
                                child: Column(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    AnimatedContainer(
                                      duration: Holo.fast,
                                      width: 24,
                                      height: 22,
                                      alignment: Alignment.center,
                                      decoration: BoxDecoration(
                                        color: selected ? c.accent : Colors.transparent,
                                        borderRadius: BorderRadius.circular(6),
                                        border: today && !selected ? Border.all(color: c.accent) : null,
                                        boxShadow: selected ? [BoxShadow(color: c.accent.withValues(alpha: 0.5), blurRadius: 10)] : null,
                                      ),
                                      child: Text(
                                        '${day.day}',
                                        style: Holo.mono(
                                          size: 13,
                                          color: selected ? Holo.deep : (inMonth ? c.ink : c.dim.withValues(alpha: 0.45)),
                                          weight: selected ? FontWeight.w700 : FontWeight.w400,
                                        ),
                                      ),
                                    ),
                                    SizedBox(
                                      height: 6,
                                      child: events.isEmpty && !(widget.agenda?.hasSomethingOn(day) ?? false)
                                          ? null
                                          : Container(
                                              width: 4,
                                              height: 4,
                                              margin: const EdgeInsets.only(top: 2),
                                              decoration: BoxDecoration(
                                                shape: BoxShape.circle,
                                                // los eventos con el color de su calendario; los recordatorios y las tareas, con el acento
                                                color: events.isEmpty ? c.accent : colorFromHex(widget.calendars.colorOf(events.first.calendar)),
                                              ),
                                            ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        // los calendarios
        Row(
          children: [
            Text('CALENDARIOS', style: Holo.label(size: 11, color: c.dim, glow: false)),
            const Spacer(),
            HoloIconButton(
              key: const Key('calendar-new-list'),
              size: 30,
              icon: HoloIcon(HoloGlyph.plus, size: 14, color: c.ink),
              onTap: () => unawaited(_newCalendar()),
              tooltip: 'Nuevo calendario',
            ),
          ],
        ),
        Column(
          children: [
            for (final cal in widget.calendars.calendars)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Row(
                  children: [
                    Container(
                      width: 10,
                      height: 10,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: colorFromHex(cal.color),
                        boxShadow: [BoxShadow(color: colorFromHex(cal.color).withValues(alpha: 0.6), blurRadius: 6)],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(cal.name, style: Holo.text(size: 15, color: cal.hidden ? c.dim : c.ink)),
                    ),
                    GestureDetector(
                      key: Key('calendar-toggle-${cal.name}'),
                      onTap: () => unawaited(widget.calendars.toggle(cal.name)),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                        child: Text(cal.hidden ? 'MOSTRAR' : 'OCULTAR', style: Holo.label(size: 10, color: c.accent, glow: false)),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ],
    );
  }

  // ---------- el día ----------

  Widget _day(BuildContext context) {
    final c = context.colors;
    final events = _visibleOn(_selected);
    final allDay = [
      for (final e in events)
        if (e.allDay) e,
    ];
    final timed = [
      for (final e in events)
        if (!e.allDay) e,
    ];
    final sync = widget.events;
    final missing = sync.syncCode == 'no_events';
    return HoloPanel(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(_selected == _today ? 'HOY' : weekdayName(_selected.weekday).toUpperCase(), style: Holo.label(size: 14, color: c.ink)),
              const SizedBox(width: 10),
              Text(
                '${events.length} evento${events.length == 1 ? '' : 's'}',
                key: const Key('calendar-count'),
                style: Holo.mono(size: 12, color: c.dim),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(textAlign: TextAlign.right, maxLines: 1, overflow: TextOverflow.ellipsis, switch (sync.syncState) {
                  SyncState.syncing => 'sincronizando…',
                  SyncState.offline => sync.pending > 0 ? '${sync.pending} por subir' : 'sin conexión',
                  SyncState.error => 'error',
                  SyncState.idle => sync.pending > 0 ? '${sync.pending} por subir' : 'al día',
                }, style: Holo.mono(size: 11, color: sync.syncState == SyncState.error ? c.warn : c.dim)),
              ),
              const SizedBox(width: 10),
              if (_selected != _today)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: HoloTextButton(key: const Key('calendar-today'), label: 'Hoy', onTap: () => _pick(_today)),
                ),
              HoloTextButton(
                key: const Key('calendar-add'),
                label: 'Evento',
                glyph: HoloGlyph.plus,
                primary: true,
                onTap: () => unawaited(_newAt(_selected == _today ? (_now().hour + 1).clamp(0, 23) : 9)),
              ),
            ],
          ),
          if (missing)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                sync.syncError ?? '',
                key: const Key('calendar-missing'),
                style: Holo.text(size: 14, color: c.warn),
              ),
            ),
          if (widget.agenda != null) AgendaDayStrip(agenda: widget.agenda!, day: _selected),
          if (allDay.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final e in allDay) _AllDayChip(event: e, color: colorFromHex(widget.calendars.colorOf(e.calendar)), onTap: () => unawaited(_edit(e))),
                ],
              ),
            ),
          const SizedBox(height: 8),
          const HoloLine(glow: false),
          Expanded(
            child: SingleChildScrollView(
              key: const Key('calendar-timeline'),
              controller: _timeline,
              child: SizedBox(
                height: 24 * CalendarSection.hourHeight,
                child: LayoutBuilder(builder: (context, box) => _timelineBody(context, box.maxWidth, timed)),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _timelineBody(BuildContext context, double width, List<CalendarEvent> timed) {
    final c = context.colors;
    const gutter = 64.0;
    const h = CalendarSection.hourHeight;
    final dayStart = _selected;
    double yOf(DateTime t) => t.difference(dayStart).inMinutes / 60 * h;
    // los que se pisan se reparten en columnas
    final lanes = <List<CalendarEvent>>[];
    final laneOf = <String, int>{};
    // un evento sin fin ocupa a la vista lo que su tarjeta: tres cuartos de hora
    DateTime shownEnd(CalendarEvent e) => e.end.isAfter(e.startsAt.add(const Duration(minutes: 45))) ? e.end : e.startsAt.add(const Duration(minutes: 45));
    for (final e in timed) {
      var placed = false;
      for (var i = 0; i < lanes.length; i++) {
        if (!shownEnd(lanes[i].last).isAfter(e.startsAt)) {
          lanes[i].add(e);
          laneOf[e.id] = i;
          placed = true;
          break;
        }
      }
      if (!placed) {
        lanes.add([e]);
        laneOf[e.id] = lanes.length - 1;
      }
    }
    final laneWidth = (width - gutter - 8) / (lanes.isEmpty ? 1 : lanes.length);
    final now = _now();
    return Stack(
      children: [
        // las horas: tocar una vacía crea un evento ahí
        for (var hour = 0; hour < 24; hour++)
          Positioned(
            left: 0,
            right: 0,
            top: hour * h,
            height: h,
            child: GestureDetector(
              key: Key('hour-$hour'),
              behavior: HitTestBehavior.opaque,
              onTap: () => unawaited(_newAt(hour)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: gutter,
                    child: Text('${hour.toString().padLeft(2, '0')}:00', style: Holo.mono(size: 12, color: c.dim)),
                  ),
                  Expanded(
                    child: Container(margin: const EdgeInsets.only(top: 8), height: 1, color: c.accent.withValues(alpha: 0.1)),
                  ),
                ],
              ),
            ),
          ),
        // los eventos
        for (final e in timed)
          Builder(
            builder: (context) {
              final start = e.startsAt.toLocal();
              final end = e.end.toLocal();
              final top = yOf(start).clamp(0.0, 24 * h) + 8;
              final height = (yOf(end) - yOf(start)).clamp(h * 0.75, 24 * h);
              final color = colorFromHex(widget.calendars.colorOf(e.calendar));
              return Positioned(
                left: gutter + laneOf[e.id]! * laneWidth,
                width: laneWidth - 6,
                top: top,
                height: height - 4,
                child: _EventCard(key: Key('event-${e.id}'), event: e, color: color, onTap: () => unawaited(_edit(e))),
              );
            },
          ),
        // la línea de ahora
        if (_selected == _today)
          Positioned(
            left: 0,
            right: 0,
            top: yOf(now) + 8 - 10,
            height: 20,
            child: IgnorePointer(
              child: Row(
                children: [
                  Container(
                    key: const Key('calendar-now'),
                    width: gutter - 6,
                    padding: const EdgeInsets.symmetric(vertical: 2),
                    decoration: BoxDecoration(color: c.warn, borderRadius: BorderRadius.circular(4)),
                    alignment: Alignment.center,
                    child: Text(
                      clockText(now),
                      style: Holo.mono(size: 11, color: Colors.white, weight: FontWeight.w700),
                    ),
                  ),
                  Expanded(
                    child: Container(
                      height: 1.5,
                      decoration: BoxDecoration(
                        color: c.warn,
                        boxShadow: [BoxShadow(color: c.warn.withValues(alpha: 0.7), blurRadius: 6)],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

/// Un evento con hora: una tarjeta con la barra de su color, el título, la nota y la hora arriba a la derecha.
class _EventCard extends StatelessWidget {
  const _EventCard({super.key, required this.event, required this.color, required this.onTap});

  final CalendarEvent event;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final start = event.startsAt.toLocal();
    final end = event.endsAt?.toLocal();
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.fromLTRB(12, 6, 10, 6),
        decoration: BoxDecoration(
          color: color.withValues(alpha: pressed ? 0.24 : 0.13),
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: color, width: 3)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    event.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Holo.text(size: 15, weight: FontWeight.w600, color: c.ink),
                  ),
                ),
                HoloIcon(HoloGlyph.bell, size: 12, color: c.dim, glow: false),
                const SizedBox(width: 4),
                Text(end == null ? clockText(start) : '${clockText(start)}–${clockText(end)}', style: Holo.mono(size: 11.5, color: c.dim)),
              ],
            ),
            if (event.description.isNotEmpty)
              Flexible(
                child: Text(
                  event.description,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: Holo.text(size: 13, color: c.dim),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _AllDayChip extends StatelessWidget {
  const _AllDayChip({required this.event, required this.color, required this.onTap});

  final CalendarEvent event;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => GestureDetector(
    key: Key('event-${event.id}'),
    onTap: onTap,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.18),
        borderRadius: BorderRadius.circular(6),
        border: Border.all(color: color.withValues(alpha: 0.7)),
      ),
      child: Text('${event.title} · todo el día', style: Holo.text(size: 13, color: context.colors.ink)),
    ),
  );
}
