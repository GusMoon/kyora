import 'dart:async';

import 'package:flutter/material.dart';

import '../models/event.dart';
import '../state/event_controller.dart';
import '../state/habit_controller.dart';
import '../state/reminder_controller.dart';
import '../state/task_controller.dart';
import '../theme.dart';
import '../util/agenda.dart';
import '../util/format.dart';
import 'agenda_editors.dart';
import 'cyber/cyber_grid.dart';
import 'cyber/cyber_occupancy.dart';
import 'event_editor.dart';
import 'reminder_editor.dart';
import 'task_detail_page.dart';
import 'widgets/agenda_card.dart';
import 'widgets/app_backdrop.dart';
import 'widgets/flat_form.dart';
import 'widgets/focus_space.dart';
import 'widgets/section_motion.dart';

export '../util/agenda.dart' show addDays, dateOnly, mondayOf, monthNames, minutesLabel, habitDaysLabel, shortDayLabel;
export 'agenda_editors.dart' show showHabitEditor, showQuickTaskEditor;
export 'widgets/agenda_card.dart' show SquareCheck;

/// El calendario de KyraAdmin como **una lista de tarjetas** (estilo CyberKyora, colocadas en la **retícula del fondo**): sin vistas de
/// semana ni de mes y sin barra de arriba. **Una tarjeta por cada día con algo** (tareas, recordatorios, hábitos y eventos); la de **hoy** se
/// ve abierta y las demás, cerradas. Después, **SIN FECHA** (tareas sin entrega) y **TERMINADOS** (lo que ya se hizo).
///
/// - Tocar o deslizar una tarjeta enseña u oculta lo suyo; tocar o deslizar una fila la abre con sus datos y sus acciones (hecho, editar,
///   borrar); solo una fila abierta a la vez.
/// - La casilla de cada fila la marca como hecha al instante; al terminar una tarea o un recordatorio, pasa a TERMINADOS.
/// - **Doble toque** en cualquier parte abre el panel para **crear** algo nuevo.
/// - Deslizar hacia abajo desde arriba lo pone al día con Supabase (además de Realtime, al volver a la app y tras cada cambio).
/// - Todo mide cuadros enteros de la retícula y la lista se detiene siempre sobre sus líneas.
///
/// Vive dentro de Inicio (al tocar la hora); «atrás» llama a [onClose].
class AgendaView extends StatefulWidget {
  const AgendaView({super.key, this.tasks, this.reminders, this.habits, this.events, this.now, this.onClose});

  final Future<TaskController>? tasks;
  final Future<ReminderController>? reminders;
  final Future<HabitController>? habits;
  final Future<EventController>? events;

  /// El reloj (en las pruebas, uno fijo).
  final DateTime Function()? now;

  /// Cerrar la lista (volver al tablero de Inicio). Si no es nulo, «atrás» lo llama.
  final VoidCallback? onClose;

  @override
  State<AgendaView> createState() => _AgendaViewState();
}

class _AgendaViewState extends State<AgendaView> {
  TaskController? _tasks;
  ReminderController? _reminders;
  HabitController? _habits;
  EventController? _events;

  /// La fila abierta (`<clase>-<id>`), o `null`.
  String? _expanded;

  /// Las tarjetas que se abrieron o se cerraron a mano (por su id); las demás: abierta la de hoy y cerradas las otras.
  final Map<String, bool> _cardOpen = {};

  DateTime get _clock => (widget.now ?? DateTime.now)();
  DateTime get _today => dateOnly(_clock);

  @override
  void initState() {
    super.initState();
    _attach<TaskController>(widget.tasks, (c) => _tasks = c);
    _attach<ReminderController>(widget.reminders, (c) => _reminders = c);
    _attach<HabitController>(widget.habits, (c) => _habits = c);
    _attach<EventController>(widget.events, (c) => _events = c);
  }

  void _attach<T>(Future<T>? future, void Function(T controller) set) {
    future?.then((c) {
      if (mounted) setState(() => set(c));
    });
  }

  @override
  void didUpdateWidget(covariant AgendaView old) {
    super.didUpdateWidget(old);
    // si se cerró sesión (o entró otra cuenta) los controladores son otros: se vuelven a pedir
    if (old.tasks != widget.tasks) {
      _tasks = null;
      _attach<TaskController>(widget.tasks, (c) => _tasks = c);
    }
    if (old.reminders != widget.reminders) {
      _reminders = null;
      _attach<ReminderController>(widget.reminders, (c) => _reminders = c);
    }
    if (old.habits != widget.habits) {
      _habits = null;
      _attach<HabitController>(widget.habits, (c) => _habits = c);
    }
    if (old.events != widget.events) {
      _events = null;
      _attach<EventController>(widget.events, (c) => _events = c);
    }
  }

