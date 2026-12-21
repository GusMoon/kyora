/// **Mensajes y notificaciones**: los mensajes del teléfono (junto al chat del administrador) y, aparte, sus demás notificaciones.
library;

import 'dart:async';

import 'package:flutter/material.dart';

import '../../kyora/data/phoneNotifications.dart';
import '../state/heraState.dart';
import '../theme/widgets.dart';
import 'common.dart';
import 'shell.dart';

/// El chat de HERA y los mensajes del teléfono, lo más nuevo primero.
List<Widget> messageRows(BuildContext context) {
  final state = HeraScope.of(context);
  final chat = state.chat;
  final name = state.settings.adminName;
  final last = chat.messages.lastOrNull;

  final admin = HeraRow(
    key: const Key('messages-chat'),
    leading: HeraAvatar(name: name, size: 40),
    title: name,
    subtitle: last == null ? 'Escríbele cuando quieras' : '${chat.isMine(last) ? 'Tú: ' : ''}${last.preview}',
    trailing: last == null ? null : _When(last.createdAt, unread: chat.unread),
    onTap: () => heraGoTab(context, HeraTab.chat),
  );

  final rows = [
    if (!state.guest) (at: last?.createdAt, row: admin as Widget),
    for (final n in state.messages.items) (at: n.time, row: _PhoneRow(n) as Widget),
  ]..sort((a, b) => (b.at ?? DateTime(0)).compareTo(a.at ?? DateTime(0)));
  return [for (final r in rows) r.row];
}

class _When extends StatelessWidget {
  const _When(this.at, {this.unread = 0});

  final DateTime at;
  final int unread;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.end,
    children: [
      Text(whenText(at), style: hMono(11, color: Hc.ink)),
      if (unread > 0) ...[const SizedBox(height: 4), HeraBadge(unread)],
    ],
  );
}

class _PhoneRow extends StatelessWidget {
  const _PhoneRow(this.note);

  final PhoneNotification note;

  @override
  Widget build(BuildContext context) {
    final app = note.app ?? 'Mensaje';
    final who = note.title ?? app;
    return HeraRow(
      key: Key('message-${note.key}'),
      leading: note.message ? HeraAvatar(name: who, size: 40) : const HeraIconBox.sand(Icons.notifications_rounded),
      title: who,
      subtitle: '${note.title == null ? '' : '$app · '}${note.text?.replaceAll('\n', ' ') ?? ''}',
      trailing: _When(note.time),
      onTap: () async {
        if (!await HeraScope.of(context).messages.open(note.key) && context.mounted) heraToast(context, 'No se pudo abrir $app.');
      },
    );
  }
}

/// La tarjeta que pide el permiso, mientras no se haya dado.
class MessagesAccessCard extends StatelessWidget {
  const MessagesAccessCard({super.key});

  @override
  Widget build(BuildContext context) {
    final messages = HeraScope.of(context).messages;
    return HeraCard(
      key: const Key('messages-access'),
      sand: true,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('Ve aquí tus mensajes y notificaciones', style: hTitle(15)),
          const SizedBox(height: 4),
          Text(
            'Activa «HERA» en el acceso a notificaciones y aquí saldrán tus mensajes de WhatsApp o SMS y los avisos de tus apps. '
            'Se quedan en tu teléfono: no se suben ni los ve nadie más.',
            style: hBody(12, color: Hc.muted),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              HeraButton(key: const Key('messages-allow'), label: 'Activar', small: true, onTap: () => unawaited(messages.openAccessSettings())),
              HeraButton(key: const Key('messages-app-info'), label: 'Ficha de la app', small: true, soft: true, onTap: () => unawaited(messages.openAppInfo())),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '¿Android no te deja activarlo? Toca «Ficha de la app», menú ⋮ y «Permitir ajustes restringidos»; luego vuelve a «Activar».',
            style: hBody(11, color: Hc.muted),
          ),
        ],
      ),
    );
  }
}

class MessagesScreen extends StatelessWidget {
  const MessagesScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = HeraScope.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([state.messages, state.chat, state.settings]),
      builder: (context, _) {
        final others = state.messages.others;
        Widget none(String text) => HeraCard(child: Text(text, style: hBody(13, color: Hc.muted)));
        return HeraScaffold(
          header: const HeraBackHeader('Mensajes y avisos'),
          body: ListView(
            padding: const EdgeInsets.all(12),
            children: [
              if (state.messages.access == false) const MessagesAccessCard(),
              const HeraSection('Mensajes'),
              HeraList(children: messageRows(context)),
              if (state.messages.access == true) ...[
                const HeraSection('Notificaciones'),
                if (others.isEmpty) none('No hay notificaciones en la barra de avisos.') else HeraList(children: [for (final n in others) _PhoneRow(n)]),
              ],
            ],
          ),
        );
      },
    );
  }
}
