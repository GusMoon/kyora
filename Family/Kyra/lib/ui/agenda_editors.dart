import 'package:flutter/material.dart';

import '../models/habit.dart';
import '../state/habit_controller.dart';
import '../state/task_controller.dart';
import '../theme.dart';
import '../util/agenda.dart';
import '../util/format.dart';
import 'widgets/cut_border.dart';
import 'widgets/form_page.dart';
import 'widgets/pixel_glyph.dart';

/// Los editores del calendario que no tienen pantalla propia (tarea rápida y hábito) y la opción del panel de crear. Se abren en un panel
/// focal (`showFocusPanel`).

/// Una opción del panel de crear: un icono en un cuadro del color de su tipo y el nombre en mayúsculas técnicas.
class AddOption extends StatelessWidget {
  const AddOption({super.key, required this.icon, required this.label, required this.color, required this.onTap});

  final IconData icon;
  final String label;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: Container(
        height: 56,
        margin: const EdgeInsets.fromLTRB(16, 4, 16, 4),
        padding: const EdgeInsets.symmetric(horizontal: 12),
        decoration: cutDecoration(color: c.field, edge: color.withValues(alpha: 0.5)),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: color.withValues(alpha: 0.14), border: Border.all(color: color.withValues(alpha: 0.7))),
              child: LcdIcon(icon, size: 20, color: color),
            ),
            const SizedBox(width: 14),
            Expanded(child: Text(label, style: lcdLabel(size: 16, color: c.ink))),
            Icon(Icons.chevron_right_rounded, color: color),
          ],
        ),
      ),
    );
  }
}

// ---------- editores ----------

/// Anota una tarea rápida, con entrega el día elegido (a una hora) o sin fecha.
Future<void> showQuickTaskEditor(BuildContext context, TaskController controller, DateTime day) {
  return showFormPage<void>(context, builder: (_) => _QuickTaskEditor(controller: controller, day: day),
  );
}

class _QuickTaskEditor extends StatefulWidget {
  const _QuickTaskEditor({required this.controller, required this.day});

  final TaskController controller;
  final DateTime day;

  @override
  State<_QuickTaskEditor> createState() => _QuickTaskEditorState();
}

class _QuickTaskEditorState extends State<_QuickTaskEditor> {
  final _name = TextEditingController();
  late DateTime _day = dateOnly(widget.day);
  TimeOfDay _time = const TimeOfDay(hour: 18, minute: 0);
  bool _dated = true;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(context: context, initialDate: _day, firstDate: DateTime(2000), lastDate: DateTime(2100));
    if (picked != null) setState(() => _day = picked);
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(context: context, initialTime: _time);
    if (picked != null) setState(() => _time = picked);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Escribe la tarea.');
      return;
    }
    final due = _dated ? DateTime(_day.year, _day.month, _day.day, _time.hour, _time.minute).toUtc() : null;
    await widget.controller.add(_name.text, due: due);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('NUEVA TAREA', style: hudLabel(color: context.colors.tasks)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('quick-task-name'),
              controller: _name,
              autofocus: true,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: '¿Qué hay que hacer?', errorText: _error),
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('quick-task-dated'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Con fecha de entrega'),
              value: _dated,
              onChanged: (v) => setState(() => _dated = v),
            ),
            if (_dated)
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('quick-task-day'),
                      onPressed: _pickDay,
                      icon: const LcdIcon(Icons.event_outlined),
                      label: Text(dayLabel(_day)),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const Key('quick-task-time'),
                      onPressed: _pickTime,
                      icon: const LcdIcon(Icons.schedule),
                      label: Text(minutesLabel(_time.hour * 60 + _time.minute)),
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 14),
            FilledButton(key: const Key('quick-task-save'), onPressed: _save, child: const Text('Guardar')),
          ],
        ),
      ),
    );
  }
}

/// Crea un hábito, o edita `existing`: nombre, días que toca y aviso opcional a una hora.
Future<void> showHabitEditor(BuildContext context, HabitController controller, {Habit? existing}) {
  return showFormPage<void>(context, builder: (_) => _HabitEditor(controller: controller, existing: existing),
  );
}

class _HabitEditor extends StatefulWidget {
  const _HabitEditor({required this.controller, this.existing});

  final HabitController controller;
  final Habit? existing;

  @override
  State<_HabitEditor> createState() => _HabitEditorState();
}

class _HabitEditorState extends State<_HabitEditor> {
  late final TextEditingController _name = TextEditingController(text: widget.existing?.name ?? '');
  late int _days = widget.existing?.weekdays ?? Habit.everyDay;
  late bool _remind = widget.existing?.remindAt != null;
  late int _at = widget.existing?.remindAt ?? 8 * 60;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _pickTime() async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: _at ~/ 60, minute: _at % 60),
    );
    if (picked != null) setState(() => _at = picked.hour * 60 + picked.minute);
  }

  Future<void> _save() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Escribe el hábito.');
      return;
    }
    if (_days == 0) {
      setState(() => _error = 'Elige al menos un día.');
      return;
    }
    final existing = widget.existing;
    if (existing == null) {
      await widget.controller.add(_name.text, weekdays: _days, remindAt: _remind ? _at : null);
    } else {
      await widget.controller.update(existing, name: _name.text, weekdays: _days, remindAt: _remind ? _at : null);
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    await widget.controller.delete(widget.existing!);
    if (mounted) Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.colors;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.existing == null ? 'Nuevo hábito' : 'Editar hábito', style: display(size: 20, color: c.ink)),
            const SizedBox(height: 12),
            TextField(
              key: const Key('habit-name'),
              controller: _name,
              autofocus: widget.existing == null,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(hintText: 'Leer 20 minutos, beber agua…', errorText: _error),
            ),
            const SizedBox(height: 14),
            Text('Qué días', style: TextStyle(color: c.dim, fontSize: 15)),
            const SizedBox(height: 6),
            Row(
              children: [
                for (var d = 1; d <= 7; d++)
                  Expanded(
                    child: Semantics(
                      button: true,
                      selected: _days & (1 << (d - 1)) != 0,
                      child: GestureDetector(
                        key: Key('habit-day-$d'),
                        behavior: HitTestBehavior.opaque,
                        onTap: () => setState(() => _days ^= 1 << (d - 1)),
                        child: Container(
                          height: 44,
                          margin: const EdgeInsets.symmetric(horizontal: 2),
                          alignment: Alignment.center,
                          decoration: cutDecoration(color: _days & (1 << (d - 1)) != 0 ? c.accent : null, edge: _days & (1 << (d - 1)) != 0 ? c.accent : c.edge, cut: 10),
                          child: Text(
                            weekdayLetters[d - 1],
                            style: TextStyle(fontFamily: bodyFont, color: _days & (1 << (d - 1)) != 0 ? c.onAccent : c.ink, fontSize: 16, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            SwitchListTile(
              key: const Key('habit-remind'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Avisarme'),
              subtitle: const Text('Una notificación los días que toca'),
              value: _remind,
              onChanged: (v) => setState(() => _remind = v),
            ),
            if (_remind)
              OutlinedButton.icon(key: const Key('habit-time'), onPressed: _pickTime, icon: const LcdIcon(Icons.schedule), label: Text(minutesLabel(_at))),
            const SizedBox(height: 14),
            FilledButton(key: const Key('habit-save'), onPressed: _save, child: const Text('Guardar')),
            if (widget.existing != null) ...[
              const SizedBox(height: 6),
              TextButton(
                key: const Key('habit-delete'),
                onPressed: _delete,
                child: Text('Borrar el hábito', style: TextStyle(color: c.warn)),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
