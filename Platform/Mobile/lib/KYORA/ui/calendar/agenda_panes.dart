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
import '../widgets/hack_text.dart';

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
        HackText(title, style: Holo.label(size: 13, color: c.ink)),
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

/// Qué es una tarjeta de la agenda.
enum AgendaKind { reminder, task, habit }

/// Una tarjeta de la agenda **en su hora** de la línea del día: la barra del color de su tipo (recordatorio, tarea o hábito), la casilla,
/// el título, la hora y un detalle (la nota, «2/5 subtareas», «rutina 1/3»). Tocarla la edita; la casilla la marca.
class AgendaSlotCard extends StatelessWidget {
  const AgendaSlotCard({
    super.key,
    required this.kind,
    required this.title,
    required this.time,
    required this.onTap,
    this.detail = '',
    this.done = false,
    this.alert = false,
    this.onCheck,
  });

  final AgendaKind kind;
  final String title;
  final String time;
  final String detail;
  final bool done;
  final bool alert;
  final VoidCallback? onCheck;
  final VoidCallback onTap;

  static HoloGlyph glyphOf(AgendaKind kind) => switch (kind) {
    AgendaKind.reminder => HoloGlyph.bell,
    AgendaKind.task => HoloGlyph.list,
    AgendaKind.habit => HoloGlyph.refresh,
  };