  // ---- lo que hay ----

  Set<AgendaKind> get _kinds => {
    if (widget.events != null) AgendaKind.event,
    if (widget.tasks != null) AgendaKind.task,
    if (widget.reminders != null) AgendaKind.reminder,
    if (widget.habits != null) AgendaKind.habit,
  };

  AgendaData get _data {
    final habits = _habits;
    return AgendaData(
      events: _events?.items ?? const [],
      tasks: _tasks?.roots() ?? const [],
      reminders: _reminders?.items ?? const [],
      habitsOn: habits?.habitsFor,
      habitDone: habits?.isDone,
      taskProgress: _tasks?.progress,
    );
  }

  /// Pone al día todo con Supabase a mano (deslizando hacia abajo).
  Future<void> _refresh() async {
    await Future.wait([
      if (_tasks != null) _tasks!.sync(),
      if (_habits != null) _habits!.sync(),
      if (_reminders != null) _reminders!.sync(),
      if (_events != null) _events!.sync(),
    ]);
  }

  /// El estado de la sincronización de lo que se ve: `null` si todo va bien.
  String? get _syncProblem {
    final list = <(SyncState, String?)>[
      if (_tasks != null) (_tasks!.syncState, _tasks!.syncError),
      if (_habits != null) (_habits!.syncState, _habits!.syncError),
      if (_reminders != null) (_reminders!.syncState, _reminders!.syncError),
      if (_events != null) (_events!.syncState, _events!.syncError),
    ];
    for (final (state, error) in list) {
      if (state == SyncState.offline) return 'Sin conexión: se actualizará al volver.';
      if (state == SyncState.error) return error ?? 'No se pudo actualizar.';
    }
    return null;
  }

  // ---- acciones ----

