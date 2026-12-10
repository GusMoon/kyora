import 'dart:async';

import 'package:flutter/material.dart';

import '../../models/agenda.dart';
import '../../state/agenda_controller.dart';
import '../../theme.dart';
import '../../util/format.dart';
import '../holo/holo.dart';
import '../holo/holo_icons.dart';
import '../holo/holo_menu.dart';
import '../holo/holo_panel.dart';
import '../server/file_navigator.dart' show confirmHolo;

/// Las letras de los días (lunes primero).
const weekdayLetters = ['L', 'M', 'X', 'J', 'V', 'S', 'D'];

String _two(int n) => n.toString().padLeft(2, '0');

/// «18:05».
String clockOf(DateTime t) => '${_two(t.hour)}:${_two(t.minute)}';

/// Cuándo, en palabras cortas: «hoy 18:00», «mañana 9:05», «ayer 8:00», «12 dic 9:00» (o «12 dic 2027 9:00» en otro año).
String agendaWhen(DateTime at, DateTime now) {
  final gap = dayOnly(at).difference(dayOnly(now)).inDays;
  final time = clockOf(at);
  if (gap == 0) return 'hoy $time';
  if (gap == 1) return 'mañana $time';
  if (gap == -1) return 'ayer $time';
  final day = '${at.day} ${monthName(at.month).substring(0, 3).toLowerCase()}';
  return at.year == now.year ? '$day $time' : '$day ${at.year} $time';
}

/// Un día sin hora: «hoy», «mañana», «ayer» o «12 dic».
String agendaDay(DateTime day, DateTime now) {
  final gap = dayOnly(day).difference(dayOnly(now)).inDays;
  if (gap == 0) return 'hoy';
  if (gap == 1) return 'mañana';
  if (gap == -1) return 'ayer';
  final text = '${day.day} ${monthName(day.month).substring(0, 3).toLowerCase()}';
  return day.year == now.year ? text : '$text ${day.year}';
}

// ---------------------------------------------------------------- las listas

/// La cabecera de una lista: su nombre, un dato y el botón de añadir.
class _PaneHeader extends StatelessWidget {
  const _PaneHeader({required this.title, required this.info, required this.addLabel, required this.addKey, required this.onAdd, this.extra});

  final String title;
  final String info;
  final String addLabel;
  final Key addKey;
  final VoidCallback onAdd;
  final Widget? extra;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Row(
      children: [
        Text(title, style: Holo.label(size: 13, color: c.ink)),
        const SizedBox(width: 10),
        Expanded(child: Text(info, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 11.5, color: c.dim))),
        ?extra,
        const SizedBox(width: 8),
        HoloTextButton(key: addKey, label: addLabel, glyph: HoloGlyph.plus, primary: true, onTap: onAdd),
      ],
    );
  }
}

/// La casilla de hecho: un cuadro (redondo si `round`) que se rellena con una palomita.
class AgendaCheck extends StatelessWidget {
  const AgendaCheck({super.key, required this.done, required this.onTap, this.round = false, this.color});

  final bool done;
  final bool round;
  final VoidCallback? onTap;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final tint = color ?? c.accent;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: 34,
        height: 34,
        child: Center(
          child: AnimatedContainer(
            duration: Holo.fast,
            width: 18,
            height: 18,
            decoration: BoxDecoration(
              color: done ? tint : Colors.transparent,
              shape: round ? BoxShape.circle : BoxShape.rectangle,
              borderRadius: round ? null : BorderRadius.circular(4),
              border: Border.all(color: tint, width: 1.4),
            ),
            child: done ? Center(child: HoloIcon(HoloGlyph.check, size: 12, color: Holo.deep, glow: false)) : null,
          ),
        ),
      ),
    );
  }
}

/// Una fila de una lista: la casilla, el texto (y una línea debajo) y lo de la derecha. Tocarla la edita.
class _Row extends StatelessWidget {
  const _Row({super.key, required this.check, required this.title, required this.onTap, this.subtitle, this.trailing, this.done = false, this.alert = false});