  static String labelOf(AgendaKind kind) => switch (kind) {
    AgendaKind.reminder => 'RECORDATORIO',
    AgendaKind.task => 'TAREA',
    AgendaKind.habit => 'HÁBITO',
  };

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final color = switch (kind) {
      AgendaKind.reminder => c.reminders,
      AgendaKind.task => c.tasks,
      AgendaKind.habit => c.habits,
    };
    final ink = done ? c.dim : (alert ? c.warn : c.ink);
    return HoloTap(
      onTap: onTap,
      builder: (context, pressed) => Container(
        padding: const EdgeInsets.fromLTRB(2, 2, 10, 2),
        decoration: BoxDecoration(
          color: color.withValues(alpha: done ? 0.05 : (pressed ? 0.24 : 0.12)),
          borderRadius: BorderRadius.circular(8),
          border: Border(left: BorderSide(color: color.withValues(alpha: done ? 0.4 : 1), width: 3)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AgendaCheck(key: key is ValueKey<String> ? Key('${(key! as ValueKey<String>).value}-check') : null, done: done, round: kind != AgendaKind.task, color: color, onTap: onCheck),
            Expanded(
              // A short slot (45 min) has no room for the second line: the detail then follows the title on one line.
              child: LayoutBuilder(
                builder: (context, box) {
                  final short = box.maxHeight.isFinite && box.maxHeight < 46;
                  return Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text.rich(
                            TextSpan(
                              text: title,
                              style: Holo.text(size: 14.5, weight: FontWeight.w600, color: ink).copyWith(decoration: done ? TextDecoration.lineThrough : null),
                              children: [
                                if (short && detail.isNotEmpty) TextSpan(text: '  $detail', style: Holo.text(size: 12, color: c.dim)),
                              ],
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        HoloIcon(glyphOf(kind), size: 12, color: done ? c.dim : color, glow: false),
                        const SizedBox(width: 4),
                        Text(time, style: Holo.mono(size: 11.5, color: alert && !done ? c.warn : c.dim)),
                      ],
                    ),
                    if (!short)
                      Text(
                        [labelOf(kind).toLowerCase(), if (detail.isNotEmpty) detail].join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Holo.text(size: 12, color: c.dim),
                      ),
                  ],
                ),
              );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Las filas de los pasos de una rutina o de las subtareas, debajo de su hábito o tarea: cada una con su casilla.
class _SubRows extends StatelessWidget {
  const _SubRows({required this.keyPrefix, required this.items, required this.onToggle, this.enabled = true});

  final String keyPrefix;
  final List<(String title, bool done)> items;
  final void Function(int index) onToggle;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: const EdgeInsets.only(left: 34, bottom: 4),
      child: Column(
        children: [
          for (var j = 0; j < items.length; j++)
            SizedBox(
              height: 34,
              child: Row(
                children: [
                  AgendaCheck(key: Key('$keyPrefix-$j'), done: items[j].$2, round: true, onTap: enabled ? () => onToggle(j) : null),
                  const SizedBox(width: 2),
                  Expanded(
                    child: Text(
                      items[j].$1,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Holo.text(size: 13.5, color: items[j].$2 ? c.dim : c.ink).copyWith(decoration: items[j].$2 ? TextDecoration.lineThrough : null),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// El botón que abre o cierra los pasos (o subtareas) de una fila: «RUTINA 1/3 ▾».
class _SubToggle extends StatelessWidget {
  const _SubToggle({super.key, required this.label, required this.open, required this.onTap});

  final String label;
  final bool open;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
        decoration: BoxDecoration(
          color: c.accent.withValues(alpha: open ? 0.18 : 0.05),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: c.accent.withValues(alpha: open ? 0.9 : 0.45)),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label, style: Holo.label(size: 8.5, spacing: 0.8, color: c.ink, glow: false)),
            const SizedBox(width: 3),
            Icon(open ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 14, color: c.accent),
          ],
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

/// **Hábitos**: primero los que tocan el día elegido, por hora (los que se hacen antes arriba), y luego los demás. Cada uno con sus días,
/// su racha y la casilla del día. Una **rutina** lleva «RUTINA 1/3»: al tocarlo se despliegan sus pasos para marcarlos uno a uno.
class HabitsPane extends StatefulWidget {
  const HabitsPane({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  State<HabitsPane> createState() => _HabitsPaneState();
}

class _HabitsPaneState extends State<HabitsPane> {
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final agenda = widget.agenda;
    final day = widget.day;
    final all = agenda.habits;
    final habits = [...all.where((h) => h.isOn(day)), ...all.where((h) => !h.isOn(day))];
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
                    final open = _open.contains(h.id) && h.steps.isNotEmpty;
                    final stepsDone = h.stepsDoneOn(day);
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Row(
                          key: Key('habit-row-$i'),
                          check: on
                              ? AgendaCheck(key: Key('habit-check-$i'), round: true, done: h.doneOn(day), onTap: future ? null : () => unawaited(agenda.toggleHabit(h, day)))
                              : const SizedBox(width: 34),
                          title: h.title,
                          done: on && h.doneOn(day),
                          subtitle: [
                            if (!on) 'hoy no toca',
                            if (h.timeMinute != null) 'a las ${minuteText(h.timeMinute!)}',
                            if (h.alertMinute != null) 'con aviso',
                          ].join(' · '),
                          onTap: () => unawaited(showHabitEditor(context, agenda: agenda, habit: h)),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              if (h.steps.isNotEmpty) ...[
                                _SubToggle(
                                  key: Key('habit-steps-$i'),
                                  label: 'RUTINA ${on ? '${stepsDone.length}/' : ''}${h.steps.length}',
                                  open: open,
                                  onTap: () => setState(() => _open.contains(h.id) ? _open.remove(h.id) : _open.add(h.id)),
                                ),
                                const SizedBox(width: 8),
                              ],
                              for (var d = 1; d <= 7; d++)
                                SizedBox(
                                  width: 13,
                                  child: Text(
                                    weekdayLetters[d - 1],
                                    textAlign: TextAlign.center,
                                    style: Holo.mono(size: 10.5, color: h.days.contains(d) ? c.accent : c.dim.withValues(alpha: 0.4), weight: d == day.weekday ? FontWeight.w700 : FontWeight.w400),
                                  ),
                                ),
                              const SizedBox(width: 8),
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
                        ),
                        if (open)
                          _SubRows(
                            keyPrefix: 'habit-step-$i',
                            items: [for (final s in h.steps) (s.title, stepsDone.contains(s.id))],
                            enabled: on && !future,
                            onToggle: (j) => unawaited(agenda.toggleHabitStep(h, h.steps[j].id, day)),
                          ),
                      ],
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

/// **Tareas**: las pendientes (las que vencen antes primero, por día y hora; las atrasadas en aviso) y las hechas al final, tachadas. Las
/// que tienen subtareas llevan «SUBTAREAS 1/3»: al tocarlo se despliegan para marcarlas (hechas todas, la tarea queda hecha).
class TasksPane extends StatefulWidget {
  const TasksPane({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  State<TasksPane> createState() => _TasksPaneState();
}

class _TasksPaneState extends State<TasksPane> {
  final Set<String> _open = {};

  @override
  Widget build(BuildContext context) {
    final agenda = widget.agenda;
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
              ? _empty(context, 'No tienes tareas.\nAñade una; si le pones día y hora, sale a esa hora en la agenda.')
              : ListView.builder(
                  itemCount: items.length,
                  itemBuilder: (context, i) {
                    final t = items[i];
                    final late = t.overdueOn(today) || (!t.done && (t.at?.isBefore(today) ?? false));
                    final open = _open.contains(t.id) && t.subtasks.isNotEmpty;
                    final when = t.due == null ? null : '${agendaDay(t.due!, today)}${t.minute == null ? '' : ' ${minuteText(t.minute!)}'}';
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        _Row(
                          key: Key('task-row-$i'),
                          check: AgendaCheck(key: Key('task-check-$i'), done: t.done, onTap: () => unawaited(agenda.toggleTask(t))),
                          title: t.title,
                          subtitle: [
                            if (when != null) late ? 'venció $when' : 'para $when',
                            if (t.notes.isNotEmpty) t.notes,
                          ].join(' · '),
                          done: t.done,
                          alert: late,
                          onTap: () => unawaited(showTaskEditor(context, agenda: agenda, task: t)),
                          trailing: t.subtasks.isEmpty
                              ? null
                              : _SubToggle(
                                  key: Key('task-subs-$i'),
                                  label: 'SUBTAREAS ${t.subtasksDone}/${t.subtasks.length}',
                                  open: open,
                                  onTap: () => setState(() => _open.contains(t.id) ? _open.remove(t.id) : _open.add(t.id)),
                                ),
                        ),
                        if (open)
                          _SubRows(
                            keyPrefix: 'task-sub-$i',
                            items: [for (final s in t.subtasks) (s.title, s.done)],
                            onToggle: (j) => unawaited(agenda.toggleSubtask(t, t.subtasks[j].id)),
                          ),
                      ],
                    );
                  },
                ),
        ),
      ],
    );
  }
}

/// En la vista del día, **lo que no tiene hora**: las tareas de ese día sin hora (hoy, también las atrasadas) y los hábitos sin hora que
/// tocan, en fichas pequeñas. Tocar una la marca. Lo que tiene hora va como tarjeta en su hora de la línea del día.
class AgendaDayStrip extends StatelessWidget {
  const AgendaDayStrip({super.key, required this.agenda, required this.day});

  final AgendaController agenda;
  final DateTime day;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final d = dayOnly(day);
    final tasks = [
      for (final t in agenda.tasksOn(day))
        if (t.at == null || dayOnly(t.at!) != d) t,
    ];
    final habits = [
      for (final h in agenda.habitsOn(day))
        if (h.timeMinute == null) h,
    ];
    final future = d.isAfter(dayOnly(agenda.now));
    if (tasks.isEmpty && habits.isEmpty) return const SizedBox.shrink();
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
            for (final h in habits)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: chip(
                  key: Key('day-habit-${h.id}'),
                  glyph: h.doneOn(day) ? HoloGlyph.check : HoloGlyph.refresh,
                  text: h.steps.isEmpty ? h.title : '${h.title} ${h.stepsDoneOn(day).length}/${h.steps.length}',
                  done: h.doneOn(day),
                  alert: false,
                  onTap: future ? () {} : () => unawaited(agenda.toggleHabit(h, day)),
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

/// Una lista que se edita dentro de un editor (las subtareas de una tarea, los pasos de una rutina): cada elemento con su «×» y, abajo,
/// un campo para añadir otro (Enter o «+»). Lo escrito en el campo sin añadir también cuenta al guardar ([pending]).
class _DraftList extends StatefulWidget {
  const _DraftList({required this.label, required this.hint, required this.keyPrefix, required this.items, required this.onChanged, required this.onPending});

  final String label;
  final String hint;
  final String keyPrefix;
  final List<AgendaDraft> items;
  final ValueChanged<List<AgendaDraft>> onChanged;
  final ValueChanged<String> onPending;

  @override
  State<_DraftList> createState() => _DraftListState();
}

class _DraftListState extends State<_DraftList> {
  final _field = TextEditingController();

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _add() {
    final text = _field.text.trim();
    if (text.isEmpty) return;
    widget.onChanged([...widget.items, (id: null, title: text)]);
    _field.clear();
    widget.onPending('');
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    final items = widget.items;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('${widget.label}${items.isEmpty ? '' : ' · ${items.length}'}', style: Holo.label(size: 9, color: c.dim, glow: false)),
        const SizedBox(height: 4),
        for (var i = 0; i < items.length; i++)
          SizedBox(
            height: 32,
            child: Row(
              children: [
                Text('${i + 1}.', style: Holo.mono(size: 12, color: c.accent)),
                const SizedBox(width: 8),
                Expanded(child: Text(items[i].title, maxLines: 1, overflow: TextOverflow.ellipsis, style: Holo.text(size: 14, color: c.ink))),
                GestureDetector(
                  key: Key('${widget.keyPrefix}-remove-$i'),
                  behavior: HitTestBehavior.opaque,
                  onTap: () => widget.onChanged([...items]..removeAt(i)),
                  child: Padding(padding: const EdgeInsets.all(6), child: HoloIcon(HoloGlyph.close, size: 12, color: c.dim, glow: false)),
                ),
              ],
            ),
          ),
        Row(
          children: [
            Expanded(
              child: TextField(
                key: Key('${widget.keyPrefix}-new'),
                controller: _field,
                textCapitalization: TextCapitalization.sentences,
                style: Holo.text(size: 14),
                decoration: InputDecoration(hintText: widget.hint, isDense: true),
                onChanged: widget.onPending,
                onSubmitted: (_) => _add(),
              ),
            ),
            const SizedBox(width: 8),
            HoloTextButton(key: Key('${widget.keyPrefix}-add'), label: 'Añadir', glyph: HoloGlyph.plus, onTap: _add),
          ],
        ),
      ],
    );
  }
}

/// Los elementos del editor más lo escrito sin añadir.
List<AgendaDraft> _withPending(List<AgendaDraft> items, String pending) => [...items, if (pending.trim().isNotEmpty) (id: null, title: pending.trim())];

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
  late int? _minute = widget.task?.minute;
  late List<AgendaDraft> _subs = [for (final s in widget.task?.subtasks ?? const <Subtask>[]) (id: s.id, title: s.title)];
  String _pending = '';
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
    final subs = _withPending(_subs, _pending);
    final minute = _due == null ? null : _minute;
    if (t == null) {
      await widget.agenda.addTask(_title.text, due: _due, minute: minute, notes: _note.text, subtasks: subs);
    } else {
      await widget.agenda.updateTask(t, title: _title.text, notes: _note.text, due: _due, clearDue: _due == null, minute: minute, clearMinute: minute == null, subtasks: subs);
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
            if (_due != null)
              Expanded(
                child: _pickBox(
                  context,
                  key: const Key('task-time'),
                  label: 'A LAS',
                  value: _minute == null ? 'Sin hora' : minuteText(_minute!),
                  onTap: () async {
                    final start = _minute == null ? TimeOfDay(hour: (now.hour + 1).clamp(0, 23), minute: 0) : TimeOfDay(hour: _minute! ~/ 60, minute: _minute! % 60);
                    final picked = await _pickTime(context, start);
                    if (picked != null) setState(() => _minute = picked.hour * 60 + picked.minute);
                  },
                ),
              ),
            const SizedBox(width: 8),
            HoloTextButton(key: const Key('task-due-today'), label: 'Hoy', onTap: () => setState(() => _due = dayOnly(now))),
            const SizedBox(width: 6),
            if (_minute != null && _due != null) ...[
              HoloTextButton(key: const Key('task-time-clear'), label: 'Sin hora', onTap: () => setState(() => _minute = null)),
              const SizedBox(width: 6),
            ],
            if (_due != null) HoloTextButton(key: const Key('task-due-clear'), label: 'Sin fecha', onTap: () => setState(() => _due = null)),
          ],
        ),
        const SizedBox(height: 12),
        _DraftList(
          label: 'SUBTAREAS',
          hint: 'Añadir una subtarea',
          keyPrefix: 'task-sub',
          items: _subs,
          onChanged: (items) => setState(() => _subs = items),
          onPending: (text) => _pending = text,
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

  /// La hora del hábito (sale a esa hora en la Agenda), o null sin hora. El aviso, si lo hay, suena a esta hora.
  late TimeOfDay? _time = switch (widget.habit?.timeMinute) {
    final m? => TimeOfDay(hour: m ~/ 60, minute: m % 60),
    null => null,
  };
  late List<AgendaDraft> _steps = [for (final s in widget.habit?.steps ?? const <HabitStep>[]) (id: s.id, title: s.title)];
  String _pending = '';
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
    final time = _time;
    final minute = time == null ? null : time.hour * 60 + time.minute;
    final alert = _alert ? minute : null;
    final steps = _withPending(_steps, _pending);
    final h = widget.habit;
    if (h == null) {
      await widget.agenda.addHabit(_title.text, _days, alertMinute: alert, minute: minute, steps: steps);
    } else {
      await widget.agenda.updateHabit(h, title: _title.text, days: _days, alertMinute: alert, clearAlert: alert == null, minute: minute, clearMinute: minute == null, steps: steps);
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
            Expanded(
              child: _pickBox(
                context,
                key: const Key('habit-time'),
                label: 'A LAS',
                value: _time == null ? 'Sin hora' : '${_two(_time!.hour)}:${_two(_time!.minute)}',
                onTap: () async {
                  final picked = await _pickTime(context, _time ?? const TimeOfDay(hour: 8, minute: 0));
                  if (picked != null) setState(() => _time = picked);
                },
              ),
            ),
            if (_time != null) ...[
              const SizedBox(width: 6),
              HoloTextButton(
                key: const Key('habit-time-clear'),
                label: 'Sin hora',
                onTap: () => setState(() {
                  _time = null;
                  _alert = false;
                }),
              ),
            ],
            const SizedBox(width: 10),
            Text('AVISARME', style: Holo.label(size: 9, color: _time == null ? c.dim.withValues(alpha: 0.5) : c.dim, glow: false)),
            Switch(
              key: const Key('habit-alert'),
              value: _alert && _time != null,
              onChanged: (v) => setState(() {
                _alert = v;
                _time ??= const TimeOfDay(hour: 8, minute: 0);
              }),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _DraftList(
          label: 'RUTINA (PASOS)',
          hint: 'Añadir un paso: calentar, sentadillas…',
          keyPrefix: 'habit-step',
          items: _steps,
          onChanged: (items) => setState(() => _steps = items),
          onPending: (text) => _pending = text,
        ),
      ],
    );
  }
}