  /// El doble toque: el panel para crear algo (elegir qué) y su editor, para hoy.
  Future<void> _create() async {
    final c = context.colors;
    final at = _today;
    final choice = await showFocusPanel<String>(
      context,
      title: 'Crear',
      builder: (sheet) => SafeArea(
        child: Column(
          key: const Key('cal-create'),
          mainAxisSize: MainAxisSize.min,
          children: [
            if (widget.tasks != null)
              AddOption(key: const Key('cal-add-task'), icon: Icons.check_box_outlined, label: 'Tarea', color: c.tasks, onTap: () => Navigator.of(sheet).pop('task')),
            if (widget.reminders != null)
              AddOption(key: const Key('cal-add-reminder'), icon: Icons.notifications_none_rounded, label: 'Recordatorio', color: c.reminders, onTap: () => Navigator.of(sheet).pop('reminder')),
            if (widget.habits != null)
              AddOption(key: const Key('cal-add-habit'), icon: Icons.repeat_rounded, label: 'Hábito', color: c.habits, onTap: () => Navigator.of(sheet).pop('habit')),
            if (widget.events != null)
              AddOption(key: const Key('cal-add-event'), icon: Icons.event_outlined, label: 'Evento', color: Color(colorValue(eventColors.first)), onTap: () => Navigator.of(sheet).pop('event')),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || choice == null) return;
    switch (choice) {
      case 'event':
        final events = _events ?? await widget.events;
        if (events != null && mounted) await showEventEditor(context, events, day: at);
      case 'task':
        final tasks = _tasks ?? await widget.tasks;
        if (tasks != null && mounted) await showQuickTaskEditor(context, tasks, at);
      case 'reminder':
        final reminders = _reminders ?? await widget.reminders;
        if (reminders != null && mounted) await showReminderEditor(context, reminders, day: at);
      case 'habit':
        final habits = _habits ?? await widget.habits;
        if (habits != null && mounted) await showHabitEditor(context, habits);
    }
  }

  /// Editar una cosa (su editor de siempre; la tarea, en su ficha).
  void _edit(AgendaItem item) {
    switch (item.kind) {
      case AgendaKind.event:
        final e = _events?.byId(item.id);
        if (e != null) unawaited(showEventEditor(context, _events!, existing: e));
      case AgendaKind.reminder:
        final r = _reminders?.rowById(item.id);
        if (r != null) unawaited(showReminderEditor(context, _reminders!, existing: r));
      case AgendaKind.task:
        final tasks = _tasks;
        if (tasks != null) unawaited(Navigator.of(context).push(QuickPageRoute<void>(builder: (_) => TaskDetailPage(controller: tasks, taskId: item.id))));
      case AgendaKind.habit:
        final h = _habits?.byId(item.id);
        if (h != null) unawaited(showHabitEditor(context, _habits!, existing: h));
    }
  }

  /// La casilla de una cosa: la marca o la desmarca. Un hábito de un día que todavía no llega no se marca.
  void _toggle(AgendaItem item) {
    switch (item.kind) {
      case AgendaKind.event:
        break;
      case AgendaKind.reminder:
        final r = _reminders?.rowById(item.id);
        if (r != null) unawaited(_reminders!.toggleDone(r));
      case AgendaKind.task:
        final t = _tasks?.byId(item.id);
        if (t != null) unawaited(_tasks!.toggleDone(t));
      case AgendaKind.habit:
        final h = _habits?.byId(item.id);
        if (h != null) unawaited(_habits!.toggle(h, item.day));
    }
  }

  bool _canToggle(AgendaItem item) => switch (item.kind) {
    AgendaKind.event => false,
    AgendaKind.habit => !(_habits?.isFuture(item.day) ?? item.day.isAfter(_today)),
    _ => true,
  };

  /// Borrar, después de confirmarlo.
  Future<void> _delete(AgendaItem item) async {
    final c = context.colors;
    final sure = await showFocusPanel<bool>(
      context,
      title: 'Borrar',
      builder: (panel) => FocusDialog(
        content: Text('¿Borrar «${item.title}»?', style: lcdStatus(color: c.ink)),
        actions: [
          TextButton(key: const Key('cal-delete-cancel'), onPressed: () => Navigator.of(panel).pop(false), child: const Text('Cancelar')),
          TextButton(key: const Key('cal-delete-confirm'), onPressed: () => Navigator.of(panel).pop(true), child: Text('Borrar', style: TextStyle(color: c.warn))),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    setState(() => _expanded = null);
    switch (item.kind) {
      case AgendaKind.event:
        final e = _events?.byId(item.id);
        if (e != null) await _events!.delete(e);
      case AgendaKind.reminder:
        final r = _reminders?.rowById(item.id);
        if (r != null) await _reminders!.delete(r);
      case AgendaKind.task:
        final t = _tasks?.byId(item.id);
        if (t != null) await _tasks!.delete(t);
      case AgendaKind.habit:
        final h = _habits?.byId(item.id);
        if (h != null) await _habits!.delete(h);
    }
  }

  // ---- dibujo ----

  String _keyOf(AgendaItem item) => '${item.kind.name}-${item.id}';

  /// Una fila. Claves: `cal-<clase>-<id>` (la fila), `cal-<clase>-check-<id>` (su casilla; los eventos no la llevan) y, abierta,
  /// `cal-details-<id>`.
  Widget _row(BuildContext context, AgendaItem item, double cell, {bool overdue = false}) {
    final color = itemColor(context, item);
    final name = item.kind.name;
    final key = _keyOf(item);
    final open = _expanded == key;
    final tone = overdue ? context.colors.warn : color;
    return AgendaRow(
      key: Key('cal-$name-${item.id}'),
      item: item,
      tone: tone,
      cell: cell,
      expanded: open,
      onToggle: () => setState(() => _expanded = open ? null : key),
      check: item.kind == AgendaKind.event
          ? null
          : SquareCheck(
              key: Key('cal-$name-check-${item.id}'),
              color: tone,
              done: item.done,
              label: item.title,
              alignment: Alignment.center,
              onTap: _canToggle(item) ? () => _toggle(item) : null,
            ),
      details: open ? _details(context, item) : null,
    );
  }

  /// Lo de dentro de una tarjeta abierta: sus datos y sus acciones.
  Widget _details(BuildContext context, AgendaItem item) {
    final c = context.colors;
    final stats = <(String, String)>[];
    String? note;
    switch (item.kind) {
      case AgendaKind.task:
        final t = _tasks?.byId(item.id);
        if (t != null) {
          stats.add(('Estado', t.status.label));
          stats.add(('Entrega', t.due == null ? 'Sin fecha' : '${longDate(t.due!)} · ${clockText(t.due!)}'));
          final progress = _tasks!.progress(t);
          if (progress.total > 0) stats.add(('Subtareas', '${progress.done} de ${progress.total}'));
          if (t.expectedMin != null) stats.add(('Tiempo previsto', '${t.expectedMin} min'));
          note = t.description.trim();
        }
      case AgendaKind.reminder:
        final r = _reminders?.rowById(item.id);
        if (r != null) {
          stats.add(('Cuándo', '${longDate(r.at)} · ${clockText(r.at)}'));
          stats.add(('Estado', r.done ? 'Hecho' : 'Pendiente'));
          note = r.notes.trim();
        }
      case AgendaKind.habit:
        final h = _habits?.byId(item.id);
        if (h != null) {
          stats.add(('Días', habitDaysLabel(h.weekdays)));
          stats.add(('Aviso', h.remindAt == null ? 'Sin aviso' : minutesLabel(h.remindAt!)));
          stats.add(('Hoy', item.done ? 'Cumplido' : 'Pendiente'));
        }
      case AgendaKind.event:
        final e = _events?.byId(item.id);
        stats.add(('Cuándo', '${longDate(item.day)} · ${item.footer}'));
        note = e?.description.trim();
    }
    final canDone = item.kind != AgendaKind.event && _canToggle(item);
    final doneLabel = switch (item.kind) {
      AgendaKind.habit => item.done ? 'Desmarcar hoy' : 'Marcar hoy',
      _ => item.done ? 'Pendiente' : 'Hecho',
    };
    return Padding(
      key: Key('cal-details-${item.id}'),
      padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(height: 1, color: Colors.white.withValues(alpha: 0.10)),
          for (final (label, value) in stats) FlatStat(label: label, padding: const EdgeInsets.symmetric(vertical: 8), child: Text(value, style: TextStyle(fontFamily: bodyFont, fontSize: 16, color: c.ink))),
          if (note != null && note.isNotEmpty)
            FlatStat(label: 'Notas', padding: const EdgeInsets.symmetric(vertical: 8), last: true, child: Text(note, style: TextStyle(fontFamily: bodyFont, fontSize: 15, height: 1.35, color: c.ink))),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (canDone) _Action(key: Key('cal-action-done-${item.id}'), label: doneLabel, color: c.accent, filled: true, onTap: () => _toggle(item)),
              _Action(key: Key('cal-action-edit-${item.id}'), label: item.kind == AgendaKind.task ? 'Abrir ficha' : 'Editar', color: c.ink, onTap: () => _edit(item)),
              _Action(key: Key('cal-action-delete-${item.id}'), label: 'Borrar', color: c.warn, onTap: () => unawaited(_delete(item))),
            ],
          ),
        ],
      ),
    );
  }

  /// Una tarjeta de la lista (un día, SIN FECHA o TERMINADOS). Claves: `cal-section-<id>` (con su entrada), `cal-card-<id>` (la tarjeta) y
  /// `cal-head-<id>` (su cabecera, lo que se toca para abrirla).
  Widget _section(BuildContext context, AgendaSection section, int index, double cell) {
    final c = context.colors;
    final id = switch (section.kind) {
      AgendaSectionKind.day => 'day-${dayKeyOf(section.day!)}',
      AgendaSectionKind.undated => 'undated',
      AgendaSectionKind.done => 'done',
    };
    final (title, subtitle) = switch (section.kind) {
      AgendaSectionKind.day => dayCardTitle(section.day!, _today),
      AgendaSectionKind.undated => ('SIN FECHA', 'TAREAS SIN ENTREGA'),
      AgendaSectionKind.done => ('TERMINADOS', 'LO QUE YA HICISTE'),
    };
    final done = section.kind == AgendaSectionKind.done;
    final pending = section.pending;
    final countLabel = done ? (section.items.length == 1 ? 'HECHO' : 'HECHOS') : (pending == 1 ? 'FALTA' : 'FALTAN');
    final open = _cardOpen[id] ?? (section.kind == AgendaSectionKind.day && section.day == _today);
    final tone = section.overdue ? c.warn : (done ? c.dim : c.accent);
    return FlyIn(
      key: Key('cal-section-$id'),
      edge: index.isEven ? MotionEdge.left : MotionEdge.right,
      order: index.clamp(0, SectionMotion.maxOrder),
      child: AgendaDayCard(
        key: Key('cal-card-$id'),
        headKey: Key('cal-head-$id'),
        order: index.clamp(0, SectionMotion.maxOrder),
        cell: cell,
        title: title,
        subtitle: subtitle,
        count: (done ? section.items.length : pending).toString().padLeft(2, '0'),
        countLabel: countLabel,
        tone: tone,
        expanded: open,
        onToggle: () => setState(() => _cardOpen[id] = !open),
        rows: [for (final item in section.items) _row(context, item, cell, overdue: section.overdue)],
      ),
    );
  }

  /// Un aviso (sin conexión, notificaciones bloqueadas, la lista vacía): también de cuadros enteros, que son su contenedor (el fondo los
  /// pinta); solo lleva una franja de su color a la izquierda.
  Widget _note(String text, {required Color color, required double cell, Key? key}) => CellOccupant(
    child: GridSnap(
      cell: cell,
      child: Container(
        key: key,
        alignment: Alignment.centerLeft,
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: color.withValues(alpha: 0.8), width: 3))),
        child: Text(text, style: lcdStatus(color: color)),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final listen = Listenable.merge([_tasks, _reminders, _habits, _events]);
    return PopScope(
      canPop: widget.onClose == null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) widget.onClose?.call();
      },
      child: ListenableBuilder(
        listenable: listen,
        builder: (context, _) {
          final c = context.colors;
          final sections = agendaSections(_data, _today, kinds: _kinds);
          // la retícula del fondo: cuatro columnas entre los márgenes de 16 px, y su primera línea, `boardTop` bajo el borde de la lista
          final cell = CyberGrid(width: MediaQuery.sizeOf(context).width, top: CyberGrid.boardTop).cell;
          final problem = _syncProblem;
          final blocked = _reminders?.notificationsBlocked ?? false;
          return GestureDetector(
            key: const Key('cal-list'),
            behavior: HitTestBehavior.opaque,
            // doble toque en cualquier parte: crear algo nuevo
            onDoubleTap: () => unawaited(_create()),
            child: RefreshIndicator(
              onRefresh: _refresh,
              color: c.accent,
              child: ListView(
                physics: GridScrollPhysics(cell: cell, parent: const AlwaysScrollableScrollPhysics()),
                padding: EdgeInsets.fromLTRB(CyberGrid.defaultMargin, CyberGrid.boardTop, CyberGrid.defaultMargin, 32 + MediaQuery.paddingOf(context).bottom),
                children: [
                  if (problem != null) _note(problem, color: c.warn, cell: cell, key: const Key('cal-sync-problem')),
                  if (blocked)
                    _note(
                      'Las notificaciones están desactivadas: los recordatorios y los hábitos se guardan pero no avisarán. Actívalas para esta app en los ajustes del teléfono.',
                      color: c.warn,
                      cell: cell,
                      key: const Key('reminders-blocked'),
                    ),
                  for (var i = 0; i < sections.length; i++) _section(context, sections[i], i, cell),
                  if (sections.isEmpty)
                    FlyIn(
                      edge: MotionEdge.bottom,
                      child: _note('Nada pendiente. Toca dos veces para crear algo.', color: c.dim, cell: cell, key: const Key('cal-empty')),
                    ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

/// La clave de un día (`yyyy-mm-dd`), para encontrarlo en la lista.
String dayKeyOf(DateTime day) => '${day.year.toString().padLeft(4, '0')}-${day.month.toString().padLeft(2, '0')}-${day.day.toString().padLeft(2, '0')}';

/// Un botón de una tarjeta abierta: texto mono en mayúsculas dentro de un filo fino; [filled], lleno de su color.
class _Action extends StatelessWidget {
  const _Action({super.key, required this.label, required this.color, required this.onTap, this.filled = false});

  final String label;
  final Color color;
  final bool filled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Semantics(
      button: true,
      label: label,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          height: 40,
          padding: const EdgeInsets.symmetric(horizontal: 14),
          alignment: Alignment.center,
          decoration: BoxDecoration(color: filled ? color : null, border: Border.all(color: filled ? color : color.withValues(alpha: 0.4))),
          child: Text(label.toUpperCase(), style: TextStyle(fontFamily: monoFont, fontSize: 15, letterSpacing: 1, fontWeight: FontWeight.w600, color: filled ? c.onAccent : color)),
        ),
      ),
    );
  }
}