  final Widget check;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final bool done;
  final bool alert;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = done ? c.dim : (alert ? c.warn : c.ink);
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Container(
        height: 46,
        decoration: BoxDecoration(color: pressed ? c.accent.withValues(alpha: 0.10) : Colors.transparent, borderRadius: BorderRadius.circular(8)),
        child: Row(
          children: [
            check,
            const SizedBox(width: 4),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: Holo.text(size: 14.5, weight: FontWeight.w600, color: color).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                  ),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.mono(size: 11, color: alert && !done ? c.warn : c.dim)),
                ],
              ),
            ),
            if (trailing != null) ...[const SizedBox(width: 8), trailing!],
            const SizedBox(width: 6),
          ],
        ),
      ),
    );
  }
}

Widget _empty(BuildContext context, String text) =>
    Center(child: Text(text, textAlign: TextAlign.center, style: Holo.text(size: 14, color: context.colors.dim)));

/// **Hábitos**: cada uno con sus días, su racha y la casilla del día elegido (si ese día toca).
class HabitsPane extends StatelessWidget {
  const HabitsPane({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final habits = agenda.habits;
    final due = habits.where((h) => h.isOn(day)).toList();
    final done = due.where((h) => h.doneOn(day)).length;
    final today = dayOnly(agenda.now);
    final future = dayOnly(day).isAfter(today);
    return Column(
      key: const Key('agenda-habits'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PaneHeader(
          title: 'HÁBITOS',
          info: due.isEmpty ? '${agendaDay(day, agenda.now)}: nada' : '${agendaDay(day, agenda.now)}: $done de ${due.length}',
          addLabel: 'Hábito',
          addKey: const Key('habit-add'),
          onAdd: () => unawaited(showHabitEditor(context, agenda: agenda)),
        ),
        const SizedBox(height: 6),
        const HoloLine(glow: false),
        Expanded(
          child: habits.isEmpty
              ? _empty(context, 'Aún no tienes hábitos.\nCrea uno y elige qué días toca.')
              : ListView.builder(
                  itemCount: habits.length,
                  itemBuilder: (context, i) {
                    final h = habits[i];
                    final on = h.isOn(day);
                    final streak = h.streak(agenda.now);
                    return _Row(
                      key: Key('habit-row-$i'),
                      check: on
                          ? AgendaCheck(key: Key('habit-check-$i'), round: true, done: h.doneOn(day), onTap: future ? null : () => unawaited(agenda.toggleHabit(h, day)))
                          : const SizedBox(width: 34),
                      title: h.title,
                      done: on && h.doneOn(day),
                      subtitle: [
                        if (!on) 'hoy no toca',
                        if (h.alertMinute != null) 'aviso ${_two(h.alertMinute! ~/ 60)}:${_two(h.alertMinute! % 60)}',
                      ].join(' · '),
                      onTap: () => unawaited(showHabitEditor(context, agenda: agenda, habit: h)),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          for (var d = 1; d <= 7; d++)
                            SizedBox(
                              width: 14,
                              child: Text(
                                weekdayLetters[d - 1],
                                textAlign: TextAlign.center,
                                style: Holo.mono(size: 10.5, color: h.days.contains(d) ? c.accent : c.dim.withValues(alpha: 0.4), weight: d == day.weekday ? FontWeight.w700 : FontWeight.w400),
                              ),
                            ),
                          const SizedBox(width: 10),
                          SizedBox(
                            width: 54,
                            child: Text(
                              streak == 0 ? '—' : 'RACHA $streak',
                              key: Key('habit-streak-$i'),
                              textAlign: TextAlign.right,
                              style: Holo.label(size: 9, spacing: 0.8, color: streak == 0 ? c.dim : c.accent, glow: false),
                            ),
                          ),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// **Recordatorios**: los pendientes por hora (los que ya pasaron, en aviso) y luego los hechos.
class RemindersPane extends StatelessWidget {
  const RemindersPane({super.key, required this.agenda, required this.day});

  final AgendaController agenda;

  /// El día elegido: un recordatorio nuevo empieza ese día.
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = agenda.reminders;
    return Column(
      key: const Key('agenda-reminders'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PaneHeader(
          title: 'RECORDATORIOS',
          info: '${agenda.pendingReminders} pendiente${agenda.pendingReminders == 1 ? '' : 's'}',
          addLabel: 'Recordatorio',
          addKey: const Key('reminder-add'),
          onAdd: () => unawaited(showReminderEditor(context, agenda: agenda, day: day)),
        ),
        if (agenda.alarmsBlocked)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'Las notificaciones de Kyora están apagadas: los recordatorios se guardan pero no sonarán.',
              key: const Key('agenda-blocked'),
              style: Holo.text(size: 12, color: c.warn),
            ),
          ),
        const SizedBox(height: 6),
        const HoloLine(glow: false),
        Expanded(
          child: items.isEmpty
              ? _empty(context, 'No tienes recordatorios.\nSuenan a su hora aunque la app esté cerrada.')
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final r = items[i];
                    return _Row(
                      key: Key('reminder-row-$i'),
                      check: AgendaCheck(key: Key('reminder-check-$i'), done: r.done, round: true, onTap: () => unawaited(agenda.toggleReminder(r))),
                      title: r.title,
                      subtitle: [agendaWhen(r.at, agenda.now), if (r.notes.isNotEmpty) r.notes].join(' · '),
                      done: r.done,
                      alert: agenda.isOverdue(r),
                      onTap: () => unawaited(showReminderEditor(context, agenda: agenda, day: day, reminder: r)),
                      trailing: HoloIcon(HoloGlyph.bell, size: 14, color: r.done ? c.dim : c.accent, glow: false),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// **Tareas**: las pendientes (las que vencen antes primero; las atrasadas en aviso) y las hechas al final, tachadas.
class TasksPane extends StatelessWidget {
  const TasksPane({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final items = agenda.tasks;
    final anyDone = items.any((t) => t.done);
    final today = agenda.now;
    return Column(
      key: const Key('agenda-tasks'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _PaneHeader(
          title: 'TAREAS',
          info: '${agenda.pendingTasks} por hacer',
          addLabel: 'Tarea',
          addKey: const Key('task-add'),
          onAdd: () => unawaited(showTaskEditor(context, agenda: agenda)),
          extra: anyDone
              ? HoloTextButton(
                  key: const Key('task-clear-done'),
                  label: 'Quitar hechas',
                  onTap: () async {
                    if (await confirmHolo(context, title: '¿Quitar las tareas hechas?', yes: 'Quitar')) await agenda.clearDoneTasks();
                  },
                )
              : null,
        ),
        const SizedBox(height: 6),
        const HoloLine(glow: false),
        Expanded(
          child: items.isEmpty
              ? _empty(context, 'No tienes tareas.\nAñade una; si le pones día, sale en la agenda.')
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final t = items[i];
                    final late = t.overdueOn(today);
                    return _Row(
                      key: Key('task-row-$i'),
                      check: AgendaCheck(key: Key('task-check-$i'), done: t.done, onTap: () => unawaited(agenda.toggleTask(t))),
                      title: t.title,
                      subtitle: [
                        if (t.due != null) late ? 'venció ${agendaDay(t.due!, today)}' : 'para ${agendaDay(t.due!, today)}',
                        if (t.notes.isNotEmpty) t.notes,
                      ].join(' · '),
                      done: t.done,
                      alert: late,
                      onTap: () => unawaited(showTaskEditor(context, agenda: agenda, task: t)),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// En la vista del día: los recordatorios de ese día y sus tareas (hoy, también las atrasadas), en fichas pequeñas. Tocar una tarea la
/// marca; tocar un recordatorio lo edita.
class AgendaDayStrip extends StatelessWidget {
  const AgendaDayStrip({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final reminders = agenda.remindersOn(day);
    final tasks = agenda.tasksOn(day);
    if (reminders.isEmpty && tasks.isEmpty) return const SizedBox.shrink();
    Widget chip({required Key key, required HoloGlyph glyph, required String text, required bool done, required bool alert, required VoidCallback onTap}) => GestureDetector(
      key: key,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
        decoration: BoxDecoration(
          color: (alert ? c.warn : c.accent).withValues(alpha: done ? 0.04 : 0.12),
          border: Border.all(color: (alert ? c.warn : c.accent).withValues(alpha: done ? 0.3 : 0.7)),
          borderRadius: BorderRadius.circular(14),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HoloIcon(glyph, size: 12, color: done ? c.dim : (alert ? c.warn : c.accent), glow: false),
            const SizedBox(width: 6),
            ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 190),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Holo.text(size: 12.5, color: done ? c.dim : c.ink).copyWith(decoration: done ? TextDecoration.lineThrough : null),
              ),
            ),
          ],
        ),
      ),
    );
    return Padding(
      key: const Key('agenda-day-strip'),
      padding: const EdgeInsets.only(top: 6),
      child: SizedBox(
        height: 26,
        child: ListView(
          scrollDirection: Axis.horizontal,
          children: [
            for (final r in reminders)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: chip(
                  key: Key('day-reminder-${r.id}'),
                  glyph: HoloGlyph.bell,
                  text: '${clockOf(r.at)} ${r.title}',
                  done: r.done,
                  alert: agenda.isOverdue(r),
                  onTap: () => unawaited(showReminderEditor(context, agenda: agenda, day: day, reminder: r)),
                ),
              ),
            for (final t in tasks)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: chip(
                  key: Key('day-task-${t.id}'),
                  glyph: t.done ? HoloGlyph.check : HoloGlyph.list,
                  text: t.title,
                  done: t.done,
                  alert: t.overdueOn(agenda.now),
                  onTap: () => unawaited(agenda.toggleTask(t)),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- los editores

Future<void> _showEditor(BuildContext context, Widget editor) => showGeneralDialog<void>(
  context: context,
  barrierDismissible: true,
  barrierLabel: 'Cerrar',
  barrierColor: Colors.black.withValues(alpha: 0.6),
  transitionDuration: Holo.fast,
  transitionBuilder: (context, animation, _, child) => FadeTransition(opacity: animation, child: child),
  pageBuilder: (context, _, _) => editor,
);

/// El marco de un editor: título con su icono, los campos (se desplazan si no caben) y abajo Borrar · Cancelar · Guardar.
class _EditorFrame extends StatelessWidget {
  const _EditorFrame({required this.panelKey, required this.glyph, required this.title, required this.children, required this.onSave, required this.saveKey, this.onDelete, this.deleteKey});

  final Key panelKey;
  final HoloGlyph glyph;
  final String title;
  final List<Widget> children;
  final VoidCallback onSave;
  final Key saveKey;
  final VoidCallback? onDelete;
  final Key? deleteKey;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: Material(
          type: MaterialType.transparency,
          child: HoloPanel(
            key: panelKey,
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      HoloIcon(glyph, size: 18),
                      const SizedBox(width: 10),
                      Text(title, style: Holo.label(size: 12.5, color: c.accent)),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ...children,
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      if (onDelete != null) HoloTextButton(key: deleteKey, label: 'Borrar', glyph: HoloGlyph.trash, danger: true, onTap: onDelete),
                      const Spacer(),
                      HoloTextButton(label: 'Cancelar', onTap: () => Navigator.of(context).pop()),
                      const SizedBox(width: 10),
                      HoloTextButton(key: saveKey, label: 'Guardar', primary: true, onTap: onSave),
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
}

/// Un recuadro para tocar (el día, la hora): su nombre y su valor.
Widget _pickBox(BuildContext context, {required Key key, required String label, required String value, required VoidCallback onTap}) {
  final c = context.colors;
  return HoloTap(
    key: key,
    onTap: onTap,
    builder: (context, pressed) => HoloPanel(
      active: pressed,
      glow: false,
      radius: 8,
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: Holo.label(size: 9, color: c.dim, glow: false)),
          const SizedBox(height: 2),
          Text(value, style: Holo.mono(size: 14, color: c.ink)),
        ],
      ),
    ),
  );
}

Future<DateTime?> _pickDate(BuildContext context, DateTime initial) =>
    showDatePicker(context: context, initialDate: initial, firstDate: DateTime(2000), lastDate: DateTime(2100));

Future<TimeOfDay?> _pickTime(BuildContext context, TimeOfDay initial) => showTimePicker(
  context: context,
  initialTime: initial,
  builder: (context, child) => MediaQuery(data: MediaQuery.of(context).copyWith(alwaysUse24HourFormat: true), child: child!),
);

TextField _titleField(TextEditingController controller, Key key, String hint, {required bool autofocus, String? error, VoidCallback? onChanged}) => TextField(
  key: key,
  controller: controller,
  autofocus: autofocus,
  textCapitalization: TextCapitalization.sentences,
  style: Holo.text(size: 17),
  decoration: InputDecoration(hintText: hint, errorText: error, isDense: true),
  onChanged: (_) => onChanged?.call(),
);

TextField _noteField(TextEditingController controller, Key key) => TextField(
  key: key,
  controller: controller,
  maxLines: 2,
  minLines: 1,
  style: Holo.text(size: 14),
  decoration: const InputDecoration(hintText: 'Nota (opcional)', isDense: true),
);

// ---------- tarea ----------

Future<void> showTaskEditor(BuildContext context, {required AgendaController agenda, Task? task}) => _showEditor(context, _TaskEditor(agenda: agenda, task: task));

class _TaskEditor extends StatefulWidget {
  const _TaskEditor({required this.agenda, this.task});

  final AgendaController agenda;
  final Task? task;

  @override
  State<_TaskEditor> createState() => _TaskEditorState();
}

class _TaskEditorState extends State<_TaskEditor> {
  late final _title = TextEditingController(text: widget.task?.title ?? '');
  late final _note = TextEditingController(text: widget.task?.notes ?? '');
  late DateTime? _due = widget.task?.due;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _error = 'Ponle un nombre.');
    final t = widget.task;
    if (t == null) {
      await widget.agenda.addTask(_title.text, due: _due, notes: _note.text);
    } else {
      await widget.agenda.updateTask(t, title: _title.text, notes: _note.text, due: _due, clearDue: _due == null);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final t = widget.task!;
    if (!await confirmHolo(context, title: '¿Borrar «${t.title}»?')) return;
    await widget.agenda.deleteTask(t);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.agenda.now;
    return _EditorFrame(
      panelKey: const Key('task-editor'),
      glyph: HoloGlyph.list,
      title: widget.task == null ? 'NUEVA TAREA' : 'TAREA',
      saveKey: const Key('task-save'),
      onSave: () => unawaited(_save()),
      deleteKey: const Key('task-delete'),
      onDelete: widget.task == null ? null : () => unawaited(_delete()),
      children: [
        _titleField(_title, const Key('task-title'), '¿Qué hay que hacer?', autofocus: widget.task == null, error: _error, onChanged: () {
          if (_error != null) setState(() => _error = null);
        }),
        const SizedBox(height: 8),
        _noteField(_note, const Key('task-note')),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _pickBox(
                context,
                key: const Key('task-due'),
                label: 'PARA',
                value: _due == null ? 'Sin fecha' : '${agendaDay(_due!, now)} · ${weekdayName(_due!.weekday).toLowerCase()}',
                onTap: () async {
                  final picked = await _pickDate(context, _due ?? dayOnly(now));
                  if (picked != null) setState(() => _due = picked);
                },
              ),
            ),
            const SizedBox(width: 8),
            HoloTextButton(key: const Key('task-due-today'), label: 'Hoy', onTap: () => setState(() => _due = dayOnly(now))),
            const SizedBox(width: 6),
            if (_due != null) HoloTextButton(key: const Key('task-due-clear'), label: 'Sin fecha', onTap: () => setState(() => _due = null)),
          ],
        ),
      ],
    );
  }
}

// ---------- recordatorio ----------

Future<void> showReminderEditor(BuildContext context, {required AgendaController agenda, required DateTime day, Reminder? reminder}) =>
    _showEditor(context, _ReminderEditor(agenda: agenda, day: day, reminder: reminder));

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor({required this.agenda, required this.day, this.reminder});

  final AgendaController agenda;
  final DateTime day;
  final Reminder? reminder;

  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  late final _title = TextEditingController(text: widget.reminder?.title ?? '');
  late final _note = TextEditingController(text: widget.reminder?.notes ?? '');
  late DateTime _day;
  late TimeOfDay _time;
  String? _error;

  @override
  void initState() {
    super.initState();
    final r = widget.reminder;
    final now = widget.agenda.now;
    if (r != null) {
      _day = dayOnly(r.at);
      _time = TimeOfDay.fromDateTime(r.at);
    } else {
      // en el día elegido; hoy, a la próxima hora en punto
      final today = dayOnly(now);
      _day = dayOnly(widget.day).isBefore(today) ? today : dayOnly(widget.day);
      _time = _day == today ? TimeOfDay(hour: (now.hour + 1).clamp(0, 23), minute: 0) : const TimeOfDay(hour: 9, minute: 0);
    }
  }

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  DateTime get _at => DateTime(_day.year, _day.month, _day.day, _time.hour, _time.minute);

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _error = 'Ponle un título.');
    final r = widget.reminder;
    if (r == null) {
      await widget.agenda.addReminder(_title.text, _at, notes: _note.text);
    } else {
      await widget.agenda.updateReminder(r, title: _title.text, notes: _note.text, at: _at);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final r = widget.reminder!;
    if (!await confirmHolo(context, title: '¿Borrar «${r.title}»?')) return;
    await widget.agenda.deleteReminder(r);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final now = widget.agenda.now;
    final past = !_at.isAfter(now);
    return _EditorFrame(
      panelKey: const Key('reminder-editor'),
      glyph: HoloGlyph.bell,
      title: widget.reminder == null ? 'NUEVO RECORDATORIO' : 'RECORDATORIO',
      saveKey: const Key('reminder-save'),
      onSave: () => unawaited(_save()),
      deleteKey: const Key('reminder-delete'),
      onDelete: widget.reminder == null ? null : () => unawaited(_delete()),
      children: [
        _titleField(_title, const Key('reminder-title'), '¿De qué te aviso?', autofocus: widget.reminder == null, error: _error, onChanged: () {
          if (_error != null) setState(() => _error = null);
        }),
        const SizedBox(height: 8),
        _noteField(_note, const Key('reminder-note')),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: _pickBox(
                context,
                key: const Key('reminder-day'),
                label: 'DÍA',
                value: '${agendaDay(_day, now)} · ${weekdayName(_day.weekday).toLowerCase()}',
                onTap: () async {
                  final picked = await _pickDate(context, _day);
                  if (picked != null) setState(() => _day = picked);
                },
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _pickBox(
                context,
                key: const Key('reminder-time'),
                label: 'HORA',
                value: '${_two(_time.hour)}:${_two(_time.minute)}',
                onTap: () async {
                  final picked = await _pickTime(context, _time);
                  if (picked != null) setState(() => _time = picked);
                },
              ),
            ),
          ],
        ),
        if (past)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('Esa hora ya pasó: no sonará.', key: const Key('reminder-past'), style: Holo.text(size: 12, color: context.colors.warn)),
          ),
      ],
    );
  }
}

// ---------- hábito ----------

Future<void> showHabitEditor(BuildContext context, {required AgendaController agenda, Habit? habit}) => _showEditor(context, _HabitEditor(agenda: agenda, habit: habit));

class _HabitEditor extends StatefulWidget {
  const _HabitEditor({required this.agenda, this.habit});

  final AgendaController agenda;
  final Habit? habit;

  @override
  State<_HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends State<_HabitEditor> {
  late final _title = TextEditingController(text: widget.habit?.title ?? '');
  late final Set<int> _days = {...?widget.habit?.days};
  late bool _alert = widget.habit?.alertMinute != null;
  late TimeOfDay _time = widget.habit?.alertMinute == null ? const TimeOfDay(hour: 8, minute: 0) : TimeOfDay(hour: widget.habit!.alertMinute! ~/ 60, minute: widget.habit!.alertMinute! % 60);
  String? _error;

  @override
  void initState() {
    super.initState();
    if (widget.habit == null) _days.addAll(const [1, 2, 3, 4, 5, 6, 7]); // todos los días, de entrada
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_title.text.trim().isEmpty) return setState(() => _error = 'Ponle un nombre.');
    if (_days.isEmpty) return setState(() => _error = 'Elige al menos un día.');
    final minute = _alert ? _time.hour * 60 + _time.minute : null;
    final h = widget.habit;
    if (h == null) {
      await widget.agenda.addHabit(_title.text, _days, alertMinute: minute);
    } else {
      await widget.agenda.updateHabit(h, title: _title.text, days: _days, alertMinute: minute, clearAlert: minute == null);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final h = widget.habit!;
    if (!await confirmHolo(context, title: '¿Borrar «${h.title}»?', subtitle: 'Se pierde su racha.')) return;
    await widget.agenda.deleteHabit(h);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return _EditorFrame(
      panelKey: const Key('habit-editor'),
      glyph: HoloGlyph.refresh,
      title: widget.habit == null ? 'NUEVO HÁBITO' : 'HÁBITO',
      saveKey: const Key('habit-save'),
      onSave: () => unawaited(_save()),
      deleteKey: const Key('habit-delete'),
      onDelete: widget.habit == null ? null : () => unawaited(_delete()),
      children: [
        _titleField(_title, const Key('habit-title'), 'Leer, entrenar, beber agua…', autofocus: widget.habit == null, error: _error, onChanged: () {
          if (_error != null) setState(() => _error = null);
        }),
        const SizedBox(height: 10),
        Text('QUÉ DÍAS', style: Holo.label(size: 9, color: c.dim, glow: false)),
        const SizedBox(height: 6),
        Row(
          children: [
            for (var d = 1; d <= 7; d++)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: GestureDetector(
                  key: Key('habit-day-$d'),
                  onTap: () => setState(() {
                    if (!_days.remove(d)) _days.add(d);
                    _error = null;
                  }),
                  child: AnimatedContainer(
                    duration: Holo.fast,
                    width: 34,
                    height: 34,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: _days.contains(d) ? c.accent : Colors.transparent,
                      border: Border.all(color: c.accent.withValues(alpha: _days.contains(d) ? 1 : 0.4)),
                    ),
                    child: Text(weekdayLetters[d - 1], style: Holo.mono(size: 13, color: _days.contains(d) ? Holo.deep : c.ink, weight: FontWeight.w700)),
                  ),
                ),
              ),
          ],
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Text('AVISARME', style: Holo.label(size: 9, color: c.dim, glow: false)),
            Switch(key: const Key('habit-alert'), value: _alert, onChanged: (v) => setState(() => _alert = v)),
            if (_alert)
              Expanded(
                child: _pickBox(
                  context,
                  key: const Key('habit-time'),
                  label: 'A LAS',
                  value: '${_two(_time.hour)}:${_two(_time.minute)}',
                  onTap: () async {
                    final picked = await _pickTime(context, _time);
                    if (picked != null) setState(() => _time = picked);
                  },
                ),
              ),
          ],
        ),
      ],
    );
  }
}
