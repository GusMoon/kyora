import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/event.dart';
import '../../state/calendar_list_controller.dart';
import '../../state/event_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../server/file_navigator.dart' show confirmHolo;

/// El editor de un evento, en un panel del holograma: título, nota, calendario, día, hora de inicio y de fin (o todo el día). Sin [event]
/// crea uno el día [day] a la hora [startHour]; con él, lo edita y deja borrarlo.
Future<void> showEventEditor(
  BuildContext context, {
  required EventController events,
  required CalendarListController calendars,
  required DateTime day,
  int startHour = 9,
  CalendarEvent? event,
}) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Cerrar',
  barrierColor: Colors.black.withValues(alpha: 0.6),
  transitionDuration: Holo.fast,
  transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => _EventEditor(events: events, calendars: calendars, day: day, startHour: startHour, event: event),
);

class _EventEditor extends StatefulWidget {
  const _EventEditor({required this.events, required this.calendars, required this.day, required this.startHour, this.event});

  final EventController events;
  final CalendarListController calendars;
  final DateTime day;
  final int startHour;
  final CalendarEvent? event;

  @override
  State<_EventEditor> createState() => _EventEditorState();
}

class _EventEditorState extends State<_EventEditor> {
  late final TextEditingController _title = TextEditingController(text: widget.event?.title ?? '');
  late final TextEditingController _note = TextEditingController(text: widget.event?.description ?? '');
  late DateTime _day;
  late TimeOfDay _start;
  late TimeOfDay _end;
  late bool _allDay = widget.event?.allDay ?? false;
  late String _calendar = widget.event?.calendar ?? (widget.calendars.calendars.isEmpty ? defaultCalendar : widget.calendars.calendars.first.name);
  String? _error;

  @override
  void initState() {
    super.initState();
    final e = widget.event;
    final start = e?.startsAt.toLocal() ?? DateTime(widget.day.year, widget.day.month, widget.day.day, widget.startHour);
    final end = e?.endsAt?.toLocal() ?? start.add(const Duration(hours: 1));
    _day = DateTime(start.year, start.month, start.day);
    _start = TimeOfDay.fromDateTime(start);
    _end = TimeOfDay.fromDateTime(end);
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime _at(TimeOfDay t) => DateTime(_day.year, _day.month, _day.day, t.hour, t.minute);

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) return setState(() => _error = 'Ponle un título.');
    final starts = _allDay ? DateTime(_day.year, _day.month, _day.day) : _at(_start);
    var ends = _allDay ? null : _at(_end);
    if (ends != null && !ends.isAfter(starts)) ends = ends.add(const Duration(days: 1)); // termina pasada la medianoche
    final color = widget.calendars.colorOf(_calendar);
    final e = widget.event;
    if (e == null) {
      await widget.events.add(title, starts, endsAt: ends, allDay: _allDay, description: _note.text, calendar: _calendar, color: color);
    } else {
      await widget.events.update(e, title: title, description: _note.text, startsAt: starts, endsAt: ends, allDay: _allDay, calendar: _calendar, color: color);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final e = widget.event!;
    if (!await confirmHolo(context, title: '¿Borrar «${e.title}»?', subtitle: 'Se borra también en tus otros dispositivos.')) return;
    await widget.events.delete(e);
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _pickTime(bool start) async {
    final picked = await showTimePicker(context: context, initialTime: start ? _start : _end, builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!));
    if (picked == null) return;
    setState(() {
      if (start) {
        final length = _at(_end).difference(_at(_start));
        _start = picked;
        _end = TimeOfDay.fromDateTime(_at(picked).add(length.isNegative ? const Duration(hours: 1) : length));
      } else {
        _end = picked;
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    String time(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
    Widget box(String label, String value, VoidCallback onTap, Key key) => HoloTap(
      key: key,
      onTap: onTap,
      builder: (context, pressed) => HoloPanel(
        active: pressed,
        glow: false,
        radius: 8,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Holo.label(size: 9, color: c.dim, glow: false)),
            const SizedBox(height: 3),
            Text(value, style: Holo.mono(size: 15, color: c.ink)),
          ],
        ),
      ),
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 640),
        child: Material(
          type: MaterialType.transparency,
          child: HoloPanel(
            key: const Key('event-editor'),
            padding: const EdgeInsets.all(18),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const HoloIcon(HoloGlyph.calendar, size: 20),
                      const SizedBox(width: 10),
                      Text(widget.event == null ? 'NUEVO EVENTO' : 'EVENTO', style: Holo.label(size: 13, color: c.accent)),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('event-title'),
                    controller: _title,
                    autofocus: widget.event == null,
                    textCapitalization: TextCapitalization.sentences,
                    style: Holo.text(size: 18),
                    decoration: InputDecoration(hintText: 'Título', errorText: _error, isDense: true),
                    onChanged: (_) => _error == null ? null : setState(() => _error = null),
                  ),
                  const SizedBox(height: 10),
                  TextField(
                    key: const Key('event-note'),
                    controller: _note,
                    maxLines: 2,
                    minLines: 1,
                    style: Holo.text(size: 15),
                    decoration: const InputDecoration(hintText: 'Nota (opcional)', isDense: true),
                  ),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(child: box('DÍA', '${_day.day} ${monthName(_day.month).substring(0, 3)} ${_day.year}', () => unawaited(_pickDay()), const Key('event-day'))),
                      const SizedBox(width: 8),
                      if (!_allDay) ...[
                        Expanded(child: box('DESDE', time(_start), () => unawaited(_pickTime(true)), const Key('event-start'))),
                        const SizedBox(width: 8),
                        Expanded(child: box('HASTA', time(_end), () => unawaited(_pickTime(false)), const Key('event-end'))),
                        const SizedBox(width: 8),
                      ],
                      Column(
                        children: [
                          Text('TODO EL DÍA', style: Holo.label(size: 9, color: c.dim, glow: false)),
                          Switch(key: const Key('event-all-day'), value: _allDay, onChanged: (v) => setState(() => _allDay = v)),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text('CALENDARIO', style: Holo.label(size: 9.5, color: c.dim, glow: false)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final cal in widget.calendars.calendars)
                        GestureDetector(
                          key: Key('event-calendar-${cal.name}'),
                          onTap: () => setState(() => _calendar = cal.name),
                          child: AnimatedContainer(
                            duration: Holo.fast,
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(20),
                              color: cal.name == _calendar ? _hex(cal.color).withValues(alpha: 0.25) : Colors.transparent,
                              border: Border.all(color: _hex(cal.color).withValues(alpha: cal.name == _calendar ? 1 : 0.4)),
                            ),
                            child: Text(cal.name, style: Holo.text(size: 14, color: c.ink)),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 18),
                  Row(
                    children: [
                      if (widget.event != null) HoloTextButton(key: const Key('event-delete'), label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: () => unawaited(_delete())),
                      const Spacer(),
                      HoloTextButton(label: 'Cancelar', onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 10),
                      HoloTextButton(key: const Key('event-save'), label: 'Guardar', primary: true, onTap: () => unawaited(_save())),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  static Color _hex(String hex) {
    final value = int.tryParse('ff${hex.replaceAll('#', '')}', radix: 16);
    return value == null ? holoBlue : Color(value);
  }
}
