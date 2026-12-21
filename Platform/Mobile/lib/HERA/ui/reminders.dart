/// **Recordatorios**: la lista entera (se marcan, se editan y se crean).
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kyora/util/format.dart';
import '../state/heraState.dart';
import '../state/reminders.dart';
import '../theme/widgets.dart';
import 'common.dart';
import 'reminderEditor.dart';
import 'shell.dart';

/// «18:00» si es hoy; si no, el día y la hora (vacío si no tiene).
String reminderWhen(Reminder reminder) {
  final at = reminder.at;
  if (at == null) return '';
  return sameDay(at, DateTime.now()) ? hourText(at) : '${shortDay(at)} ${hourText(at)}';
}

class RemindersScreen extends StatelessWidget {
  const RemindersScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final reminders = HeraScope.of(context).reminders;
    return ListenableBuilder(
      listenable: reminders,
      builder: (context, _) => HeraScaffold(
        header: HeraBackHeader(
          'Recordatorios',
          trailing: HeraButton(key: const Key('reminders-add'), label: 'Nuevo', icon: Icons.add_rounded, small: true, onTap: () => editReminder(context)),
        ),
        body: ListView(
          padding: const EdgeInsets.all(12),
          children: [
            if (reminders.items.isEmpty)
              HeraEmpty(icon: Icons.alarm_add_rounded, text: 'No tienes recordatorios.', action: 'Agregar uno', onAction: () => editReminder(context))
            else
              HeraList(sand: true, children: [for (final r in reminders.items) _ReminderRow(r)]),
          ],
        ),
      ),
    );
  }
}

class _ReminderRow extends StatelessWidget {
  const _ReminderRow(this.reminder);

  final Reminder reminder;

  @override
  Widget build(BuildContext context) {
    final reminders = HeraScope.of(context).reminders;
    final at = reminder.at;
    final late = at != null && !reminder.done && at.isBefore(DateTime.now());
    return HeraRow(
      key: Key('reminder-${reminder.id}'),
      leading: Tooltip(
        message: reminder.done ? 'Marcar pendiente' : 'Marcar hecho',
        child: InkWell(
          key: Key('reminder-done-${reminder.id}'),
          customBorder: const CircleBorder(),
          onTap: () => unawaited(reminders.toggle(reminder)),
          child: reminder.done
              ? const HeraIconBox.wine(Icons.check_rounded, size: 36)
              : HeraIconBox(Icons.alarm_rounded, color: Hc.surface, size: 36),
        ),
      ),
      title: reminder.title,
      subtitle: reminder.note.isEmpty ? null : reminder.note,
      titleColor: reminder.done ? Hc.muted : null,
      trailing: Text(reminderWhen(reminder), style: hMono(11, color: late ? Hc.danger : Hc.ink)),
      onTap: () => editReminder(context, reminder),
    );
  }
}
