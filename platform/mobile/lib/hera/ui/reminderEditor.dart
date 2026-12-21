/// Crear o cambiar un recordatorio: título, nota, día y hora.
library;

import 'package:flutter/material.dart';

import '../state/heraState.dart';
import '../state/reminders.dart';
import '../theme/widgets.dart';
import 'common.dart';

Future<void> editReminder(BuildContext context, [Reminder? reminder]) async {
  final reminders = HeraScope.of(context).reminders;
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Hc.surface,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (context) => _ReminderEditor(reminders: reminders, reminder: reminder),
  );
}

class _ReminderEditor extends StatefulWidget {
  const _ReminderEditor({required this.reminders, this.reminder});

  final HeraReminders reminders;
  final Reminder? reminder;

  @override
  State<_ReminderEditor> createState() => _ReminderEditorState();
}

class _ReminderEditorState extends State<_ReminderEditor> {
  late final _title = TextEditingController(text: widget.reminder?.title ?? '');
  late final _note = TextEditingController(text: widget.reminder?.note ?? '');
  late DateTime? _at = widget.reminder?.at;
  String? _error;

  @override
  void dispose() {
    _title.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final day = await showDatePicker(
      context: context,
      initialDate: _at == null || _at!.isBefore(now) ? now : _at!,
      firstDate: DateTime(now.year, now.month, now.day),
      lastDate: DateTime(now.year + 5),
    );
    if (day == null || !mounted) return;
    final base = _at ?? now.add(const Duration(hours: 1));
    setState(() => _at = DateTime(day.year, day.month, day.day, base.hour, _at == null ? 0 : base.minute));
  }

  Future<void> _pickHour() async {
    final base = _at ?? DateTime.now().add(const Duration(hours: 1));
    final time = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(hour: base.hour, minute: _at == null ? 0 : base.minute),
    );
    if (time == null || !mounted) return;
    setState(() => _at = DateTime(base.year, base.month, base.day, time.hour, time.minute));
  }

  Future<void> _save() async {
    final title = _title.text.trim();
    if (title.isEmpty) {
      setState(() => _error = 'Escribe qué quieres recordar.');
      return;
    }
    final old = widget.reminder;
    Navigator.pop(context);
    if (old == null) {
      await widget.reminders.add(title, note: _note.text, at: _at);
    } else {
      await widget.reminders.update(old.copyWith(title: title, note: _note.text.trim(), at: _at, clearAt: _at == null));
    }
  }

  @override
  Widget build(BuildContext context) {
    final at = _at;
    // el teclado empuja la hoja hacia arriba y, sin él, la zona segura deja libre la barra de navegación del teléfono (los 3 botones)
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.only(bottom: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(widget.reminder == null ? 'Nuevo recordatorio' : 'Recordatorio', style: hTitle(18)),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('reminder-title'),
                  controller: _title,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: '¿Qué hay que recordar?'),
                ),
                const SizedBox(height: 10),
                TextField(
                  key: const Key('reminder-note'),
                  controller: _note,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(labelText: 'Nota (opcional)'),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    HeraButton(label: at == null ? 'Día' : '${shortDay(at)} ${at.year}', icon: Icons.event_rounded, soft: true, small: true, onTap: _pickDay),
                    HeraButton(label: at == null ? 'Hora' : hourText(at), icon: Icons.schedule_rounded, soft: true, small: true, onTap: _pickHour),
                    if (at != null) HeraButton(label: 'Sin aviso', pink: true, small: true, onTap: () => setState(() => _at = null)),
                  ],
                ),
                if (_error != null) ...[const SizedBox(height: 10), Text(_error!, style: hBody(13, color: Hc.danger))],
                const SizedBox(height: 16),
                Row(
                  children: [
                    if (widget.reminder != null) ...[
                      HeraButton(
                        key: const Key('reminder-delete'),
                        label: 'Eliminar',
                        pink: true,
                        onTap: () {
                          Navigator.pop(context);
                          widget.reminders.remove(widget.reminder!);
                        },
                      ),
                      const SizedBox(width: 10),
                    ],
                    Expanded(
                      child: HeraButton(key: const Key('reminder-save'), label: 'Guardar', expand: true, onTap: _save),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
